// dsh-ohos: in-process replacement for the small pnpm surface used by
// @deepseek-ai/dsh-plugin-manager. The HarmonyOS app sandbox cannot spawn pnpm
// (or git), so this module implements the required commands with Node builtins:
//   pnpm view / pnpm config get registry / pnpm add / pnpm remove / pnpm install
// Supported install specs: local directory, local or remote .tgz, registry specs.
// This is intentionally a focused shim, not a complete pnpm: transitive npm
// dependencies and git specs are not resolved. Bundles that are self-contained
// (or whose runtime peers are already in the DSH payload) work.
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import os from 'node:os';
import zlib from 'node:zlib';
import { EventEmitter } from 'node:events';
import { PassThrough } from 'node:stream';
import semver from 'semver';

const DEFAULT_REGISTRY = 'https://registry.npmjs.org/';

function pnpmError(code, message, exitCode = 1) {
  const text = `${code} ${message}\n`;
  const err = new Error(message);
  err.exitCode = exitCode;
  err.failed = true;
  err.code = code;
  err.stderr = text;
  err.stdout = '';
  err.shortMessage = `${code} ${message}`;
  return err;
}

function flagValue(args, name) {
  const prefix = `--${name}=`;
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a.startsWith(prefix)) return a.slice(prefix.length);
    if (a === `--${name}` && i + 1 < args.length) return args[i + 1];
  }
  return undefined;
}

function readNpmrcRegistry(dir) {
  try {
    const text = fs.readFileSync(path.join(dir, '.npmrc'), 'utf8');
    const m = /^\s*registry\s*=\s*["']?(https?:\/\/[^\s"']+)/m.exec(text);
    if (m) return m[1];
  } catch {}
  return undefined;
}

function resolveRegistry(dir, args) {
  const fromFlag = flagValue(args, 'registry') || flagValue(args, 'config.registry');
  let url = fromFlag || readNpmrcRegistry(dir) || process.env.npm_config_registry || DEFAULT_REGISTRY;
  url = String(url).trim();
  if (!/^https?:\/\//i.test(url)) url = DEFAULT_REGISTRY;
  return url.endsWith('/') ? url : url + '/';
}

function splitSpec(raw) {
  let spec = String(raw || '').trim();
  if (!spec) throw pnpmError('ERR_PNPM_INVALID_SPEC', 'empty package spec');
  if (spec.startsWith('npm:')) spec = spec.slice(4);
  if (spec.startsWith('@')) {
    const slash = spec.indexOf('/');
    if (slash < 0) return { name: spec, range: '' };
    const at = spec.indexOf('@', slash + 1);
    if (at < 0) return { name: spec, range: '' };
    return { name: spec.slice(0, at), range: spec.slice(at + 1) };
  }
  const at = spec.indexOf('@');
  if (at > 0) return { name: spec.slice(0, at), range: spec.slice(at + 1) };
  return { name: spec, range: '' };
}

function encodePackageName(name) {
  return name.startsWith('@') ? '@' + encodeURIComponent(name.slice(1)) : encodeURIComponent(name);
}

async function fetchPackument(name, registry, signal) {
  const url = registry + encodePackageName(name);
  let res;
  try {
    res = await fetch(url, {
      headers: { accept: 'application/json', 'user-agent': 'dsh-ohos-pnpm-shim/0.1' },
      signal,
    });
  } catch (err) {
    if (err && (err.name === 'AbortError' || err.code === 'ABORT_ERR')) throw err;
    const cause = err && err.cause ? ` (${err.cause.code || err.cause.message})` : '';
    throw pnpmError('ERR_PNPM_META_FETCH_FAIL', `GET ${url}: ${err && err.message}${cause}`);
  }
  if (res.status === 404) throw pnpmError('ERR_PNPM_FETCH_404', `GET ${url}: Not Found`);
  if (!res.ok) throw pnpmError('ERR_PNPM_META_FETCH_FAIL', `GET ${url}: ${res.status} ${res.statusText}`);
  try {
    return await res.json();
  } catch (err) {
    throw pnpmError('ERR_PNPM_META_FETCH_FAIL', `GET ${url}: invalid JSON (${err && err.message})`);
  }
}

function selectVersion(pack, name, range) {
  const versions = pack && pack.versions && typeof pack.versions === 'object' ? pack.versions : {};
  const tags = pack && pack['dist-tags'] && typeof pack['dist-tags'] === 'object' ? pack['dist-tags'] : {};
  const wanted = String(range || '').trim();
  if (wanted === '' || wanted === '*' || wanted === 'latest') {
    if (tags.latest && versions[tags.latest]) return tags.latest;
  }
  if (Object.prototype.hasOwnProperty.call(tags, wanted) && versions[tags[wanted]]) return tags[wanted];
  if (Object.prototype.hasOwnProperty.call(versions, wanted)) return wanted;
  if (semver.validRange(wanted)) {
    const best = semver.maxSatisfying(Object.keys(versions), wanted, { includePrerelease: true });
    if (best) return best;
  }
  throw pnpmError('ERR_PNPM_NO_MATCHING_VERSION', `No matching version found for ${name}@${wanted || 'latest'}`);
}

async function pnpmView(args, cwd, signal) {
  let spec = null;
  const fields = [];
  for (let i = 1; i < args.length; i++) {
    const a = args[i];
    if (a.startsWith('-')) continue;
    if (spec === null) spec = a;
    else fields.push(a);
  }
  if (!spec) throw pnpmError('ERR_PNPM_INVALID_SPEC', 'pnpm view requires a package spec');
  const { name, range } = splitSpec(spec);
  const registry = resolveRegistry(cwd, args);
  const pack = await fetchPackument(name, registry, signal);
  const top = new Set(['versions', 'time', 'dist-tags', 'users', 'maintainers']);
  const needSelected = fields.some((f) => !top.has(f));
  let selected = null;
  let selectedVersion = null;
  if (needSelected) {
    selectedVersion = selectVersion(pack, name, range);
    selected = pack.versions[selectedVersion];
    if (!selected) throw pnpmError('ERR_PNPM_NO_MATCHING_VERSION', `No manifest for ${name}@${selectedVersion}`);
  }
  const out = {};
  for (const field of fields) {
    if (field === 'versions') out[field] = Object.keys(pack.versions || {});
    else if (field === 'time') out[field] = pack.time || {};
    else if (field === 'dist-tags') out[field] = pack['dist-tags'] || {};
    else if (field === 'users') out[field] = pack.users || {};
    else if (field === 'maintainers') out[field] = pack.maintainers || [];
    else if (selected && Object.prototype.hasOwnProperty.call(selected, field)) out[field] = selected[field];
  }
  return { exitCode: 0, stdout: JSON.stringify(out) + '\n', stderr: '' };
}

// Extract a gzipped npm tarball without spawning tar. Handles ustar/prefix,
// pax path headers and GNU long-name records. Symlinks and special entries are skipped.
function extractTarGz(buf, dest) {
  const tar = zlib.gunzipSync(buf);
  let off = 0;
  let longName = null;
  let paxPath = null;
  while (off + 512 <= tar.length) {
    const block = tar.subarray(off, off + 512);
    if (block.every((b) => b === 0)) { off += 512; continue; }
    const str = (s, e) => {
      const raw = block.subarray(s, e);
      const z = raw.indexOf(0);
      return raw.subarray(0, z === -1 ? raw.length : z).toString('utf8');
    };
    const name = str(0, 100);
    const sizeRaw = str(124, 136).trim();
    const size = sizeRaw ? parseInt(sizeRaw, 8) : 0;
    const modeRaw = str(100, 108).trim();
    const mode = modeRaw ? parseInt(modeRaw, 8) & 0o777 : 0o644;
    const type = String.fromCharCode(block[156] || 48);
    const prefix = str(345, 500);
    const dataStart = off + 512;
    const data = tar.subarray(dataStart, dataStart + size);
    off = dataStart + Math.ceil(size / 512) * 512;
    if (type === 'x' || type === 'g') {
      if (type === 'x') {
        const txt = data.toString('utf8');
        const m = /(?:^|\n)\d+ path=([^\n]*)\n/.exec(txt);
        if (m) paxPath = m[1];
      }
      continue;
    }
    if (type === 'L') { longName = data.toString('utf8').replace(/\0+$/, ''); continue; }
    let full = paxPath || longName || (prefix ? prefix + '/' + name : name);
    paxPath = null; longName = null;
    full = full.replace(/^\.\//, '').replace(/\/+$/, '');
    if (!full) continue;
    const target = path.resolve(dest, full);
    const rel = path.relative(dest, target);
    if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) continue;
    if (type === '5') { fs.mkdirSync(target, { recursive: true }); continue; }
    if (type !== '0' && type !== '\0' && type !== '') continue;
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, data);
    try { fs.chmodSync(target, mode | 0o600); } catch {}
  }
}

function findPackageRoot(dir) {
  const candidates = [dir, path.join(dir, 'package')];
  for (const c of candidates) {
    if (fs.existsSync(path.join(c, 'package.json'))) return c;
  }
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    if (!ent.isDirectory()) continue;
    const c = path.join(dir, ent.name);
    if (fs.existsSync(path.join(c, 'package.json'))) return c;
  }
  throw pnpmError('ERR_PNPM_INVALID_TARBALL', 'tarball contains no package.json');
}

function safeInstallDir(cwd, name) {
  if (typeof name !== 'string' || !/^(@[a-z0-9._~-]+\/)?[a-z0-9._~-]+$/i.test(name)) {
    throw pnpmError('ERR_PNPM_INVALID_NAME', `invalid package name: ${String(name)}`);
  }
  const dest = path.join(cwd, 'node_modules', ...name.split('/'));
  const nm = path.resolve(cwd, 'node_modules');
  const rel = path.relative(nm, path.resolve(dest));
  if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) throw pnpmError('ERR_PNPM_INVALID_NAME', `package escapes node_modules: ${name}`);
  return dest;
}

function statePath(cwd) { return path.join(cwd, '.plugin-manager', 'ohos-shim-installed.json'); }
function readState(cwd) {
  try { return JSON.parse(fs.readFileSync(statePath(cwd), 'utf8')) || {}; } catch { return {}; }
}
function writeState(cwd, state) {
  fs.mkdirSync(path.dirname(statePath(cwd)), { recursive: true, mode: 0o700 });
  fs.writeFileSync(statePath(cwd), JSON.stringify(state, null, 2) + '\n', { mode: 0o600 });
}

async function copyPackageTree(srcDir, cwd, name, manifest) {
  if (!manifest || typeof manifest.name !== 'string' || typeof manifest.version !== 'string') {
    throw pnpmError('ERR_PNPM_INVALID_PACKAGE', `package.json in ${srcDir} has no name/version`);
  }
  if (name && manifest.name !== name) throw pnpmError('ERR_PNPM_INVALID_PACKAGE', `installed name ${manifest.name} does not match ${name}`);
  const dest = safeInstallDir(cwd, manifest.name);
  await fsp.mkdir(path.dirname(dest), { recursive: true });
  await fsp.rm(dest, { recursive: true, force: true });
  await fsp.cp(srcDir, dest, { recursive: true, dereference: true });
  return dest;
}

async function installLocalDir(spec, cwd) {
  let raw = spec;
  if (/^(file|link|portal):/i.test(raw)) raw = raw.replace(/^(file|link|portal):/i, '');
  const abs = path.isAbsolute(raw) ? raw : path.resolve(cwd, raw);
  let mf;
  try { mf = JSON.parse(await fsp.readFile(path.join(abs, 'package.json'), 'utf8')); }
  catch (err) { throw pnpmError('ERR_PNPM_INVALID_PACKAGE', `cannot read ${abs}/package.json: ${err.message}`); }
  const dest = await copyPackageTree(abs, cwd, null, mf);
  return { name: mf.name, version: mf.version, spec: `file:${abs}`, dest, source: 'local' };
}

// dsh-ohos 的 npm shim 不解析完整依赖图；但 profile 里已经装好的依赖（例如
// dshmarket 需要的 undici/js-yaml）可以直接复用。仅在依赖确实缺失时报错。
function missingNpmDependencies(manifest, cwd, bundledDir) {
  const deps = manifest && manifest.dependencies && typeof manifest.dependencies === 'object'
    ? Object.keys(manifest.dependencies) : [];
  const missing = [];
  for (const dep of deps) {
    const profileDep = path.join(cwd, 'node_modules', ...dep.split('/'), 'package.json');
    const bundledDep = bundledDir
      ? path.join(bundledDir, 'node_modules', ...dep.split('/'), 'package.json')
      : '';
    if (!fs.existsSync(profileDep) && !(bundledDep && fs.existsSync(bundledDep))) missing.push(dep);
  }
  return missing;
}

async function installTarballBuf(buf, spec, cwd) {
  const tmp = await fsp.mkdtemp(path.join(os.tmpdir(), 'dsh-ohos-pkg-'));
  try {
    extractTarGz(buf, tmp);
    const root = findPackageRoot(tmp);
    const mf = JSON.parse(await fsp.readFile(path.join(root, 'package.json'), 'utf8'));
    const missingDeps = missingNpmDependencies(mf, cwd, root);
    if (missingDeps.length > 0) {
      // Do not pretend to resolve a full dependency graph.
      throw pnpmError('ERR_PNPM_UNSUPPORTED', `${mf.name}@${mf.version} needs npm dependencies not present in the profile: ${missingDeps.join(', ')}`);
    }
    const dest = await copyPackageTree(root, cwd, null, mf);
    return { name: mf.name, version: mf.version, spec, dest, source: 'tarball' };
  } finally {
    await fsp.rm(tmp, { recursive: true, force: true });
  }
}

async function installRegistrySpec(spec, cwd, registry, signal) {
  const { name, range } = splitSpec(spec);
  const pack = await fetchPackument(name, registry, signal);
  const version = selectVersion(pack, name, range);
  const manifest = pack.versions[version];
  if (!manifest || !manifest.dist || !manifest.dist.tarball) {
    throw pnpmError('ERR_PNPM_META_FETCH_FAIL', `registry has no tarball for ${name}@${version}`);
  }
  const tarballUrl = new URL(manifest.dist.tarball, registry).href;
  let res;
  try {
    res = await fetch(tarballUrl, { headers: { 'user-agent': 'dsh-ohos-pnpm-shim/0.1' }, signal });
  } catch (err) {
    if (err && (err.name === 'AbortError' || err.code === 'ABORT_ERR')) throw err;
    throw pnpmError('ERR_PNPM_TARBALL_FETCH', `GET ${tarballUrl}: ${err && err.message}`);
  }
  if (!res.ok) throw pnpmError('ERR_PNPM_TARBALL_FETCH', `GET ${tarballUrl}: ${res.status} ${res.statusText}`);
  const buf = Buffer.from(await res.arrayBuffer());
  const tmp = await fsp.mkdtemp(path.join(os.tmpdir(), 'dsh-ohos-pkg-'));
  try {
    extractTarGz(buf, tmp);
    const root = findPackageRoot(tmp);
    const mf = JSON.parse(await fsp.readFile(path.join(root, 'package.json'), 'utf8'));
    if (mf.name !== name || mf.version !== version) {
      throw pnpmError('ERR_PNPM_TARBALL_FETCH', `tarball contains ${mf.name}@${mf.version}, expected ${name}@${version}`);
    }
    const missingDeps = missingNpmDependencies(mf, cwd, root);
    if (missingDeps.length > 0) {
      throw pnpmError('ERR_PNPM_UNSUPPORTED', `${name}@${version} needs npm dependencies not present in the profile: ${missingDeps.join(', ')}`);
    }
    const dest = await copyPackageTree(root, cwd, name, mf);
    return { name, version, spec: range ? `${name}@${range}` : name, dest, source: 'registry' };
  } finally {
    await fsp.rm(tmp, { recursive: true, force: true });
  }
}

async function pnpmAdd(args, cwd, signal) {
  const specs = [];
  let saveExact = false;
  for (let i = 1; i < args.length; i++) {
    const a = args[i];
    if (a === '--save-exact') { saveExact = true; continue; }
    if (a.startsWith('-')) continue;
    specs.push(a);
  }
  if (specs.length === 0) return { exitCode: 0, stdout: '', stderr: '' };
  const registry = resolveRegistry(cwd, args);
  const state = readState(cwd);
  const installed = [];
  for (const spec of specs) {
    let result;
    if (/^(git\+|github:|gitlab:|bitbucket:|git@|.*\.git(?:#.*)?$)/i.test(spec)) {
      throw pnpmError('ERR_PNPM_UNSUPPORTED', `git spec ${spec} is not supported on dsh-ohos`);
    }
    const maybeLocal = path.resolve(cwd, spec.replace(/^(file|link|portal):/i, ''));
    const localPath = /^(file|link|portal):/i.test(spec) || path.isAbsolute(spec) || spec.startsWith('./') || spec.startsWith('../')
      || (fs.existsSync(maybeLocal) && fs.existsSync(path.join(maybeLocal, 'package.json')));
    if (localPath) {
      result = await installLocalDir(spec, cwd);
    } else if (/^https?:\/\//i.test(spec) && /\.(tgz|tar\.gz)(?:[?#].*)?$/i.test(spec)) {
      const res = await fetch(spec, { headers: { 'user-agent': 'dsh-ohos-pnpm-shim/0.1' }, signal });
      if (!res.ok) throw pnpmError('ERR_PNPM_TARBALL_FETCH', `GET ${spec}: ${res.status}`);
      result = await installTarballBuf(Buffer.from(await res.arrayBuffer()), spec, cwd);
    } else if (/\.(tgz|tar\.gz)$/i.test(spec)) {
      const file = path.isAbsolute(spec) ? spec : path.resolve(cwd, spec);
      result = await installTarballBuf(await fsp.readFile(file), spec, cwd);
    } else {
      result = await installRegistrySpec(spec, cwd, registry, signal);
    }
    const pkgFile = path.join(cwd, 'package.json');
    let profile = {};
    try { profile = JSON.parse(fs.readFileSync(pkgFile, 'utf8')); } catch {}
    profile.dependencies = profile.dependencies && typeof profile.dependencies === 'object' ? profile.dependencies : {};
    profile.dependencies[result.name] = result.source === 'registry'
      ? (saveExact ? result.version : `^${result.version}`)
      : result.spec;
    fs.writeFileSync(pkgFile, JSON.stringify(profile, null, 2) + '\n');
    state[result.name] = { version: result.version, spec: result.spec, source: result.source };
    installed.push(result);
  }
  writeState(cwd, state);
  return {
    exitCode: 0,
    stdout: installed.map((r) => `+ ${r.name}@${r.version}`).join('\n') + '\n',
    stderr: '',
  };
}

async function pnpmRemove(args, cwd) {
  const names = [];
  for (let i = 1; i < args.length; i++) {
    if (args[i].startsWith('-')) continue;
    names.push(args[i]);
  }
  const pkgFile = path.join(cwd, 'package.json');
  let profile = {};
  try { profile = JSON.parse(fs.readFileSync(pkgFile, 'utf8')); } catch {}
  if (profile.dependencies && typeof profile.dependencies === 'object') {
    for (const name of names) delete profile.dependencies[name];
  }
  for (const name of names) {
    const dest = safeInstallDir(cwd, name);
    await fsp.rm(dest, { recursive: true, force: true });
  }
  fs.writeFileSync(pkgFile, JSON.stringify(profile, null, 2) + '\n');
  const state = readState(cwd);
  for (const name of names) delete state[name];
  writeState(cwd, state);
  return { exitCode: 0, stdout: names.map((n) => `- ${n}`).join('\n') + '\n', stderr: '' };
}

async function pnpmInstall(args, cwd) {
  // Repair path after a rejected installation: remove packages this shim added
  // that are no longer direct dependencies. Existing profile-deps are untouched.
  let profile = {};
  try { profile = JSON.parse(fs.readFileSync(path.join(cwd, 'package.json'), 'utf8')); } catch {}
  const deps = profile.dependencies && typeof profile.dependencies === 'object' ? profile.dependencies : {};
  const state = readState(cwd);
  let changed = false;
  for (const name of Object.keys(state)) {
    if (!Object.prototype.hasOwnProperty.call(deps, name)) {
      try { await fsp.rm(safeInstallDir(cwd, name), { recursive: true, force: true }); } catch {}
      delete state[name];
      changed = true;
    }
  }
  if (changed) writeState(cwd, state);
  return { exitCode: 0, stdout: 'dsh-ohos pnpm shim: install/reconcile complete\n', stderr: '' };
}

function parsePnpmArgs(args) {
  // options.args (if any) are already prepended by the caller; pnpm's first
  // positional word is the command.
  const commandIndex = args.findIndex((a) => !String(a).startsWith('-'));
  if (commandIndex < 0) return { command: '', argv: [] };
  return { command: args[commandIndex], argv: [args[commandIndex], ...args.slice(commandIndex + 1)] };
}

async function runInternal(command, args, options, signal) {
  const cwd = typeof options.cwd === 'string' ? options.cwd : process.cwd();
  const base = path.basename(String(command).replace(/\\/g, '/'));
  if (base === 'node' || base === 'node.exe') {
    throw pnpmError('ERR_PNPM_UNSUPPORTED', `spawn of ${command} is not available in the dsh-ohos sandbox`);
  }
  if (base === 'git') {
    return { exitCode: 1, stdout: '', stderr: 'fatal: git is not available in the dsh-ohos sandbox\n', shortMessage: 'git is not available' };
  }
  if (base !== 'pnpm' && base !== 'pnpm.cjs' && base !== 'pnpm.js') {
    throw pnpmError('ERR_PNPM_UNSUPPORTED', `command ${command} is not available in the dsh-ohos sandbox`);
  }
  const { command: cmd, argv } = parsePnpmArgs(args);
  if (cmd === '--version' || cmd === '-v') {
    return { exitCode: 0, stdout: '9.0.0-ohos-shim\n', stderr: '' };
  }
  if (cmd === 'view' || cmd === 'info' || cmd === 'v') return await pnpmView(argv, cwd, signal);
  if (cmd === 'config') {
    if (argv[1] === 'get' && argv[2] === 'registry') {
      return { exitCode: 0, stdout: resolveRegistry(cwd, args) + '\n', stderr: '' };
    }
    return { exitCode: 1, stdout: '', stderr: 'ERR_PNPM_UNSUPPORTED pnpm config is not supported by the dsh-ohos shim\n' };
  }
  if (cmd === 'add' || cmd === 'i') return await pnpmAdd(argv, cwd, signal);
  if (cmd === 'install') {
    const hasSpec = argv.slice(1).some((a) => !String(a).startsWith('-'));
    return hasSpec ? await pnpmAdd(argv, cwd, signal) : await pnpmInstall(argv, cwd);
  }
  if (cmd === 'remove' || cmd === 'rm' || cmd === 'uninstall' || cmd === 'un') return await pnpmRemove(argv, cwd);
  if (cmd === '') return await pnpmInstall(argv, cwd);
  throw pnpmError('ERR_PNPM_UNSUPPORTED', `pnpm ${cmd} is not supported by the dsh-ohos shim`);
}

class OhosChild {
  constructor(command, args, options) {
    this.command = command;
    this.args = Array.isArray(args) ? args : [];
    this.options = options && typeof options === 'object' ? options : {};
    this.stdout = new PassThrough();
    this.stderr = new PassThrough();
    this.nodeChildProcess = new EventEmitter();
    // Deliberately no pid: the run is inside the DSH process. Without a pid
    // dsh-plugin-manager will not write a run.json whose owner cannot be killed.
    this.pid = undefined;
    this._controller = new AbortController();
    this._timedOut = false;
    this._canceled = false;
    this._done = false;
    this._timer = null;
    const external = this.options.cancelSignal;
    if (external) {
      if (external.aborted) { this._canceled = true; this._controller.abort(); }
      else external.addEventListener('abort', () => { this._canceled = true; this._controller.abort(); }, { once: true });
    }
    this.promise = new Promise((resolve, reject) => { this._resolve = resolve; this._reject = reject; });
    // Give dsh-plugin-manager a tick to attach stream/exit listeners and to
    // record its profile operation before a quick local install completes.
    setTimeout(() => this._start(), 10);
  }
  then(onFulfilled, onRejected) { return this.promise.then(onFulfilled, onRejected); }
  catch(onRejected) { return this.promise.catch(onRejected); }
  finally(onFinally) { return this.promise.finally(onFinally); }
  kill() {
    this._canceled = true;
    try { this._controller.abort(); } catch {}
  }
  _start() {
    if (this.options.timeout !== undefined && Number.isFinite(Number(this.options.timeout))) {
      this._timer = setTimeout(() => {
        this._timedOut = true;
        try { this._controller.abort(); } catch {}
      }, Number(this.options.timeout));
    }
    Promise.resolve()
      .then(() => runInternal(this.command, this.args, this.options, this._controller.signal))
      .then((result) => this._complete(result))
      .catch((err) => this._completeError(err));
  }
  _completeError(err) {
    if (this._timedOut) {
      return this._complete({ exitCode: undefined, failed: true, stdout: '', stderr: '', shortMessage: 'Timed out', timedOut: true });
    }
    if (this._canceled) {
      return this._complete({ exitCode: undefined, failed: true, stdout: '', stderr: '', shortMessage: 'Canceled', isCanceled: true });
    }
    if (err && (err.name === 'AbortError' || err.code === 'ABORT_ERR')) {
      return this._complete({ exitCode: undefined, failed: true, stdout: '', stderr: '', shortMessage: 'Canceled', isCanceled: true });
    }
    const code = err && err.code;
    const stderr = err && typeof err.stderr === 'string' && err.stderr
      ? err.stderr
      : `${code ? code + ' ' : ''}${err && err.message ? err.message : String(err)}\n`;
    return this._complete({
      exitCode: err && Number.isInteger(err.exitCode) ? err.exitCode : 1,
      failed: true,
      stdout: err && typeof err.stdout === 'string' ? err.stdout : '',
      stderr,
      shortMessage: err && err.shortMessage ? err.shortMessage : (err && err.message) || String(err),
      code: err && typeof err.code === 'string' ? err.code : undefined,
    });
  }
  _complete(result) {
    if (this._done) return;
    this._done = true;
    if (this._timer) clearTimeout(this._timer);
    const stdout = result.stdout === undefined || result.stdout === null ? '' : String(result.stdout);
    const stderr = result.stderr === undefined || result.stderr === null ? '' : String(result.stderr);
    const exitCode = result.exitCode === undefined
      ? (result.timedOut || result.isCanceled ? undefined : 1)
      : result.exitCode;
    const failed = result.failed !== undefined ? !!result.failed : exitCode !== 0;
    const finalResult = {
      ...result,
      exitCode,
      failed,
      stdout,
      stderr,
      shortMessage: result.shortMessage || (failed ? (stderr.trim().split('\n')[0] || 'pnpm failed') : ''),
      isCanceled: !!(result.isCanceled || this._canceled),
      timedOut: !!(result.timedOut || this._timedOut),
      signal: null,
    };
    try {
      if (stdout) this.stdout.write(stdout);
      this.stdout.end();
      if (stderr) this.stderr.write(stderr);
      this.stderr.end();
    } catch {}
    this.nodeChildProcess.emit('exit', exitCode, null);
    this.nodeChildProcess.emit('close', exitCode, null);
    if (failed && this.options.reject !== false) {
      const e = new Error(finalResult.shortMessage || 'pnpm failed');
      Object.assign(e, finalResult);
      this._reject(e);
    } else {
      this._resolve(finalResult);
    }
  }
}

export function execa(command, args, options) {
  return new OhosChild(command, args, options);
}
export default { execa };
