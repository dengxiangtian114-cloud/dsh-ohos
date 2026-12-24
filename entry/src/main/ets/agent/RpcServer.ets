/**
 * RpcServer.ets — 设备内 JSON-RPC 服务（默认 127.0.0.1:8787）
 *
 * 一行一个 JSON 请求，一行一个 JSON 响应。开发期从 Mac 用
 *   hd.sh fport 8787 8787 && printf '{"op":"exec","cmd":"id"}\n' | nc 127.0.0.1 8787
 * 直接驱动 App，不用重装。上层 DSH 也可以直接把它当设备 tool 端点。
 *
 * op: ping | exec | pty | pull | push | info | drop | shot | agentstate
 *     drop = 主动断开 hdc 连接（验证自动重连用）
 *     shot = 截屏并落进 App 沙箱的 tmp/shots/（DSH 会话 cwd 就是 ${filesDir}/tmp），
 *            返回绝对路径 path 与相对路径 rel（shots/<name>）
 *     agentstate = 读后台画中画浮窗的 agent 状态（推送用 GET /agentstate?running=0|1&pending=0|1&completed=N）
 *     sh_open | sh_write | sh_read | sh_signal | sh_close   （常驻 pty 会话，cd 之类状态可保留）
 */
import { socket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { HdcClient, LogFn } from '../hdc/HdcClient';
import { CMD_CHANNEL_CLOSE, CMD_ECHO_RAW, fromUtf8 } from '../hdc/HdcProto';
import { PipView, getPipCompleted, getPipView, isPipDone, isPipPending, isPipRunning, setAgentState } from './PipNote';
import { CuaBridge, CuaResult } from './CuaBridge';

interface RpcReq {
  op: string;
  cmd: string;
  cwd: string;
  path: string;
  b64: string;
  timeout: number;
  sid: string;
  data: string;
  status: string;
  code: number;
  wait: number;
}

/** 一条常驻 pty 会话 */
class ShellSess {
  ch: number = -1;
  buf: string = '';
  closed: boolean = false;
}

interface RpcResp {
  ok: boolean;
  out: string;
  b64: string;
  size: number;
  ms: number;
  msg: string;
}

interface ShotResult {
  ok: boolean;
  path: string;
  rel: string;
  size: number;
  ms: number;
  msg: string;
}

interface AgentStateResp {
  ok: boolean;
  mode: string;
  text: string;
  dot: string;
  spinning: boolean;
  running: boolean;
  pending: boolean;
  completed: number;
  done: boolean;
  enabled: boolean;
}

const MAX_PULL: number = 6 * 1024 * 1024;
const MAX_SHOTS: number = 50;

export class RpcServer {
  private srv: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
  private bufs: Map<number, number[]> = new Map<number, number[]>();
  private conns: Map<number, socket.TCPSocketConnection> = new Map<number, socket.TCPSocketConnection>();
  private running: boolean = false;
  private port: number = 8787;
  private client: HdcClient;
  private log: LogFn;
  private connSeq: number = 0;
  private sess: Map<string, ShellSess> = new Map<string, ShellSess>();
  private sessSeq: number = 0;
  private shotDir: string = '';
  private shotSeq: number = 0;
  private filesDir: string = '';

  constructor(client: HdcClient, logFn: LogFn, filesDir: string = '') {
    this.client = client;
    this.log = logFn;
    this.filesDir = filesDir;
    // 设备内 DSH 会话的 working directory 是 TMPDIR（${filesDir}/tmp），不是 payload/dsh。
    // 截图放这里，相对路径 shots/<name> 才对 read_image 有效；绝对路径 path 则任何 cwd 都能用。
    this.shotDir = filesDir.length > 0 ? filesDir + '/tmp/shots' : '';
  }

  get alive(): boolean {
    return this.running;
  }

  get bindPort(): number {
    return this.port;
  }

  start(port: number = 8787): Promise<boolean> {
    this.port = port;
    return new Promise<boolean>((resolve) => {
      this.srv.on('connect', (conn: socket.TCPSocketConnection) => {
        const id: number = this.connSeq++;
        this.bufs.set(id, []);
        this.conns.set(id, conn);
        conn.on('message', (info: socket.SocketMessageInfo) => {
          this.onBytes(id, conn, new Uint8Array(info.message));
        });
        conn.on('close', () => {
          this.bufs.delete(id);
          this.conns.delete(id);
        });
        conn.on('error', () => {
          this.bufs.delete(id);
          this.conns.delete(id);
        });
      });
      this.srv.on('error', (e: BusinessError) => {
        this.log('rpc error ' + e.code + ' ' + e.message);
      });
      const addr: socket.NetAddress = { address: '127.0.0.1', port: port, family: 1 } as socket.NetAddress;
      this.srv.listen(addr).then(() => {
        this.running = true;
        this.log('rpc listening 127.0.0.1:' + port);
        resolve(true);
      }).catch((e: BusinessError) => {
        this.log('rpc listen failed ' + e.code + ' ' + e.message);
        resolve(false);
      });
    });
  }

  private onBytes(id: number, conn: socket.TCPSocketConnection, u: Uint8Array): void {
    let b: number[] = this.bufs.get(id) ?? [];
    for (let i = 0; i < u.length; i++) {
      b.push(u[i]);
    }

    // 极简 HTTP GET：给 dsh 的 web_fetch 直接当设备 shell 用
    if (b.length >= 3 && b[0] === 0x47 && b[1] === 0x45 && b[2] === 0x54) {
      let end: number = -1;
      for (let i = 3; i + 3 < b.length; i++) {
        if (b[i] === 13 && b[i + 1] === 10 && b[i + 2] === 13 && b[i + 3] === 10) {
          end = i;
          break;
        }
      }
      if (end < 0) {
        this.bufs.set(id, b);
        return;
      }
      const head: string = new util.TextDecoder().decodeToString(new Uint8Array(b.slice(0, end)));
      this.bufs.set(id, []);
      const firstLine: string = head.split('\r\n')[0];
      this.handleHttp(conn, firstLine);
      return;
    }
    for (;;) {
      let nl: number = -1;
      for (let i = 0; i < b.length; i++) {
        if (b[i] === 0x0A) {
          nl = i;
          break;
        }
      }
      if (nl < 0) {
        break;
      }
      const lineB: number[] = b.slice(0, nl);
      b = b.slice(nl + 1);
      const line: string = new util.TextDecoder().decodeToString(new Uint8Array(lineB)).trim();
      if (line.length > 0) {
        this.handle(conn, line);
      }
    }
    this.bufs.set(id, b);
  }

  /**
   * 截一张屏，落进 DSH 会话的实际工作区（${filesDir}/tmp/shots/）。
   * 实测设备内 DSH 会话的 working directory 是 ${filesDir}/tmp（TMPDIR），所以
   * read_image(rel) 能解析到 shots/<name>；同时返回绝对路径 path，任何 cwd 下都可直接传
   * read_image(path)（完全访问模式）。
   */
  private async takeShot(): Promise<ShotResult> {
    const t0: number = Date.now();
    const res: ShotResult = { ok: false, path: '', rel: '', size: 0, ms: 0, msg: '' };
    if (this.shotDir.length === 0) {
      res.msg = 'no filesDir';
      return res;
    }
    this.shotSeq++;
    const name: string = 'shot-' + Date.now() + '-' + this.shotSeq + '.jpeg';
    const remote: string = '/data/local/tmp/dsh-' + name;
    try {
      const s = await this.client.exec('snapshot_display -f ' + remote, 20000);
      const d: Uint8Array = await this.client.pull(remote);
      this.client.exec('rm -f ' + remote, 5000).catch(() => {
      });
      if (d.length === 0) {
        res.msg = 'empty screenshot' + (s.out.length > 0 ? ': ' + s.out.trim() : '');
        res.ms = Date.now() - t0;
        return res;
      }
      let exists: boolean = false;
      try {
        exists = fs.accessSync(this.shotDir);
      } catch (e) {
        exists = false;
      }
      if (!exists) {
        fs.mkdirSync(this.shotDir, true);
      }
      const local: string = this.shotDir + '/' + name;
      const f: fs.File = fs.openSync(local, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(f.fd, d.buffer as ArrayBuffer);
      fs.closeSync(f);
      this.pruneShots();
      res.ok = true;
      res.path = local;
      res.rel = 'shots/' + name;
      res.size = d.length;
      res.ms = Date.now() - t0;
      return res;
    } catch (e) {
      res.msg = 'shot failed: ' + (e as Error).message;
      res.ms = Date.now() - t0;
      return res;
    }
  }

  private pruneShots(): void {
    try {
      const names: string[] = fs.listFileSync(this.shotDir);
      const shots: string[] = names.filter((n: string) => n.startsWith('shot-') && n.endsWith('.jpeg')).sort();
      while (shots.length > MAX_SHOTS) {
        const old: string | undefined = shots.shift();
        if (old !== undefined) {
          try {
            fs.unlinkSync(this.shotDir + '/' + old);
          } catch (e) {
          }
        }
      }
    } catch (e) {
    }
  }

  private async handle(conn: socket.TCPSocketConnection, line: string): Promise<void> {
    let req: RpcReq;
    try {
      req = JSON.parse(line) as RpcReq;
    } catch (e) {
      this.reply(conn, { ok: false, out: '', b64: '', size: 0, ms: 0, msg: 'bad json' });
      return;
    }
    const t0: number = Date.now();
    const resp: RpcResp = { ok: false, out: '', b64: '', size: 0, ms: 0, msg: '' };
    if (req.op === 'ping') {
      resp.ok = true;
      resp.msg = this.client.connected ? 'pong' : 'offline';
    } else if (req.op === 'exec') {
      const r = await this.client.exec(req.cmd ?? '', req.timeout > 0 ? req.timeout : 30000);
      resp.ok = r.ok;
      resp.out = r.out;
    } else if (req.op === 'pull') {
      const d: Uint8Array = await this.client.pull(req.path ?? '');
      if (d.length > MAX_PULL) {
        resp.msg = 'too large (' + d.length + ')';
      } else {
        resp.ok = d.length > 0;
        resp.b64 = d.length > 0 ? new util.Base64Helper().encodeToStringSync(d) : '';
        resp.size = d.length;
      }
    } else if (req.op === 'push') {
      const d: Uint8Array = new util.Base64Helper().decodeSync(req.b64 ?? '');
      resp.ok = await this.client.push(req.path ?? '', d);
      resp.size = d.length;
    } else if (req.op === 'pty') {
      const out: string = await this.client.execPty(req.cmd ?? '', req.timeout > 0 ? req.timeout : 30000);
      resp.ok = true;
      resp.out = out;
    } else if (req.op === 'sh_open') {
      const sid: string = 's' + (++this.sessSeq);
      const ss: ShellSess = new ShellSess();
      ss.ch = this.client.openShell();
      this.sess.set(sid, ss);
      this.client.bind(ss.ch, (cmdId: number, data: Uint8Array) => {
        if (cmdId === CMD_ECHO_RAW) {
          ss.buf += fromUtf8(data);
        } else if (cmdId === CMD_CHANNEL_CLOSE) {
          ss.closed = true;
        }
      });
      resp.ok = ss.ch >= 0;
      resp.msg = sid;
    } else if (req.op === 'sh_write') {
      const ss: ShellSess | undefined = this.sess.get(req.sid ?? '');
      if (ss === undefined || ss.closed) {
        resp.msg = 'no such session';
      } else {
        const d: string = req.data ?? '';
        this.client.shellWrite(ss.ch, d.endsWith('\n') ? d : d + '\n');
        resp.ok = true;
      }
    } else if (req.op === 'sh_read') {
      const ss: ShellSess | undefined = this.sess.get(req.sid ?? '');
      if (ss === undefined) {
        resp.msg = 'no such session';
      } else {
        const deadline: number = Date.now() + (req.wait > 0 ? req.wait : 0);
        while (ss.buf.length === 0 && !ss.closed && Date.now() < deadline) {
          await new Promise<void>((r) => {
            setTimeout(() => r(), 50);
          });
        }
        resp.ok = true;
        resp.out = ss.buf;
        resp.size = ss.buf.length;
        ss.buf = '';
        resp.msg = ss.closed ? 'closed' : '';
      }
    } else if (req.op === 'sh_signal') {
      const ss: ShellSess | undefined = this.sess.get(req.sid ?? '');
      if (ss !== undefined) {
        this.client.shellSignal(ss.ch, req.code > 0 ? req.code : 3);
        resp.ok = true;
      }
    } else if (req.op === 'sh_close') {
      const ss: ShellSess | undefined = this.sess.get(req.sid ?? '');
      if (ss !== undefined) {
        this.client.unbind(ss.ch);
        this.client.shellSignal(ss.ch, 0x04);
        this.client.sendFrame(ss.ch, CMD_CHANNEL_CLOSE, [0x31]);
        this.sess.delete(req.sid);
        resp.ok = true;
      }
    } else if (req.op === 'info') {
      resp.ok = true;
      resp.msg = 'hdc=' + (this.client.connected ? 'ok' : 'down') + ' sessions=' + this.sess.size
        + ' shots=' + this.shotDir;
    } else if (req.op === 'cua') {
      const cuaRes: CuaResult = await CuaBridge.handle(req.cmd ?? '', req.data ?? '');
      resp.ok = cuaRes.ok;
      resp.out = cuaRes.json;
      resp.msg = cuaRes.msg;
    } else if (req.op === 'shot') {
      const shot: ShotResult = await this.takeShot();
      resp.ok = shot.ok;
      resp.out = shot.path;
      resp.size = shot.size;
      resp.msg = shot.ok ? 'rel=' + shot.rel : shot.msg;
    } else if (req.op === 'agentstate') {
      // 后台画中画浮窗的 agent 状态（只读；推送用 GET /agentstate?running=..&pending=..&completed=..）
      const v: PipView = getPipView();
      resp.ok = true;
      resp.msg = 'mode=' + v.mode + ' dot=' + v.dot + ' spinning=' + String(v.spinning)
        + ' running=' + String(isPipRunning()) + ' pending=' + String(isPipPending())
        + ' completed=' + String(getPipCompleted()) + ' done=' + String(isPipDone());
    } else if (req.op === 'drop') {
      // 调试自检：模拟 hdcd 重启导致的断链；下一条 exec 应自动重连
      this.client.dropConn();
      resp.ok = true;
      resp.msg = 'dropped';
    } else {
      resp.msg = 'unknown op ' + req.op;
    }
    resp.ms = Date.now() - t0;
    this.reply(conn, resp);
  }

  private async handleHttp(conn: socket.TCPSocketConnection, line: string): Promise<void> {
    const parts: string[] = line.split(' ');
    const target: string = parts.length > 1 ? parts[1] : '/';
    const qi: number = target.indexOf('?');
    const path: string = qi >= 0 ? target.substring(0, qi) : target;
    const query: string = qi >= 0 ? target.substring(qi + 1) : '';
    let cmd: string = '';
    let runParam: string = '';
    let hasRun: boolean = false;
    let pendParam: string = '';
    let hasPend: boolean = false;
    let compParam: string = '';
    let hasComp: boolean = false;
    const kvs: string[] = query.split('&');
    for (let i = 0; i < kvs.length; i++) {
      const eq: number = kvs[i].indexOf('=');
      if (eq > 0) {
        const k: string = kvs[i].substring(0, eq);
        if (k === 'cmd' || k === 'q') {
          cmd = decodeURIComponent(kvs[i].substring(eq + 1).replace(/\+/g, ' '));
        } else if (k === 'running') {
          runParam = kvs[i].substring(eq + 1);
          hasRun = true;
        } else if (k === 'pending') {
          pendParam = kvs[i].substring(eq + 1);
          hasPend = true;
        } else if (k === 'completed') {
          compParam = kvs[i].substring(eq + 1);
          hasComp = true;
        }
      }
    }
    let body: string = '';
    let ctype: string = 'text/plain; charset=utf-8';
    if (path === '/shot') {
      const shot: ShotResult = await this.takeShot();
      ctype = 'application/json; charset=utf-8';
      body = JSON.stringify(shot) + '\n';
    } else if (path === '/debug') {
      // 以 App 自身权限查看沙箱内路径（shell/uid2000 读不了 App 沙箱）。
      ctype = 'application/json; charset=utf-8';
      body = this.debugPath(cmd, query.indexOf('read=1') >= 0);
    } else if (path === '/log') {
      ctype = 'text/plain; charset=utf-8';
      body = this.logTail(cmd);
    } else if (path === '/agentstate') {
      // 后台画中画浮窗的 agent 状态：running/pending/completed 任一给出即更新（缺省项保持原值）；
      // 不带参数 = 只查询。设备内 dsh 插件 dsh-pip-status 会持续推送。
      ctype = 'application/json; charset=utf-8';
      if (hasRun || hasPend || hasComp) {
        let c0: number | null = null;
        if (hasComp) {
          const n0: number = parseInt(compParam, 10);
          c0 = Number.isNaN(n0) ? null : n0;
        }
        setAgentState(hasRun ? runParam === '1' : null, hasPend ? pendParam === '1' : null, c0);
      }
      const v: PipView = getPipView();
      const out: AgentStateResp = {
        ok: true,
        mode: v.mode,
        text: v.text,
        dot: v.dot,
        spinning: v.spinning,
        running: isPipRunning(),
        pending: isPipPending(),
        completed: getPipCompleted(),
        done: isPipDone(),
        enabled: v.enabled
      };
      body = JSON.stringify(out) + '\n';
    } else if (cmd.length === 0) {
      body = 'hdc=' + (this.client.connected ? 'ok' : 'down') + ' sessions=' + this.sess.size
        + ' shots=' + this.shotDir + '\n'
        + 'usage: /sh?cmd=<urlencoded command> | /pty?cmd=... | /info | /shot | /debug?cmd=<path> | /log?cmd=<lines> | /agentstate?running=0|1&pending=0|1&completed=N';
    } else if (path === '/pty') {
      body = await this.client.execPty(cmd, 60000);
    } else {
      const r = await this.client.exec(cmd, 60000);
      body = r.out;
    }
    const bytes: Uint8Array = new util.TextEncoder().encodeInto(body);
    const head: string = 'HTTP/1.1 200 OK\r\nContent-Type: ' + ctype + '\r\nContent-Length: '
      + bytes.length + '\r\nConnection: close\r\n\r\n';
    const all: Uint8Array = new Uint8Array(head.length + bytes.length);
    const hb: Uint8Array = new util.TextEncoder().encodeInto(head);
    all.set(hb, 0);
    all.set(bytes, hb.length);
    conn.send({ data: all.buffer as ArrayBuffer }).then(() => {
      conn.close().catch(() => {
      });
    }).catch(() => {
    });
  }

  private debugPath(p: string, withContent: boolean = false): string {
    try {
      const target: string = p.length > 0 ? p : this.filesDir;
      const st: fs.Stat = fs.statSync(target);
      if (withContent && !st.isDirectory() && st.size <= 2 * 1024 * 1024) {
        const text: string = fs.readTextSync(target);
        return '{"path":' + JSON.stringify(target) + ',"size":' + st.size + ',"content":' + JSON.stringify(text) + '}\n';
      }
      let s: string = '{"path":' + JSON.stringify(target) + ',"isDir":' + (st.isDirectory() ? 'true' : 'false')
        + ',"size":' + st.size + ',"mode":"' + (st.mode & 0o7777).toString(8) + '"';
      if (st.isDirectory()) {
        const names: string[] = fs.listFileSync(target);
        s += ',"count":' + names.length + ',"entries":' + JSON.stringify(names.slice(0, 300));
      }
      return s + '}\n';
    } catch (e) {
      return '{"error":' + JSON.stringify(String(e)) + '}\n';
    }
  }

  private logTail(nStr: string): string {
    try {
      const all: string = fs.readTextSync(this.filesDir + '/payload/node.log');
      const lines: string[] = all.split('\n');
      let n: number = nStr.length > 0 ? Number.parseInt(nStr) : 80;
      if (n < 1 || n > 4000) {
        n = 80;
      }
      return lines.slice(Math.max(0, lines.length - n)).join('\n') + '\n';
    } catch (e) {
      return 'log error: ' + String(e) + '\n';
    }
  }

  private reply(conn: socket.TCPSocketConnection, r: RpcResp): void {
    const s: string = JSON.stringify(r) + '\n';
    const data: Uint8Array = new util.TextEncoder().encodeInto(s);
    const ab: ArrayBuffer = data.buffer as ArrayBuffer;
    conn.send({ data: ab }).catch(() => {
    });
  }

  stop(): void {
    this.srv.close().then(() => {
    }).catch(() => {
    });
    this.running = false;
  }
}
