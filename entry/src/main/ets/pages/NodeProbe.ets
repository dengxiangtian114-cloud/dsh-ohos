import { NodeRuntime, NodeState, NodeStartResult } from '@fellow99/node-bridge';
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';

@Entry
@Component
struct NodeProbe {
  @State stateTxt: string = 'idle';
  @State detail: string = '';
  @State logTxt: string = '';
  @State targetUrl: string = 'about:blank';
  private timer: number = -1;
  private wc: webview.WebviewController = new webview.WebviewController();
  private started: boolean = false;
  private loaded: boolean = false;

  aboutToAppear(): void {
    this.boot();
  }

  aboutToDisappear(): void {
    if (this.timer > 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  boot(): void {
    if (this.started) {
      return;
    }
    this.started = true;
    const ctx = getContext(this) as common.UIAbilityContext;
    const rt = NodeRuntime.getInstance();
    const script = `${ctx.resourceDir}/node/bootstrap.js`;
    this.detail = `resourceDir=${ctx.resourceDir}`;
    try {
      const r: NodeStartResult = rt.start(ctx, {
        scriptPath: script,
        payloadRoot: `${ctx.filesDir}/payload`,
        homeDir: ctx.filesDir,
        logPath: `${ctx.filesDir}/payload/node.log`,
        flags: '--expose-internals --no-verify-heap',
        env: { NODE_ENV: 'production', DSH_PORT: '3081' },
        jitless: false
      });
      this.stateTxt = `${r.state}`;
      this.detail += `\nstart ok=${r.ok} code=${r.code} state=${r.state}`;
    } catch (e) {
      this.detail += `\nstart threw: ${e}`;
    }

    this.timer = setInterval(() => {
      try {
        const logs = rt.logs(80);
        const lines: string[] = [];
        for (let i = 0; i < logs.length; i++) {
          lines.push(`[${logs[i].stream}] ${logs[i].text}`);
        }
        this.logTxt = lines.join('\n');
        if (!this.loaded) {
          const m = /dsh web: (http:\/\/\S+)/.exec(this.logTxt);
          if (m) {
            this.targetUrl = m[1];
            try {
              this.wc.loadUrl(m[1]);
              this.loaded = true;
              this.detail += `\nloadUrl ok ${m[1]}`;
            } catch (err) {
              this.detail += `\nloadUrl retry: ${err}`;
            }
          }
        }
      } catch (e) {
        this.detail += `\npoll error: ${e}`;
      }
    }, 1500);
  }

  build() {
    Column() {
      Column() {
        Row() {
          Text(`node ${this.stateTxt} · ${this.loaded ? 'loaded' : 'booting'}`).fontSize(11).fontColor('#666')
        }.width('100%')
        Text(this.detail.split('\n').slice(-2).join(' | ')).fontSize(9).fontColor('#999').maxLines(2)
      }.width('100%').padding({ left: 6, right: 6 })

      Web({ src: this.targetUrl, controller: this.wc })
        .width('100%')
        .layoutWeight(1)
        .backgroundColor('#ffffff')
        .onErrorReceive((e) => {
          this.detail += `\nweb error ${e.error.getErrorCode()}`;
        })
    }
    .width('100%')
    .height('100%')
  }
}
