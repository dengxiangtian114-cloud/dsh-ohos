/**
 * HdcClient.ets — 设备内 hdc 客户端（连本机 hdcd 的 127.0.0.1:8710）
 *
 * 能力：
 *   connect()            握手 + RSA3072/PSS 公钥认证（密钥持久化，二次连接不弹窗）
 *   exec(cmd)            一次性命令（CMD_UNITY_EXECUTE），输出经 CMD_KERNEL_ECHO_RAW 回传
 *   openShell()/write()  常驻 pty（CMD_SHELL_INIT + CMD_SHELL_DATA），可 cd、可 Ctrl-C
 *   pull()/push()        文件读写（走 shell + base64，无需 root）
 *   heartbeat            自动回 daemon 的 cmd=5000，长时间不断线
 *   reconnect            hdcd 重启（拔 USB 自动关 USB 调试、param 变化）导致连接断开后，
 *                        exec() 会自动重连；EntryAbility 另有低频重连循环刷新状态
 *
 * 所有网络/编码细节在 HdcProto.ets，本文件只管连接状态机与通道复用。
 */
import { socket } from '@kit.NetworkKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  AUTH_NONE, AUTH_OK, AUTH_PUBLICKEY, AUTH_SIGNATURE, CMD_CHANNEL_CLOSE, CMD_ECHO_RAW, CMD_HANDSHAKE,
  CMD_HEARTBEAT, CMD_SHELL_DATA, CMD_SHELL_INIT, CMD_UNITY_EXECUTE, Handshake, HDC_VER, hex, packFrame,
  parseFrameHead, parseHandshake, parseTlv, pBytes, pStr, pU32, Pb, toArr, tlv, u8, utf8, fromUtf8
} from './HdcProto';

export type LogFn = (line: string) => void;
/** 通道数据回调：cmd 是命令号，data 是负载 */
export type ChCb = (cmd: number, data: Uint8Array) => void;

export interface ExecResult {
  ok: boolean;
  out: string;
  ms: number;
}

const MAX_OUT: number = 8 * 1024 * 1024;
/** 建连成功后等认证完成的时限；超时视为这次尝试失败，避免 connecting 永久卡住 */
const AUTH_TIMEOUT_MS: number = 8000;

export class HdcClient {
  private tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
  private rx: number[] = [];
  private sid: number = Math.floor(Math.random() * 0x3FFFFF00) + 0x100;
  private chSeq: number = 1;
  private dir: string = '';
  private priKey: cryptoFramework.PriKey | null = null;
  private pubPem: string = '';
  private live: boolean = false;
  private loggedIn: boolean = false;
  private cbMap: Map<number, ChCb> = new Map<number, ChCb>();
  private log: LogFn;
  private authResolve: ((ok: boolean, msg: string) => void) | null = null;
  private frameCount: number = 0;
  private connecting: Promise<string> | null = null;
  /** 连接代次：旧 socket 的 message/close/error 回调必须被丢掉，否则会把新连接判死 */
  private gen: number = 0;
  /** 正在进行的 close 先落地，避免新 socket 立刻收到旧连接的 close */
  private pendingClose: Promise<void> | null = null;

  constructor(filesDir: string, logFn: LogFn) {
    this.dir = filesDir;
    this.log = logFn;
  }

  get connected(): boolean {
    return this.loggedIn;
  }

  // ---------------- 连接与认证 ----------------

  /** 连本机 hdcd 并完成公钥认证；并发调用复用同一次连接。返回 'OK' 即认证成功。 */
  connect(host: string = '127.0.0.1', port: number = 8710): Promise<string> {
    if (this.loggedIn && this.live) {
      return Promise.resolve('OK');
    }
    if (this.connecting !== null) {
      return this.connecting;
    }
    this.connecting = this.runConnect(host, port);
    return this.connecting;
  }

  private async runConnect(host: string, port: number): Promise<string> {
    try {
      const msg: string = await this.doConnect(host, port);
      this.connecting = null;
      return msg;
    } catch (e) {
      const err: Error = e as Error;
      this.connecting = null;
      this.log('connect error ' + err.message);
      return 'ERROR ' + err.message;
    }
  }

  private async doConnect(host: string, port: number): Promise<string> {
    if (this.pendingClose !== null) {
      try {
        await this.pendingClose;
      } catch (e) {
        this.log('close wait: ' + JSON.stringify(e));
      }
      this.pendingClose = null;
    }
    return new Promise<string>((resolve) => {
      let settled: boolean = false;
      let authTimer: number = -1;
      // 每次连接都换一个全新的 socket 实例：已 close 的实例在 OHOS 上重连会报 2301000
      const tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
      // 代次自增后，旧 socket 上注册的回调全部失效
      const myGen: number = ++this.gen;
      const oldTcp: socket.TCPSocket = this.tcp;
      if (this.live) {
        oldTcp.close().catch(() => {
        });
      }
      this.tcp = tcp;
      this.live = false;
      this.loggedIn = false;
      this.rx = [];
      // 每次连接都用新的 session id：daemon 侧旧会话还没回收时复用同一个 sid 会让握手石沉大海
      this.sid = Math.floor(Math.random() * 0x3FFFFF00) + 0x100;

      const finish = (msg: string): void => {
        if (settled) {
          return;
        }
        settled = true;
        if (authTimer >= 0) {
          clearTimeout(authTimer);
          authTimer = -1;
        }
        resolve(msg);
      };

      /** 本次尝试失败：作废回调、关 socket、唤醒等待方 */
      const abort = (msg: string): void => {
        if (settled) {
          return;
        }
        if (myGen === this.gen) {
          this.gen++;
        }
        this.live = false;
        this.loggedIn = false;
        this.authResolve = null;
        const pc: Promise<void> = tcp.close().then(() => {
        }).catch(() => {
        });
        this.pendingClose = pc;
        pc.then(() => {
          if (this.pendingClose === pc) {
            this.pendingClose = null;
          }
        });
        finish(msg);
      };

      this.authResolve = (ok: boolean, msg: string) => {
        finish(msg);
      };

      tcp.on('message', (info: socket.SocketMessageInfo) => {
        if (myGen !== this.gen) {
          return;
        }
        this.onData(new Uint8Array(info.message));
      });
      tcp.on('close', () => {
        if (myGen !== this.gen) {
          return;
        }
        this.live = false;
        this.loggedIn = false;
        this.log('tcp closed');
        this.authResolve = null;
        finish('CLOSED');
      });
      tcp.on('error', (e: BusinessError) => {
        if (myGen !== this.gen) {
          return;
        }
        this.log('tcp error ' + e.code + ' ' + e.message);
        this.live = false;
        this.loggedIn = false;
        tcp.close().catch(() => {
        });
        if (this.authResolve !== null) {
          this.authResolve(false, 'ERROR ' + e.code);
          this.authResolve = null;
        }
      });

      authTimer = setTimeout(() => {
        this.log('auth timeout');
        abort('AUTH TIMEOUT');
      }, AUTH_TIMEOUT_MS);

      const opt: socket.TCPConnectOptions = {
        address: { address: host, port: port, family: 1 } as socket.NetAddress,
        timeout: 5000
      };
      tcp.connect(opt).then(() => {
        if (myGen !== this.gen) {
          tcp.close().catch(() => {
          });
          return;
        }
        this.live = true;
        this.log('connected ' + host + ':' + port + ' sid=' + this.sid);
        try {
          this.handshake(AUTH_NONE, utf8(tlv('authtype', '1')));
        } catch (e) {
          const err: BusinessError = e as BusinessError;
          this.log('handshake throw ' + err.name + ' ' + err.message + '\n' + (err.stack ?? ''));
          abort('HANDSHAKE THROW');
        }
      }).catch((e: BusinessError) => {
        if (myGen !== this.gen) {
          return;
        }
        this.log('connect failed ' + e.code + ' ' + e.message);
        abort('CONNECT FAIL');
      });
    });
  }

  private handshake(authType: number, buf: number[]): void {
    const hs: number[] = pStr(1, 'OHOS HDC')
      .concat(pU32(2, authType))
      .concat(pU32(3, this.sid))
      .concat(pStr(4, ''))
      .concat(pBytes(5, buf))
      .concat(pStr(6, HDC_VER));
    this.sendFrame(0, CMD_HANDSHAKE, hs);
  }

  private onHandshake(info: Handshake): void {
    const txt: string = fromUtf8(info.buf);
    if (info.authType === AUTH_PUBLICKEY) {
      this.sendPubkey(this.gen);
    } else if (info.authType === AUTH_SIGNATURE) {
      this.doSign(info.buf, this.gen);
    } else if (info.authType === AUTH_OK) {
      const m: Map<string, string> = parseTlv(txt);
      const status: string = m.get('daemonauthstatus') ?? '';
      if (status === 'SUCCESS') {
        this.loggedIn = true;
        const dev: string = m.get('devname') ?? '?';
        this.log('AUTH OK dev=' + dev + ' features=' + (m.get('supportfeatures') ?? ''));
        if (this.authResolve !== null) {
          this.authResolve(true, 'OK');
          this.authResolve = null;
        }
      } else {
        const emg: string = m.get('emgmsg') ?? txt;
        this.log('AUTH FAIL ' + emg);
        if (this.authResolve !== null) {
          this.authResolve(false, 'AUTH ' + emg);
          this.authResolve = null;
        }
      }
    }
  }

  private async sendPubkey(gen: number): Promise<void> {
    try {
      await this.loadKey();
      if (gen !== this.gen) {
        return;
      }
      this.handshake(AUTH_PUBLICKEY, utf8('phone' + '\x0C' + this.pubPem));
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('key error ' + err.code + ' ' + err.message);
    }
  }

  private async doSign(token: Uint8Array, gen: number): Promise<void> {
    try {
      if (this.priKey === null) {
        return;
      }
      const signer: cryptoFramework.Sign = cryptoFramework.createSign('RSA3072|PSS|SHA512|MGF1_SHA512');
      await signer.init(this.priKey);
      const blob: cryptoFramework.DataBlob = { data: token };
      const sig: cryptoFramework.DataBlob = await signer.sign(blob);
      if (gen !== this.gen) {
        return;
      }
      const b64: string = new util.Base64Helper().encodeToStringSync(sig.data);
      this.handshake(AUTH_SIGNATURE, utf8(b64));
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('sign failed ' + err.code + ' ' + err.message);
    }
  }

  /** 复用 filesDir 里的 RSA3072 密钥；已信任过的 key 再连不会弹系统框 */
  private async loadKey(): Promise<void> {
    if (this.priKey !== null) {
      return;
    }
    const pubPath: string = this.dir + '/hdc_pub.der';
    const priPath: string = this.dir + '/hdc_pri.der';
    if (fs.accessSync(pubPath) && fs.accessSync(priPath)) {
      try {
        const gen: cryptoFramework.AsyKeyGenerator = cryptoFramework.createAsyKeyGenerator('RSA3072');
        const pubB: ArrayBuffer = this.readFile(pubPath);
        const priB: ArrayBuffer = this.readFile(priPath);
        const kp: cryptoFramework.KeyPair =
          await gen.convertKey({ data: new Uint8Array(pubB) }, { data: new Uint8Array(priB) });
        this.priKey = kp.priKey;
        this.pubPem = this.pemOf(kp.pubKey.getEncoded().data);
        return;
      } catch (e) {
        const err: BusinessError = e as BusinessError;
        this.log('load key failed, regenerate ' + err.code);
      }
    }
    const gen2: cryptoFramework.AsyKeyGenerator = cryptoFramework.createAsyKeyGenerator('RSA3072');
    const kp2: cryptoFramework.KeyPair = await gen2.generateKeyPair();
    this.priKey = kp2.priKey;
    this.writeFile(pubPath, kp2.pubKey.getEncoded().data);
    this.writeFile(priPath, kp2.priKey.getEncoded().data);
    this.pubPem = this.pemOf(kp2.pubKey.getEncoded().data);
    this.log('key generated (first run needs on-device trust dialog)');
  }

  private pemOf(der: Uint8Array): string {
    const b64: string = new util.Base64Helper().encodeToStringSync(der);
    let body: string = '';
    let i: number = 0;
    while (i < b64.length) {
      body += b64.substring(i, i + 64) + '\n';
      i += 64;
    }
    return '-----BEGIN PUBLIC KEY-----\n' + body + '-----END PUBLIC KEY-----\n';
  }

  private readFile(p: string): ArrayBuffer {
    const st: fs.Stat = fs.statSync(p);
    const buf: ArrayBuffer = new ArrayBuffer(st.size);
    const f: fs.File = fs.openSync(p, fs.OpenMode.READ_ONLY);
    fs.readSync(f.fd, buf);
    fs.closeSync(f);
    return buf;
  }

  private writeFile(p: string, d: Uint8Array): void {
    const f: fs.File = fs.openSync(p, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    fs.writeSync(f.fd, d.buffer as ArrayBuffer);
    fs.closeSync(f);
  }

  /** 主动断线（自检用）：下一次 exec()/connect() 会新建 socket 重连。 */
  dropConn(): void {
    const tcp: socket.TCPSocket = this.tcp;
    this.gen++;
    this.live = false;
    this.loggedIn = false;
    const cb = this.authResolve;
    this.authResolve = null;
    if (cb !== null) {
      cb(false, 'DROPPED');
    }
    const pc: Promise<void> = tcp.close().then(() => {
    }).catch(() => {
    });
    this.pendingClose = pc;
    pc.then(() => {
      if (this.pendingClose === pc) {
        this.pendingClose = null;
      }
    });
  }

  // ---------------- 帧收发 ----------------

  sendFrame(ch: number, cmd: number, data: number[]): void {
    if (!this.live) {
      return;
    }
    const ab: ArrayBuffer = packFrame(ch, cmd, data).buffer as ArrayBuffer;
    this.tcp.send({ data: ab }).catch((e: BusinessError) => {
      this.log('send failed ' + e.code + ' ' + e.message);
    });
  }

  private onData(u: Uint8Array): void {
    for (let i = 0; i < u.length; i++) {
      this.rx.push(u[i]);
    }
    // 不设帧数上限：单次 message 可能合并几十上百帧（大 base64 输出），
    // 提前 break 会让剩余帧（含 CHANNEL_CLOSE）卡在 rx 里等到 exec 超时。
    while (this.rx.length >= 11) {
      if (this.rx[0] !== 0x48 || this.rx[1] !== 0x57) {
        // 失步：丢一个字节重新对齐（正常流里不会出现）
        this.log('desync, drop byte');
        this.rx.shift();
        continue;
      }
      const headSize: number = (this.rx[5] << 8) | this.rx[6];
      const dataSize: number = ((this.rx[7] << 24) | (this.rx[8] << 16) | (this.rx[9] << 8) | this.rx[10]) >>> 0;
      const total: number = 11 + headSize + dataSize;
      if (this.rx.length < total) {
        return;
      }
      const frame: Uint8Array = u8(this.rx.slice(0, total));
      this.rx = this.rx.slice(total);
      this.onFrame(frame, headSize, dataSize);
    }
  }

  private onFrame(f: Uint8Array, headSize: number, dataSize: number): void {
    this.frameCount++;
    const prot: Uint8Array = f.subarray(11, 11 + headSize);
    const data: Uint8Array = f.subarray(11 + headSize, 11 + headSize + dataSize);
    const h = parseFrameHead(prot);
    if (h.cmd === CMD_HANDSHAKE) {
      this.onHandshake(parseHandshake(data));
      return;
    }
    if (h.cmd === CMD_HEARTBEAT) {
      // daemon 心跳：原样回一条即可续命
      this.sendFrame(0, CMD_HEARTBEAT, toArr(data));
      return;
    }
    const cb: ChCb | undefined = this.cbMap.get(h.ch);
    if (cb !== undefined) {
      cb(h.cmd, data);
    } else if (h.cmd === CMD_CHANNEL_CLOSE) {
      // 没人认领的通道关闭，忽略
    }
  }

  // ---------------- 一次性命令 ----------------

  /** 执行一条 shell 命令，拿完整 stdout+stderr（走 CMD_UNITY_EXECUTE + ECHO_RAW）。连接掉了会自动重连。 */
  async exec(cmd: string, timeoutMs: number = 30000): Promise<ExecResult> {
    if (!this.loggedIn || !this.live) {
      const m: string = await this.connect();
      if (m !== 'OK') {
        return { ok: false, out: 'reconnect failed: ' + m, ms: 0 };
      }
    }
    return this.execOnce(cmd, timeoutMs);
  }

  private execOnce(cmd: string, timeoutMs: number = 30000): Promise<ExecResult> {
    return new Promise<ExecResult>((resolve) => {
      if (!this.loggedIn) {
        resolve({ ok: false, out: 'not connected', ms: 0 });
        return;
      }
      const ch: number = this.chSeq++;
      const t0: number = Date.now();
      const chunks: number[] = [];
      let done: boolean = false;
      const finish = (okFlag: boolean): void => {
        if (done) {
          return;
        }
        done = true;
        this.cbMap.delete(ch);
        clearTimeout(timer);
        resolve({ ok: okFlag, out: fromUtf8(u8(chunks)), ms: Date.now() - t0 });
      };
      const timer = setTimeout(() => {
        this.sendFrame(ch, CMD_CHANNEL_CLOSE, [0x31]);
        finish(false);
      }, timeoutMs);
      this.cbMap.set(ch, (cmdId: number, data: Uint8Array) => {
        if (cmdId === CMD_ECHO_RAW) {
          if (chunks.length < MAX_OUT) {
            for (let i = 0; i < data.length; i++) {
              chunks.push(data[i]);
            }
          }
        } else if (cmdId === CMD_CHANNEL_CLOSE) {
          finish(true);
        }
      });
      this.sendFrame(ch, CMD_UNITY_EXECUTE, utf8(cmd));
    });
  }

  // ---------------- 常驻 shell ----------------

  /** 打开一个常驻 pty（等价 `hdc shell`），返回通道号 */
  openShell(): number {
    const ch: number = this.chSeq++;
    this.sendFrame(ch, CMD_SHELL_INIT, []);
    return ch;
  }

  shellWrite(ch: number, s: string): void {
    this.sendFrame(ch, CMD_SHELL_DATA, utf8(s));
  }

  /** Ctrl-C 之类：单字节控制符走 SpecialSignal 分支 */
  shellSignal(ch: number, code: number): void {
    this.sendFrame(ch, CMD_SHELL_DATA, [code]);
  }

  bind(ch: number, cb: ChCb): void {
    this.cbMap.set(ch, cb);
  }

  unbind(ch: number): void {
    this.cbMap.delete(ch);
  }

  // ---------------- 文件（shell + base64） ----------------

  private shq(p: string): string {
    return '\'' + p.replace(/'/g, '\'\\\'\'') + '\'';
  }

  /** 读文件为字节（base64 走 shell，不依赖 root；可读 /data/local/tmp 等 shell 可达路径） */
  async pull(path: string): Promise<Uint8Array> {
    const r: ExecResult = await this.exec('base64 ' + this.shq(path), 60000);
    const s: string = r.out.replace(/[^A-Za-z0-9+/=]/g, '');
    if (s.length === 0) {
      return new Uint8Array(0);
    }
    return new util.Base64Helper().decodeSync(s);
  }

  /** 写文件：分块 echo base64 | base64 -d，先 > 再 >> */
  async push(path: string, data: Uint8Array, chunk: number = 18000): Promise<boolean> {
    if (data.length === 0) {
      const r0: ExecResult = await this.exec(': > ' + this.shq(path));
      return r0.ok;
    }
    const b64: string = new util.Base64Helper().encodeToStringSync(data);
    let off: number = 0;
    let first: boolean = true;
    while (off < b64.length) {
      const piece: string = b64.substring(off, off + chunk);
      off += chunk;
      const redir: string = first ? '>' : '>>';
      const cmd: string = 'printf %s ' + this.shq(piece) + ' | base64 -d ' + redir + ' ' + this.shq(path);
      const r: ExecResult = await this.exec(cmd, 60000);
      if (!r.ok) {
        return false;
      }
      first = false;
    }
    return true;
  }

  // ---------------- 一次性 pty（等价 `hdc shell <cmd>`，但走真 tty） ----------------

  /**
   * 开一个临时 pty 执行命令，靠哨兵判断结束。
   * 和 exec() 的区别：真实终端（有 $PS1、有 isatty、会展开别名），适合需要 tty 的命令。
   */
  /** pty 里跑一段脚本：cd 等状态在段内保留，返回剥掉回显与哨兵后的输出。 */
  execPty(cmd: string, timeoutMs: number = 30000): Promise<string> {
    const ch: number = this.openShell();
    // 哨兵用 shell 展开（$RANDOM），这样回显里的字面量 "\${RANDOM}" 不会误命中
    const echoLine: string = 'echo __HDC_END_' + '${RANDOM}' + '__';
    let acc: string = '';
    let sent: boolean = false;
    let done: boolean = false;
    return new Promise<string>((resolve) => {
      const finish = (): void => {
        if (done) {
          return;
        }
        done = true;
        clearTimeout(timer);
        this.unbind(ch);
        this.shellSignal(ch, 0x04);
        this.sendFrame(ch, CMD_CHANNEL_CLOSE, [0x31]);
        resolve(cleanPty(acc, cmd, echoLine));
      };
      const timer = setTimeout(finish, timeoutMs);
      this.bind(ch, (cmdId: number, data: Uint8Array) => {
        if (cmdId === CMD_ECHO_RAW) {
          acc += fromUtf8(data);
          if (sent && new RegExp('__HDC_END_[0-9]+__').test(acc)) {
            setTimeout(finish, 50);
          }
        } else if (cmdId === CMD_CHANNEL_CLOSE) {
          finish();
        }
      });
      setTimeout(() => {
        sent = true;
        this.shellWrite(ch, cmd + '\n' + echoLine + '\n');
      }, 150);
    });
  }

  close(): void {
    this.gen++;
    this.live = false;
    this.loggedIn = false;
    const cb = this.authResolve;
    this.authResolve = null;
    if (cb !== null) {
      cb(false, 'CLOSED');
    }
    this.tcp.close().catch(() => {
    });
  }
}

/** 去掉 pty 回显的命令行、哨兵行与尾部提示符噪音。 */
function cleanPty(raw: string, cmd: string, echoLine: string): string {
  const flat: string = raw.replace(/\r/g, '');
  const lines: string[] = flat.split('\n');
  const keep: string[] = [];
  const want: string = cmd.trim();
  for (let i = 0; i < lines.length; i++) {
    const l: string = lines[i];
    let t: string = l.trim();
    while (t.length > 0 && (t.charAt(0) === '$' || t.charAt(0) === '#' || t.charAt(0) === '>')) {
      t = t.substring(1).trim();
    }
    if (t.length === 0) {
      keep.push('');
      continue;
    }
    if (t === want || t === echoLine.trim() || t.indexOf('__HDC_END_') >= 0 || t === '^D' || t === '^C') {
      continue;
    }
    keep.push(l);
  }
  let out: string = keep.join('\n');
  while (out.indexOf('\n\n\n') >= 0) {
    out = out.replace('\n\n\n', '\n\n');
  }
  return out.replace(/\s+$/, '');
}
