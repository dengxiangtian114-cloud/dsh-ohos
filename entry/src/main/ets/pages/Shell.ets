/**
 * Shell.ets — 纯套壳：两个网页（dsh-ohos 本机核心 / Agents Anywhere），左侧白色三选项竖栏。
 * 没有地址栏、前进后退、刷新、菜单。
 *
 * dsh 核心 = 本 App 进程内的 Node 运行时（@fellow99/node-bridge + node-runtime），
 * 首次启动时把 resfile 里的 dsh 负载解包到 filesDir，再 runCli() 起 web server，
 * 然后把日志里带 token 的 URL 交给 WebView 加载。全程不联网到 Mac。
 */
import { NodeRuntime, NodeState, NodeStartResult, NodeLogEntry } from '@fellow99/node-bridge';
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { AA_URL, AA_BOOT_JS } from '../common/AaScripts';
import { setPipEnabled, setCoreState } from '../agent/PipNote';
import { LaunchDefaults, loadLaunchDefaults, savePipLaunchDefault, saveCoreLaunchDefault } from '../agent/LaunchDefaults';
import { Terminal } from './Terminal';
import { MarkdownReader } from './MarkdownReader';
import { UpdateManager, UPDATE_SOURCES, UpdateCheckResult, UpdateSource, InstallOutcome, UpdateProgress, UpdateControl } from '../agent/UpdateManager';

const TAG: string = 'DshShell';
const PORT: string = '3081';
const LOCAL_BASE: string = `http://127.0.0.1:${PORT}`;
const CTL_BASE: string = 'http://127.0.0.1:3999';
const REPO_URL: string = 'https://github.com/dengxiangtian114-cloud/dsh-ohos';

interface CoreProgress {
  step: string;
  detail: string;
  ts: number;
}

function formatBytes(n: number): string {
  const v: number = n > 0 ? n : 0;
  if (v >= 1024 * 1024 * 1024) {
    return (v / 1024 / 1024 / 1024).toFixed(2) + ' GB';
  }
  if (v >= 1024 * 1024) {
    return (v / 1024 / 1024).toFixed(1) + ' MB';
  }
  if (v >= 1024) {
    return (v / 1024).toFixed(0) + ' KB';
  }
  return Math.round(v) + ' B';
}

function formatSpeed(bps: number): string {
  return bps > 0 ? formatBytes(bps) + '/s' : '—';
}

@Entry
@Component
struct Shell {
  @State pane: number = 0;             // 0 = dsh-ohos, 1 = Agents Anywhere, 2 = Terminal
  @State termMounted: boolean = false; // 首次打开 Terminal 后才挂载，之后仅切显隐（保留日志与 shell 状态）
  @State coreOn: boolean = true;      // 当前会话的核心开关
  @State coreAlive: boolean = false;
  @State pipOn: boolean = true;       // 当前会话的浮窗开关
  @State pipDefaultOn: boolean = true;  // 每次打开 App 时的浮窗默认（设置面板配置）
  @State coreDefaultOn: boolean = true; // 每次打开 App 时的核心默认（设置面板配置）
  @State pageState: string = 'booting';
  @State corePhase: string = 'stopped'; // starting | running | stopped（用于启动白屏与浮窗状态）
  @State startStep: string = '启动内置 DSH 核心';
  @State startDetail: string = '正在加载内置 Node 运行时';
  @State dshUrl: string = 'about:blank';
  @State dbg: string = '';
  @State settingsOpen: boolean = false;
  @State notesReaderOpen: boolean = false;
  @State updateSourceId: string = 'github';
  @State updateCustomBase: string = 'http://127.0.0.1:8800';
  @State currentVersion: string = '0.0.0';
  @State latestVersion: string = '';
  @State updateMessage: string = '点击“检测更新”获取最新版本。';
  @State releaseNotes: string = '';
  @State updateAvailable: boolean = false;
  @State checking: boolean = false;
  @State installing: boolean = false;
  @State updateProgress: UpdateProgress = {
    step: '',
    detail: '',
    downloaded: 0,
    total: 0,
    speed: 0,
    speedLabel: '当前下载速度',
    percent: 0
  };

  private dshCtl: webview.WebviewController = new webview.WebviewController();
  private aaCtl: webview.WebviewController = new webview.WebviewController();
  private rt: NodeRuntime = NodeRuntime.getInstance();
  private timer: number = -1;
  private probeTimer: number = -1;
  private progressTimer: number = -1;
  private started: boolean = false;
  private loaded: boolean = false;
  private retries: number = 0;
  private t0: number = 0;
  private tryUrl: string = '';
  private tryAt: number = 0;
  private retryTimer: number = -1;
  private lastUpdate: UpdateCheckResult | null = null;
  private updateControl: UpdateControl | null = null;

  aboutToAppear(): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    const launch: LaunchDefaults = loadLaunchDefaults(ctx.filesDir);
    this.pipDefaultOn = launch.pip;
    this.coreDefaultOn = launch.core;
    this.pipOn = launch.pip;
    setPipEnabled(launch.pip);
    this.coreOn = launch.core;
    this.pageState = this.coreOn ? 'booting' : 'stopped';
    if (this.coreOn) {
      this.bootCore();
    } else {
      this.corePhase = 'stopped';
      this.startStep = 'DSH 核心已关闭';
      this.startDetail = '';
      setCoreState('stopped');
    }
    this.currentVersion = UpdateManager.currentVersion();
    this.timer = setInterval(() => this.poll(), 1200);
    this.probeTimer = setInterval(() => this.probe(), 8000);
    this.progressTimer = setInterval(() => this.refreshProgress(), 250);
  }

  aboutToDisappear(): void {
    if (this.timer > 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
    if (this.probeTimer > 0) {
      clearInterval(this.probeTimer);
      this.probeTimer = -1;
    }
    if (this.progressTimer > 0) {
      clearInterval(this.progressTimer);
      this.progressTimer = -1;
    }
  }

  // ---------- 核心 ----------

  private bootCore(): void {
    if (this.started) {
      return;
    }
    this.started = true;
    const ctx = getContext(this) as common.UIAbilityContext;
    const rt = this.rt;
    if (rt.isRunning()) {
      this.pageState = 'running';
      this.corePhase = 'running';
      this.startStep = 'DSH 核心已在运行';
      this.startDetail = '正在加载工作台界面';
      setCoreState('running');
      return;
    }
    try {
      this.corePhase = 'starting';
      this.startStep = '启动内置 DSH 核心';
      this.startDetail = '正在加载内置 Node 运行时';
      setCoreState('starting');
      const r: NodeStartResult = rt.start(ctx, {
        scriptPath: `${ctx.resourceDir}/node/bootstrap.js`,
        payloadRoot: `${ctx.filesDir}/payload`,
        homeDir: ctx.filesDir,
        logPath: `${ctx.filesDir}/payload/node.log`,
        flags: '--expose-internals --no-verify-heap',
        env: { NODE_ENV: 'production', DSH_PORT: PORT },
        jitless: false
      });
      this.pageState = r.ok ? 'starting' : `failed:${r.code}`;
      this.t0 = Date.now();
      if (!r.ok) {
        this.corePhase = 'stopped';
        this.startStep = 'DSH 核心启动失败';
        this.startDetail = `Node 启动失败（code ${r.code}）`;
        setCoreState('stopped');
      }
      hilog.info(0x0000, TAG, 'core start ok=%{public}s code=%{public}d', `${r.ok}`, r.code);
    } catch (e) {
      this.pageState = 'start-threw';
      this.corePhase = 'stopped';
      this.startStep = 'DSH 核心启动失败';
      this.startDetail = `${e}`;
      setCoreState('stopped');
      hilog.error(0x0000, TAG, 'core start threw %{public}s', `${e}`);
    }
  }

  /** 读取 bootstrap 写出的启动阶段（白屏和后台浮窗都以此为准） */
  private refreshProgress(): void {
    if (!this.coreOn || this.pageState === 'ready') {
      return;
    }
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const text = fs.readTextSync(`${ctx.filesDir}/.core-progress.json`);
      const p = JSON.parse(text) as CoreProgress;
      if (p.ts >= this.t0 - 2000 && (p.step.length > 0 || p.detail.length > 0)) {
        if (p.step !== this.startStep) {
          this.startStep = p.step;
        }
        if (p.detail !== this.startDetail) {
          this.startDetail = p.detail;
        }
      }
    } catch (e) {
      // 进度文件尚未写出或解析失败时沿用当前文案
    }
  }

  private startTitle(): string {
    if (this.pageState.indexOf('failed:') === 0 || this.pageState === 'start-threw') {
      return 'DSH 核心启动失败';
    }
    if (this.corePhase === 'running') {
      return this.pageState === 'retry' ? 'DSH 界面加载重试中' : '正在加载 DSH 界面';
    }
    return 'DSH核心正在启动';
  }

  /** 轮询 node 日志，抓到 `dsh web: http://…` 就加载；失败按退避重试 */
  private poll(): void {
    try {
      const logs: NodeLogEntry[] = this.rt.logs(40);
      if (!this.loaded) {
        let url = '';
        for (let i = logs.length - 1; i >= 0; i--) {
          if (logs[i].at < this.t0 - 500) {
            continue;
          }
          const m = /dsh web: (http:\/\/\S+)/.exec(logs[i].text);
          if (m) {
            url = m[1];
            break;
          }
        }
        if (url.length > 0) {
          const now = Date.now();
          const same = url === this.tryUrl;
          if (!same || now - this.tryAt > 3000) {
            this.tryUrl = url;
            this.tryAt = now;
            this.corePhase = 'running';
            this.startStep = 'DSH 核心已就绪';
            this.startDetail = '正在加载工作台界面';
            setCoreState('running');
            this.tryLoad(url);
          }
        }
      }
      if (this.pageState === 'starting' && this.rt.isRunning()) {
        this.pageState = 'running';
      }

    } catch (e) {
      hilog.warn(0x0000, TAG, 'poll failed');
    }
  }

  private tryLoad(url: string): void {
    try {
      this.dshCtl.loadUrl(url);
      this.dshUrl = url;
      this.loaded = true;
      this.retries = 0;
      this.pageState = 'loading';
      this.corePhase = 'running';
      this.startStep = 'DSH 核心已就绪';
      this.startDetail = '正在加载工作台界面';
    } catch (e) {
      this.scheduleRetry(url);
    }
  }

  private scheduleRetry(url: string): void {
    this.loaded = false;
    this.pageState = 'retry';
  }

  private probe(): void {
    if (!this.coreOn) {
      this.coreAlive = false;
      return;
    }
    const req = http.createHttp();
    req.request(LOCAL_BASE + '/', { method: http.RequestMethod.GET, connectTimeout: 2000, readTimeout: 2000 })
      .then((resp: http.HttpResponse) => {
        this.coreAlive = resp.responseCode > 0 && resp.responseCode < 500;
        req.destroy();
      })
      .catch(() => {
        this.coreAlive = false;
        req.destroy();
      });
  }

  /** 调 bootstrap 的控制口：stop = terminate 掉跑 dsh 的 worker，start = 再拉一个 */
  private coreCtl(action: string): void {
    const req = http.createHttp();
    req.request(`${CTL_BASE}/__core/${action}`,
      { method: http.RequestMethod.GET, connectTimeout: 3000, readTimeout: 15000 })
      .then(() => {
        req.destroy();
      })
      .catch(() => {
        req.destroy();
      });
  }

  /** 第三个按键：核心开关（可反复切换，不再退出 App；仅影响当前会话） */
  private toggleCore(): void {
    if (this.coreOn) {
      this.coreOn = false;
      this.coreAlive = false;
      this.loaded = false;
      this.pageState = 'stopped';
      this.corePhase = 'stopped';
      this.startStep = 'DSH 核心已关闭';
      this.startDetail = '';
      setCoreState('stopped');
      if (this.rt.isRunning()) {
        this.coreCtl('stop');
      }
      try {
        this.dshCtl.loadUrl('about:blank');
      } catch (e) {}
    } else {
      this.coreOn = true;
      this.loaded = false;
      this.pageState = 'starting';
      this.corePhase = 'starting';
      this.startStep = '启动内置 DSH 核心';
      this.startDetail = this.rt.isRunning() ? '正在重新启动 DSH 核心进程' : '正在加载内置 Node 运行时';
      setCoreState('starting');
      this.t0 = Date.now();
      this.tryUrl = '';
      if (this.rt.isRunning()) {
        this.coreCtl('start');
      } else {
        // 启动时默认关闭核心的情况下运行时还没拉起：这里首次拉起
        this.started = false;
        this.bootCore();
      }
    }
  }

  /** 浮窗开关：只切换当前会话是否自动拉起画中画卡片；启动默认在设置面板配置 */
  private togglePip(): void {
    const next: boolean = !this.pipOn;
    this.pipOn = next;
    setPipEnabled(next);
  }

  // ---------- 启动默认（设置面板） ----------

  private setPipLaunchDefault(on: boolean): void {
    this.pipDefaultOn = on;
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      savePipLaunchDefault(ctx.filesDir, on);
    } catch (e) {
      hilog.warn(0x0000, TAG, 'pip default save failed');
    }
  }

  private setCoreLaunchDefault(on: boolean): void {
    this.coreDefaultOn = on;
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      saveCoreLaunchDefault(ctx.filesDir, on);
    } catch (e) {
      hilog.warn(0x0000, TAG, 'core default save failed');
    }
  }

  // ---------- 设置 / 更新 ----------

  private resetUpdateInfo(msg: string): void {
    this.latestVersion = '';
    this.releaseNotes = '';
    this.updateAvailable = false;
    this.lastUpdate = null;
    this.updateMessage = msg;
    this.updateProgress = {
      step: '',
      detail: '',
      downloaded: 0,
      total: 0,
      speed: 0,
      speedLabel: '当前下载速度',
      percent: 0,
      stoppable: false
    };
  }

  private selectSource(id: string): void {
    if (this.checking || this.installing || this.updateSourceId === id) {
      return;
    }
    this.updateSourceId = id;
    this.resetUpdateInfo('点击“检测更新”获取最新版本。');
  }

  private checkUpdate(): void {
    if (this.checking || this.installing) {
      return;
    }
    this.checking = true;
    this.resetUpdateInfo('正在检测更新…');
    const source: string = this.updateSourceId;
    const customBase: string = this.updateCustomBase;
    UpdateManager.check(source, customBase).then((r: UpdateCheckResult) => {
      this.checking = false;
      this.lastUpdate = r;
      this.currentVersion = r.currentVersion;
      this.latestVersion = r.latestVersion;
      this.releaseNotes = r.releaseNotes;
      this.updateAvailable = r.hasUpdate;
      this.updateMessage = r.message;
    }).catch((err: Error) => {
      this.checking = false;
      this.updateMessage = '检测失败：' + err.message;
    });
  }

  private startUpdate(): void {
    if (this.installing || this.checking) {
      return;
    }
    const info: UpdateCheckResult | null = this.lastUpdate;
    if (info === null || !info.hasUpdate) {
      return;
    }
    this.installing = true;
    this.updateMessage = `正在下载并安装 v${info.latestVersion}…安装完成后应用会退出，请重新打开。`;
    this.updateProgress = {
      step: '准备更新',
      detail: '正在启动更新通道…',
      downloaded: 0,
      total: info.assetSize,
      speed: 0,
      speedLabel: '当前下载速度',
      percent: 0,
      stoppable: false
    };
    const control: UpdateControl = new UpdateControl();
    this.updateControl = control;
    const ctx = getContext(this) as common.UIAbilityContext;
    UpdateManager.install(ctx, info, (p: UpdateProgress) => {
      this.updateProgress = p;
    }, control).then((o: InstallOutcome) => {
      this.installing = false;
      this.updateControl = null;
      this.updateMessage = o.message;
      const cur: UpdateProgress = this.updateProgress;
      this.updateProgress = {
        step: o.ok ? '安装完成' : (o.deleted === true ? '已删除下载项' : '更新停止'),
        detail: o.ok ? '重新打开应用以使用新版本' : o.message,
        downloaded: cur.downloaded,
        total: cur.total,
        speed: 0,
        speedLabel: cur.speedLabel,
        percent: o.ok ? 100 : cur.percent,
        reused: cur.reused,
        network: cur.network,
        stoppable: false
      };
      if (o.ok) {
        this.updateAvailable = false;
      }
    }).catch((err: Error) => {
      this.installing = false;
      this.updateControl = null;
      this.updateMessage = '更新失败：' + err.message;
      const cur: UpdateProgress = this.updateProgress;
      this.updateProgress = {
        step: '更新失败',
        detail: err.message,
        downloaded: cur.downloaded,
        total: cur.total,
        speed: 0,
        speedLabel: cur.speedLabel,
        percent: cur.percent,
        reused: cur.reused,
        network: cur.network,
        stoppable: false
      };
    });
  }

  /** 停止下载（保留 .part 分块文件，可继续） */
  private stopUpdate(): void {
    const c: UpdateControl | null = this.updateControl;
    if (c === null || !this.installing) {
      return;
    }
    c.pause();
    const cur: UpdateProgress = this.updateProgress;
    this.updateProgress = {
      step: '已暂停',
      detail: '下载已停止：可点击“继续更新”从断点继续，或点击“删除下载项”清理已下载部分。',
      downloaded: cur.downloaded,
      total: cur.total,
      speed: 0,
      speedLabel: cur.speedLabel,
      percent: cur.percent,
      reused: cur.reused,
      network: cur.network,
      stoppable: true
    };
    this.updateMessage = '已停止下载，可继续更新或删除下载项。';
  }

  /** 从暂停处继续下载 */
  private resumeUpdate(): void {
    const c: UpdateControl | null = this.updateControl;
    if (c === null || !this.installing) {
      return;
    }
    c.resume();
    const cur: UpdateProgress = this.updateProgress;
    this.updateProgress = {
      step: '正在下载更新包',
      detail: '正在继续下载，从已完成的分块边界恢复…',
      downloaded: cur.downloaded,
      total: cur.total,
      speed: 0,
      speedLabel: cur.speedLabel,
      percent: cur.percent,
      reused: cur.reused,
      network: cur.network,
      stoppable: true
    };
    this.updateMessage = '继续下载更新…';
  }

  /** 删除已下载的更新项（删除 .part，并结束本次更新） */
  private deleteUpdate(): void {
    const c: UpdateControl | null = this.updateControl;
    if (c === null) {
      return;
    }
    c.cancel();
    this.updateMessage = '正在删除已下载的更新项…';
  }

  private openRepo(): void {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      ctx.openLink(REPO_URL).catch((err: Error) => {
        hilog.warn(0x0000, TAG, 'open repo failed %{public}s', err.message);
      });
    } catch (e) {
      hilog.warn(0x0000, TAG, 'open repo threw');
    }
  }

  // ---------- UI ----------

  @Builder
  railItem(index: number, glyph: string, label: string) {
    Column({ space: 6 }) {
      Text(glyph)
        .fontSize(19)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pane === index ? '#0A59F7' : '#3C3C43')
        .textAlign(TextAlign.Center)
        .width(44)
        .height(44)
        .borderRadius(14)
        .backgroundColor(this.pane === index ? '#E9F1FF' : '#F4F5F7')
      Text(label)
        .fontSize(11)
        .fontColor(this.pane === index ? '#0A59F7' : '#6B6B70')
        .maxLines(1)
    }
    .width('100%')
    .height(84)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      if (index === 2) {
        this.termMounted = true;
      }
      this.pane = index;
    })
  }

  /** 左侧栏设置入口：位于浮窗 / 核心开关上方；扁平化矢量图标与其它栏图标风格统一 */
  @Builder
  settingsSwitch() {
    Column({ space: 6 }) {
      Stack() {
        Column()
          .width(44)
          .height(44)
          .borderRadius(14)
          .backgroundColor(this.settingsOpen ? '#E9F1FF' : '#F4F5F7')
        SymbolGlyph($r('sys.symbol.gearshape'))
          .fontSize(22)
          .fontColor([this.settingsOpen ? '#0A59F7' : '#3C3C43'])
      }
      Text('设置')
        .fontSize(11)
        .fontColor(this.settingsOpen ? '#0A59F7' : '#6B6B70')
    }
    .width('100%')
    .height(88)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.settingsOpen = !this.settingsOpen;
    })
  }

  /** 左侧栏靠下的浮窗开关：与核心开关同款，放在核心开关上方 */
  @Builder
  pipSwitch() {
    Column({ space: 6 }) {
      Row() {
        Text('▣')
          .fontSize(20)
          .fontColor(this.pipOn ? '#0A59F7' : '#8A8A8E')
      }
      .width(44)
      .height(44)
      .borderRadius(22)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.pipOn ? '#E9F1FF' : '#F0F0F2')
      Text(this.pipOn ? '浮窗 开' : '浮窗 关')
        .fontSize(11)
        .fontColor(this.pipOn ? '#0A59F7' : '#8A8A8E')
    }
    .width('100%')
    .height(96)
    .justifyContent(FlexAlign.Center)
    .onClick(() => this.togglePip())
  }

  @Builder
  rail() {
    Column() {
      this.railItem(0, 'D', 'dsh-ohos')
      this.railItem(1, 'A', 'Agents')
      this.railItem(2, '>_', 'Terminal')

      Blank()
      this.settingsSwitch()
      this.pipSwitch()

      Column({ space: 6 }) {
        Row() {
          SymbolGlyph($r('sys.symbol.power'))
            .fontSize(22)
            .fontColor([this.coreOn ? '#0A59F7' : '#8A8A8E'])
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .backgroundColor(this.coreOn ? '#E9F1FF' : '#F0F0F2')
        Text(this.coreOn ? '核心 开' : '核心 关')
          .fontSize(11)
          .fontColor(this.coreOn ? '#0A59F7' : '#8A8A8E')
        Column()
          .width(5)
          .height(5)
          .borderRadius(3)
          .backgroundColor(this.coreOn && this.coreAlive ? '#0A59F7' : '#C7C7CC')
      }
      .width('100%')
      .height(96)
      .justifyContent(FlexAlign.Center)
      .onClick(() => this.toggleCore())
    }
    .width(104)
    .height('100%')
    .padding({ top: 14, bottom: 14 })
    .backgroundColor(Color.White)
  }

  @Builder
  sourceChip(s: UpdateSource) {
    Text(s.label)
      .fontSize(13)
      .fontColor(this.updateSourceId === s.id ? '#0A59F7' : '#5B5B60')
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .borderRadius(14)
      .backgroundColor(this.updateSourceId === s.id ? '#E9F1FF' : '#F4F5F7')
      .onClick(() => this.selectSource(s.id))
  }

  /** 更新进度：当前步骤、总下载量、已下载量与实时速度 */
  @Builder
  updateProgressPanel() {
    Column({ space: 6 }) {
      Row() {
        Text('当前步骤')
          .fontSize(12)
          .fontColor('#5B5B60')
        Blank()
        Text(this.updateProgress.step.length > 0 ? this.updateProgress.step : '准备更新')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor('#0A59F7')
      }
      .width('100%')

      Progress({ value: this.updateProgress.percent, total: 100, type: ProgressType.Linear })
        .width('100%')
        .height(8)
        .color('#0A59F7')
        .backgroundColor('#DCE6F7')

      if (this.updateProgress.detail.length > 0) {
        Text(this.updateProgress.detail)
          .fontSize(12)
          .fontColor('#5B5B60')
          .lineHeight(17)
      }

      Text(`${this.updateProgress.reused !== undefined ? '更新包大小' : '总下载量'}：${this.updateProgress.total > 0 ? formatBytes(this.updateProgress.total) : '获取中…'}`)
        .fontSize(12)
        .fontColor('#3C3C43')
      Text(`${this.updateProgress.reused !== undefined ? '已处理量' : '已下载量'}：${formatBytes(this.updateProgress.downloaded)}（${Math.round(this.updateProgress.percent)}%）`)
        .fontSize(12)
        .fontColor('#3C3C43')
      if (this.updateProgress.reused !== undefined || this.updateProgress.network !== undefined) {
        Text(`复用本机：${formatBytes(this.updateProgress.reused !== undefined ? this.updateProgress.reused : 0)} · 实际下载：${formatBytes(this.updateProgress.network !== undefined ? this.updateProgress.network : 0)}`)
          .fontSize(12)
          .fontColor('#0A59F7')
      }
      Text(`${this.updateProgress.speedLabel}：${formatSpeed(this.updateProgress.speed)}`)
        .fontSize(12)
        .fontColor('#3C3C43')

      if (this.installing && this.updateProgress.stoppable === true) {
        Row({ space: 10 }) {
          if (this.updateProgress.step === '已暂停') {
            Button('继续更新')
              .layoutWeight(1)
              .height(38)
              .fontSize(14)
              .backgroundColor('#0A59F7')
              .fontColor(Color.White)
              .onClick(() => this.resumeUpdate())
            Button('删除下载项')
              .layoutWeight(1)
              .height(38)
              .fontSize(14)
              .fontColor('#D93025')
              .backgroundColor('#FDECEA')
              .onClick(() => this.deleteUpdate())
          } else {
            Button('停止下载')
              .layoutWeight(1)
              .height(38)
              .fontSize(14)
              .fontColor('#5B5B60')
              .backgroundColor('#E6E8EC')
              .onClick(() => this.stopUpdate())
          }
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(12)
    .borderRadius(10)
    .backgroundColor('#F2F6FF')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  settingsOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.settingsOpen = false;
        })

      Column() {
        Row() {
          Column({ space: 3 }) {
            Text('设置')
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor('#1C1C1E')
            Text(`dsh-ohos v${this.currentVersion}`)
              .fontSize(12)
              .fontColor('#8A8A8E')
          }
          .alignItems(HorizontalAlign.Start)

          Blank()

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(18)
              .fontColor(['#3C3C43'])
          }
          .width(40)
          .height(40)
          .backgroundColor('#F0F0F2')
          .onClick(() => {
            this.settingsOpen = false;
          })
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 14 })

        Divider()
          .color('#EEEEF0')

        Scroll() {
          Column({ space: 14 }) {
            Text('启动默认')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor('#1C1C1E')

            Text('每次打开应用时的默认状态，两项独立设置；左侧栏的开关只影响当前这次打开，下次打开仍按这里的默认值。')
              .fontSize(12)
              .fontColor('#8A8A8E')
              .lineHeight(18)

            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text('默认开启浮窗')
                  .fontSize(14)
                  .fontColor('#1C1C1E')
                Text('打开应用时自动启用后台画中画提示')
                  .fontSize(11)
                  .fontColor('#8A8A8E')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.pipDefaultOn })
                .selectedColor('#0A59F7')
                .onChange((on: boolean) => {
                  this.setPipLaunchDefault(on);
                })
            }
            .width('100%')

            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text('默认开启 dsh 核心')
                  .fontSize(14)
                  .fontColor('#1C1C1E')
                Text('打开应用时自动启动 dsh 核心，关闭后可在侧栏手动开启')
                  .fontSize(11)
                  .fontColor('#8A8A8E')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.coreDefaultOn })
                .selectedColor('#0A59F7')
                .onChange((on: boolean) => {
                  this.setCoreLaunchDefault(on);
                })
            }
            .width('100%')

            Text('修改后下次打开应用生效。')
              .fontSize(11)
              .fontColor('#9A9AA0')

            Divider()
              .color('#EEEEF0')

            Text('应用更新')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor('#1C1C1E')

            Row() {
              Text('当前版本')
                .fontSize(14)
                .fontColor('#5B5B60')
              Blank()
              Text('v' + this.currentVersion)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor('#1C1C1E')
            }
            .width('100%')

            if (this.latestVersion.length > 0) {
              Row() {
                Text('最新版本')
                  .fontSize(14)
                  .fontColor('#5B5B60')
                Blank()
                Text('v' + this.latestVersion)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.updateAvailable ? '#0A59F7' : '#1C1C1E')
              }
              .width('100%')
            }

            Text('更新源')
              .fontSize(14)
              .fontColor('#5B5B60')

            Row({ space: 8 }) {
              ForEach(UPDATE_SOURCES, (s: UpdateSource) => {
                this.sourceChip(s)
              }, (s: UpdateSource) => s.id)
            }
            .width('100%')

            if (this.updateSourceId === 'custom') {
              TextInput({ text: this.updateCustomBase, placeholder: 'http://127.0.0.1:8800' })
                .height(42)
                .fontSize(13)
                .backgroundColor('#F4F5F7')
                .borderRadius(10)
                .padding({ left: 12, right: 12 })
                .onChange((value: string) => {
                  this.updateCustomBase = value;
                })
              Text('自定义源填写 API 根地址（自动拼接 /repos/dengxiangtian114-cloud/dsh-ohos/releases/latest），也可填写完整 release API URL。')
                .fontSize(11)
                .fontColor('#8A8A8E')
                .lineHeight(17)
            }

            Button(this.checking ? '检测中…' : '检测更新')
              .height(42)
              .fontSize(15)
              .backgroundColor('#0A59F7')
              .fontColor(Color.White)
              .enabled(!this.checking && !this.installing)
              .onClick(() => this.checkUpdate())

            Text(this.updateMessage)
              .fontSize(13)
              .fontColor(this.updateAvailable ? '#0A59F7' : '#5B5B60')
              .lineHeight(20)

            if (this.installing || this.updateProgress.step.length > 0) {
              this.updateProgressPanel()
            }

            if (this.releaseNotes.length > 0) {
              Column({ space: 8 }) {
                Row() {
                  Text('更新说明')
                    .fontSize(14)
                    .fontColor('#5B5B60')
                  Blank()
                  Button('阅读更新说明')
                    .height(30)
                    .fontSize(12)
                    .fontColor('#0A59F7')
                    .backgroundColor('#E9F1FF')
                    .onClick(() => {
                      this.notesReaderOpen = true;
                    })
                }
                .width('100%')

                Text(this.releaseNotes)
                  .fontSize(12)
                  .fontColor('#3C3C43')
                  .lineHeight(19)
                  .maxLines(3)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(12)
              .borderRadius(10)
              .backgroundColor('#F7F8FA')
            }

            Button(this.installing ? '正在更新…' : (this.updateAvailable ? `立即更新到 v${this.latestVersion}` : '立即更新'))
              .height(44)
              .fontSize(15)
              .backgroundColor(this.updateAvailable ? '#0A59F7' : '#DADADF')
              .fontColor(Color.White)
              .enabled(this.updateAvailable && !this.installing && !this.checking)
              .onClick(() => this.startUpdate())

            Text('更新会保留 App 数据：DSH API Key、Agents Anywhere 登录、会话和已安装插件；仅刷新本项目随包插件。安装完成后应用会退出，请重新打开。')
              .fontSize(12)
              .fontColor('#8A8A8E')
              .lineHeight(18)

            Divider()
              .color('#EEEEF0')

            Text('项目与许可')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor('#1C1C1E')

            Row({ space: 10 }) {
              Text(REPO_URL)
                .fontSize(13)
                .fontColor('#0A59F7')
                .copyOption(CopyOptions.LocalDevice)
                .layoutWeight(1)
              Button('打开仓库')
                .height(34)
                .fontSize(12)
                .backgroundColor('#F0F0F2')
                .fontColor('#0A59F7')
                .onClick(() => this.openRepo())
            }
            .width('100%')

            Column({ space: 6 }) {
              Text('本项目以 MITNC-1.0 发布。使用的其他 MIT 项目主要包括：')
                .fontSize(12)
                .fontColor('#5B5B60')
                .lineHeight(19)
              Text('• DeepSeek Harness (dsh) 及多数 @deepseek-ai 包 — MIT / Apache-2.0')
                .fontSize(12)
                .fontColor('#3C3C43')
                .lineHeight(18)
              Text('• Node.js (libnode) — MIT')
                .fontSize(12)
                .fontColor('#3C3C43')
                .lineHeight(18)
              Text('• @fellow99/node-bridge / node-runtime — MIT')
                .fontSize(12)
                .fontColor('#3C3C43')
                .lineHeight(18)
              Text('• dsh-pip-status — MIT')
                .fontSize(12)
                .fontColor('#3C3C43')
                .lineHeight(18)
              Text('• @agents-anywhere/dsh-bridge-next — MIT')
                .fontSize(12)
                .fontColor('#3C3C43')
                .lineHeight(18)
              Text('• dsh-cua-harmonyos — 本项目 (MITNC-1.0)')
                .fontSize(12)
                .fontColor('#3C3C43')
                .lineHeight(18)
              Text('完整第三方清单见仓库 THIRD_PARTY_NOTICES.md。')
                .fontSize(11)
                .fontColor('#8A8A8E')
                .lineHeight(17)
                .margin({ top: 4 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 16, bottom: 24 })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Auto)
      }
      .width('82%')
      .constraintSize({ maxWidth: 760, minWidth: 300 })
      .height('88%')
      .backgroundColor(Color.White)
      .borderRadius(20)
      .clip(true)
    }
    .width('100%')
    .height('100%')
    .zIndex(20)
  }

  @Builder
  notesReaderOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.notesReaderOpen = false;
        })

      Column() {
        Row() {
          Column({ space: 3 }) {
            Text('更新说明')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor('#1C1C1E')
            Text(this.latestVersion.length > 0 ? `v${this.latestVersion}` : `当前版本 v${this.currentVersion}`)
              .fontSize(12)
              .fontColor('#8A8A8E')
          }
          .alignItems(HorizontalAlign.Start)

          Blank()

          Button('关闭')
            .height(34)
            .fontSize(13)
            .fontColor('#3C3C43')
            .backgroundColor('#F0F0F2')
            .onClick(() => {
              this.notesReaderOpen = false;
            })
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 18, bottom: 12 })

        Divider()
          .color('#EEEEF0')

        Scroll() {
          Column() {
            MarkdownReader({ markdown: this.releaseNotes })
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 16, bottom: 24 })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Auto)
        .align(Alignment.TopStart)
      }
      .width('88%')
      .constraintSize({ maxWidth: 900, minWidth: 320 })
      .height('90%')
      .backgroundColor(Color.White)
      .borderRadius(20)
      .clip(true)
    }
    .width('100%')
    .height('100%')
    .zIndex(30)
  }

  build() {
    Column() {
      // 顶部留白：避让系统状态栏
      Row()
        .width('100%')
        .height(38)
        .backgroundColor(Color.White)

      Row() {
        this.rail()

        Stack({ alignContent: Alignment.Center }) {
          Web({ src: 'about:blank', controller: this.dshCtl })
            .width('100%')
            .height('100%')
            .darkMode(WebDarkMode.Auto)
            .domStorageAccess(true)
            .javaScriptAccess(true)
            .fileAccess(false)
            .onPageBegin((e) => {
              hilog.info(0x0000, TAG, 'begin %{public}s', e.url.slice(0, 80));
            })
            .onConsole((e) => {
              hilog.info(0x0000, TAG, 'console %{public}s', e.message.getMessage().slice(0, 80));
              return false;
            })
            .onPageEnd(() => {
              try {
                const cur = this.dshCtl.getUrl();
                if (this.coreOn && this.loaded && this.dshUrl !== 'about:blank' && cur !== 'about:blank'
                  && cur !== '') {
                  this.pageState = 'ready';
                  this.coreAlive = true;
                  this.corePhase = 'running';
                }
                hilog.info(0x0000, TAG, 'end %{public}s', cur.slice(0, 80));
              } catch (err) {}
            })
            .onErrorReceive((e) => {
              if (this.coreOn && !this.loaded && this.dshUrl !== 'about:blank') {
                this.scheduleRetry(this.dshUrl);
              }
              hilog.warn(0x0000, TAG, 'dsh web error %{public}d', e.error.getErrorCode());
            })
            .zIndex(this.pane === 0 ? 2 : 1)
            .visibility(this.pane === 0 ? Visibility.Visible : Visibility.None)

          Web({ src: AA_URL, controller: this.aaCtl })
            .width('100%')
            .height('100%')
            .darkMode(WebDarkMode.Off)
            .domStorageAccess(true)
            .javaScriptAccess(true)
            .fileAccess(false)
            .javaScriptOnDocumentStart([{ script: AA_BOOT_JS, scriptRules: ['*'] }])
            .zIndex(this.pane === 1 ? 2 : 1)
            .visibility(this.pane === 1 ? Visibility.Visible : Visibility.None)

          if (this.termMounted) {
            Stack() {
              Terminal()
            }
            .width('100%')
            .height('100%')
            .zIndex(this.pane === 2 ? 3 : 1)
            .visibility(this.pane === 2 ? Visibility.Visible : Visibility.None)
          }

          if (!this.coreOn && this.pane === 0) {
            Column({ space: 10 }) {
              Text('核心已关闭')
                .fontSize(17)
                .fontColor('#6B6B70')
              Text('点击左侧「核心」开关即可启动')
                .fontSize(13)
                .fontColor('#9A9AA0')
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .backgroundColor('#FAFAFB')
            .zIndex(4)
          }

          if (this.coreOn && this.pane === 0 && this.pageState !== 'ready') {
            Column({ space: 14 }) {
              Text(this.startTitle())
                .fontSize(22)
                .fontWeight(FontWeight.Medium)
                .fontColor('#1F1F24')
              Text(this.startStep)
                .fontSize(15)
                .fontColor('#4E4E55')
              Text(this.startDetail)
                .fontSize(13)
                .fontColor('#8E8E93')
                .maxLines(3)
                .textAlign(TextAlign.Center)
                .padding({ left: 48, right: 48 })
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .backgroundColor(Color.White)
            .zIndex(5)
          }

          if (this.settingsOpen) {
            this.settingsOverlay()
          }

          if (this.notesReaderOpen) {
            this.notesReaderOverlay()
          }
        }
        .layoutWeight(1)
        .height('100%')
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.White)
  }
}
