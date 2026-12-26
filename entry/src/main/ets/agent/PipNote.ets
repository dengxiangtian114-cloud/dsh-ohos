/**
 * PipNote.ets — 后台画中画浮窗的全局状态：由 agent 状态推导的提示文字 + 图标/小点 + 浮窗开关。
 *
 * 数据源：设备内 dsh 插件 dsh-pip-status 通过
 *   GET 127.0.0.1:8787/agentstate?running=0|1&pending=0|1&completed=N
 * 推送（也可手动 curl 同一个端点模拟/测试）：
 *   running   = 是否有任意 agent 正在运行（agent.status === 'running'）
 *   pending   = 是否有任意 agent 在等待回答问题或审批（approval/request、user-questions/request）
 *   completed = 累计“运行结束”次数（agent 从 running 回到 idle 记一次）
 *
 * 画面规则：
 *   最左四瓣菱形：running 时 1Hz 顺时针轮转点亮一块深灰；否则四瓣全浅灰。
 *   文字优先级：待审批 > 新完成 > 运行中 > 空闲
 *     pending →「DSH任务等待审批」
 *     done（completed 超过前台已查看基准）→「DSH新完成了任务」
 *     running →「DSH正在后台运行」
 *     否则 →「DSH处于空闲状态」
 *   末尾一个小点：pending 黄 > done 绿 > 浅灰。
 *   回前台（用户查看结果）时把已查看基准对齐到 completed，清掉“新完成”。
 * 开关（左侧栏「浮窗 开/关」）持久化在 ${filesDir}/.pip_enabled。
 */
import { fileIo as fs } from '@kit.CoreFileKit';

export interface PipView {
  /** 当前文字档位：core-stopped | core-starting | core-started | pending | done | running | idle */
  mode: string;
  text: string;
  /** 末尾小点颜色：yellow | green | gray */
  dot: string;
  /** 四瓣菱形是否旋转（有任意 agent 运行时） */
  spinning: boolean;
  enabled: boolean;
}

export type PipListener = (v: PipView) => void;

export type PipMode = 'core-stopped' | 'core-starting' | 'core-started' | 'pending' | 'done' | 'running' | 'idle';
export type PipDot = 'yellow' | 'green' | 'gray';
export type CoreState = 'starting' | 'running' | 'stopped';

export const PIP_TEXT_CORE_STOPPED: string = 'DSH核心已经关闭';
export const PIP_TEXT_CORE_STARTING: string = 'DSH核心正在启动';
export const PIP_TEXT_CORE_STARTED: string = 'DSH核心已经启动';
export const PIP_TEXT_PENDING: string = 'DSH任务等待审批';
export const PIP_TEXT_DONE: string = 'DSH新完成了任务';
export const PIP_TEXT_RUNNING: string = 'DSH正在后台运行';
export const PIP_TEXT_IDLE: string = 'DSH处于空闲状态';

let gCoreState: CoreState = 'stopped';
let gCoreUnseen: boolean = false;
let gRunning: boolean = false;
let gPending: boolean = false;
let gCompleted: number = 0;
let gDoneBase: number = 0;
let gForeground: boolean = false;
let gEnabled: boolean = true;
let gListener: PipListener | null = null;
let gLastKey: string = '';

export function isPipEnabled(): boolean {
  return gEnabled;
}

/** 当前是否显示“新完成”。completed 比回前台时的基准多即为未查看的新完成 */
export function isPipDone(): boolean {
  return gCompleted > gDoneBase;
}

export function isPipRunning(): boolean {
  return gRunning;
}

export function isPipPending(): boolean {
  return gPending;
}

export function getPipCompleted(): number {
  return gCompleted;
}

export function getPipMode(): PipMode {
  if (gCoreState === 'stopped') {
    return 'core-stopped';
  }
  if (gCoreState === 'starting') {
    return 'core-starting';
  }
  if (gCoreState === 'running' && gCoreUnseen) {
    return 'core-started';
  }
  if (gPending) {
    return 'pending';
  }
  if (gCompleted > gDoneBase) {
    return 'done';
  }
  if (gRunning) {
    return 'running';
  }
  return 'idle';
}

export function getPipView(): PipView {
  const mode: PipMode = getPipMode();
  let text: string = PIP_TEXT_IDLE;
  let dot: PipDot = 'gray';
  let spinning: boolean = gRunning;
  if (mode === 'core-stopped') {
    text = PIP_TEXT_CORE_STOPPED;
    spinning = false;
  } else if (mode === 'core-starting') {
    text = PIP_TEXT_CORE_STARTING;
    spinning = true;
  } else if (mode === 'core-started') {
    text = PIP_TEXT_CORE_STARTED;
    dot = 'green';
    spinning = false;
  } else if (mode === 'pending') {
    text = PIP_TEXT_PENDING;
    dot = 'yellow';
  } else if (mode === 'done') {
    text = PIP_TEXT_DONE;
    dot = 'green';
  } else if (mode === 'running') {
    text = PIP_TEXT_RUNNING;
  }
  const v: PipView = {
    mode: mode,
    text: text,
    dot: dot,
    spinning: spinning,
    enabled: gEnabled
  };
  return v;
}

function viewKey(v: PipView): string {
  return v.mode + '|' + v.dot + '|' + (v.spinning ? '1' : '0') + '|' + (v.enabled ? '1' : '0');
}

function fire(): void {
  const v: PipView = getPipView();
  const k: string = viewKey(v);
  if (k === gLastKey) {
    return;
  }
  gLastKey = k;
  if (gListener !== null) {
    gListener(v);
  }
}

/**
 * 插件推送/手动模拟：更新 agent 状态（传 null 表示该项保持不变）。
 * 前台时完成的都算已查看，基准同步到 completed。
 */
export function setAgentState(running: boolean | null, pending: boolean | null, completed: number | null): PipView {
  if (running !== null) {
    gRunning = running;
  }
  if (pending !== null) {
    gPending = pending;
  }
  if (completed !== null && Number.isFinite(completed) && completed >= 0) {
    gCompleted = Math.floor(completed);
  }
  if (gForeground) {
    gDoneBase = gCompleted;
  }
  fire();
  return getPipView();
}

/** DSH 核心生命周期（Shell 调用）：启动中/运行中/已关闭 */
export function setCoreState(state: CoreState): void {
  gCoreState = state;
  if (state === 'running') {
    gCoreUnseen = !gForeground;
  } else {
    gCoreUnseen = false;
  }
  fire();
}

/** 前后台切换：回前台表示用户查看过结果，清掉“新完成”与“核心已启动”未读 */
export function setPipForeground(fg: boolean): void {
  gForeground = fg;
  if (fg) {
    gDoneBase = gCompleted;
    if (gCoreState === 'running') {
      gCoreUnseen = false;
    }
  }
  fire();
}

/** 开关浮窗（左侧栏的「浮窗 开/关」调用；EntryAbility 监听后 setAutoStartEnabled / stopPiP） */
export function setPipEnabled(on: boolean): boolean {
  if (on !== gEnabled) {
    gEnabled = on;
    fire();
  }
  return gEnabled;
}

export function setPipListener(l: PipListener | null): void {
  gListener = l;
}

/** 启动时从 ${filesDir}/.pip_default 恢复浮窗启动默认（缺省回退旧版 .pip_enabled，再缺省为开） */
export function loadPipEnabled(filesDir: string): boolean {
  try {
    if (filesDir.length > 0) {
      let p: string = filesDir + '/.pip_default';
      if (!fs.accessSync(p)) {
        p = filesDir + '/.pip_enabled';
      }
      if (fs.accessSync(p)) {
        const s: string = fs.readTextSync(p).trim();
        gEnabled = s !== '0';
      }
    }
  } catch (e) {
    gEnabled = true;
  }
  return gEnabled;
}

/** 持久化浮窗开关（Shell 左侧栏切换时调用） */
export function savePipEnabled(filesDir: string, on: boolean): void {
  try {
    if (filesDir.length > 0) {
      const p: string = filesDir + '/.pip_enabled';
      const f: fs.File = fs.openSync(p, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
      fs.writeSync(f.fd, on ? '1' : '0');
      fs.closeSync(f);
    }
  } catch (e) {
    // 持久化失败不影响当前会话的开关状态
  }
}
