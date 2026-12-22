/**
 * Index.ets — 设备内控制台（自控自）
 *
 * 全部动作都走本机 hdcd（127.0.0.1:8710）的 hdc 协议，不需要电脑：
 *   exec 模式：每条命令一次性执行，输出流式回显
 *   shell 模式：常驻 pty，可 cd / Ctrl-C（^C 按钮）
 *   同时起一个 127.0.0.1:8787 的 JSON-RPC，方便外部 DSH 或脚本驱动本 App
 */
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HdcClient, ExecResult } from '../hdc/HdcClient';
import { RpcServer } from '../agent/RpcServer';
import { CMD_CHANNEL_CLOSE, CMD_ECHO_RAW, fromUtf8, packFrame, pStr, pU32, pBytes, tlv, utf8 } from '../hdc/HdcProto';
import { socket } from '@kit.NetworkKit';
import { cliManager } from '@kit.AbilityKit';

const MAX_LINES: number = 400;

@Entry
@Component
struct Index {
  @State logs: string[] = [];
  @State cmd: string = 'id';
  @State status: string = 'connecting';
  @State shellMode: boolean = false;
  @State rpcOn: boolean = false;
  @State busy: boolean = false;
  private client: HdcClient | null = null;
  private rpc: RpcServer | null = null;
  private shellCh: number = -1;
  private scroller: Scroller = new Scroller();
  private started: boolean = false;

  aboutToAppear(): void {
    this.probeUnix();
    this.probeCli();
    this.boot();
  }

  /**
   * PROBE: hdcd 在 /dev/unix/socket/hdcd 上是否接受 app 连接（不依赖 TCP 8710）
   * 结果只写日志，成败都不影响主流程
   */
  private probeUnix(): void {
    try {
      const ls: socket.LocalSocket = socket.constructLocalSocketInstance();
      ls.on('message', (info: socket.LocalSocketMessageInfo) => {
        const b: Uint8Array = new Uint8Array(info.message);
        let hex: string = '';
        const n: number = b.length < 16 ? b.length : 16;
        for (let i = 0; i < n; i++) {
          hex += (b[i] < 16 ? '0' : '') + b[i].toString(16);
        }
        this.log('UNIX rx ' + b.length + 'B ' + hex);
      });
      ls.on('error', (e: Object) => {
        this.log('UNIX sock error ' + JSON.stringify(e));
      });
      ls.connect({ address: { address: '/dev/unix/socket/hdcd' }, timeout: 3000 })
        .then(() => {
          this.log('UNIX_CONNECT_OK /dev/unix/socket/hdcd');
          const hs: Uint8Array = packFrame(0, 1,
            pStr(1, 'OHOS HDC').concat(pU32(2, 0)).concat(pU32(3, 4242)).concat(pStr(4, ''))
              .concat(pBytes(5, utf8(tlv('authtype', '1'))))
              .concat(pStr(6, 'Ver: 3.2.0f73c487f8b34a2ba5')));
          ls.send({ data: hs.buffer as ArrayBuffer }).then(() => {
            this.log('UNIX tx ok ' + hs.length + 'B (handshake)');
          }).catch((e: Object) => this.log('UNIX tx fail ' + JSON.stringify(e)));
        })
        .catch((e: Object) => this.log('UNIX_CONNECT_FAIL ' + JSON.stringify(e)));
    } catch (e) {
      this.log('UNIX probe throw ' + JSON.stringify(e));
    }
  }

  private stamp(): string {
    const d: Date = new Date();
    const p = (n: number): string => n < 10 ? '0' + n : '' + n;
    return p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds());
  }

  private log(line: string): void {
    hilog.info(0x0000, 'PROBE', line.replace(/\n/g, ' | '));
    const rows: string[] = line.split('\n');
    const add: string[] = [];
    for (let i = 0; i < rows.length; i++) {
      add.push(this.stamp() + '  ' + rows[i]);
    }
    let next: string[] = this.logs.concat(add);
    if (next.length > MAX_LINES) {
      next = next.slice(next.length - MAX_LINES);
    }
    this.logs = next;
    setTimeout(() => {
      this.scroller.scrollEdge(Edge.Bottom);
    }, 30);
  }

  /** PROBE: 平板上的 cliManager.execCmd 到底返回什么（801 不支持 / 201 无权限 / 正常） */
  private probeCli(): void {
    try {
      cliManager.execCmd('id', { timeout: 5000 }).then((info: Object) => {
        this.log('CLI_OK ' + JSON.stringify(info));
      }).catch((e: Object) => {
        this.log('CLI_FAIL ' + JSON.stringify(e));
      });
    } catch (e) {
      this.log('CLI_THROW ' + JSON.stringify(e));
    }
  }

  private boot(): void {
    if (this.started) {
      return;
    }
    this.started = true;
    const ctx = getContext(this);
    const c: HdcClient = new HdcClient(ctx.filesDir, (s: string) => this.log(s));
    this.client = c;
    this.log('== MatePadShell / on-device hdc client ==');
    this.status = 'handshake';
    c.connect().then((msg: string) => {
      if (msg === 'OK') {
        this.status = 'ready';
        this.log('已连上本机 hdcd，可以下命令了');
        this.startRpc();
        this.run('id; echo ---; param get const.product.model; echo ---; pwd; ls -l /data/local/tmp | head -5');
      } else {
        this.status = 'fail: ' + msg;
        this.log('连接失败: ' + msg + '（设备侧 8710 端口需要 hdc tmode port 8710 打开）');
      }
    });
  }

  private async startRpc(): Promise<void> {
    if (this.rpc === null && this.client !== null) {
      const r: RpcServer = new RpcServer(this.client, (s: string) => this.log(s));
      this.rpc = r;
      const ok: boolean = await r.start(8787);
      this.rpcOn = ok;
    }
  }

  private async run(text: string): Promise<void> {
    if (this.client === null || this.busy) {
      return;
    }
    const t: string = text.trim();
    if (t.length === 0) {
      return;
    }
    if (this.shellMode) {
      this.shellInput(t);
      return;
    }
    this.busy = true;
    this.log('$ ' + t);
    const r: ExecResult = await this.client.exec(t);
    const out: string = r.out.replace(/\s+$/, '');
    this.log(out.length > 0 ? out : '(no output)');
    this.log('— ' + r.ms + ' ms' + (r.ok ? '' : ' [timeout/closed]'));
    this.busy = false;
  }

  // ---------------- 常驻 shell ----------------

  private toggleShell(): void {
    if (this.client === null) {
      return;
    }
    if (this.shellMode) {
      if (this.shellCh >= 0) {
        this.client.shellSignal(this.shellCh, 0x04); // Ctrl-D
        this.client.unbind(this.shellCh);
        this.shellCh = -1;
      }
      this.shellMode = false;
      this.log('-- 退出 shell 模式 --');
      return;
    }
    const ch: number = this.client.openShell();
    this.shellCh = ch;
    this.shellMode = true;
    this.client.bind(ch, (cmdId: number, data: Uint8Array) => {
      if (cmdId === CMD_ECHO_RAW) {
        const s: string = fromUtf8(data);
        if (s.length > 0) {
          this.log(s.replace(/\s+$/, ''));
        }
      } else if (cmdId === CMD_CHANNEL_CLOSE) {
        this.log('-- shell 通道关闭 --');
        this.shellMode = false;
        this.shellCh = -1;
      }
    });
    this.log('-- 进入 shell 模式 ch=' + ch + '（cd 等状态会保留；^C 中断）--');
    setTimeout(() => {
      this.client?.shellWrite(ch, 'export PS1="[dev]\\$ "; pwd\n');
    }, 400);
  }

  private shellInput(t: string): void {
    if (this.client === null || this.shellCh < 0) {
      return;
    }
    this.client.shellWrite(this.shellCh, t + '\n');
  }

  private ctrlC(): void {
    if (this.client !== null && this.shellCh >= 0) {
      this.client.shellSignal(this.shellCh, 0x03);
    }
  }

  // ---------------- UI ----------------

  @Builder
  chip(label: string, cmdText: string) {
    Button(label)
      .fontSize(12)
      .height(32)
      .backgroundColor('#EEF1F6')
      .fontColor('#1D2129')
      .borderRadius(16)
      .margin({ right: 8 })
      .onClick(() => {
        this.cmd = cmdText;
        this.run(cmdText);
      })
  }

  build() {
    Column() {
      // 顶部状态条
      Row() {
        Text(this.status === 'ready' ? '●' : '○')
          .fontColor(this.status === 'ready' ? '#00B42A' : '#F53F3F')
          .fontSize(16)
        Text(' hdcd ' + this.status + (this.rpcOn ? '  ·  rpc:8787' : ''))
          .fontSize(13)
          .fontColor('#4E5969')
          .layoutWeight(1)
        Text(this.shellMode ? 'SHELL' : 'EXEC')
          .fontSize(12)
          .fontColor('#165DFF')
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(6)
          .backgroundColor('#E8F3FF')
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 6 })

      // 日志区
      List({ scroller: this.scroller }) {
        ForEach(this.logs, (line: string, idx: number) => {
          ListItem() {
            Text(line)
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor(idx === this.logs.length - 1 ? '#0D0D0D' : '#4E5969')
              .width('100%')
              .textAlign(TextAlign.Start)
          }
          .padding({ left: 12, right: 12, top: 2, bottom: 2 })
        }, (line: string, idx: number) => idx + ':' + line)
      }
      .layoutWeight(1)
      .width('100%')
      .backgroundColor('#F7F8FA')
      .borderRadius(10)
      .margin({ left: 10, right: 10 })

      // 快捷命令
      Scroll() {
        Row() {
          this.chip('id', 'id')
          this.chip('ls tmp', 'ls -l /data/local/tmp | head -20')
          this.chip('ps', 'ps -A | head -15')
          this.chip('df', 'df -h')
          this.chip('props', 'param get const.product.model; param get const.ohos.apiversion')
          this.chip('log', 'hilog -x 2>/dev/null | tail -5')
          this.chip('net', 'netstat -an 2>/dev/null | head -8')
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .padding({ left: 10, top: 6, bottom: 4 })

      // 输入区
      Row({ space: 8 }) {
        TextInput({ text: this.cmd, placeholder: this.shellMode ? 'shell 命令，回车发送' : '一次性命令' })
          .layoutWeight(1)
          .fontSize(13)
          .height(40)
          .onChange((v: string) => {
            this.cmd = v;
          })
          .onSubmit(() => {
            this.run(this.cmd);
            if (this.shellMode) {
              this.cmd = '';
            }
          })
        Button(this.busy ? '…' : '发送')
          .height(40)
          .fontSize(13)
          .onClick(() => this.run(this.cmd))
        Button(this.shellMode ? '退出' : 'shell')
          .height(40)
          .fontSize(13)
          .backgroundColor(this.shellMode ? '#F53F3F' : '#165DFF')
          .onClick(() => this.toggleShell())
        Button('^C')
          .height(40)
          .fontSize(13)
          .backgroundColor('#86909C')
          .onClick(() => this.ctrlC())
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 4, bottom: 12 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#FFFFFF')
  }
}
