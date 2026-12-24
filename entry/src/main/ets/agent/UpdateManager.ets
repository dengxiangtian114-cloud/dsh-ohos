/**
 * UpdateManager.ets — dsh-ohos 应用自更新（仅在用户点击“检测更新”时联网）
 *
 * 检测：按所选来源请求 GitHub 风格的 releases/latest，比较 versionName 并挑 .hap 资产。
 * 模拟器/有宿主桥的调试环境：把资产 URL 交给 127.0.0.1:8790/install-hap，由宿主下载并执行
 *   hdc install -r；设备会随安装结束当前进程，重新打开应用即可。
 * 真机独立环境：App 内用 request.downloadFile 下载到沙箱，再通过内置 HdcClient（127.0.0.1:8710）
 *   把 HAP 推到 /data/local/tmp 并执行 bm install -r -p（要求设备内 hdc 自调试通道在线）。
 * 数据保留：依赖 hdc install -r 保留应用沙箱 + bootstrap 的种子合并逻辑（凭据/插件配置）。
 */
import { common, bundleManager } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';
import { request } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { getSelfHdc } from './SelfDebug';
import type { HdcClient } from '../hdc/HdcClient';

export interface UpdateSource {
  id: string;
  label: string;
}

export const UPDATE_SOURCES: UpdateSource[] = [
  { id: 'github', label: 'GitHub 直连' },
  { id: 'mirror', label: '境内镜像' },
  { id: 'custom', label: '自定义源' }
];

export interface UpdateCheckResult {
  ok: boolean;
  message: string;
  currentVersion: string;
  latestVersion: string;
  hasUpdate: boolean;
  assetName: string;
  assetUrl: string;
  assetSha256: string;
  assetSize: number;
  releaseNotes: string;
  manifestName: string;
  manifestUrl: string;
}

export interface InstallOutcome {
  ok: boolean;
  message: string;
  deleted?: boolean;
}

export interface UpdateProgress {
  step: string;
  detail: string;
  downloaded: number;
  total: number;
  speed: number;
  speedLabel: string;
  percent: number;
  reused?: number;
  network?: number;
  stoppable?: boolean;
}

interface BridgeProgress {
  active?: boolean;
  step?: string;
  detail?: string;
  downloaded?: number;
  total?: number;
  speed?: number;
  percent?: number;
}

interface HttpHeader {
  'User-Agent': string;
  'Accept': string;
}

interface RangeHeader {
  'User-Agent': string;
  'Accept': string;
  'Range': string;
}

interface RangeResult {
  ok: boolean;
  code: number;
  data: ArrayBuffer;
  message: string;
}

interface GithubAsset {
  name?: string;
  size?: number;
  browser_download_url?: string;
  digest?: string;
}

interface GithubRelease {
  tag_name?: string;
  name?: string;
  body?: string;
  html_url?: string;
  assets?: GithubAsset[];
}

interface UpdateManifestChunk {
  o: number;
  l: number;
  h?: string;
  from?: number;
}

interface UpdateManifestTarget {
  name?: string;
  size?: number;
  sha256?: string;
}

interface UpdateManifestBase {
  version?: string;
  name?: string;
  size?: number;
  sha256?: string;
}

interface UpdateManifest {
  schema?: number;
  version?: string;
  target?: UpdateManifestTarget;
  base?: UpdateManifestBase;
  chunks?: UpdateManifestChunk[];
}

const REPO_PATH: string = 'dengxiangtian114-cloud/dsh-ohos';
const GITHUB_API: string = `https://api.github.com/repos/${REPO_PATH}/releases/latest`;
const MIRROR_PREFIX: string = 'https://gh-proxy.com/';
const MIRROR_API: string = MIRROR_PREFIX + GITHUB_API;
const BRIDGE_BASE: string = 'http://127.0.0.1:8790';
const CUSTOM_DEFAULT_BASE: string = 'http://127.0.0.1:8800';

function logInfo(m: string): void {
  console.info('[dsh-update] ' + m);
}

function delayMs(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => resolve(), ms);
  });
}

function percentOf(done: number, total: number): number {
  if (total <= 0) {
    return 0;
  }
  let p: number = Math.floor(done * 100 / total);
  if (p < 0) {
    p = 0;
  }
  if (p > 100) {
    p = 100;
  }
  return p;
}

function makeProgress(step: string, detail: string, downloaded: number, total: number, speed: number,
  percent: number, speedLabel: string): UpdateProgress {
  let p: number = Math.round(percent);
  if (p < 0) {
    p = 0;
  }
  if (p > 100) {
    p = 100;
  }
  return {
    step: step,
    detail: detail,
    downloaded: downloaded > 0 ? Math.round(downloaded) : 0,
    total: total > 0 ? Math.round(total) : 0,
    speed: speed > 0 ? Math.round(speed) : 0,
    speedLabel: speedLabel,
    percent: p
  };
}

const BASE_HAP_PATH: string = '/data/storage/el1/bundle/entry.hap';

function shortBytes(n: number): string {
  const v: number = n > 0 ? n : 0;
  if (v >= 1024 * 1024) {
    return (v / 1024 / 1024).toFixed(1) + 'MB';
  }
  if (v >= 1024) {
    return (v / 1024).toFixed(0) + 'KB';
  }
  return Math.round(v) + 'B';
}

function hexOf(data: Uint8Array): string {
  let out: string = '';
  for (let i = 0; i < data.length; i++) {
    let h: string = data[i].toString(16);
    if (h.length === 1) {
      h = '0' + h;
    }
    out += h;
  }
  return out;
}

function sha256Hex(data: Uint8Array): string {
  const md: cryptoFramework.Md = cryptoFramework.createMd('SHA256');
  md.updateSync({ data: data });
  return hexOf(md.digestSync().data);
}

function sha256FileHex(path: string): string {
  const md: cryptoFramework.Md = cryptoFramework.createMd('SHA256');
  const file: fs.File = fs.openSync(path, fs.OpenMode.READ_ONLY);
  const buf: ArrayBuffer = new ArrayBuffer(256 * 1024);
  try {
    while (true) {
      const n: number = fs.readSync(file.fd, buf);
      if (n <= 0) {
        break;
      }
      md.updateSync({ data: new Uint8Array(buf, 0, n) });
    }
  } finally {
    fs.closeSync(file);
  }
  return hexOf(md.digestSync().data);
}

function readExact(fd: number, len: number): Uint8Array {
  const out: Uint8Array = new Uint8Array(len);
  let off: number = 0;
  while (off < len) {
    const buf: ArrayBuffer = new ArrayBuffer(len - off);
    const n: number = fs.readSync(fd, buf);
    if (n <= 0) {
      break;
    }
    out.set(new Uint8Array(buf, 0, n), off);
    off += n;
  }
  if (off < len) {
    throw new Error(`本地旧 HAP 读取不完整（${off}/${len}）`);
  }
  return out;
}

function writeFully(fd: number, data: Uint8Array): boolean {
  let off: number = 0;
  while (off < data.length) {
    const slice: Uint8Array = data.slice(off);
    const n: number = fs.writeSync(fd, slice.buffer as ArrayBuffer);
    if (n <= 0) {
      return false;
    }
    off += n;
  }
  return true;
}

function removeQuietly(path: string): void {
  try {
    if (fs.accessSync(path)) {
      fs.unlinkSync(path);
    }
  } catch (e) {
  }
}

function fileSizeOrZero(path: string): number {
  try {
    return fs.statSync(path).size;
  } catch (e) {
    return 0;
  }
}

function httpRange(url: string, start: number, end: number, timeoutMs: number): Promise<RangeResult> {
  return new Promise<RangeResult>((resolve) => {
    const req: http.HttpRequest = http.createHttp();
    const header: RangeHeader = {
      'User-Agent': 'dsh-ohos-updater',
      'Accept': '*/*',
      'Range': `bytes=${start}-${end}`
    };
    req.request(url, {
      method: http.RequestMethod.GET,
      header: header,
      connectTimeout: 10000,
      readTimeout: timeoutMs,
      expectDataType: http.HttpDataType.ARRAY_BUFFER
    }).then((resp: http.HttpResponse) => {
      const code: number = resp.responseCode;
      req.destroy();
      if (code === 206) {
        resolve({ ok: true, code: code, data: resp.result as ArrayBuffer, message: '' });
      } else if (code === 200) {
        resolve({ ok: false, code: code, data: new ArrayBuffer(0), message: '源站不支持 Range 分块下载（HTTP 200）' });
      } else {
        resolve({ ok: false, code: code, data: new ArrayBuffer(0), message: 'HTTP ' + code });
      }
    }).catch((err: Error) => {
      req.destroy();
      resolve({ ok: false, code: 0, data: new ArrayBuffer(0), message: err.message });
    });
  });
}

function parseUpdateManifest(text: string, info: UpdateCheckResult): UpdateManifest | null {
  try {
    const m: UpdateManifest = JSON.parse(text) as UpdateManifest;
    if (m.version !== undefined && m.version.length > 0 &&
      normalizeVersion(m.version) !== normalizeVersion(info.latestVersion)) {
      return null;
    }
    const target: UpdateManifestTarget | undefined = m.target;
    if (target === undefined || target.size === undefined || target.size <= 0) {
      return null;
    }
    if (info.assetSize > 0 && target.size !== info.assetSize) {
      return null;
    }
    if (target.name !== undefined && target.name.length > 0 && info.assetName.length > 0 &&
      target.name !== info.assetName) {
      return null;
    }
    if (target.sha256 !== undefined && target.sha256.length > 0 && info.assetSha256.length > 0 &&
      target.sha256 !== info.assetSha256) {
      return null;
    }
    const chunks: UpdateManifestChunk[] | undefined = m.chunks;
    if (chunks === undefined || chunks.length === 0) {
      return null;
    }
    let cursor: number = 0;
    for (let i = 0; i < chunks.length; i++) {
      const c: UpdateManifestChunk = chunks[i];
      if (c.o !== cursor || c.l <= 0 || c.o + c.l > target.size) {
        return null;
      }
      if (c.h === undefined || c.h.length !== 64) {
        return null;
      }
      if (c.from !== undefined && c.from < 0) {
        return null;
      }
      cursor = c.o + c.l;
    }
    if (cursor !== target.size) {
      return null;
    }
    return m;
  } catch (e) {
    return null;
  }
}

function buildPlainChunks(size: number): UpdateManifestChunk[] {
  const out: UpdateManifestChunk[] = [];
  const step: number = 2 * 1024 * 1024;
  let o: number = 0;
  while (o < size) {
    const l: number = size - o > step ? step : size - o;
    out.push({ o: o, l: l });
    o += l;
  }
  return out;
}

function makeDeltaProgress(step: string, detail: string, downloaded: number, total: number, speed: number,
  speedLabel: string, reused: number, network: number, stoppable: boolean): UpdateProgress {
  const p: UpdateProgress = makeProgress(step, detail, downloaded, total, speed,
    percentOf(downloaded, total), speedLabel);
  p.reused = reused;
  p.network = network;
  if (stoppable) {
    p.stoppable = true;
  }
  return p;
}

/** 安装期间由设置界面持有：暂停 / 继续 / 取消（删除下载项）。 */
export class UpdateControl {
  private paused: boolean = false;
  private cancelled: boolean = false;
  private waiters: Array<() => void> = [];

  pause(): void {
    this.paused = true;
  }

  isPaused(): boolean {
    return this.paused;
  }

  isCancelled(): boolean {
    return this.cancelled;
  }

  resume(): void {
    this.paused = false;
    this.cancelled = false;
    this.wake();
  }

  cancel(): void {
    this.cancelled = true;
    this.paused = false;
    this.wake();
  }

  private wake(): void {
    const ws: Array<() => void> = this.waiters.splice(0, this.waiters.length);
    for (let i = 0; i < ws.length; i++) {
      ws[i]();
    }
  }

  async checkpoint(): Promise<boolean> {
    if (this.cancelled) {
      return false;
    }
    if (!this.paused) {
      return true;
    }
    await new Promise<void>((resolve) => {
      this.waiters.push(() => {
        resolve();
      });
    });
    return this.checkpoint();
  }
}

function trimSlash(s: string): string {
  let v: string = s.trim();
  while (v.length > 0 && v.charAt(v.length - 1) === '/') {
    v = v.substring(0, v.length - 1);
  }
  return v;
}

function normalizeVersion(v: string): string {
  let s: string = v.trim();
  if (s.length > 0 && (s.charAt(0) === 'v' || s.charAt(0) === 'V')) {
    s = s.substring(1);
  }
  // 去掉预发布/构建后缀，例如 0.2.0-rc.1 / 0.2.0+1
  const cut: number = s.search(/[-+]/);
  if (cut >= 0) {
    s = s.substring(0, cut);
  }
  return s;
}

/** 返回 1 表示 a>b，-1 表示 a<b，0 表示相等（比较主版本数字段）。 */
export function compareVersions(a: string, b: string): number {
  const pa: string[] = normalizeVersion(a).split('.');
  const pb: string[] = normalizeVersion(b).split('.');
  const n: number = Math.max(pa.length, pb.length, 3);
  for (let i = 0; i < n; i++) {
    const va: number = i < pa.length ? parseInt(pa[i], 10) : 0;
    const vb: number = i < pb.length ? parseInt(pb[i], 10) : 0;
    const na: number = isNaN(va) ? 0 : va;
    const nb: number = isNaN(vb) ? 0 : vb;
    if (na > nb) {
      return 1;
    }
    if (na < nb) {
      return -1;
    }
  }
  return 0;
}

function shellQuote(p: string): string {
  return '\'' + p.replace(/'/g, '\'\\\'\'') + '\'';
}

function sha256FromOutput(out: string): string {
  const m: RegExpMatchArray | null = out.match(/[0-9a-fA-F]{64}/);
  return m !== null ? m[0].toLowerCase() : '';
}

/** 读取设备侧文件 SHA-256（toybox sha256sum；shell 走自调试 hdc exec）。 */
async function remoteFileSha256(hdc: HdcClient, remotePath: string): Promise<string> {
  try {
    const r = await hdc.exec('sha256sum ' + shellQuote(remotePath), 120000);
    return sha256FromOutput(r.out);
  } catch (e) {
    return '';
  }
}

export class UpdateManager {
  static currentVersion(): string {
    try {
      return bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
    } catch (e) {
      return '0.0.0';
    }
  }

  private static requestText(url: string, readTimeout: number): Promise<string> {
    return new Promise<string>((resolve, reject) => {
      const req: http.HttpRequest = http.createHttp();
      const header: HttpHeader = { 'User-Agent': 'dsh-ohos-updater', 'Accept': 'application/json' };
      req.request(url, {
        method: http.RequestMethod.GET,
        header: header,
        connectTimeout: 10000,
        readTimeout: readTimeout,
        expectDataType: http.HttpDataType.STRING
      }).then((resp: http.HttpResponse) => {
        const code: number = resp.responseCode;
        const body: string = resp.result as string;
        req.destroy();
        if (code >= 200 && code < 300) {
          resolve(body);
        } else {
          reject(new Error('HTTP ' + code));
        }
      }).catch((err: Error) => {
        req.destroy();
        reject(new Error(err.message));
      });
    });
  }

  private static apiUrl(sourceId: string, customBase: string): string {
    if (sourceId === 'github') {
      return GITHUB_API;
    }
    if (sourceId === 'mirror') {
      return MIRROR_API;
    }
    let base: string = trimSlash(customBase.length > 0 ? customBase : CUSTOM_DEFAULT_BASE);
    if (base.indexOf('://') === -1) {
      base = 'http://' + base;
    }
    if (base.indexOf('/releases') >= 0) {
      return base;
    }
    return base + '/repos/' + REPO_PATH + '/releases/latest';
  }

  private static assetDownloadUrl(sourceId: string, customBase: string, assetUrl: string): string {
    if (sourceId === 'mirror') {
      if (assetUrl.indexOf(MIRROR_PREFIX) === 0) {
        return assetUrl;
      }
      return MIRROR_PREFIX + assetUrl;
    }
    if (sourceId === 'custom' && assetUrl.indexOf('http://') !== 0 && assetUrl.indexOf('https://') !== 0) {
      const base: string = trimSlash(customBase.length > 0 ? customBase : CUSTOM_DEFAULT_BASE);
      const prefix: string = base.indexOf('://') === -1 ? 'http://' + base : base;
      return prefix + '/' + assetUrl.replace(/^\/+/, '');
    }
    return assetUrl;
  }

  /** 只在用户点击按钮时调用；不随页面切源自动联网。 */
  static async check(sourceId: string, customBase: string): Promise<UpdateCheckResult> {
    const current: string = UpdateManager.currentVersion();
    const result: UpdateCheckResult = {
      ok: false,
      message: '',
      currentVersion: current,
      latestVersion: '',
      hasUpdate: false,
      assetName: '',
      assetUrl: '',
      assetSha256: '',
      assetSize: 0,
      releaseNotes: '',
      manifestName: '',
      manifestUrl: ''
    };
    const url: string = UpdateManager.apiUrl(sourceId, customBase);
    logInfo('checking ' + url);
    let body: string = '';
    try {
      body = await UpdateManager.requestText(url, 25000);
    } catch (err) {
      const e: Error = err as Error;
      result.message = `检测失败：${e.message}（请检查网络/来源；GitHub 直连可能受网络限制）`;
      return result;
    }
    let rel: GithubRelease;
    try {
      rel = JSON.parse(body) as GithubRelease;
    } catch (err) {
      result.message = '检测失败：返回内容不是有效的 JSON';
      return result;
    }
    const tag: string = rel.tag_name ? rel.tag_name.trim() : '';
    if (tag.length === 0) {
      result.message = '检测失败：响应中没有 tag_name';
      return result;
    }
    result.latestVersion = normalizeVersion(tag);
    result.releaseNotes = rel.body ? rel.body.trim() : '';
    if (result.releaseNotes.length > 20000) {
      result.releaseNotes = result.releaseNotes.substring(0, 20000) + '\n…';
    }
    let signed: GithubAsset | null = null;
    let unsigned: GithubAsset | null = null;
    let manifestAsset: GithubAsset | null = null;
    const assets: GithubAsset[] = rel.assets ? rel.assets : [];
    for (let i = 0; i < assets.length; i++) {
      const a: GithubAsset = assets[i];
      const name: string = a.name ? a.name : '';
      const lower: string = name.toLowerCase();
      if (lower.indexOf('update-manifest') >= 0 && lower.endsWith('.json') && a.browser_download_url) {
        if (manifestAsset === null) {
          manifestAsset = a;
        }
      }
      if (lower.endsWith('.hap') && a.browser_download_url) {
        if (lower.indexOf('unsigned') >= 0) {
          if (unsigned === null) {
            unsigned = a;
          }
        } else if (signed === null) {
          signed = a;
        }
      }
    }
    if (manifestAsset !== null) {
      result.manifestName = manifestAsset.name ? manifestAsset.name : 'update-manifest.json';
      result.manifestUrl = UpdateManager.assetDownloadUrl(sourceId, customBase,
        manifestAsset.browser_download_url ? manifestAsset.browser_download_url : '');
    }
    const selected: GithubAsset | null = signed !== null ? signed : unsigned;
    if (selected === null) {
      result.message = `最新版本 v${result.latestVersion} 没有可下载的 .hap 资产`;
      return result;
    }
    result.assetName = selected.name ? selected.name : 'update.hap';
    result.assetUrl = UpdateManager.assetDownloadUrl(sourceId, customBase, selected.browser_download_url ? selected.browser_download_url : '');
    const digest: string = selected.digest ? selected.digest : '';
    result.assetSha256 = digest.indexOf('sha256:') === 0 ? digest.substring(7) : digest;
    result.assetSize = selected.size && selected.size > 0 ? selected.size : 0;
    const cmp: number = compareVersions(result.latestVersion, current);
    if (cmp > 0) {
      result.hasUpdate = true;
      result.ok = true;
      result.message = `发现新版本 v${result.latestVersion}（当前 v${current}）`;
    } else if (cmp === 0) {
      result.ok = true;
      result.message = `当前已是最新版本（v${current}）`;
    } else {
      result.ok = true;
      result.message = `最新发布版本 v${result.latestVersion} 低于当前开发版 v${current}`;
    }
    return result;
  }

  private static async bridgeAvailable(): Promise<boolean> {
    try {
      const body: string = await UpdateManager.requestText(BRIDGE_BASE + '/ping', 2500);
      return body.indexOf('pong') >= 0;
    } catch (e) {
      return false;
    }
  }

  private static async installViaBridge(info: UpdateCheckResult,
    onProgress: (p: UpdateProgress) => void): Promise<InstallOutcome> {
    let url: string = BRIDGE_BASE + '/install-hap?url=' + encodeURIComponent(info.assetUrl);
    if (info.assetSha256.length > 0) {
      url += '&sha256=' + encodeURIComponent(info.assetSha256);
    }
    if (info.assetSize > 0) {
      url += '&size=' + info.assetSize;
    }
    onProgress(makeProgress('连接宿主安装服务', '检查本机调试桥 127.0.0.1:8790…', 0, info.assetSize, 0, 0, '当前下载速度'));
    let finished: boolean = false;
    let responseBody: string = '';
    let requestError: string = '';
    const installPromise: Promise<void> = UpdateManager.requestText(url, 600000).then((body: string) => {
      responseBody = body;
      finished = true;
    }).catch((err: Error) => {
      requestError = err.message;
      finished = true;
    });
    while (!finished) {
      await delayMs(250);
      if (finished) {
        break;
      }
      try {
        const progressBody: string = await UpdateManager.requestText(BRIDGE_BASE + '/install-progress', 2000);
        const bp: BridgeProgress = JSON.parse(progressBody) as BridgeProgress;
        const stepText: string = bp.step !== undefined ? bp.step : '';
        if (stepText.length > 0) {
          const total: number = bp.total !== undefined && bp.total > 0 ? bp.total : info.assetSize;
          const downloaded: number = bp.downloaded !== undefined ? bp.downloaded : 0;
          const speed: number = bp.speed !== undefined ? bp.speed : 0;
          const pct: number = bp.percent !== undefined ? bp.percent : percentOf(downloaded, total);
          let label: string = '当前下载速度';
          if (stepText.indexOf('写入') >= 0 || stepText.indexOf('传输') >= 0) {
            label = '当前写入速度';
          } else if (stepText.indexOf('安装') >= 0 || stepText.indexOf('校验') >= 0) {
            label = '当前速度';
          }
          onProgress(makeProgress(stepText, bp.detail !== undefined ? bp.detail : '', downloaded, total, speed, pct, label));
        }
      } catch (e) {
        // 宿主桥可能已退出；继续等待 /install-hap 的最终结果
      }
    }
    await installPromise;
    if (requestError.length > 0) {
      return { ok: false, message: `安装请求中断：${requestError}。若应用随后退出，请重新打开并查看版本。` };
    }
    const lower: string = responseBody.toLowerCase();
    if (lower.indexOf('"ok":true') >= 0) {
      return { ok: true, message: '更新已安装完成，请重新打开应用。' };
    }
    return { ok: false, message: '安装失败：' + responseBody.substring(0, 240) };
  }

  private static async fetchManifest(info: UpdateCheckResult): Promise<UpdateManifest | null> {
    if (info.manifestUrl.length === 0) {
      return null;
    }
    try {
      const txt: string = await UpdateManager.requestText(info.manifestUrl, 20000);
      const m: UpdateManifest | null = parseUpdateManifest(txt, info);
      if (m === null) {
        logInfo('manifest rejected: ' + info.manifestName);
      } else {
        logInfo('manifest accepted: ' + info.manifestName);
      }
      return m;
    } catch (e) {
      logInfo('manifest fetch failed');
      return null;
    }
  }

  /** 把已就绪的本地 HAP 经原生 hdc 文件协议推到设备，远端 SHA-256 核对通过后才 bm install。 */
  private static async installLocalFile(hdc: HdcClient | null, localFile: string, size: number,
    onProgress: (p: UpdateProgress) => void, expectedHash?: string): Promise<InstallOutcome> {
    const remote: string = '/data/local/tmp/dsh-ohos-update.hap';
    if (hdc === null) {
      return { ok: false, message: '更新包已下载并校验完成，但设备内调试通道未启动；请连接电脑或用调试通道后重试安装。' };
    }
    if (!hdc.connected) {
      const msg: string = await hdc.connect();
      if (msg !== 'OK') {
        return { ok: false, message: `更新包已下载并校验完成，但设备内 hdc 不可用（${msg}）；请检查调试通道后重试。` };
      }
    }
    let wantHash: string = expectedHash !== undefined ? expectedHash.toLowerCase() : '';
    if (wantHash.length !== 64) {
      try {
        wantHash = sha256FileHex(localFile);
      } catch (e) {
        const err: Error = e as Error;
        return { ok: false, message: '计算更新包 SHA-256 失败：' + err.message };
      }
    }
    logInfo('pushing ' + size + ' bytes to ' + remote + ' via native hdc file, local sha256=' + wantHash);
    onProgress(makeProgress('正在写入设备', '原生 hdc 文件传输 ' + remote, 0, size, 0, 0, '当前写入速度'));
    let lastTime: number = Date.now();
    let lastSent: number = 0;
    let speed: number = 0;
    const onWrite = (sent: number, total: number): void => {
      const now: number = Date.now();
      const dt: number = now - lastTime;
      if (dt >= 250) {
        speed = dt > 0 ? Math.round((sent - lastSent) * 1000 / dt) : 0;
        lastSent = sent;
        lastTime = now;
      }
      const pct: number = percentOf(sent, total);
      onProgress(makeProgress('正在写入设备',
        `已写入设备 ${shortBytes(sent)} / ${shortBytes(total)}（${pct}%）`,
        sent, total, speed, pct, '当前写入速度'));
    };
    let wr = await hdc.pushFile(localFile, remote, onWrite);
    let uploaded: boolean = false;
    let nativeErr: string = wr.out;
    if (wr.ok) {
      onProgress(makeProgress('正在校验写入', '核对设备侧文件 SHA-256…', size, size, 0, 100, '当前写入速度'));
      const remoteHash: string = await remoteFileSha256(hdc, remote);
      if (remoteHash === wantHash) {
        uploaded = true;
        logInfo('native hdc file transfer verified: ' + remoteHash);
      } else {
        nativeErr = '远端 SHA-256 不符（' +
          (remoteHash.length > 0 ? remoteHash : '无法读取远端哈希') + '）';
        logInfo('native hdc file transfer finished but verification failed: ' + nativeErr);
      }
    }
    if (!uploaded) {
      logInfo('native hdc file transfer failed, fallback to base64: ' + nativeErr);
      onProgress(makeProgress('正在写入设备', '原生文件传输不可用，改用兼容写入（base64 分块）…',
        0, size, 0, 0, '当前写入速度'));
      lastTime = Date.now();
      lastSent = 0;
      speed = 0;
      wr = await hdc.pushFileFallback(localFile, remote, onWrite);
      if (!wr.ok) {
        return { ok: false, message: '更新包写入设备失败：' + wr.out.substring(0, 160) };
      }
      onProgress(makeProgress('正在校验写入', '核对设备侧文件 SHA-256…', size, size, 0, 100, '当前写入速度'));
      const remoteHash: string = await remoteFileSha256(hdc, remote);
      if (remoteHash !== wantHash) {
        logInfo('base64 file upload verification failed: want=' + wantHash + ' got=' +
          (remoteHash.length > 0 ? remoteHash : 'none'));
        return { ok: false,
          message: '更新包写入设备后校验失败（远端 ' +
            (remoteHash.length > 0 ? remoteHash.substring(0, 16) + '…' : '无 SHA-256') +
            '，期望 ' + wantHash.substring(0, 16) + '…），已停止安装。' };
      }
      logInfo('base64 file upload verified: ' + remoteHash);
      uploaded = true;
    }
    if (!uploaded) {
      return { ok: false, message: '更新包写入设备失败：' + nativeErr.substring(0, 160) };
    }
    onProgress(makeProgress('正在安装更新包', '执行 bm install -r -p（应用会退出）', size, size, 0, 100, '当前速度'));
    const r = await hdc.exec('bm install -r -p ' + shellQuote(remote), 300000);
    const out: string = r.out;
    if (out.indexOf('successfully') >= 0 || out.indexOf('success') >= 0) {
      onProgress(makeProgress('安装完成', '更新已安装，请重新打开应用', size, size, 0, 100, '当前速度'));
      return { ok: true, message: '更新已安装完成，请重新打开应用。' };
    }
    return { ok: false, message: '安装失败：' + out.substring(0, 240) };
  }

  /** 老式自定义源没有 size 时退回系统 DownloadTask（不支持暂停/断点）。 */
  private static async legacyDownloadAndInstall(ctx: common.UIAbilityContext, info: UpdateCheckResult,
    hdc: HdcClient | null, localFile: string, onProgress: (p: UpdateProgress) => void): Promise<InstallOutcome> {
    logInfo('asset size missing, fallback request.downloadFile');
    removeQuietly(localFile);
    onProgress(makeProgress('正在下载更新包', info.assetName, 0, 0, 0, 0, '当前下载速度'));
    try {
      const task: request.DownloadTask = await request.downloadFile(ctx, {
        url: info.assetUrl,
        filePath: localFile,
        enableMetered: true,
        enableRoaming: true
      });
      let lastTime: number = Date.now();
      let lastBytes: number = 0;
      let speed: number = 0;
      await new Promise<void>((resolve, reject) => {
        task.on('progress', (received: number, totalBytes: number) => {
          const now: number = Date.now();
          const dt: number = now - lastTime;
          if (dt >= 250) {
            speed = dt > 0 ? Math.round((received - lastBytes) * 1000 / dt) : 0;
            lastBytes = received;
            lastTime = now;
          }
          onProgress(makeProgress('正在下载更新包', info.assetName, received, totalBytes, speed,
            percentOf(received, totalBytes), '当前下载速度'));
        });
        task.on('complete', () => resolve());
        task.on('fail', (code: number) => reject(new Error('download fail ' + code)));
      });
      const size: number = fileSizeOrZero(localFile);
      if (size <= 0) {
        return { ok: false, message: '下载失败：文件为空' };
      }
      onProgress(makeProgress('下载完成', '正在准备写入设备', size, size, 0, 100, '当前下载速度'));
      return await UpdateManager.installLocalFile(hdc, localFile, size, onProgress);
    } catch (err) {
      const e: Error = err as Error;
      return { ok: false, message: `更新失败：${e.message}` };
    }
  }

  /**
   * 资源比对 + 增量下载：
   * - 读取 release 的 update-manifest.json；分块可以是「从本机旧 HAP 相同偏移复用」（from）或重新下载。
   * - 已就绪的块保留在 <hap>.part，支持暂停/继续/删除；取消时删除 .part。
   * - 每块按清单 SHA-256 校验，完整后校验全文件 SHA-256，再用原生 hdc 文件协议推送安装。
   * - 没有清单时按 assetSize 切成 2MB Range 块下载（仍支持暂停/继续/删除）。
   */
  private static async downloadAndInstall(ctx: common.UIAbilityContext, info: UpdateCheckResult, hdc: HdcClient | null,
    onProgress: (p: UpdateProgress) => void, control: UpdateControl): Promise<InstallOutcome> {
    const dir: string = ctx.filesDir + '/updates';
    try {
      fs.mkdirSync(dir, true);
    } catch (e) {
    }
    const safeName: string = info.assetName.replace(/[^A-Za-z0-9._-]/g, '_');
    const localFile: string = dir + '/' + (safeName.length > 0 ? safeName : 'update.hap');
    const partFile: string = localFile + '.part';

    onProgress(makeProgress('正在比对资源', '读取更新清单，比对已安装的旧包…', 0, info.assetSize, 0, 0, '当前下载速度'));
    const manifest: UpdateManifest | null = await UpdateManager.fetchManifest(info);
    let chunks: UpdateManifestChunk[] = [];
    let targetSize: number = 0;
    let expectedHash: string = info.assetSha256;
    let hasManifest: boolean = false;
    if (manifest !== null && manifest.target !== undefined && manifest.target.size !== undefined) {
      chunks = manifest.chunks !== undefined ? manifest.chunks : [];
      targetSize = manifest.target.size;
      hasManifest = true;
      if (manifest.target.sha256 !== undefined && manifest.target.sha256.length === 64) {
        expectedHash = manifest.target.sha256;
      }
    } else if (info.assetSize > 0) {
      targetSize = info.assetSize;
      chunks = buildPlainChunks(targetSize);
    }
    if (targetSize <= 0 || chunks.length === 0) {
      return await UpdateManager.legacyDownloadAndInstall(ctx, info, hdc, localFile, onProgress);
    }

    // 上次已完整下载并通过校验的更新包：直接复用，不重复下载。
    if (fileSizeOrZero(localFile) === targetSize && expectedHash.length === 64) {
      onProgress(makeProgress('正在校验已下载更新包', '发现已下载的更新包，校验 SHA-256…',
        targetSize, targetSize, 0, 100, '当前下载速度'));
      let cachedOk: boolean = false;
      try {
        cachedOk = sha256FileHex(localFile) === expectedHash;
      } catch (e) {
        cachedOk = false;
      }
      if (cachedOk) {
        logInfo(`reuse downloaded ${targetSize} bytes: ${localFile}`);
        onProgress(makeDeltaProgress('下载完成', '复用已校验的更新包，无需重新下载',
          targetSize, targetSize, 0, '当前下载速度', targetSize, 0, false));
        return await UpdateManager.installLocalFile(hdc, localFile, targetSize, onProgress, expectedHash);
      }
      removeQuietly(localFile);
    }

    let baseFd: number = -1;
    let baseLimit: number = 0;
    let useBase: boolean = false;
    if (manifest !== null && manifest.base !== undefined && manifest.base.size !== undefined &&
      manifest.base.size > 0) {
      try {
        const bst: fs.Stat = fs.statSync(BASE_HAP_PATH);
        if (bst.size === manifest.base.size) {
          baseFd = fs.openSync(BASE_HAP_PATH, fs.OpenMode.READ_ONLY).fd;
          baseLimit = bst.size;
          useBase = true;
        }
      } catch (e) {
        useBase = false;
        baseFd = -1;
      }
    }

    const partSize: number = fileSizeOrZero(partFile);
    let completed: number = 0;
    let reused: number = 0;
    let network: number = 0;
    while (completed < chunks.length) {
      const c: UpdateManifestChunk = chunks[completed];
      if (c.o + c.l > partSize) {
        break;
      }
      if (useBase && c.from !== undefined && c.from >= 0 && c.from + c.l <= baseLimit) {
        reused += c.l;
      } else {
        network += c.l;
      }
      completed++;
    }
    let cursor: number = 0;
    if (completed > 0) {
      cursor = chunks[completed - 1].o + chunks[completed - 1].l;
    }
    logInfo(`delta target=${targetSize} chunks=${chunks.length} base=${useBase ? baseLimit : 0} part=${partSize} resume=${completed}@${cursor}`);
    const compareDetail: string = useBase
      ? `已比对：可复用本机旧包（${shortBytes(baseLimit)}）；当前可复用 ${shortBytes(reused)}，需下载分块`
      : (hasManifest ? '本机旧包与清单不匹配，按分块下载完整更新包' : '未找到增量清单，按范围分块下载完整更新包');
    onProgress(makeDeltaProgress('正在比对资源', compareDetail, cursor, targetSize, 0, '当前下载速度',
      reused, network, true));

    let outFd: number = -1;
    let deleted: boolean = false;
    let failure: string = '';
    let lastTime: number = Date.now();
    let lastNet: number = network;
    let lastEmit: number = 0;
    let speed: number = 0;
    const emit = (step: string, detail: string, force: boolean): void => {
      const now: number = Date.now();
      const dt: number = now - lastTime;
      if (dt >= 250) {
        speed = dt > 0 ? Math.round((network - lastNet) * 1000 / dt) : 0;
        lastNet = network;
        lastTime = now;
      }
      if (force || now - lastEmit >= 250) {
        lastEmit = now;
        onProgress(makeDeltaProgress(step, detail, cursor, targetSize, speed, '当前下载速度',
          reused, network, true));
      }
    };
    try {
      const out: fs.File = fs.openSync(partFile, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
      outFd = out.fd;
      if (partSize !== cursor) {
        fs.truncateSync(outFd, cursor);
      }
      fs.lseek(outFd, cursor, fs.WhenceType.SEEK_SET);
      emit('正在下载更新包',
        `已复用 ${shortBytes(reused)} · 实际下载 ${shortBytes(network)} · 从第 ${completed + 1} 块继续`, true);
      for (let i: number = completed; i < chunks.length; i++) {
        if (control.isCancelled()) {
          deleted = true;
          break;
        }
        const wasPaused: boolean = control.isPaused();
        if (wasPaused) {
          emit('已暂停', '下载已停止，可点击「继续」或「删除下载项」。', true);
        }
        const cont: boolean = await control.checkpoint();
        if (!cont) {
          deleted = true;
          break;
        }
        if (wasPaused) {
          lastTime = Date.now();
          lastNet = network;
        }
        const c: UpdateManifestChunk = chunks[i];
        let okChunk: boolean = false;
        const fromPos: number = c.from !== undefined ? c.from : -1;
        const canCopy: boolean = useBase && fromPos >= 0 && fromPos + c.l <= baseLimit;
        if (canCopy) {
          try {
            fs.lseek(baseFd, fromPos, fs.WhenceType.SEEK_SET);
            const oldBytes: Uint8Array = readExact(baseFd, c.l);
            const oldHash: string = sha256Hex(oldBytes);
            if (c.h === undefined || oldHash === c.h) {
              if (!writeFully(outFd, oldBytes)) {
                failure = `写入 ${partFile} 失败`;
                break;
              }
              reused += c.l;
              okChunk = true;
            }
          } catch (e) {
            okChunk = false;
          }
        }
        if (!okChunk) {
          let gotBytes: Uint8Array | null = null;
          let lastErr: string = '';
          for (let attempt: number = 0; attempt < 3 && gotBytes === null; attempt++) {
            if (control.isCancelled()) {
              deleted = true;
              break;
            }
            if (!(await control.checkpoint())) {
              deleted = true;
              break;
            }
            const rr: RangeResult = await httpRange(info.assetUrl, c.o, c.o + c.l - 1, 180000);
            if (!rr.ok) {
              lastErr = rr.message;
              await delayMs(400);
              continue;
            }
            if (rr.data.byteLength !== c.l) {
              lastErr = `长度不符（${rr.data.byteLength}/${c.l}）`;
              await delayMs(400);
              continue;
            }
            const bytes: Uint8Array = new Uint8Array(rr.data);
            if (c.h !== undefined) {
              const gotHash: string = sha256Hex(bytes);
              if (gotHash !== c.h) {
                lastErr = 'SHA-256 校验失败';
                await delayMs(400);
                continue;
              }
            }
            gotBytes = bytes;
          }
          if (deleted) {
            break;
          }
          if (gotBytes === null) {
            failure = `第 ${i + 1}/${chunks.length} 块下载失败：${lastErr}`;
            break;
          }
          if (!writeFully(outFd, gotBytes)) {
            failure = `写入 ${partFile} 失败`;
            break;
          }
          network += c.l;
        }
        cursor = c.o + c.l;
        const detail: string = okChunk
          ? `复用本机分块 ${i + 1}/${chunks.length} · 累计复用 ${shortBytes(reused)} · 实际下载 ${shortBytes(network)}`
          : `下载分块 ${i + 1}/${chunks.length} · 累计下载 ${shortBytes(network)} · 复用 ${shortBytes(reused)}`;
        if (control.isPaused()) {
          emit('已暂停', '下载已停止，可点击“继续更新”或“删除下载项”。', true);
        } else {
          emit('正在下载更新包', detail, false);
        }
        // 让出事件循环，保证大文件复用/写入期间界面和停止按钮仍可响应。
        await delayMs(0);
      }
    } catch (err) {
      const e: Error = err as Error;
      failure = '下载处理异常：' + e.message;
    } finally {
      if (outFd >= 0) {
        try {
          fs.closeSync(outFd);
        } catch (e) {
        }
      }
      if (baseFd >= 0) {
        try {
          fs.closeSync(baseFd);
        } catch (e) {
        }
      }
    }

    if (deleted) {
      removeQuietly(partFile);
      logInfo('download deleted by user');
      onProgress(makeProgress('已删除下载项', '已删除下载的更新包，可重新点击立即更新。',
        0, targetSize, 0, 0, '当前下载速度'));
      return { ok: false, deleted: true, message: '已删除下载项。' };
    }
    if (failure.length > 0) {
      return { ok: false, message: failure };
    }
    if (cursor !== targetSize) {
      return { ok: false, message: `下载不完整（${cursor}/${targetSize}）` };
    }
    if (expectedHash.length === 64) {
      onProgress(makeProgress('正在校验更新包', 'SHA-256 校验中…', targetSize, targetSize, 0, 100, '当前速度'));
      try {
        const actual: string = sha256FileHex(partFile);
        if (actual !== expectedHash) {
          removeQuietly(partFile);
          return { ok: false, message: '更新包 SHA-256 校验失败，已删除下载项。' };
        }
      } catch (err) {
        const e: Error = err as Error;
        return { ok: false, message: '校验更新包失败：' + e.message };
      }
    }
    removeQuietly(localFile);
    try {
      fs.renameSync(partFile, localFile);
    } catch (err) {
      const e: Error = err as Error;
      return { ok: false, message: '整理下载文件失败：' + e.message };
    }
    logInfo(`downloaded ${targetSize} bytes (reused=${reused} network=${network})`);
    onProgress(makeDeltaProgress('下载完成',
      `资源比对完成：复用 ${shortBytes(reused)}，实际下载 ${shortBytes(network)}`,
      targetSize, targetSize, 0, '当前下载速度', reused, network, false));
    return await UpdateManager.installLocalFile(hdc, localFile, targetSize, onProgress, expectedHash);
  }

  private static async installViaHdc(ctx: common.UIAbilityContext, info: UpdateCheckResult,
    onProgress: (p: UpdateProgress) => void, control: UpdateControl): Promise<InstallOutcome> {
    onProgress(makeProgress('正在比对资源', '准备更新清单并比对本机旧包…', 0, info.assetSize, 0, 0, '当前下载速度'));
    const hdc: HdcClient | null = getSelfHdc();
    try {
      return await UpdateManager.downloadAndInstall(ctx, info, hdc, onProgress, control);
    } catch (err) {
      const e: Error = err as Error;
      return { ok: false, message: `更新失败：${e.message}` };
    }
  }

  static async install(ctx: common.UIAbilityContext, info: UpdateCheckResult,
    onProgress: (p: UpdateProgress) => void, control?: UpdateControl): Promise<InstallOutcome> {
    if (!info.ok || !info.hasUpdate || info.assetUrl.length === 0) {
      return { ok: false, message: '没有可安装的新版本' };
    }
    const viaBridge: boolean = await UpdateManager.bridgeAvailable();
    if (viaBridge) {
      logInfo('installing via host bridge');
      return UpdateManager.installViaBridge(info, onProgress);
    }
    logInfo('host bridge unavailable, installing via embedded hdc');
    const ctrl: UpdateControl = control !== undefined ? control : new UpdateControl();
    return UpdateManager.installViaHdc(ctx, info, onProgress, ctrl);
  }

}
