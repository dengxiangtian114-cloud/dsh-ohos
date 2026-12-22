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
import { AA_URL, AA_BOOT_JS } from '../common/AaScripts';
import { isPipEnabled, savePipEnabled, setPipEnabled } from '../agent/PipNote';
import { Terminal } from './Terminal';

const TAG: string = 'DshShell';
const PORT: string = '3081';
const LOCAL_BASE: string = `http://127.0.0.1:${PORT}`;
const CTL_BASE: string = 'http://127.0.0.1:3999';

@Entry
@Component
struct Shell {
  @State pane: number = 0;             // 0 = dsh-ohos, 1 = Agents Anywhere, 2 = Terminal
  @State termMounted: boolean = false; // 首次打开 Terminal 后才挂载，之后仅切显隐（保留日志与 shell 状态）
  @State coreOn: boolean = true;
  @State coreAlive: boolean = false;
  @State pipOn: boolean = true;
  @State pageState: string = 'booting';
  @State dshUrl: string = 'about:blank';
  @State dbg: string = '';

  private dshCtl: webview.WebviewController = new webview.WebviewController();
  private aaCtl: webview.WebviewController = new webview.WebviewController();
  private rt: NodeRuntime = NodeRuntime.getInstance();
  private timer: number = -1;
  private probeTimer: number = -1;
  private started: boolean = false;
  private loaded: boolean = false;
  private retries: number = 0;
  private t0: number = 0;
  private tryUrl: string = '';
  private tryAt: number = 0;
  private retryTimer: number = -1;

  aboutToAppear(): void {
    this.pipOn = isPipEnabled();
    this.bootCore();
    this.timer = setInterval(() => this.poll(), 1200);
    this.probeTimer = setInterval(() => this.probe(), 8000);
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
      return;
    }
    try {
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
      hilog.info(0x0000, TAG, 'core start ok=%{public}s code=%{public}d', `${r.ok}`, r.code);
    } catch (e) {
      this.pageState = 'start-threw';
      hilog.error(0x0000, TAG, 'core start threw %{public}s', `${e}`);
    }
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

  /** 第三个按键：核心开关（可反复切换，不再退出 App） */
  private toggleCore(): void {
    if (this.coreOn) {
      this.coreOn = false;
      this.coreAlive = false;
      this.loaded = false;
      this.pageState = 'stopped';
      this.coreCtl('stop');
      try {
        this.dshCtl.loadUrl('about:blank');
      } catch (e) {}
    } else {
      this.coreOn = true;
      this.loaded = false;
      this.pageState = 'starting';
      this.t0 = Date.now();
      this.tryUrl = '';
      this.coreCtl('start');
    }
  }

  /** 浮窗开关：控制后台画中画卡片是否自动拉起（持久化到 filesDir/.pip_enabled） */
  private togglePip(): void {
    const next: boolean = !this.pipOn;
    this.pipOn = next;
    setPipEnabled(next);
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      savePipEnabled(ctx.filesDir, next);
    } catch (e) {
      hilog.warn(0x0000, TAG, 'pip switch save failed');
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

  /** 左侧栏靠下的浮窗开关：与核心开关同款，放在核心开关上方 */
  @Builder
  pipSwitch() {
    Column({ space: 6 }) {
      Stack() {
        Column()
          .width(44)
          .height(44)
          .borderRadius(22)
          .backgroundColor(this.pipOn ? '#E8F7EC' : '#F0F0F2')
        Text('▣')
          .fontSize(19)
          .fontColor(this.pipOn ? '#1F9D3A' : '#8A8A8E')
      }
      Text(this.pipOn ? '浮窗 开' : '浮窗 关')
        .fontSize(11)
        .fontColor(this.pipOn ? '#1F9D3A' : '#8A8A8E')
      Column()
        .width(5)
        .height(5)
        .borderRadius(3)
        .backgroundColor(this.pipOn ? '#34C759' : '#C7C7CC')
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
      this.pipSwitch()

      Column({ space: 6 }) {
        Stack() {
          Column()
            .width(44)
            .height(44)
            .borderRadius(22)
            .backgroundColor(this.coreOn ? '#E8F7EC' : '#F0F0F2')
          Text('⏻')
            .fontSize(19)
            .fontColor(this.coreOn ? '#1F9D3A' : '#8A8A8E')
        }
        Text(this.coreOn ? '核心 开' : '核心 关')
          .fontSize(11)
          .fontColor(this.coreOn ? '#1F9D3A' : '#8A8A8E')
        Column()
          .width(5)
          .height(5)
          .borderRadius(3)
          .backgroundColor(this.coreOn && this.coreAlive ? '#34C759' : '#C7C7CC')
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
              this.pageState = 'ready';
              this.coreAlive = true;
              try {
                hilog.info(0x0000, TAG, 'end %{public}s', this.dshCtl.getUrl().slice(0, 80));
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
              Text('重新打开 App 即可拉起核心')
                .fontSize(13)
                .fontColor('#9A9AA0')
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .backgroundColor('#FAFAFB')
            .zIndex(4)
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
