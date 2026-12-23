/**
 * LaunchDefaults.ets — 每次打开 App 时的启动默认状态（可在设置面板独立配置）。
 *
 *   ${filesDir}/.pip_default  = '1' 默认开启浮窗；'0' 默认关闭
 *   ${filesDir}/.core_default = '1' 默认开启 dsh 核心；'0' 默认关闭
 *
 * 兼容旧版 ${filesDir}/.pip_enabled：`.pip_default` 缺失时读它作为迁移值。
 * 两个文件都不存在时缺省为开启（与旧版本行为一致）。
 * 这两个值只在「打开 App」时生效；左侧栏的「浮窗」「核心」开关只改当前会话状态。
 */
import { fileIo as fs } from '@kit.CoreFileKit';

export interface LaunchDefaults {
  pip: boolean;
  core: boolean;
}

const PIP_DEFAULT_FILE: string = '/.pip_default';
const CORE_DEFAULT_FILE: string = '/.core_default';
const PIP_LEGACY_FILE: string = '/.pip_enabled';

/** 读取标记文件：1 = 开，0 = 关，-1 = 文件不存在或读失败 */
function readFlag(path: string): number {
  try {
    if (fs.accessSync(path)) {
      const s: string = fs.readTextSync(path).trim();
      return s === '0' ? 0 : 1;
    }
  } catch (e) {
    // 读失败按不存在处理
  }
  return -1;
}

function writeFlag(path: string, on: boolean): void {
  try {
    const f: fs.File = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
    fs.writeSync(f.fd, on ? '1' : '0');
    fs.closeSync(f);
  } catch (e) {
    // 持久化失败不影响当前会话
  }
}

export function loadLaunchDefaults(filesDir: string): LaunchDefaults {
  let pip: boolean = true;
  let core: boolean = true;
  if (filesDir.length > 0) {
    let pv: number = readFlag(filesDir + PIP_DEFAULT_FILE);
    if (pv < 0) {
      pv = readFlag(filesDir + PIP_LEGACY_FILE);
    }
    if (pv >= 0) {
      pip = pv === 1;
    }
    const cv: number = readFlag(filesDir + CORE_DEFAULT_FILE);
    if (cv >= 0) {
      core = cv === 1;
    }
  }
  const d: LaunchDefaults = { pip: pip, core: core };
  return d;
}

export function savePipLaunchDefault(filesDir: string, on: boolean): void {
  if (filesDir.length > 0) {
    writeFlag(filesDir + PIP_DEFAULT_FILE, on);
  }
}

export function saveCoreLaunchDefault(filesDir: string, on: boolean): void {
  if (filesDir.length > 0) {
    writeFlag(filesDir + CORE_DEFAULT_FILE, on);
  }
}
