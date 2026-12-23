import { AbilityConstant, ConfigurationConstant, UIAbility, Want, wantAgent, WantAgent, abilityAccessCtrl, bundleManager, Permissions } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window, PiPWindow, typeNode } from '@kit.ArkUI';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { startSelfDebug, stopSelfDebug } from '../agent/SelfDebug';
import { PipCard, PIP_W, PIP_H } from '../agent/PipCard';
import { CuaBridge } from '../agent/CuaBridge';
import { PipView, getPipView, isPipEnabled, loadPipEnabled, setPipForeground, setPipListener } from '../agent/PipNote';

const DOMAIN = 0x0000;

/** 待用户逐个确认的 user_grant 权限组（一次弹窗一组；已授的自动跳过）。LOCATION_IN_BACKGROUND 无法弹窗授权，需去系统设置手动开。 */
const USER_GRANT_SEQ: Permissions[][] = [
  ['ohos.permission.READ_WRITE_DOCUMENTS_DIRECTORY'],
  ['ohos.permission.CUSTOM_SCREEN_CAPTURE'],
  ['ohos.permission.DISTRIBUTED_DATASYNC'],
  ['ohos.permission.CAMERA'],
  ['ohos.permission.MICROPHONE'],
  ['ohos.permission.READ_MEDIA'],
  ['ohos.permission.WRITE_MEDIA'],
  ['ohos.permission.MEDIA_LOCATION'],
  ['ohos.permission.APPROXIMATELY_LOCATION', 'ohos.permission.LOCATION'],
  ['ohos.permission.READ_CALENDAR', 'ohos.permission.WRITE_CALENDAR'],
  ['ohos.permission.ACTIVITY_MOTION'],
  ['ohos.permission.READ_HEALTH_DATA'],
  ['ohos.permission.ACCESS_BLUETOOTH'],
  ['ohos.permission.ACCESS_NEARLINK'],
  ['ohos.permission.APP_TRACKING_CONSENT']
];

export default class EntryAbility extends UIAbility {
  private bgTaskActive: boolean = false;
  private bgTaskStarting: boolean = false;
  private bgTaskId: number = -1;
  private bgTickTimer: number = -1;
  private permSeqStarted: boolean = false;
  private pipInited: boolean = false;
  private pipCtl: PiPWindow.PiPController | null = null;
  private pipXc: XComponentController | null = null;
  private pipNode: typeNode.XComponent | null = null;
  private pipCard: PipCard | null = null;
  private pipState: number = 0;
  private pipDrawTimer: number = -1;
  private pipDrawTries: number = 0;
  private pipEnabledOn: boolean = true;
  private pipBlinkLeft: number = 0;
  private pipStateKey: string = '';
  private pipRatioFixTries: number = 0;
  private pipWinW: number = 0;
  private pipWinH: number = 0;
  private pipAdaptH: number = 0;
  private pipSizeTimer: number = -1;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    loadPipEnabled(this.context.filesDir);
    CuaBridge.init(this.context);
    this.bootSelfDebug();
  }

  /** 起设备内 hdc 客户端 + RPC/HTTP 端点（127.0.0.1:8787），供 dsh 自调试与 Terminal 页面共用 */
  private bootSelfDebug(): void {
    startSelfDebug(this.context.filesDir);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
    this.stopPipSizePoll();
    this.stopBgTask();
    stopSelfDebug();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    windowStage.getMainWindow().then((win) => {
      win.setWindowLayoutFullScreen(true).catch(() => {});
      win.setWindowSystemBarEnable(['status']).catch(() => {});
      win.setWindowSystemBarProperties({ statusBarContentColor: '#000000' }).catch(() => {});
    }).catch(() => {});

    windowStage.loadContent('pages/Shell', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
      this.initPip(windowStage);
    });
  }

  /**
   * 画中画浮窗（后台提示贴片）：系统托管，无需任何权限声明。
   * 只在前后台切换时自动出现（setAutoStartEnabled(true)）：退到后台由系统拉起 PiP，
   * 画面由 PipCard 画成 1088x150 圆头长方形（左四瓣菱形图标 + 一句提示文字 + 末尾小点），
   * 通过 libpipdraw.so 的 blit() 写进 typeNode XComponent 的 surface。
   */
  private initPip(windowStage: window.WindowStage): void {
    if (this.pipInited) {
      return;
    }
    this.pipInited = true;
    this.pipEnabledOn = isPipEnabled();
    try {
      const enabled: boolean = PiPWindow.isPiPEnabled();
      hilog.info(DOMAIN, 'testTag', 'pip init isPiPEnabled=%{public}s switch=%{public}s',
        String(enabled), String(this.pipEnabledOn));
      if (!enabled) {
        return;
      }
      const win = windowStage.getMainWindowSync();
      const uiCtx = win.getUIContext();
      const xc = new XComponentController();
      const opts: XComponentOptions = {
        type: XComponentType.SURFACE,
        controller: xc
      };
      const node: typeNode.XComponent = typeNode.createNode(uiCtx, 'XComponent', opts);
      const cfg: PiPWindow.PiPConfiguration = {
        context: this.context,
        componentController: xc,
        templateType: PiPWindow.PiPTemplateType.VIDEO_PLAY,
        contentWidth: PIP_W,
        contentHeight: PIP_H,
        // 1 = 小窗（1088×150 内容 → 约 480×66 px）：窗口宽度随系统字号缩小（大窗 2 是 981×123 px）
        defaultWindowSizeType: 1
      };
      this.pipCard = new PipCard();
      setPipListener((v: PipView) => {
        if (v.enabled !== this.pipEnabledOn) {
          this.pipEnabledOn = v.enabled;
          this.applyPipEnabled(v.enabled);
        }
        if (this.pipState === PiPWindow.PiPState.STARTED) {
          this.schedulePipDraw(30);
        }
      });
      PiPWindow.create(cfg, node).then((ctl: PiPWindow.PiPController) => {
        this.pipCtl = ctl;
        this.pipXc = xc;
        this.pipNode = node;
        hilog.info(DOMAIN, 'testTag', 'pip init create ok');
        ctl.on('stateChange', (state: PiPWindow.PiPState, reason: string) => {
          hilog.info(DOMAIN, 'testTag', 'pip state=%{public}d reason=%{public}s', state, reason);
          this.pipState = state;
          if (state === PiPWindow.PiPState.STARTED) {
            this.pipDrawTries = 0;
            this.pipBlinkLeft = 0;
            this.pipStateKey = '';
            this.pipRatioFixTries = 0;
            this.pipAdaptH = 0;
            this.schedulePipDraw(120);
            this.startPipSizePoll();
            // 息屏/亮屏后系统可能改了窗口比例且不发 pipWindowSizeChange：主动查一次当前尺寸
            ctl.getPiPWindowInfo().then((info: PiPWindow.PiPWindowInfo) => {
              hilog.info(DOMAIN, 'testTag', 'pip window info %{public}dx%{public}d scale=%{public}s',
                info.size.width, info.size.height, String(info.size.scale));
              this.onPipSizeChange(info.size.width, info.size.height);
            }).catch((err: BusinessError) => {
              hilog.error(DOMAIN, 'testTag', 'pip window info err %{public}d %{public}s', err.code, err.message);
            });
          } else if (state === PiPWindow.PiPState.ABOUT_TO_STOP || state === PiPWindow.PiPState.STOPPED) {
            this.clearPipTimer();
            this.stopPipSizePoll();
          }
        });
        try {
          ctl.on('pipWindowSizeChange', (size: PiPWindow.PiPWindowSize) => {
            hilog.info(DOMAIN, 'testTag', 'pip size change %{public}dx%{public}d scale=%{public}s',
              size.width, size.height, String(size.scale));
            this.onPipSizeChange(size.width, size.height);
          });
        } catch (e) {
          hilog.error(DOMAIN, 'testTag', 'pip size listen failed %{public}s', JSON.stringify(e));
        }
        ctl.setAutoStartEnabled(this.pipEnabledOn);
        hilog.info(DOMAIN, 'testTag', 'pip init autoStart=%{public}s', String(this.pipEnabledOn));
      }).catch((err: BusinessError) => {
        hilog.error(DOMAIN, 'testTag', 'pip init create err %{public}d %{public}s', err.code, err.message);
      });
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, 'testTag', 'pip init exception %{public}d %{public}s', e.code, e.message);
    }
  }

  private stopPipSizePoll(): void {
    if (this.pipSizeTimer >= 0) {
      clearInterval(this.pipSizeTimer);
      this.pipSizeTimer = -1;
    }
  }

  /**
   * 每 1.5s 主动查一次 PiP 窗口实际尺寸。
   * 实测：息屏约 3 分钟后亮屏，系统会把窗口悄悄从 981x135 改成 981x231（内容被拉伸），
   * 但既不触发 'pipWindowSizeChange' 事件也不改 state；只能靠轮询 getPiPWindowInfo 发现。
   */
  private startPipSizePoll(): void {
    this.stopPipSizePoll();
    this.pipSizeTimer = setInterval(() => {
      if (this.pipState !== PiPWindow.PiPState.STARTED || this.pipCtl === null) {
        return;
      }
      const ctl: PiPWindow.PiPController = this.pipCtl;
      ctl.getPiPWindowInfo().then((info: PiPWindow.PiPWindowInfo) => {
        const w: number = info.size.width;
        const h: number = info.size.height;
        if (w !== this.pipWinW || h !== this.pipWinH) {
          hilog.info(DOMAIN, 'testTag', 'pip size poll %{public}dx%{public}d (was %{public}dx%{public}d)',
            w, h, this.pipWinW, this.pipWinH);
          this.onPipSizeChange(w, h);
        }
      }).catch((err: BusinessError) => {
        // 瞬态错误忽略，下个周期再查
      });
    }, 1500);
  }

  /**
   * 系统 PiP 窗口尺寸回调（API 15 'pipWindowSizeChange'）及 STARTED 后主动查询的结果都会进这里。
   * 正常比例 1088:150（小窗 480×66 px）。息屏→亮屏后系统可能把窗口变成 480×113（比例 4.25）且内容被纵向拉伸：
   * 比例偏差 >3% 时先请求系统按 PIP_W×PIP_H 重算比例（updateContentSize，最多 3 次）；
   * 仍不一致则把画布高度按窗口实际比例自适应（PIP_W * h / w），让内容居中不被拉伸。
   */
  private onPipSizeChange(winW: number, winH: number): void {
    if (winW <= 0 || winH <= 0) {
      return;
    }
    this.pipWinW = winW;
    this.pipWinH = winH;
    const want: number = PIP_W / PIP_H;
    const got: number = winW / winH;
    const off: number = Math.abs(got - want) / want;
    if (off <= 0.03) {
      const hadAdapt: boolean = this.pipAdaptH !== 0;
      this.pipRatioFixTries = 0;
      this.pipAdaptH = 0;
      if (hadAdapt) {
        hilog.info(DOMAIN, 'testTag', 'pip ratio ok %{public}dx%{public}d back to default canvas', winW, winH);
        if (this.pipState === PiPWindow.PiPState.STARTED) {
          this.schedulePipDraw(30);
        }
      }
      return;
    }
    if (this.pipRatioFixTries < 3 && this.pipCtl !== null) {
      this.pipRatioFixTries++;
      try {
        this.pipCtl.updateContentSize(PIP_W, PIP_H);
        hilog.info(DOMAIN, 'testTag', 'pip ratio fix try=%{public}d %{public}dx%{public}d got=%{public}f want=%{public}f',
          this.pipRatioFixTries, winW, winH, got, want);
      } catch (err) {
        const e = err as BusinessError;
        hilog.error(DOMAIN, 'testTag', 'pip ratio fix err %{public}d %{public}s', e.code, e.message);
      }
      return;
    }
    const nh: number = Math.round(PIP_W * winH / winW);
    if (nh !== this.pipAdaptH) {
      this.pipAdaptH = nh;
      hilog.info(DOMAIN, 'testTag', 'pip ratio fallback canvas h=%{public}d for %{public}dx%{public}d', nh, winW, winH);
      if (this.pipState === PiPWindow.PiPState.STARTED) {
        this.schedulePipDraw(30);
      }
    }
  }

  /** 左侧栏「浮窗」开关：关掉时停掉自动拉起并立刻收掉正在显示的 PiP；打开时恢复自动拉起 */
  private applyPipEnabled(on: boolean): void {
    if (this.pipCtl === null) {
      return;
    }
    const ctl: PiPWindow.PiPController = this.pipCtl;
    ctl.setAutoStartEnabled(on);
    hilog.info(DOMAIN, 'testTag', 'pip switch on=%{public}s', String(on));
    if (!on && (this.pipState === PiPWindow.PiPState.STARTED || this.pipState === PiPWindow.PiPState.ABOUT_TO_START)) {
      ctl.stopPiP().then(() => {
        hilog.info(DOMAIN, 'testTag', 'pip stop on switch off');
      }).catch((err: BusinessError) => {
        hilog.error(DOMAIN, 'testTag', 'pip stop err %{public}d %{public}s', err.code, err.message);
      });
    }
  }

  private clearPipTimer(): void {
    if (this.pipDrawTimer >= 0) {
      clearTimeout(this.pipDrawTimer);
      this.pipDrawTimer = -1;
    }
  }

  private schedulePipDraw(delay: number): void {
    this.clearPipTimer();
    this.pipDrawTimer = setTimeout(() => {
      this.pipDrawTimer = -1;
      this.drawPipCard();
    }, delay);
  }

  /** 把当前提示文字画进 PiP surface；surface 尚未就绪时退避重试 */
  private drawPipCard(): void {
    if (this.pipState !== PiPWindow.PiPState.STARTED || this.pipXc === null || this.pipCard === null) {
      return;
    }
    let sid: string = '';
    try {
      sid = this.pipXc.getXComponentSurfaceId();
    } catch (e) {
      sid = '';
    }
    if (sid.length === 0 || sid === '0') {
      if (this.pipDrawTries < 20) {
        this.pipDrawTries++;
        this.schedulePipDraw(150);
      } else {
        hilog.error(DOMAIN, 'testTag', 'pip draw: no surface id');
      }
      return;
    }
    const card: PipCard = this.pipCard;
    const v: PipView = getPipView();
    const key: string = v.mode + '|' + v.dot;
    // 状态变化（文字档位/点颜色）时，让末尾小点闪 3 次（隐→显 ×3，半周期 140ms）
    if (key !== this.pipStateKey) {
      if (this.pipStateKey.length > 0) {
        this.pipBlinkLeft = 6;
        hilog.info(DOMAIN, 'testTag', 'pip dot blink start state=%{public}s', key);
      }
      this.pipStateKey = key;
    }
    let showDot: boolean = true;
    if (this.pipBlinkLeft > 0) {
      showDot = (this.pipBlinkLeft % 2) === 1;   // 6:隐 5:显 4:隐 3:显 2:隐 1:显 → 闪 3 次
    }
    card.draw(sid, v.text, v.dot, v.spinning, showDot,
      this.pipAdaptH > 0 ? this.pipAdaptH : PIP_H).then((ok: boolean) => {
      if (ok) {
        this.pipDrawTries = 0;
        hilog.info(DOMAIN, 'testTag', 'pip card drawn sid=%{public}s mode=%{public}s dot=%{public}s spin=%{public}s blink=%{public}d adaptH=%{public}d',
          sid, v.mode, v.dot, String(v.spinning), this.pipBlinkLeft, this.pipAdaptH);
        if (this.pipState === PiPWindow.PiPState.STARTED) {
          if (this.pipBlinkLeft > 0) {
            this.pipBlinkLeft--;
            this.schedulePipDraw(140);
          } else if (v.spinning) {
            // 四瓣菱形 1Hz 轮转：对齐到下一个整秒边界重绘（只换一块深灰三角）
            this.schedulePipDraw(1000 - (Date.now() % 1000) + 30);
          } else {
            const now: PipView = getPipView();
            if (now.mode + '|' + now.dot !== key) {
              this.schedulePipDraw(10);
            }
          }
        }
      } else if (this.pipDrawTries < 6) {
        this.pipDrawTries++;
        this.schedulePipDraw(200);
      }
    }).catch((err: BusinessError) => {
      hilog.error(DOMAIN, 'testTag', 'pip draw err %{public}d %{public}s', err.code, err.message);
    });
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
    setPipForeground(true);
    this.stopBgTask();
    this.requestUserGrantSeq();
    this.clearPipTimer();
    if (this.pipCtl !== null && (this.pipState === PiPWindow.PiPState.STARTED || this.pipState === PiPWindow.PiPState.ABOUT_TO_START)) {
      const ctl: PiPWindow.PiPController = this.pipCtl;
      ctl.stopPiP().then(() => {
        hilog.info(DOMAIN, 'testTag', 'pip stop on foreground');
      }).catch((err: BusinessError) => {
        hilog.error(DOMAIN, 'testTag', 'pip stop err %{public}d %{public}s', err.code, err.message);
      });
    }
  }

  /**
   * 前台时把 user_grant 权限挨个弹窗申请（每个权限组一次弹窗，答完一组才弹下一组）。
   * 跑完一轮后在 filesDir/.user_grants_requested 落标记，之后启动不再自动弹窗。
   */
  private requestUserGrantSeq(): void {
    if (this.permSeqStarted) {
      return;
    }
    this.permSeqStarted = true;
    const marker = this.context.filesDir + '/.user_grants_requested';
    try {
      if (fs.accessSync(marker)) {
        return;
      }
    } catch (e) {
      // 还没申请过
    }
    const at = abilityAccessCtrl.createAtManager();
    let tokenId = -1;
    try {
      const bundleInfo = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      tokenId = bundleInfo.appInfo.accessTokenId;
    } catch (e) {
      hilog.error(DOMAIN, 'testTag', 'perm seq tokenId failed: %{public}s', JSON.stringify(e));
    }
    this.runPermSeq(at, tokenId, marker);
  }

  private async runPermSeq(at: abilityAccessCtrl.AtManager, tokenId: number, marker: string): Promise<void> {
    for (const group of USER_GRANT_SEQ) {
      const need: Permissions[] = [];
      for (const p of group) {
        let granted = false;
        if (tokenId >= 0) {
          try {
            granted = at.checkAccessTokenSync(tokenId, p) === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
          } catch (e) {
            granted = false;
          }
        }
        if (!granted) {
          need.push(p);
        }
      }
      if (need.length === 0) {
        continue;
      }
      try {
        hilog.info(DOMAIN, 'testTag', 'perm seq ask %{public}s', need.join(','));
        const res = await at.requestPermissionsFromUser(this.context, need);
        hilog.info(DOMAIN, 'testTag', 'perm seq result %{public}s auth=%{public}s', need.join(','), JSON.stringify(res.authResults));
      } catch (err) {
        hilog.error(DOMAIN, 'testTag', 'perm seq err %{public}s %{public}s', need.join(','), JSON.stringify(err));
      }
    }
    try {
      const f = fs.openSync(marker, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
      fs.writeSync(f.fd, String(Date.now()));
      fs.closeSync(f);
      hilog.info(DOMAIN, 'testTag', 'perm seq done, marker written');
    } catch (e) {
      hilog.error(DOMAIN, 'testTag', 'perm seq marker write failed: %{public}s', JSON.stringify(e));
    }
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
    setPipForeground(false);
    this.startBgTask();
  }

  /**
   * 后台（Home/最近任务里尚可见、未退出）保持执行能力：申请 DATA_TRANSFER 连续任务，
   * 否则应用进入后台后被系统冻结，8787/3081 全部无响应。
   */
  private async startBgTask(): Promise<void> {
    if (this.bgTaskActive || this.bgTaskStarting) {
      return;
    }
    this.bgTaskStarting = true;
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: this.context.abilityInfo.bundleName,
          abilityName: this.context.abilityInfo.name
        }],
        operationType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      const note = await backgroundTaskManager.startBackgroundRunning(this.context, ['dataTransfer'], agent);
      this.bgTaskActive = true;
      this.bgTaskId = note.continuousTaskId !== undefined ? note.continuousTaskId : -1;
      hilog.info(DOMAIN, 'testTag', 'continuous task up id=%{public}d notificationId=%{public}d',
        this.bgTaskId, note.notificationId);
      this.tickBgTask();
      if (this.bgTickTimer < 0) {
        this.bgTickTimer = setInterval(() => { this.tickBgTask(); }, 240000);
      }
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, 'testTag', 'startBackgroundRunning failed code=%{public}d msg=%{public}s', e.code, e.message);
    } finally {
      this.bgTaskStarting = false;
    }
  }

  /** DATA_TRANSFER 连续任务超过 10 分钟不更新进度会被系统取消，每 4 分钟刷新一次 */
  private tickBgTask(): void {
    if (!this.bgTaskActive || this.bgTaskId < 0) {
      return;
    }
    try {
      backgroundTaskManager.updateDataTransferProgress(this.context, {
        continuousTaskId: this.bgTaskId,
        progressInfo: { title: 'DSH 运行中', fileName: '后台调试通道保持活跃', progressValue: 50, isMute: true }
      });
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, 'testTag', 'updateDataTransferProgress failed code=%{public}d msg=%{public}s',
        e.code, e.message);
    }
  }

  private stopBgTask(): void {
    if (this.bgTickTimer >= 0) {
      clearInterval(this.bgTickTimer);
      this.bgTickTimer = -1;
    }
    if (!this.bgTaskActive) {
      return;
    }
    this.bgTaskActive = false;
    this.bgTaskId = -1;
    backgroundTaskManager.stopBackgroundRunning(this.context).then(() => {
      hilog.info(DOMAIN, 'testTag', '%{public}s', 'continuous task stopped');
    }).catch((err: BusinessError) => {
      hilog.error(DOMAIN, 'testTag', 'stopBackgroundRunning failed code=%{public}d msg=%{public}s', err.code, err.message);
    });
  }
}