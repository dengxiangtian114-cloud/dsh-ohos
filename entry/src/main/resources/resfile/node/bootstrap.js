// dsh-ohos bootstrap：解包 dsh 负载，用 worker_thread 托管 dsh 核心，并提供可反复 stop/start 的控制口。
// 主线程 = 监督者（控制口 127.0.0.1:DSH_CTL_PORT，默认 3999）
// worker   = 真正跑 dsh web 的线程（被 terminate 后端口自动释放，可再次拉起）
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const crypto = require('node:crypto');
const http = require('node:http');
const { pathToFileURL } = require('node:url');
const { Worker, isMainThread, threadId } = require('node:worker_threads');

const HOME = process.env.HOME || process.env.DSH_HOME || '/data/storage/el2/base/files';
const RESFILE = process.env.NODE_BRIDGE_READONLY_ROOT || process.env.DSH_RESFILE || '';
const ROOT = process.env.DSH_ROOT || path.join(HOME, 'payload', 'dsh');
const STAMP = path.join(HOME, 'payload', 'dsh.stamp');
const ARCHIVE = path.join(RESFILE, 'dsh', 'dsh-payload.tar.gz');
const PORT = process.env.DSH_PORT || '3081';
const CTL_PORT = Number(process.env.DSH_CTL_PORT || '3999');
const ENTRY = path.join(ROOT, 'lib', 'bin.js');

function log(...a) { console.log('[dsh-ohos]', ...a); }

// 启动阶段进度：主线程写到 HOME，App 侧在白屏期间轮询显示；写失败不影响核心启动。
const PROGRESS_FILE = path.join(HOME, '.core-progress.json');
function progress(step, detail) {
  try {
    fs.writeFileSync(PROGRESS_FILE, JSON.stringify({ step: step, detail: detail || '', ts: Date.now() }));
  } catch (e) {}
  log('progress', step, detail || '');
}

// ---------------------------------------------------------------- worker 侧

async function runCore() {
  progress('加载 DSH 核心模块', '加载 lib/bin.js，准备启动 Web 服务');
  log('core worker thread', threadId, 'up', process.version, 'cwd=', process.cwd());
  process.env.DSH_OHOS_PTC_WORKER = '1';
  process.argv = [process.execPath, ENTRY, '--profile', 'web', '--port', PORT, '--host', '127.0.0.1', '--no-open'];
  log('starting', process.argv.slice(1).join(' '));
  const mod = await import(pathToFileURL(ENTRY).href);
  log('module loaded, runCli=', typeof mod.runCli);
  if (typeof mod.runCli === 'function') {
    progress('初始化 DSH 插件与服务', '等待 DSH 插件树与服务就绪');
    await mod.runCli();
    log('runCli settled');
    progress('DSH 核心已就绪', '正在加载工作台界面');
  } else {
    log('runCli missing');
    progress('DSH 核心启动失败', '核心入口不可用');
  }
}

// ---------------------------------------------------------------- 监督者侧

function extractTar(buf, dest, onCount) {
  let off = 0;
  let longName = null;
  let paxPath = null;
  let count = 0;
  while (off + 512 <= buf.length) {
    const block = buf.subarray(off, off + 512);
    if (block.every((b) => b === 0)) { off += 512; continue; }
    const str = (s, e) => {
      const raw = block.subarray(s, e);
      const z = raw.indexOf(0);
      return raw.subarray(0, z === -1 ? raw.length : z).toString('utf8');
    };
    const name = str(0, 100);
    const sizeOctal = str(124, 136).trim();
    const size = sizeOctal ? parseInt(sizeOctal, 8) : 0;
    const modeOctal = str(100, 108).trim();
    const fileMode = modeOctal ? (parseInt(modeOctal, 8) & 0o777) : 0o644;
    const type = String.fromCharCode(block[156] || 48);
    const prefix = str(345, 500);
    const dataStart = off + 512;
    const data = buf.subarray(dataStart, dataStart + size);
    off = dataStart + Math.ceil(size / 512) * 512;

    if (type === 'x' || type === 'g') {
      const txt = data.toString('utf8');
      const m = /(?:^|\n)\d+ path=([^\n]*)\n/.exec(txt);
      if (m) paxPath = m[1];
      continue;
    }
    if (type === 'L') { longName = data.toString('utf8').replace(/\0+$/, ''); continue; }

    let full = paxPath || longName || (prefix ? prefix + '/' + name : name);
    paxPath = null;
    longName = null;
    full = full.replace(/^\.\//, '').replace(/\/$/, '');
    if (!full) continue;
    const target = path.join(dest, full);
    if (type === '5') { fs.mkdirSync(target, { recursive: true }); continue; }
    if (type === '2') {
      try { fs.mkdirSync(path.dirname(target), { recursive: true }); fs.symlinkSync(data.toString('utf8'), target); } catch (e) {}
      continue;
    }
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, data);
    // 保留 tar 里的权限位（.node/.so 必须带 +x，否则 OHOS 的 dlopen 直接失败）
    try { fs.chmodSync(target, fileMode | 0o600); } catch (e) {}
    count++;
    if (count % 2000 === 0) {
      log('extracted', count);
      if (typeof onCount === 'function') {
        try { onCount(count); } catch (e) {}
      }
    }
  }
  return count;
}


// CUA 平台补丁：dsh-cua 的 systemPermissions 判别联合只接受 darwin/windows。
// 鸿蒙 provider 返回 platform:'harmonyos' 的权限状态，这里补一个分支（幂等）。
function patchCuaPlatform() {
  const f = path.join(ROOT, 'node_modules', '@deepseek-ai', 'dsh-cua', 'lib', 'index.js');
  try {
    if (!fs.existsSync(f)) return;
    let src = fs.readFileSync(f, 'utf8');
    if (src.indexOf('OHOS_CUA_HARMONYOS') !== -1) return;
    const anchor = '\tplatform: z.literal("windows"),\n\tsessionLocked: z.boolean().nullable(),\n\tcaptureAvailable: z.boolean(),\n\televated: z.boolean(),\n\thelper: permissionProcess\n})]);';
    if (src.indexOf(anchor) === -1) { log('cua platform patch: anchor not found'); return; }
    const repl = '\tplatform: z.literal("windows"),\n\tsessionLocked: z.boolean().nullable(),\n\tcaptureAvailable: z.boolean(),\n\televated: z.boolean(),\n\thelper: permissionProcess\n}), z.object({\n\t/* OHOS_CUA_HARMONYOS: permissionStatus branch for the dsh-cua-harmonyos provider */\n\tplatform: z.literal("harmonyos"),\n\tsessionLocked: z.boolean().nullable(),\n\tcaptureAvailable: z.boolean(),\n\taccessibility: z.boolean(),\n\tscreenRecording: z.boolean(),\n\thelper: permissionProcess\n})]);';
    src = src.replace(anchor, () => repl);
    fs.writeFileSync(f, src);
    log('cua platform patch applied');
  } catch (e) {
    log('cua platform patch failed', e && e.message);
  }
}

// 插件安装适配：App 沙箱不能 spawn pnpm/git。把 dsh-plugin-manager 的 execa
// 改用随包的纯 JS 实现（view/config/add/remove/install，本地目录/tarball/registry）。
function patchPluginManagerOhos() {
  const pmDir = path.join(ROOT, 'node_modules', '@deepseek-ai', 'dsh-plugin-manager');
  const shimSrc = path.join(RESFILE, 'node', 'execa-ohos.js');
  const shimDst = path.join(pmDir, 'lib', 'execa-ohos.js');
  try {
    if (!fs.existsSync(pmDir)) return;
    if (!fs.existsSync(shimSrc)) { log('plugin manager patch: shim source missing', shimSrc); return; }
    const shim = fs.readFileSync(shimSrc, 'utf8');
    let oldShim = '';
    try { oldShim = fs.readFileSync(shimDst, 'utf8'); } catch (e) {}
    if (oldShim !== shim) { fs.writeFileSync(shimDst, shim); log('plugin manager shim installed'); }
    const indexFile = path.join(pmDir, 'lib', 'index.js');
    let src = fs.readFileSync(indexFile, 'utf8');
    if (src.indexOf('OHOS_EXECA_SHIM') !== -1) return;
    const needle = 'import { execa } from "execa";';
    if (src.indexOf(needle) === -1) { log('plugin manager patch: anchor not found'); return; }
    src = src.replace(needle, 'import { execa } from "./execa-ohos.js"; /* OHOS_EXECA_SHIM */');
    fs.writeFileSync(indexFile, src);
    log('plugin manager patch applied');
  } catch (e) {
    log('plugin manager patch failed', e && e.message);
  }
}

// 会话标题回退：打开模型/插件已不存在的历史会话时，Host 会 dispose 该会话并通知
// 客户端移除 summary，会话顶部随后退回显示原始 sessionId。这里在前端缓存列表标题，
// summary 被移除后仍用缓存标题绘制顶部面包屑（幂等）。
function patchClientTitleFallback() {
  try {
    const ctrl = path.join(ROOT, 'node_modules', '@deepseek-ai', 'dsh-api-session-controller', 'lib', 'client.js');
    if (fs.existsSync(ctrl)) {
      let src = fs.readFileSync(ctrl, 'utf8');
      if (src.indexOf('OHOS_TITLE_CACHE_CTRL') === -1) {
        const anchor = 'this.list.set({ids,byId,phase,projectionsBySession})';
        if (src.indexOf(anchor) === -1) {
          log('client title cache patch: controller anchor not found');
        } else {
          const inject = anchor +
            ';const __ohosTitleCache=globalThis.__dshOhosSessionTitles||(globalThis.__dshOhosSessionTitles=new Map);' +
            'for(const __ohosId of ids){const __ohosRow=byId[__ohosId];' +
            'if(__ohosRow&&typeof __ohosRow.displayTitle==="string"&&__ohosRow.displayTitle!=="")' +
            '__ohosTitleCache.set(__ohosId,__ohosRow.displayTitle)}' +
            '/* OHOS_TITLE_CACHE_CTRL */';
          src = src.replace(anchor, () => inject);
          fs.writeFileSync(ctrl, src);
          log('client title cache patch applied');
        }
      }
    }
    const conv = path.join(ROOT, 'node_modules', '@deepseek-ai', 'dsh-client-ui-conversation', 'lib', 'client.js');
    if (fs.existsSync(conv)) {
      let src = fs.readFileSync(conv, 'utf8');
      if (src.indexOf('OHOS_TITLE_CACHE_CONV') === -1) {
        const anchor = 'cursor=summary.parentId}return chain}';
        if (src.indexOf(anchor) === -1) {
          log('client title fallback patch: conversation anchor not found');
        } else {
          const repl = 'cursor=summary.parentId}if(chain.length===0){' +
            'const __ohosTitles=globalThis.__dshOhosSessionTitles;' +
            'if(__ohosTitles){const __ohosTitle=__ohosTitles.get(id);' +
            'if(typeof __ohosTitle==="string"&&__ohosTitle!=="")' +
            'return[{id,displayTitle:__ohosTitle,subagent:false}]}}' +
            'return chain}/* OHOS_TITLE_CACHE_CONV */';
          src = src.replace(anchor, () => repl);
          fs.writeFileSync(conv, src);
          log('client title fallback patch applied');
        }
      }
    }
  } catch (e) {
    log('client title patch failed', e && e.message);
  }
}

// 设备适配补丁：node-addon-system 的 flock 只认 linux/darwin，openharmony 直接抛错。
// dsh 用它串行化会话文件写入；单进程场景用无操作锁足够。
function patchPayloadForOhos() {
  const f = path.join(ROOT, 'node_modules', '@deepseek-ai', 'node-addon-system', 'lib', 'flock.js');
  try {
    if (!fs.existsSync(f)) return;
    let src = fs.readFileSync(f, 'utf8');
    if (src.indexOf('OHOS_FLOCK_STUB') !== -1) return;
    const needle = "    if (platform !== 'linux' && platform !== 'darwin') {";
    if (src.indexOf(needle) === -1) { log('flock patch: anchor not found'); return; }
    src = src.replace(needle, "    if (platform === 'openharmony') { /* OHOS_FLOCK_STUB */\n        return { tryLock: (_fd, cb) => cb(0) };\n    }\n" + needle);
    fs.writeFileSync(f, src);
    log('flock patch applied');
  } catch (e) {
    log('flock patch failed', e && e.message);
  }
}

// ArkWeb（HarmonyOS WebView）对 dsh-resource://file/... 这类非特殊 scheme 的 URL
// 解析时 hostname 为空（标准浏览器是 "file"），导致 ResourceRegistry.protocolOf()
// 返回 undefined：file/plan 等 resource provider 虽然已注册，但所有记录都停留在
// status:"none"，预览页显示「文件资源服务不可用」。这里在原始地址上做 host 兜底。
function patchResourceAddress() {
  const f = path.join(ROOT, 'node_modules', '@deepseek-ai', 'dsh-client-resources', 'lib', 'client.js');
  try {
    if (!fs.existsSync(f)) return;
    let src = fs.readFileSync(f, 'utf8');
    if (src.indexOf('OHOS_URL_HOST_FALLBACK') !== -1) return;
    const needle = 'if(parsed.protocol!==`${`dsh-resource`}:`)return void 0;return parsed.hostname===``?void 0:parsed.hostname.toLowerCase()';
    if (src.indexOf(needle) === -1) { log('resource protocol patch: anchor not found'); return; }
    const repl = 'if(parsed.protocol!==`${`dsh-resource`}:`)return void 0;if(parsed.hostname!==``)return parsed.hostname.toLowerCase();/* OHOS_URL_HOST_FALLBACK: ArkWeb reports an empty host for non-special schemes */var m=/^dsh-resource:\\/\\/([^/?#]+)/i.exec(address);return m&&m[1]?m[1].toLowerCase():void 0';
    src = src.replace(needle, () => repl);
    fs.writeFileSync(f, src);
    log('resource protocol patch applied');
  } catch (e) {
    log('resource protocol patch failed', e && e.message);
  }
}


// OpenHarmony 沙箱禁止 link()（EACCES），dsh 用硬链接做"原子发布会话文件"。
// 换成 copyFile + 预检 EEXIST，语义等价（单用户单进程）。
function patchSessionLink() {
  const f = path.join(ROOT, 'node_modules', '@deepseek-ai', 'dsh-session-persistence-jsonl', 'lib', 'index.js');
  try {
    if (!fs.existsSync(f)) return;
    let src = fs.readFileSync(f, 'utf8');
    if (src.indexOf('OHOS_LINK_SHIM') !== -1) return;
    const imp = 'import { link, lstat, mkdir, mkdtemp, open, readFile, readdir, realpath, rename, rm, stat, truncate } from "node:fs/promises";';
    const impRe = /^import \{ ([^}]*\blink\b[^}]*) \} from "node:fs\/promises";$/m;
    const m = impRe.exec(src);
    if (src.indexOf(imp) === -1 && !m) { log('link patch: import anchor not found'); return; }
    const names = (m ? m[1] : '').split(',').map((s) => s.trim()).filter((n) => n && n !== 'link');
    if (m) for (const extra of ['copyFile', 'lstat']) if (names.indexOf(extra) === -1) names.push(extra);
    const lines = [
      'import { ' + (m ? names.sort().join(', ') : 'copyFile, lstat, mkdir, mkdtemp, open, readFile, readdir, realpath, rm, stat, truncate') + ' } from "node:fs/promises";',
      '/* OHOS_LINK_SHIM */',
      'const link = async (from, to) => {',
      '  let exists = false;',
      '  try { await lstat(to); exists = true; } catch (e) { if (e && e.code !== "ENOENT") throw e; }',
      '  if (exists) { const err = new Error("EEXIST: file already exists, link"); err.code = "EEXIST"; err.errno = -17; err.syscall = "link"; throw err; }',
      '  await copyFile(from, to);',
      '};',
    ];
    src = src.replace(m ? m[0] : imp, () => lines.join('\n'));
    fs.writeFileSync(f, src);
    log('link patch applied');
  } catch (e) {
    log('link patch failed', e && e.message);
  }
}

// 附件存储（图片）同样两处 OHOS 不兼容：
// 1) 用 link() 发布 immutable 文件 → 同会话一样换成 copyFile + EEXIST 预检；
// 2) ensureDurableHome() 从沙箱目录逐级 fsync 到 '/'，open('/data/storage/el2') 被拒 EACCES → 跳过目录 fsync。
function patchAttachmentOhos() {
  const f = path.join(ROOT, 'node_modules', '@deepseek-ai', 'dsh-attachment-local', 'lib', 'index.js');
  try {
    if (!fs.existsSync(f)) return;
    let src = fs.readFileSync(f, 'utf8');
    let changed = false;
    if (src.indexOf('OHOS_LINK_SHIM') === -1) {
      const imp = 'import { chmod, link, mkdir, open, readFile, rename, rm, unlink, writeFile } from "node:fs/promises";';
      if (src.indexOf(imp) !== -1) {
        const lines = [
          'import { chmod, copyFile, lstat, mkdir, open, readFile, rename, rm, unlink, writeFile } from "node:fs/promises";',
          '/* OHOS_LINK_SHIM */',
          'const link = async (from, to) => {',
          '  let exists = false;',
          '  try { await lstat(to); exists = true; } catch (e) { if (e && e.code !== "ENOENT") throw e; }',
          '  if (exists) { const err = new Error("EEXIST: file already exists, link"); err.code = "EEXIST"; err.errno = -17; err.syscall = "link"; throw err; }',
          '  await copyFile(from, to);',
          '};',
        ];
        src = src.replace(imp, lines.join('\n'));
        changed = true;
      } else {
        log('attachment link patch: import anchor not found');
      }
    }
    if (src.indexOf('OHOS_DIRSYNC_SHIM') === -1) {
      const guard = '\tif (process.platform === "win32") return;\n\t/* v8 ignore start -- Windows cannot exercise directory fsync; POSIX behavior tests enforce this peer. */';
      if (src.indexOf(guard) !== -1) {
        src = src.replace(guard, '\t/* OHOS_DIRSYNC_SHIM */\n\tif (process.platform === "win32" || process.platform === "openharmony") return;\n\t/* v8 ignore start -- Windows cannot exercise directory fsync; POSIX behavior tests enforce this peer. */');
        changed = true;
      } else {
        log('attachment dirsync patch: anchor not found');
      }
    }
    if (changed) {
      fs.writeFileSync(f, src);
      log('attachment patch applied');
    }
  } catch (e) {
    log('attachment patch failed', e && e.message);
  }
}

function patchPtcRuntimeOhos() {
  const base = path.join(ROOT, 'node_modules', '@deepseek-ai', 'dsh-ptc-runtime-node', 'lib');
  const idxPath = path.join(base, 'index.js');
  const procPath = path.join(base, 'process.js');
  try {
    if (!fs.existsSync(idxPath) || !fs.existsSync(procPath)) return;
    let idx = fs.readFileSync(idxPath, 'utf8');
    let proc = fs.readFileSync(procPath, 'utf8');
    if (idx.indexOf('OHOS_PTC_WORKER_PATCH') === -1) {
      const imp = 'import { createBirpc } from "birpc";\n';
      if (idx.indexOf(imp) === -1) { log('ptc runtime patch: index import anchor not found'); return; }
      const parentHelper = `import { Worker as __OhosPtcWorker } from "node:worker_threads";
import { EventEmitter as __OhosPtcEventEmitter } from "node:events";
// OHOS_PTC_WORKER_PATCH: OpenHarmony app sandboxes cannot spawn /system/bin/appspawn.
// Run the PTC private Node worker in a worker_threads thread so the default agent
// mode (run_code and its tool bindings) works without native child processes.
class __OhosPtcControl extends __OhosPtcEventEmitter {
	constructor(worker) {
		super();
		this.worker = worker;
		this.writableLength = 0;
		this.closed = false;
		worker.on("message", (msg) => {
			if (!msg || msg.__ohosPtc !== 1 || this.closed) return;
			if (msg.kind === "data") this.emit("data", Buffer.from(msg.data));
			else if (msg.kind === "close") {
				this.closed = true;
				this.emit("end");
				this.emit("close");
			}
		});
		worker.once("exit", () => {
			if (!this.closed) {
				this.closed = true;
				this.emit("end");
				this.emit("close");
			}
		});
	}
	write(chunk) {
		if (this.closed) return false;
		const data = typeof chunk === "string" ? Buffer.from(chunk) : Buffer.from(chunk);
		this.worker.postMessage({ __ohosPtc: 1, kind: "data", data });
		return true;
	}
	destroy() {
		if (this.closed) return;
		this.closed = true;
		try { this.worker.postMessage({ __ohosPtc: 1, kind: "close" }); } catch (e) {}
		this.emit("close");
	}
}
function __ohosCreatePtcWorkerHandle(cwd, config) {
	const worker = new __OhosPtcWorker(new URL("./process.js", import.meta.url), {
		workerData: { cwd, maxMessageBytes: config.maxMessageBytes },
		stdout: true,
		stderr: true,
		resourceLimits: { maxOldGenerationSizeMb: config.maxOldGenerationSizeMb }
	});
	const control = new __OhosPtcControl(worker);
	let exited = false;
	const done = new Promise((resolve, reject) => {
		worker.once("error", (error) => { reject(error); });
		worker.once("exit", (code, signal) => {
			exited = true;
			resolve({ exitCode: code, signal: signal || null });
		});
	});
	return {
		control,
		stdout: worker.stdout,
		stderr: worker.stderr,
		done,
		waitForExit: () => done.then(() => undefined, () => undefined),
		terminate() {
			if (exited) return;
			try { control.destroy(); } catch (e) {}
			worker.terminate().catch(() => {});
		}
	};
}
`;
      idx = idx.replace(imp, imp + parentHelper);
      const startMarker = '\tasync start(cwd) {\n';
      const start = idx.indexOf(startMarker);
      const assignMarker = '\t\tthis.handle = handle;\n';
      const assignEnd = start >= 0 ? idx.indexOf(assignMarker, start + startMarker.length) : -1;
      if (start === -1 || assignEnd === -1) { log('ptc runtime patch: start anchors not found'); return; }
      const bodyStart = start + startMarker.length;
      let inner = idx.slice(bodyStart, assignEnd);
      const spawnNeedle = '\t\tconst handle = this.ctx.subprocess.spawn(';
      if (inner.indexOf(spawnNeedle) === -1) { log('ptc runtime patch: spawn anchor not found'); return; }
      inner = inner.replace(spawnNeedle, '\t\t\thandle = this.ctx.subprocess.spawn(');
      const newStart = '\tasync start(cwd) {\n\t\tlet handle;\n\t\tif (process.env.DSH_OHOS_PTC_WORKER === "1") {\n\t\t\thandle = __ohosCreatePtcWorkerHandle(cwd, this.config);\n\t\t} else {\n' + inner + '\t\t}\n\t\tthis.handle = handle;\n';
      idx = idx.slice(0, start) + newStart + idx.slice(assignEnd + assignMarker.length);
      fs.writeFileSync(idxPath, idx);
      log('ptc runtime parent patch applied');
    }
    if (proc.indexOf('OHOS_PTC_WORKER_PATCH') === -1) {
      const imp = 'import { registerHooks, syncBuiltinESMExports } from "node:module";\n';
      const bottom = 'runNodeMain(openInheritedControlChannel(), Number(process.argv[2]), process);\n//#endregion\nexport {};\n';
      if (proc.indexOf(imp) === -1 || proc.indexOf(bottom) === -1) { log('ptc runtime patch: process anchors not found'); return; }
      proc = proc.replace(imp, 'import { parentPort as __ohosParentPort, workerData as __ohosWorkerData } from "node:worker_threads";\nimport { EventEmitter as __ohosEventEmitter } from "node:events";\n// OHOS_PTC_WORKER_PATCH\n' + imp);
      const workerHelper = `function __ohosOpenWorkerControl() {
	const stream = new __ohosEventEmitter();
	stream.writableLength = 0;
	let closed = false;
	stream.write = (chunk) => {
		if (closed) return false;
		const data = typeof chunk === "string" ? Buffer$1.from(chunk) : Buffer$1.from(chunk);
		__ohosParentPort.postMessage({ __ohosPtc: 1, kind: "data", data });
		return true;
	};
	stream.destroy = () => {
		if (closed) return;
		closed = true;
		try { __ohosParentPort.postMessage({ __ohosPtc: 1, kind: "close" }); } catch (e) {}
		stream.emit("close");
	};
	__ohosParentPort.on("message", (msg) => {
		if (!msg || msg.__ohosPtc !== 1 || closed) return;
		if (msg.kind === "data") stream.emit("data", Buffer$1.from(msg.data));
		else if (msg.kind === "close") {
			closed = true;
			stream.emit("end");
			stream.emit("close");
		}
	});
	return stream;
}
if (__ohosParentPort) {
	process.env.DSH_OHOS_PTC_WORKER = "1";
	const __ohosCwd = { value: __ohosWorkerData?.cwd || process.cwd() };
	process.chdir = (dir) => { __ohosCwd.value = resolve(__ohosCwd.value, String(dir)); };
	process.cwd = () => __ohosCwd.value;
	try {
		await runNodeMain(__ohosOpenWorkerControl(), Number(__ohosWorkerData?.maxMessageBytes ?? process.argv[2]), process);
	} catch (error) {
		console.error(error);
	} finally {
		try { __ohosParentPort.close(); } catch (e) {}
	}
} else {
	runNodeMain(openInheritedControlChannel(), Number(process.argv[2]), process);
}
//#endregion
export {};
`;
      proc = proc.replace(bottom, workerHelper);
      fs.writeFileSync(procPath, proc);
      log('ptc runtime worker patch applied');
    }
  } catch (e) {
    log('ptc runtime patch failed', e && e.message);
  }
}

function ensurePayload() {
  // 负载包大小变化时重新解包（与 dsh-user 的 .synced 机制同思路），方便随 HAP 升级负载。
  let mark = '';
  try { mark = 'v2-' + String(fs.statSync(ARCHIVE).size); } catch (e) { log('archive missing', ARCHIVE); return; }
  let prev = '';
  try { prev = fs.readFileSync(STAMP, 'utf8').trim().split(/\s+/)[0]; } catch (e) {}
  if (fs.existsSync(ENTRY) && prev === mark) {
    progress('解包内置 DSH 负载', '负载已是最新，跳过解包');
    return;
  }
  progress('解包内置 DSH 负载', '首次启动或版本更新后需要解包');
  log('extracting payload from', ARCHIVE, 'mark=', mark, 'prev=', prev);
  const t0 = Date.now();
  const gz = fs.readFileSync(ARCHIVE);
  log('archive bytes', gz.length);
  const raw = zlib.gunzipSync(gz, { finishFlush: zlib.constants.Z_SYNC_FLUSH });
  log('tar bytes', raw.length);
  fs.mkdirSync(ROOT, { recursive: true });
  const n = extractTar(raw, ROOT, (count) => {
    progress('解包内置 DSH 负载', '正在写入内置负载（已写入 ' + count + ' 个文件）');
  });
  fs.writeFileSync(STAMP, `${mark} ${Date.now()} ${n}\n`);
  progress('解包内置 DSH 负载', '内置 DSH 负载解包完成');
  log('extracted files', n, 'in', Date.now() - t0, 'ms');
}

const USER_TAR = path.join(RESFILE, 'dsh-user.tar.gz');
const USER_DIR = path.join(HOME, '.dsh');
const USER_STAMP = path.join(USER_DIR, '.synced');

// 首启时把「技能 / 预设 / AGENTS.md」解到家目录。后续随 HAP 升级时，
// 种子会覆盖随包技能/插件源码，但必须保留用户自己的 DSH 凭据、已安装插件和
// profile 配置：否则升级一次就会把 API key 和插件市场的安装记录清掉。
function mergeUserPackage(seedPkgRaw, userPkgRaw) {
  let seedPkg = {};
  let userPkg = {};
  try { seedPkg = JSON.parse(seedPkgRaw); } catch (e) { seedPkg = {}; }
  try { userPkg = JSON.parse(userPkgRaw); } catch (e) { userPkg = {}; }
  const merged = Object.assign({}, seedPkg, userPkg);
  merged.dsh = Object.assign({}, seedPkg.dsh || {}, userPkg.dsh || {});
  merged.dsh.profile = Object.assign({}, (seedPkg.dsh && seedPkg.dsh.profile) || {}, (userPkg.dsh && userPkg.dsh.profile) || {});
  const seedBundles = Array.isArray(seedPkg.dsh && seedPkg.dsh.profile && seedPkg.dsh.profile.bundles) ? seedPkg.dsh.profile.bundles : [];
  const userBundles = Array.isArray(userPkg.dsh && userPkg.dsh.profile && userPkg.dsh.profile.bundles) ? userPkg.dsh.profile.bundles : [];
  const bundles = [];
  for (const name of seedBundles.concat(userBundles)) {
    if (typeof name !== 'string' || !name || bundles.indexOf(name) === -1) {
      if (typeof name === 'string' && name && REMOVED_PLUGINS.indexOf(name) === -1) bundles.push(name);
    }
  }
  merged.dsh.profile.bundles = bundles;
  const seedDeps = (seedPkg && typeof seedPkg.dependencies === 'object' && seedPkg.dependencies) || {};
  const userDeps = (userPkg && typeof userPkg.dependencies === 'object' && userPkg.dependencies) || {};
  const deps = Object.assign({}, seedDeps, userDeps);
  for (const removed of REMOVED_PLUGINS) delete deps[removed];
  if (Object.keys(deps).length > 0) merged.dependencies = deps;
  return merged;
}

function ensureUserFiles() {
  if (!fs.existsSync(USER_TAR)) { log('user tar missing', USER_TAR); return false; }
  const compressed = fs.readFileSync(USER_TAR);
  const digest = crypto.createHash('sha256').update(compressed).digest('hex').slice(0, 16);
  const mark = `v2-${compressed.length}-${digest}`;
  let prev = '';
  try { prev = fs.readFileSync(USER_STAMP, 'utf8').trim(); } catch (e) {}
  // credentials-local 要求 .credentials.yaml 仅属主可读写；无论种子是否更新都校正一次
  try { fs.chmodSync(path.join(USER_DIR, '.credentials.yaml'), 0o600); } catch (e) {}
  if (prev === mark) {
    progress('同步用户配置与内置插件', '用户配置已是最新，跳过同步');
    return false;
  }
  progress('同步用户配置与内置插件', '正在写入种子文件');
  log('syncing user files from', USER_TAR, 'mark=', mark, 'prev=', prev);
  const credFile = path.join(USER_DIR, '.credentials.yaml');
  const profileDir = path.join(USER_DIR, 'profiles', 'web');
  const pkgFile = path.join(profileDir, 'package.json');
  const cordisPatchFile = path.join(profileDir, 'cordis.patch.yml');
  const hadCred = fs.existsSync(credFile);
  const oldCred = hadCred ? fs.readFileSync(credFile) : null;
  const hadPkg = fs.existsSync(pkgFile);
  const oldPkg = hadPkg ? fs.readFileSync(pkgFile, 'utf8') : null;
  const hadCordisPatch = fs.existsSync(cordisPatchFile);
  const oldCordisPatch = hadCordisPatch ? fs.readFileSync(cordisPatchFile, 'utf8') : null;
  const raw = zlib.gunzipSync(compressed, { finishFlush: zlib.constants.Z_SYNC_FLUSH });
  fs.mkdirSync(USER_DIR, { recursive: true });
  const n = extractTar(raw, USER_DIR, (count) => {
    progress('同步用户配置与内置插件', '正在写入用户文件（已写入 ' + count + ' 个文件）');
  });
  if (hadCred) {
    // 保留 DSH 在 App 内配置的 API key 等凭据；首次安装才用种子的空文件。
    fs.writeFileSync(credFile, oldCred);
    log('user credentials preserved');
  }
  if (hadPkg) {
    try {
      const seedPkgRaw = fs.readFileSync(pkgFile, 'utf8');
      const merged = mergeUserPackage(seedPkgRaw, oldPkg);
      fs.writeFileSync(pkgFile, JSON.stringify(merged, null, 2));
      log('user package merged bundles=', merged.dsh.profile.bundles.length, 'deps=', Object.keys(merged.dependencies || {}).length);
    } catch (e) {
      try { fs.writeFileSync(pkgFile, oldPkg); } catch (e2) {}
      log('user package merge failed; kept old package.json:', e && e.message);
    }
  }
  if (hadCordisPatch) {
    // 用户可能改过 profile 补丁（或插件管理写入）；升级时保留现有文件。
    fs.writeFileSync(cordisPatchFile, oldCordisPatch);
    log('user cordis.patch.yml preserved');
  }
  try { fs.chmodSync(credFile, 0o600); } catch (e) {}
  fs.writeFileSync(USER_STAMP, mark);
  log('user files synced', n);
  return true;
}

const PLUGIN_PKGS = ['dsh-pip-status', '@agents-anywhere/dsh-bridge-next', 'dsh-cua-harmonyos'];
// 用户可按需安装 opencode-go 等模型插件；不再在启动时清理 dsh-opencode-go。
// DSH 0.4.0 移除了 workflow / Ralph 相关的包（官方 workflow-ralph-removal 升级指南）：
// 旧 profile 残留这些 bundle 会导致 0.4.0 找不到包或预设挂载失败，升级时清理。
const REMOVED_PLUGINS = [
  '@deepseek-ai/dsh-workflow-ptc',
  '@deepseek-ai/dsh-tool-workflow',
  '@deepseek-ai/dsh-client-ui-workflow-run',
  '@deepseek-ai/dsh-tool-ralph',
  '@deepseek-ai/dsh-experimental-ralph-bundle',
  '@deepseek-ai/dsh-workflow-worker-thread',
];
// 旧预设插件列表里按 name 匹配的已移除包/子插件（id 在不同版本里叫 workflow-ptc 或 model-workflow-ptc）。
const REMOVED_PRESET_PLUGIN_NAMES = [
  '@deepseek-ai/dsh-workflow-ptc',
  '@deepseek-ai/dsh-tool-workflow',
  '@deepseek-ai/dsh-client-ui-workflow-run',
  '@deepseek-ai/dsh-tool-ralph',
  '@deepseek-ai/dsh-workflow-worker-thread',
  '@deepseek-ai/dsh-experimental-ralph-bundle',
];
// 顶层补丁里只按 id 覆盖已移除宿主/预设行的条目（没有 name 字段）。
const REMOVED_PRESET_OVERRIDE_IDS = [
  'workflow-ptc',
  'model-workflow-ptc',
  'tool-workflow',
  'tool-ralph',
  'workflow-worker-thread',
];

// 把随包携带的本机插件装进 profile 的 node_modules，并把它们加进 bundles 列表（幂等）
// 旧版 dsh-ohos 的用户 cordis.patch.yml 里保存过 DSH 0.2.x 的模型配置。
// DSH 0.3.0 移除了 dsh-opencode-go，并把 llm-deepseek 的 imageMaxBytes 改名为
// imageTargetBytes；保留的旧配置会让默认模型和 DeepSeek API key provider 启动失败，
// 表现为所有会话 agentAvailable=false、无法新建对话。这里做最小、幂等的迁移，
// 只改已知失效字段，其余用户配置和凭据原样保留。
// DSH 0.3.0 的 standard/ptc 预设移除了 dsh-tool-office 和 dsh-tool-executor-ptc：
// office 工具改由 office skill + tool-document 提供，PTC 改用 tool-registry-ptc，
// standard 新增 tool-cordis。旧版在 cordis.patch.yml 里保存了整份预设，
// 启动时会报 tool-office never started 导致无法创建会话。这里做等价迁移。
// DSH 0.4.0 的 workflow-ralph-removal 迁移：旧 cordis.patch.yml 里保存的预设插件列表
// 还引用已移除的 workflow / Ralph 包（不同历史版本的行 id 不一样，如 workflow-ptc /
// model-workflow-ptc），0.4.0 挂载预设时会把它们报成 never started，新建会话直接失败。
// 这里按包名删掉整条插件行，去掉仅服务于它们的 workflowEngine 隔离/注入以及
// toolOrder 里的 workflow/ralph 项；其余用户预设与配置保持原样。行式处理保证幂等。
function yamlIndent(line) {
  const m = /^[ \t]*/.exec(line);
  return m ? m[0].length : 0;
}

function yamlScalarValue(raw) {
  const s = String(raw == null ? '' : raw).trim();
  if (!s) return '';
  if (s[0] === "'" || s[0] === '"') {
    const quote = s[0];
    let outText = '';
    for (let i = 1; i < s.length; i++) {
      const ch = s[i];
      if (quote === '"' && ch === '\\' && i + 1 < s.length) { outText += s[i + 1]; i++; continue; }
      if (ch === quote) {
        if (quote === "'" && s[i + 1] === "'") { outText += "'"; i++; continue; }
        return outText;
      }
      outText += ch;
    }
    return outText;
  }
  const hash = s.search(/\s+#/);
  return (hash >= 0 ? s.slice(0, hash) : s).trim();
}

function filterYamlFlowList(line, key, banned) {
  const re = new RegExp('^(\\s*' + key + ':\\s*)\\[([^\\]]*)\\](\\s*(?:#.*)?)$');
  const m = re.exec(line);
  if (!m) return { line, changed: false };
  const items = m[2].trim() ? m[2].split(',').map((x) => x.trim()).filter(Boolean) : [];
  const kept = items.filter((item) => banned.indexOf(yamlScalarValue(item)) === -1);
  if (kept.length === items.length) return { line, changed: false };
  return { line: m[1] + '[' + kept.join(', ') + ']' + m[3], changed: true };
}

function filterYamlFlowMap(line, key, banned) {
  const re = new RegExp('^(\\s*' + key + ':\\s*)\\{([^}]*)\\}(\\s*(?:#.*)?)$');
  const m = re.exec(line);
  if (!m) return { line, changed: false };
  const items = m[2].trim() ? m[2].split(',').map((x) => x.trim()).filter(Boolean) : [];
  const kept = items.filter((item) => {
    const colon = item.indexOf(':');
    const k = yamlScalarValue(colon >= 0 ? item.slice(0, colon) : item);
    return banned.indexOf(k) === -1;
  });
  if (kept.length === items.length) return { line, changed: false };
  return { line: m[1] + '{' + kept.join(', ') + '}' + m[3], changed: true };
}

function previousYamlKey(lines, indent) {
  for (let k = lines.length - 1; k >= 0; k--) {
    const l = lines[k];
    if (!l.trim() || /^\s*#/.test(l)) continue;
    const ind = yamlIndent(l);
    if (ind < indent) {
      const m = /^\s*(?:-\s+)?['"]?([A-Za-z0-9_.-]+)['"]?\s*:/.exec(l);
      return m ? m[1] : '';
    }
    if (ind === indent && !/^\s*-\s/.test(l)) {
      const m = /^\s*['"]?([A-Za-z0-9_.-]+)['"]?\s*:/.exec(l);
      return m ? m[1] : '';
    }
  }
  return '';
}

// 删除变为空壳的 isolate/inject/toolOrder 键（只剩 workflowEngine 或 workflow/ralph 时）。
function pruneEmptyRemovedKeys(lines) {
  const out = [];
  let changed = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const m = /^(\s*)(isolate|inject|toolOrder)\s*:\s*(?:#.*)?$/.exec(line);
    if (m) {
      const keyIndent = m[1].length;
      let hasChild = false;
      let j = i + 1;
      while (j < lines.length) {
        if (!lines[j].trim() || /^\s*#/.test(lines[j])) { j++; continue; }
        const ind = yamlIndent(lines[j]);
        if (ind > keyIndent || (ind === keyIndent && /^\s*-\s/.test(lines[j]))) hasChild = true;
        break;
      }
      if (!hasChild) {
        log('migrate removed empty', m[2], 'key');
        changed++;
        continue;
      }
    }
    out.push(line);
  }
  return { text: out.join('\n'), changed };
}

function stripRemovedLegacyPresetRows(text) {
  const lines = text.split(/\r?\n/);
  const out = [];
  let changed = 0;
  let i = 0;
  while (i < lines.length) {
    const line = lines[i];
    const seq = /^(\s*)-(?:\s+(.*))?$/.exec(line);
    if (seq) {
      const indent = seq[1].length;
      const rest = seq[2] || '';
      const propIndent = rest ? line.length - rest.length : indent + 2;
      let j = i + 1;
      while (j < lines.length) {
        const l = lines[j];
        if (!l.trim() || /^\s*#/.test(l)) { j++; continue; }
        if (yamlIndent(l) <= indent) break;
        j++;
      }
      let id = '';
      let name = '';
      const first = /^([A-Za-z0-9_.-]+)\s*:\s*(.*)$/.exec(rest);
      if (first) {
        if (first[1] === 'id') id = yamlScalarValue(first[2]);
        else if (first[1] === 'name') name = yamlScalarValue(first[2]);
      }
      for (let k = i + 1; k < j; k++) {
        const l = lines[k];
        if (!l.trim() || /^\s*#/.test(l)) continue;
        if (yamlIndent(l) !== propIndent) continue;
        const kv = /^([A-Za-z0-9_.-]+)\s*:\s*(.*)$/.exec(l.slice(propIndent));
        if (!kv) continue;
        if (kv[1] === 'id' && !id) id = yamlScalarValue(kv[2]);
        else if (kv[1] === 'name' && !name) name = yamlScalarValue(kv[2]);
      }
      const removeByName = name && REMOVED_PRESET_PLUGIN_NAMES.indexOf(name) !== -1;
      const removeOverride = indent === 0 && !name && REMOVED_PRESET_OVERRIDE_IDS.indexOf(id) !== -1;
      if (removeByName || removeOverride) {
        log('migrate removed legacy preset row', id || '(no id)', name || '(no name)', 'lines=', j - i);
        changed++;
        i = j;
        continue;
      }
    }
    let ln = line;
    let lineChanged = false;
    let res = filterYamlFlowList(ln, 'inject', ['workflowEngine']);
    if (res.changed) { ln = res.line; lineChanged = true; }
    res = filterYamlFlowMap(ln, 'isolate', ['workflowEngine']);
    if (res.changed) { ln = res.line; lineChanged = true; }
    res = filterYamlFlowList(ln, 'toolOrder', ['workflow', 'ralph']);
    if (res.changed) { ln = res.line; lineChanged = true; }
    if (/^\s*['"]?workflowEngine['"]?\s*:\s*(?:true|false)?\s*(?:#.*)?$/.test(ln)
      || /^\s*-\s+['"]?workflowEngine['"]?\s*(?::\s*(?:true|false)?\s*)?(?:#.*)?$/.test(ln)) {
      log('migrate removed workflowEngine config');
      changed++;
      i++;
      continue;
    }
    if (/^\s*-\s+['"]?(?:workflow|ralph)['"]?\s*(?:#.*)?$/.test(ln)
      && previousYamlKey(out, yamlIndent(ln)) === 'toolOrder') {
      log('migrate removed toolOrder item', yamlScalarValue(ln.replace(/^\s*-\s+/, '')));
      changed++;
      i++;
      continue;
    }
    if (lineChanged) changed++;
    out.push(ln);
    i++;
  }
  const pruned = pruneEmptyRemovedKeys(out);
  return { text: pruned.text, changed: changed + pruned.changed };
}

function migrateLegacyPresetOverrides(text) {
  const lines = text.split(/\r?\n/);
  const out = [];
  let block = '';
  let hasToolCordis = false;
  let changed = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const head = /^-\s+id:\s*['"]?([A-Za-z0-9_.-]+)['"]?\s*(?:#.*)?$/.exec(line);
    if (head) {
      block = head[1];
      hasToolCordis = false;
    }
    let m;
    if ((m = /^(\s*)- id:\s*tool-office\s*$/.exec(line))) {
      out.push(m[1] + '- id: tool-document');
      changed++;
      log('migrate preset tool-office -> tool-document');
      continue;
    }
    if ((m = /^(\s*)name:\s*['"]?@deepseek-ai\/dsh-tool-office['"]?\s*$/.exec(line))) {
      out.push(m[1] + "name: '@deepseek-ai/dsh-tool-document'");
      changed++;
      continue;
    }
    if ((m = /^(\s*)- id:\s*tool-executor-ptc\s*$/.exec(line))) {
      out.push(m[1] + '- id: tool-registry-ptc');
      changed++;
      log('migrate preset tool-executor-ptc -> tool-registry-ptc');
      continue;
    }
    if ((m = /^(\s*)name:\s*['"]?@deepseek-ai\/dsh-tool-executor-ptc['"]?\s*$/.exec(line))) {
      out.push(m[1] + "name: '@deepseek-ai/dsh-tool-registry-ptc'");
      changed++;
      continue;
    }
    if (/^\s*- id:\s*tool-cordis\s*$/.test(line)) hasToolCordis = true;
    if (block === 'preset-standard' && /^\s*- id:\s*present\s*$/.test(line) && !hasToolCordis) {
      const indent = /^(\s*)/.exec(line)[1];
      out.push(indent + '- id: tool-cordis');
      out.push(indent + "  name: '@deepseek-ai/dsh-tool-cordis'");
      out.push(line);
      hasToolCordis = true;
      changed++;
      log('migrate preset added tool-cordis');
      continue;
    }
    out.push(line);
  }
  const stripped = stripRemovedLegacyPresetRows(out.join('\n'));
  return { text: stripped.text, changed: changed + stripped.changed };
}

function migrateLegacyProfileConfig() {
  const patchFile = path.join(USER_DIR, 'profiles', 'web', 'cordis.patch.yml');
  let text = '';
  try { text = fs.readFileSync(patchFile, 'utf8'); } catch (e) { return; }
  const lines = text.split(/\r?\n/);
  const out = [];
  let block = '';
  let changed = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const head = /^-\s+id:\s*['"]?([A-Za-z0-9_.-]+)['"]?\s*(?:#.*)?$/.exec(line);
    if (head) block = head[1];
    if (block === 'llm-deepseek') {
      const oldImage = /^(\s+)imageMaxBytes\s*:\s*([^#\n]+?)\s*(#.*)?$/.exec(line);
      if (oldImage) {
        out.push(oldImage[1] + 'imageTargetBytes: ' + oldImage[2].trim() + (oldImage[3] ? ' ' + oldImage[3] : ''));
        log('migrate llm-deepseek imageMaxBytes -> imageTargetBytes');
        changed++;
        continue;
      }
    }
    if (block === 'agent-default-model') {
      if (/^(\s+provider\s*:\s*)['"]?dsh-opencode-go['"]?\s*(?:#.*)?$/.test(line)) {
        out.push(line.replace('dsh-opencode-go', 'deepseek-official'));
        log('migrate agent-default-model provider dsh-opencode-go -> deepseek-official');
        changed++;
        continue;
      }
      if (/^(\s+model\s*:\s*)['"]?deepseek-v4\.1-flash['"]?\s*(?:#.*)?$/.test(line)) {
        out.push(line.replace(/deepseek-v4\.1-flash/, 'deepseek-flash'));
        log('migrate agent-default-model model deepseek-v4.1-flash -> deepseek-flash');
        changed++;
        continue;
      }
    }
    out.push(line);
  }
  const presetMigrated = migrateLegacyPresetOverrides(out.join('\n'));
  if (presetMigrated.changed > 0) changed += presetMigrated.changed;
  if (changed > 0) {
    try {
      fs.writeFileSync(patchFile, presetMigrated.text);
      log('legacy profile config migrated fields=', changed);
    } catch (e) {
      log('legacy profile config migrate failed:', e && e.message);
    }
  }
}

function ensurePlugins() {
  const srcRoot = path.join(USER_DIR, 'plugins');
  if (!fs.existsSync(srcRoot)) { log('plugin source missing', srcRoot); return; }
  const nm = path.join(USER_DIR, 'profiles', 'web', 'node_modules');
  fs.mkdirSync(nm, { recursive: true });
  let copied = 0;
  // 插件的第三方依赖（pnpm 提升上去的那些）单独放在 profile-deps 下
  const depsRoot = path.join(USER_DIR, 'profile-deps');
  if (fs.existsSync(depsRoot)) {
    const entries = fs.readdirSync(depsRoot, { withFileTypes: true });
    for (const e of entries) {
      if (!e.isDirectory()) continue;
      const targets = e.name.startsWith('@')
        ? fs.readdirSync(path.join(depsRoot, e.name)).map((x) => e.name + '/' + x)
        : [e.name];
      for (const rel of targets) {
        const from = path.join(depsRoot, rel);
        const to = path.join(nm, rel);
        if (!fs.existsSync(from)) continue;
        if (fs.existsSync(path.join(to, 'package.json'))) continue;
        try {
          fs.mkdirSync(path.dirname(to), { recursive: true });
          fs.cpSync(from, to, { recursive: true, dereference: true });
          copied++;
        } catch (err) {
          log('dep copy failed', rel, err && err.message);
        }
      }
    }
  }
  for (const name of PLUGIN_PKGS) {
    const from = path.join(srcRoot, name);
    const to = path.join(nm, name);
    if (!fs.existsSync(from)) { log('plugin missing', name); continue; }
    // 随包插件纳入升级：种子更新后强制覆盖 profile 里的旧副本
    try {
      fs.mkdirSync(path.dirname(to), { recursive: true });
      fs.rmSync(to, { recursive: true, force: true });
      fs.cpSync(from, to, { recursive: true, dereference: true });
      copied++;
    } catch (e) {
      log('plugin copy failed', name, e && e.message);
    }
  }
  for (const name of REMOVED_PLUGINS) {
    for (const p of [path.join(nm, name), path.join(srcRoot, name)]) {
      try { if (fs.existsSync(p)) { fs.rmSync(p, { recursive: true, force: true }); log('removed plugin', p); } } catch (e) {}
    }
  }
  const pf = path.join(USER_DIR, 'profiles', 'web', 'package.json');
  let pkg = { name: 'dsh-profile-web', private: true };
  try { pkg = JSON.parse(fs.readFileSync(pf, 'utf8')); } catch (e) {}
  pkg.dsh = pkg.dsh || {};
  pkg.dsh.profile = pkg.dsh.profile || {};
  const bundles = (Array.isArray(pkg.dsh.profile.bundles) && pkg.dsh.profile.bundles.length
    ? pkg.dsh.profile.bundles.slice()
    : ['@deepseek-ai/dsh-base', '@deepseek-ai/dsh-web-app']).filter((n) => !REMOVED_PLUGINS.includes(n));
  let added = 0;
  for (const name of PLUGIN_PKGS) {
    if (bundles.indexOf(name) === -1) { bundles.push(name); added++; }
  }
  pkg.dsh.profile.bundles = bundles;
  try { fs.writeFileSync(pf, JSON.stringify(pkg, null, 2)); } catch (e) { log('package.json write failed', e && e.message); }
  log('plugins installed', copied, 'bundles added', added, 'total', bundles.length);
}

function main() {
  progress('启动内置 DSH 核心', '正在检查内置负载与配置');
  log('bootstrap start', process.version, 'HOME=', HOME, 'ROOT=', ROOT);
  try {
    ensurePayload();
  } catch (e) {
    log('extract failed', e && e.stack);
    throw e;
  }

  progress('应用鸿蒙平台补丁', '注入鸿蒙平台适配补丁');
  try {
    patchPayloadForOhos();
    patchCuaPlatform();
    patchPluginManagerOhos();
    patchClientTitleFallback();
    patchResourceAddress();
    patchSessionLink();
    patchAttachmentOhos();
    patchPtcRuntimeOhos();
  } catch (e) {
    log('patch step failed', e && e.message);
  }

  // 自检：确认 OHOS 上能 dlopen sharp 原生模块并完成一次最小编码。
  // 应用沙箱的 dlopen 只能加载包内 libs 目录，故原生库放在 HAP libs/arm64-v8a（设备侧 <bundle>/libs/arm64）。
  progress('检查图像模块', '检查 libsharp_ohos.so 与编码能力');
  try {
    const libDirs = [];
    try {
      const maps = fs.readFileSync('/proc/self/maps', 'utf8');
      for (const line of maps.split('\n')) {
        if (line.indexOf('libnode.so') === -1) continue;
        const m = line.match(/(\/[^\s]+\.so)/);
        if (m) {
          const d = path.dirname(m[1]);
          log('maps libnode dir', d);
          if (libDirs.indexOf(d) === -1) libDirs.push(d);
          break;
        }
      }
    } catch (e) { log('maps read failed', e && e.message); }
    for (const d of ['/data/storage/el1/bundle/entry/libs/arm64', '/data/storage/el1/bundle/libs/arm64']) {
      if (libDirs.indexOf(d) === -1) libDirs.push(d);
    }
    let sharpOk = false;
    for (const d of libDirs) {
      const nodePath = path.join(d, 'libsharp_ohos.so');
      let exists = false;
      try { exists = fs.existsSync(nodePath); } catch (e) {}
      log('sharp candidate', nodePath, 'exists=', exists);
      if (!exists) continue;
      process.env.DSH_SHARP_NODE = nodePath;
      try {
        const sharpMod = require(path.join(ROOT, 'node_modules', 'sharp'));
        log('sharp probe loaded', JSON.stringify(sharpMod.versions || {}));
        sharpMod({ create: { width: 8, height: 8, channels: 3, background: { r: 255, g: 0, b: 0 } } })
          .jpeg().toBuffer()
          .then((b) => log('sharp probe encode ok', b.length))
          .catch((e) => log('sharp probe encode failed', e && e.message));
        sharpOk = true;
        break;
      } catch (e) {
        log('sharp probe load failed', e && e.message);
        log('sharp probe stack', e && e.stack);
      }
    }
    if (!sharpOk) log('sharp probe: no candidate loaded');
  } catch (e) {
    log('sharp probe crashed', e && e.message);
  }

  try {
    ensureUserFiles();
  } catch (e) {
    log('user sync failed', e && e.message);
  }

  progress('迁移旧版插件配置', '保留用户凭据并清理旧配置');
  try {
    migrateLegacyProfileConfig();
  } catch (e) {
    log('legacy profile config migration failed', e && e.message);
  }

  progress('同步内置插件与配置', '同步 3 个随包插件');
  try {
    ensurePlugins();
  } catch (e) {
    log('plugin setup failed', e && e.message);
  }

  try {
    process.chdir(ROOT);
    log('cwd ->', process.cwd());
  } catch (e) {
    log('chdir failed', e && e.message);
  }

  let worker = null;
  let startedAt = 0;
  let stopping = false;
  let shuttingDown = false;
  let restarts = 0;

  function startCore() {
    if (worker) return false;
    shuttingDown = false;
    progress('启动 DSH 核心进程', '创建 Node Worker');
    worker = new Worker(__filename, { stdout: true, stderr: true, env: process.env });
    worker.stdout.pipe(process.stdout);
    worker.stderr.pipe(process.stderr);
    worker.on('exit', (code) => {
      const wanted = stopping;
      log('core worker exit', code, 'stopping=', wanted);
      worker = null;
      stopping = false;
      if (!wanted && !shuttingDown) {
        restarts++;
        log('unexpected core exit -> restart #' + restarts + ' in 2s');
        progress('DSH 核心异常退出', '2 秒后自动重启 DSH 核心');
        setTimeout(() => { if (!worker && !shuttingDown) startCore(); }, 2000);
      }
    });
    worker.on('error', (e) => log('core worker error', e && e.message));
    startedAt = Date.now();
    return true;
  }

  async function stopCore() {
    shuttingDown = true;
    if (!worker) { shuttingDown = false; return false; }
    stopping = true;
    const w = worker;
    try { await w.terminate(); } catch (e) {}
    worker = null;
    return true;
  }

  // 能力探针：OHOS 上 child_process 是否可执行系统 shell（决定 dsh 的 shell 工具能否直接用）
  (async () => {
    try {
      const cp = require('node:child_process');
      const r = cp.spawnSync('/system/bin/sh', ['-c', 'id'], { timeout: 5000, encoding: 'utf8' });
      log('spawn probe: status=', r.status, 'err=', r.error && r.error.message, 'out=', (r.stdout || '').trim().slice(0, 80));
    } catch (e) {
      log('spawn probe threw', e && e.message);
    }
  })();

  const srv = http.createServer((req, res) => {
    const url = req.url || '/';
    const send = (obj) => {
      const body = JSON.stringify(obj);
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(body);
    };
    if (url.indexOf('/__core/status') === 0) {
      send({ running: !!worker, startedAt, pid: process.pid });
      return;
    }
    if (url.indexOf('/__core/start') === 0) {
      progress('重新启动 DSH 核心', '通过控制接口重启 Node Worker');
      const ok = startCore();
      send({ running: !!worker, started: ok });
      return;
    }
    if (url.indexOf('/__core/stop') === 0) {
      progress('DSH 核心已关闭', '');
      stopCore().then((ok) => send({ running: false, stopped: ok }));
      return;
    }
    send({ ok: false, hint: 'use /__core/status|start|stop' });
  });

  // 自调试通道探针：证明 dsh 运行时（node）能打通 App 内置的 8787 设备 shell 端点
  let probeTries = 0;
  const probeSelfDebug = () => {
    probeTries++;
    const req = http.get({ host: '127.0.0.1', port: 8787, path: '/info', timeout: 3000 }, (res) => {
      let b = '';
      res.on('data', (d) => { b += d; });
      res.on('end', () => log('selfdebug probe ok:', b.trim()));
    });
    req.on('error', (e) => {
      if (probeTries < 10) setTimeout(probeSelfDebug, 1500);
      else log('selfdebug probe failed:', e && e.message);
    });
    req.on('timeout', () => req.destroy());
  };
  setTimeout(probeSelfDebug, 3000);

  srv.on('error', (e) => log('ctl server error', e && e.message));
  srv.listen(CTL_PORT, '127.0.0.1', () => log('control listening on', CTL_PORT));
  startCore();
}

if (isMainThread) {
  main();
} else {
  runCore().catch((e) => {
    console.error('[dsh-ohos] core failed', e && e.stack);
    process.exit(1);
  });
}
