/**
 * SelfDebug.ets — 设备内自调试服务的单例
 *
 * 全 App 共用一份 HdcClient + 一个 127.0.0.1:8787 的 RpcServer：
 *   - EntryAbility.onCreate 启动，供 dsh web_fetch / psh / Terminal 页面共用
 *   - 连接断开后低频重连，8787 端点本身不随 hdcd 重启而消失
 *   - Terminal 页面通过 getSelfHdc() 拿同一个客户端，不再另起连接或重复监听
 */
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HdcClient } from '../hdc/HdcClient';
import { RpcServer } from './RpcServer';

const DOMAIN = 0x0000;
const HDC_RETRY_MS: number = 3000;
const HDC_WATCH_MS: number = 5000;

let gHdc: HdcClient | null = null;
let gRpc: RpcServer | null = null;
let hdcTimer: number = -1;
let stopping: boolean = true;

function log(m: string): void {
  hilog.info(DOMAIN, 'selfdbg', '%{public}s', m);
}

/** 低频重连循环：拔 USB 后 hdcd 重启/断链能自动恢复 */
function watchHdc(c: HdcClient): void {
  if (stopping) {
    return;
  }
  if (c.connected) {
    hdcTimer = setTimeout(() => {
      watchHdc(c);
    }, HDC_WATCH_MS);
    return;
  }
  c.connect().then((msg: string) => {
    if (stopping) {
      return;
    }
    if (msg === 'OK') {
      log('hdc connected');
      hdcTimer = setTimeout(() => {
        watchHdc(c);
      }, HDC_WATCH_MS);
    } else {
      log('hdc offline: ' + msg + ', retry in ' + (HDC_RETRY_MS / 1000) + 's');
      hdcTimer = setTimeout(() => {
        watchHdc(c);
      }, HDC_RETRY_MS);
    }
  }).catch((e: Error) => {
    if (stopping) {
      return;
    }
    log('hdc watch error ' + e.message);
    hdcTimer = setTimeout(() => {
      watchHdc(c);
    }, HDC_RETRY_MS);
  });
}

export function startSelfDebug(filesDir: string): void {
  if (gRpc !== null) {
    return;
  }
  stopping = false;
  const c: HdcClient = new HdcClient(filesDir, log);
  gHdc = c;
  // 关键：RPC 端点不等 hdc 连上才启动。hdc down/被重置时 /info、/sh 依然可达，
  // 下一条命令会触发 HdcClient 自动重连；8787 自身也不随 hdcd 重启而消失。
  const r: RpcServer = new RpcServer(c, log, filesDir);
  gRpc = r;
  r.start(8787).then((ok: boolean) => {
    log('rpc ' + (ok ? 'up' : 'failed'));
  }).catch((e: Error) => {
    log('rpc start error ' + e.message);
  });
  watchHdc(c);
}

export function stopSelfDebug(): void {
  stopping = true;
  if (hdcTimer >= 0) {
    clearTimeout(hdcTimer);
    hdcTimer = -1;
  }
  if (gRpc !== null) {
    gRpc.stop();
    gRpc = null;
  }
  if (gHdc !== null) {
    gHdc.close();
    gHdc = null;
  }
}

/** Terminal 页面与 RpcServer 共用同一个 HdcClient */
export function getSelfHdc(): HdcClient | null {
  return gHdc;
}

export function selfRpcAlive(): boolean {
  return gRpc !== null && gRpc.alive;
}
