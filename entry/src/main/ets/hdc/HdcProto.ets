/**
 * HdcProto.ets — hdc 线协议编解码（纯函数，无副作用）
 *
 * 帧格式（实测 + 源码 developtools_hdc src/common/session.cpp）：
 *   11 字节头: 'H''W' | flag(2) | ver(1)=0x01 | headSize(2,be) | dataSize(4,be)
 *   protobuf 头: 1=channelId(u32) 2=command(u32) 3=checkSum(u32) 4=vCode(u32, 固定 9)
 *   data: 裸字节
 *
 * 认证 TLV: tag 补空格到 16 字节 + 值长度(十进制)补空格到 16 字节 + 值
 */
import { util } from '@kit.ArkTS';

// ---- 命令号（src/common/define_enum.h）----
export const CMD_HANDSHAKE: number = 1;
export const CMD_CHANNEL_CLOSE: number = 2;
export const CMD_ECHO_RAW: number = 10;
export const CMD_UNITY_EXECUTE: number = 1001;
export const CMD_SHELL_INIT: number = 2000;
export const CMD_SHELL_DATA: number = 2001;
export const CMD_HEARTBEAT: number = 5000;

// 文件传输（src/common/define_enum.h；daemon 侧 HdcFile 任务）
export const CMD_KERNEL_WAKEUP_SLAVETASK: number = 12;
export const CMD_FILE_INIT: number = 3000;
export const CMD_FILE_CHECK: number = 3001;
export const CMD_FILE_BEGIN: number = 3002;
export const CMD_FILE_DATA: number = 3003;
export const CMD_FILE_FINISH: number = 3004;

export const VCODE: number = 9;

// ---- 认证类型 ----
export const AUTH_NONE: number = 0;
export const AUTH_SIGNATURE: number = 2;
export const AUTH_PUBLICKEY: number = 3;
export const AUTH_OK: number = 4;

/** daemon 只认这个版本串，空串回 [E000001] sdk version too low */
export const HDC_VER: string = 'Ver: 3.2.0f73c487f8b34a2ba5';

const enc: util.TextEncoder = new util.TextEncoder();
const dec: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });

export function utf8(s: string): number[] {
  const a: number[] = [];
  if (s === undefined || s === null || s.length === 0) {
    return a;
  }
  const u: Uint8Array = enc.encodeInto(s);
  if (u === undefined || u === null) {
    return a;
  }
  for (let i = 0; i < u.length; i++) {
    a.push(u[i]);
  }
  return a;
}

export function fromUtf8(u: Uint8Array): string {
  return dec.decodeToString(u);
}

export function toArr(u: Uint8Array): number[] {
  const a: number[] = [];
  for (let i = 0; i < u.length; i++) {
    a.push(u[i]);
  }
  return a;
}

export function u8(a: number[]): Uint8Array {
  const r: Uint8Array = new Uint8Array(a.length);
  for (let i = 0; i < a.length; i++) {
    r[i] = a[i];
  }
  return r;
}

// ---- protobuf 编码 ----
export function vint(v0: number): number[] {
  const out: number[] = [];
  let v: number = v0;
  if (v === 0) {
    out.push(0);
    return out;
  }
  while (v > 0) {
    let b: number = v % 128;
    v = Math.floor(v / 128);
    if (v > 0) {
      b = b | 0x80;
    }
    out.push(b);
  }
  return out;
}

export function pU32(field: number, val: number): number[] {
  return vint((field << 3) | 0).concat(vint(val));
}

export function pBytes(field: number, data: number[]): number[] {
  return vint((field << 3) | 2).concat(vint(data.length)).concat(data);
}

export function pStr(field: number, s: string): number[] {
  return pBytes(field, utf8(s));
}

// ---- TLV ----
function padRight(s: string, n: number): string {
  let r: string = s;
  while (r.length < n) {
    r += ' ';
  }
  return r;
}

/** hdc 的 TLV：16 字节 tag + 16 字节十进制长度 + 值（长度必须补到 16，不是 4） */
export function tlv(tag: string, val: string): string {
  return padRight(tag, 16) + padRight(val.length.toString(), 16) + val;
}

// ---- 帧 ----
export function packFrame(ch: number, cmd: number, data: number[]): Uint8Array {
  const prot: number[] = pU32(1, ch).concat(pU32(2, cmd)).concat(pU32(3, 0)).concat(pU32(4, VCODE));
  const out: number[] = [0x48, 0x57, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00];
  out[5] = (prot.length >> 8) & 0xFF;
  out[6] = prot.length & 0xFF;
  out[7] = (data.length >>> 24) & 0xFF;
  out[8] = (data.length >>> 16) & 0xFF;
  out[9] = (data.length >>> 8) & 0xFF;
  out[10] = data.length & 0xFF;
  return u8(out.concat(prot).concat(data));
}

/** 大数据帧：避免 number[] 逐字节拷贝（11B 帧头 + protobuf 头 + 裸 data） */
export function packFrameBytes(ch: number, cmd: number, data: Uint8Array): Uint8Array {
  const prot: number[] = pU32(1, ch).concat(pU32(2, cmd)).concat(pU32(3, 0)).concat(pU32(4, VCODE));
  const hs: number = prot.length;
  const n: number = data.length;
  const out: Uint8Array = new Uint8Array(11 + hs + n);
  out[0] = 0x48;
  out[1] = 0x57;
  out[2] = 0x00;
  out[3] = 0x00;
  out[4] = 0x01;
  out[5] = (hs >> 8) & 0xFF;
  out[6] = hs & 0xFF;
  out[7] = (n >>> 24) & 0xFF;
  out[8] = (n >>> 16) & 0xFF;
  out[9] = (n >>> 8) & 0xFF;
  out[10] = n & 0xFF;
  for (let i = 0; i < hs; i++) {
    out[11 + i] = prot[i];
  }
  out.set(data, 11 + hs);
  return out;
}

// ---- hdc 文件传输（native HdcFile）----

/** TransferConfig：字段顺序/类型须与 transfer.h 完全一致（所有字段都写，包括 0/空串） */
export function packTransferConfig(fileSize: number, path: string): number[] {
  return pU32(1, fileSize)
    .concat(pU32(2, 0))
    .concat(pU32(3, 0))
    .concat(pStr(4, ''))
    .concat(pStr(5, path))
    .concat(pStr(6, ''))
    .concat(pU32(7, 0))
    .concat(pU32(8, 0))
    .concat(pU32(9, 0))
    .concat(pStr(10, ''))
    .concat(pStr(11, ''))
    .concat(pStr(12, ''))
    .concat(pStr(13, ''));
}

/** TransferPayload 序列化后拷进 64 字节前缀（C++ payloadPrefixReserve，尾部含 \0，其余补 0） */
export function packTransferPayloadPrefix(index: number, size: number): Uint8Array {
  const head: number[] = pU32(1, index).concat(pU32(2, 0)).concat(pU32(3, size)).concat(pU32(4, size));
  const out: Uint8Array = new Uint8Array(64);
  const n: number = head.length < 63 ? head.length : 63;
  for (let i = 0; i < n; i++) {
    out[i] = head[i];
  }
  return out;
}

// ---- protobuf 解析 ----
export class Pb {
  b: Uint8Array;
  p: number = 0;

  constructor(b: Uint8Array) {
    this.b = b;
  }

  more(): boolean {
    return this.p < this.b.length;
  }

  uv(): number {
    let r: number = 0;
    let s: number = 1;
    while (this.p < this.b.length) {
      const c: number = this.b[this.p];
      this.p++;
      r += (c & 0x7F) * s;
      if ((c & 0x80) === 0) {
        break;
      }
      s *= 128;
    }
    return r;
  }

  raw(n: number): Uint8Array {
    const e: number = this.p + n > this.b.length ? this.b.length : this.p + n;
    const s: Uint8Array = this.b.subarray(this.p, e);
    this.p = e;
    return s;
  }
}

export interface Handshake {
  banner: string;
  authType: number;
  sessionId: number;
  buf: Uint8Array;
  version: string;
}

export function parseHandshake(u: Uint8Array): Handshake {
  const info: Handshake = { banner: '', authType: -1, sessionId: -1, buf: new Uint8Array(0), version: '' };
  const pb: Pb = new Pb(u);
  while (pb.more()) {
    const key: number = pb.uv();
    const field: number = key >> 3;
    const wt: number = key & 7;
    if (wt === 0) {
      const v: number = pb.uv();
      if (field === 2) {
        info.authType = v;
      } else if (field === 3) {
        info.sessionId = v;
      }
    } else if (wt === 2) {
      const n: number = pb.uv();
      const d: Uint8Array = pb.raw(n);
      if (field === 1) {
        info.banner = fromUtf8(d);
      } else if (field === 5) {
        info.buf = d;
      } else if (field === 6) {
        info.version = fromUtf8(d);
      }
    } else if (wt === 5) {
      pb.raw(4);
    } else if (wt === 1) {
      pb.raw(8);
    } else {
      break;
    }
  }
  return info;
}

export interface FrameHead {
  ch: number;
  cmd: number;
}

export function parseFrameHead(prot: Uint8Array): FrameHead {
  const h: FrameHead = { ch: -1, cmd: -1 };
  const pb: Pb = new Pb(prot);
  while (pb.more()) {
    const key: number = pb.uv();
    const field: number = key >> 3;
    const wt: number = key & 7;
    if (wt === 0) {
      const v: number = pb.uv();
      if (field === 1) {
        h.ch = v;
      } else if (field === 2) {
        h.cmd = v;
      }
    } else if (wt === 2) {
      pb.raw(pb.uv());
    } else if (wt === 5) {
      pb.raw(4);
    } else if (wt === 1) {
      pb.raw(8);
    } else {
      break;
    }
  }
  return h;
}

export function hex(u: Uint8Array, max: number): string {
  let s: string = '';
  const n: number = u.length < max ? u.length : max;
  for (let i = 0; i < n; i++) {
    const h: string = u[i].toString(16);
    s += h.length === 1 ? '0' + h : h;
  }
  return s;
}

/** 把 TLV 串拆成 tag→val（只用于看 daemon 回的 auth 结果，容错优先） */
export function parseTlv(s: string): Map<string, string> {
  const m: Map<string, string> = new Map<string, string>();
  let p: number = 0;
  while (p + 32 <= s.length) {
    const tag: string = s.substring(p, p + 16).trim();
    const lenStr: string = s.substring(p + 16, p + 32).trim();
    const len: number = parseInt(lenStr, 10);
    if (isNaN(len) || len < 0 || p + 32 + len > s.length) {
      break;
    }
    m.set(tag, s.substring(p + 32, p + 32 + len));
    p = p + 32 + len;
  }
  return m;
}
