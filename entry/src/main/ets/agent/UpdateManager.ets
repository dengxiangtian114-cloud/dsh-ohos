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
import { util } from '@kit.ArkTS';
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
}

export interface InstallOutcome {
  ok: boolean;
  message: string;
}

export interface UpdateProgress {
  step: string;
  detail: string;
  downloaded: number;
  total: number;
  speed: number;
  speedLabel: string;
  percent: number;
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
      releaseNotes: ''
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
    const assets: GithubAsset[] = rel.assets ? rel.assets : [];
    for (let i = 0; i < assets.length; i++) {
      const a: GithubAsset = assets[i];
      const name: string = a.name ? a.name : '';
      if (name.toLowerCase().endsWith('.hap') && a.browser_download_url) {
        if (name.toLowerCase().indexOf('unsigned') >= 0) {
          if (unsigned === null) {
            unsigned = a;
          }
        } else if (signed === null) {
          signed = a;
        }
      }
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

  private static async pushToDevice(hdc: HdcClient, localFile: string, remotePath: string, size: number,
    onProgress: (p: UpdateProgress) => void): Promise<boolean> {
    onProgress(makeProgress('正在写入设备', `准备写入 ${remotePath}`, size, size, 0, 0, '当前写入速度'));
    let r = await hdc.exec(': > ' + shellQuote(remotePath), 30000);
    if (!r.ok) {
      return false;
    }
    const chunkBytes: number = 36 * 1024;
    const buf: ArrayBuffer = new ArrayBuffer(chunkBytes);
    const f: fs.File = fs.openSync(localFile, fs.OpenMode.READ_ONLY);
    let done: number = 0;
    let lastTime: number = Date.now();
    let lastDone: number = 0;
    let speed: number = 0;
    try {
      while (done < size) {
        const n: number = fs.readSync(f.fd, buf);
        if (n <= 0) {
          break;
        }
        const b64: string = new util.Base64Helper().encodeToStringSync(new Uint8Array(buf, 0, n));
        let off: number = 0;
        while (off < b64.length) {
          const piece: string = b64.substring(off, off + 18000);
          off += 18000;
          const cmd: string = 'printf %s ' + shellQuote(piece) + ' | base64 -d >> ' + shellQuote(remotePath);
          const pr = await hdc.exec(cmd, 60000);
          if (!pr.ok) {
            return false;
          }
        }
        done += n;
        const now: number = Date.now();
        const dt: number = now - lastTime;
        if (dt >= 250) {
          speed = dt > 0 ? Math.round((done - lastDone) * 1000 / dt) : 0;
          lastDone = done;
          lastTime = now;
          const pct: number = percentOf(done, size);
          onProgress(makeProgress('正在写入设备', `已写入 ${pct}%（${done} / ${size}）`, size, size, speed, pct,
            '当前写入速度'));
        }
      }
      onProgress(makeProgress('写入完成', '更新包已传输到设备', size, size, 0, 100, '当前写入速度'));
      return true;
    } finally {
      try { fs.closeSync(f); } catch (e) {}
    }
  }

  private static async installViaHdc(ctx: common.UIAbilityContext, info: UpdateCheckResult,
    onProgress: (p: UpdateProgress) => void): Promise<InstallOutcome> {
    const totalHint: number = info.assetSize;
    onProgress(makeProgress('检查设备调试通道', '连接设备内 hdc 127.0.0.1:8710…', 0, totalHint, 0, 0, '当前下载速度'));
    const hdc: HdcClient | null = getSelfHdc();
    if (hdc === null) {
      return { ok: false, message: '设备内调试通道未启动；可连接电脑后用 hdc install -r 安装更新包。' };
    }
    if (!hdc.connected) {
      const msg: string = await hdc.connect();
      if (msg !== 'OK') {
        return { ok: false, message: `设备内 hdc 不可用（${msg}）；可连接电脑后用 hdc install -r 安装更新包。` };
      }
    }
    try {
      const dir: string = ctx.filesDir + '/updates';
      try { fs.mkdirSync(dir, true); } catch (e) {}
      const safeName: string = info.assetName.replace(/[^A-Za-z0-9._-]/g, '_');
      const localFile: string = dir + '/' + (safeName.length > 0 ? safeName : 'update.hap');
      try { if (fs.accessSync(localFile)) { fs.unlinkSync(localFile); } } catch (e) {}
      logInfo('downloading via app ' + info.assetUrl);
      onProgress(makeProgress('正在下载更新包', info.assetName, 0, totalHint, 0, 0, '当前下载速度'));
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
          const total: number = totalBytes > 0 ? totalBytes : totalHint;
          onProgress(makeProgress('正在下载更新包', info.assetName, received, total, speed,
            percentOf(received, total), '当前下载速度'));
        });
        task.on('complete', () => resolve());
        task.on('fail', (code: number) => reject(new Error('download fail ' + code)));
      });
      const size: number = fs.statSync(localFile).size;
      if (size <= 0) {
        return { ok: false, message: '下载失败：文件为空' };
      }
      onProgress(makeProgress('下载完成', '正在准备写入设备', size, size, 0, 100, '当前下载速度'));
      const remote: string = '/data/local/tmp/dsh-ohos-update.hap';
      logInfo('pushing ' + size + ' bytes to ' + remote);
      const pushed: boolean = await UpdateManager.pushToDevice(hdc, localFile, remote, size, onProgress);
      if (!pushed) {
        return { ok: false, message: '更新包传输到设备 shell 失败' };
      }
      onProgress(makeProgress('正在安装更新包', '执行 bm install -r -p（应用会退出）', size, size, 0, 100, '当前速度'));
      const r = await hdc.exec('bm install -r -p ' + shellQuote(remote), 300000);
      const out: string = r.out;
      if (out.indexOf('successfully') >= 0 || out.indexOf('success') >= 0) {
        onProgress(makeProgress('安装完成', '更新已安装，请重新打开应用', size, size, 0, 100, '当前速度'));
        return { ok: true, message: '更新已安装完成，请重新打开应用。' };
      }
      return { ok: false, message: '安装失败：' + out.substring(0, 240) };
    } catch (err) {
      const e: Error = err as Error;
      return { ok: false, message: `更新失败：${e.message}` };
    }
  }

  static async install(ctx: common.UIAbilityContext, info: UpdateCheckResult,
    onProgress: (p: UpdateProgress) => void): Promise<InstallOutcome> {
    if (!info.ok || !info.hasUpdate || info.assetUrl.length === 0) {
      return { ok: false, message: '没有可安装的新版本' };
    }
    const viaBridge: boolean = await UpdateManager.bridgeAvailable();
    if (viaBridge) {
      logInfo('installing via host bridge');
      return UpdateManager.installViaBridge(info, onProgress);
    }
    logInfo('host bridge unavailable, installing via embedded hdc');
    return UpdateManager.installViaHdc(ctx, info, onProgress);
  }

}
