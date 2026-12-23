#!/usr/bin/env node
// Host-side command bridge for dsh-cua-harmonyos / dsh-ohos updater on HarmonyOS emulators.
// Run on the Mac:  node tools/cua-host-bridge.mjs
// Then forward inside the emulator:  hdc -t 127.0.0.1:16555 rport tcp:8790 tcp:8790
// Env: CUA_HDC_TARGET (default 127.0.0.1:16555), CUA_BRIDGE_PORT (default 8790), HDC (hdc path).
import http from 'node:http';
import { execFile } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { Readable, Transform } from 'node:stream';
import { pipeline } from 'node:stream/promises';

const PORT = Number(process.env.CUA_BRIDGE_PORT || 8790);
const TARGET = process.env.CUA_HDC_TARGET || '127.0.0.1:16555';
const HDC = process.env.HDC || '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc';
const MAX = 12 * 1024 * 1024;
const UPDATE_DIR = path.join(os.tmpdir(), 'dsh-ohos-updates');

let activeJob = {
  active: false,
  step: '',
  detail: '',
  downloaded: 0,
  total: 0,
  speed: 0,
  percent: 0,
  done: false,
  ok: false
};

function setJob(patch) {
  activeJob = { ...activeJob, ...patch };
}

function percentOf(done, total) {
  if (total <= 0) return 0;
  return Math.min(100, Math.max(0, Math.floor(done * 100 / total)));
}

function run(cmd) {
  return new Promise((resolve) => {
    execFile(HDC, ['-t', TARGET, 'shell', cmd], { timeout: 45000, maxBuffer: MAX, encoding: 'utf8' }, (err, stdout, stderr) => {
      if (err) resolve({ ok: false, code: typeof err.code === 'number' ? err.code : 1, out: stdout || '', error: String(err.message || stderr || err) });
      else resolve({ ok: true, code: 0, out: stdout || '', stderr: stderr || '' });
    });
  });
}

function installHapOnDevice(file) {
  return new Promise((resolve) => {
    execFile(HDC, ['-t', TARGET, 'install', '-r', file], { timeout: 300000, maxBuffer: 4 * 1024 * 1024, encoding: 'utf8' }, (err, stdout, stderr) => {
      if (err) {
        resolve({ ok: false, code: typeof err.code === 'number' ? err.code : 1, out: stdout || '', err: stderr || String(err.message || err) });
      } else {
        resolve({ ok: true, code: 0, out: stdout || '', err: stderr || '' });
      }
    });
  });
}

/** Download a HAP from the URL chosen inside the app, verify its SHA-256 when provided, then install. */
async function downloadAndInstall(url, expectedSha, hooks = {}) {
  fs.mkdirSync(UPDATE_DIR, { recursive: true });
  const file = path.join(UPDATE_DIR, `update-${Date.now()}-${process.pid}.hap`);
  let size = 0;
  let total = hooks.totalHint > 0 ? hooks.totalHint : 0;
  let lastBytes = 0;
  let lastTime = Date.now();
  try {
    const response = await fetch(url, { redirect: 'follow' });
    if (!response.ok || !response.body) throw new Error(`download HTTP ${response.status}`);
    const headerTotal = Number(response.headers.get('content-length') || 0);
    if (headerTotal > 0) total = headerTotal;
    setJob({ step: '正在下载更新包', detail: '正在接收安装包数据', downloaded: 0, total, speed: 0, percent: 0 });
    const hash = crypto.createHash('sha256');
    const meter = new Transform({
      transform(chunk, _enc, cb) {
        size += chunk.length;
        hash.update(chunk);
        const now = Date.now();
        if (now - lastTime >= 250) {
          const speed = Math.max(0, Math.round((size - lastBytes) * 1000 / (now - lastTime)));
          lastBytes = size;
          lastTime = now;
          setJob({
            step: '正在下载更新包',
            detail: '正在接收安装包数据',
            downloaded: size,
            total,
            speed,
            percent: percentOf(size, total)
          });
        }
        cb(null, chunk);
      }
    });
    await pipeline(Readable.fromWeb(response.body), meter, fs.createWriteStream(file));
    const sha256 = hash.digest('hex');
    setJob({ step: '下载完成，正在校验', detail: '校验安装包 SHA-256', downloaded: size, total: total || size, speed: 0, percent: 100 });
    if (expectedSha && sha256.toLowerCase() !== expectedSha.toLowerCase()) {
      throw new Error(`sha256 mismatch: expected ${expectedSha}, got ${sha256}`);
    }
    setJob({ step: '正在安装更新包', detail: 'hdc install -r（设备会退出当前应用）', downloaded: size, total: total || size, speed: 0, percent: 100 });
    const result = await installHapOnDevice(file);
    return { ...result, sha256, size, fileRemoved: true };
  } finally {
    try { fs.rmSync(file, { force: true }); } catch (e) {}
  }
}

http.createServer(async (req, res) => {
  const u = new URL(req.url, 'http://127.0.0.1');
  if (u.pathname === '/ping') { res.writeHead(200, { 'content-type': 'text/plain' }); res.end('pong'); return; }
  if (u.pathname === '/run') {
    const cmd = u.searchParams.get('cmd') || '';
    if (!cmd) { res.writeHead(400); res.end('missing cmd'); return; }
    const r = await run(cmd);
    res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
    res.end(JSON.stringify(r));
    return;
  }
  if (u.pathname === '/install-progress') {
    res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
    res.end(JSON.stringify(activeJob));
    return;
  }
  if (u.pathname === '/install-hap') {
    const url = u.searchParams.get('url') || '';
    if (!/^https?:\/\//i.test(url)) { res.writeHead(400); res.end('missing or invalid url'); return; }
    const sizeHint = Number(u.searchParams.get('size') || 0) || 0;
    setJob({
      active: true,
      step: '准备下载更新包',
      detail: '正在启动宿主下载…',
      downloaded: 0,
      total: sizeHint,
      speed: 0,
      percent: 0,
      done: false,
      ok: false
    });
    try {
      const r = await downloadAndInstall(url, u.searchParams.get('sha256') || '', { totalHint: sizeHint });
      setJob({
        active: false,
        step: r.ok ? '安装完成' : '安装失败',
        detail: r.ok ? '更新已安装，请重新打开应用' : 'hdc install 返回错误',
        speed: 0,
        percent: r.ok ? 100 : activeJob.percent,
        done: true,
        ok: Boolean(r.ok)
      });
      console.log(`[cua-host-bridge] install-hap ok=${r.ok} size=${r.size} sha256=${r.sha256}`);
      res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify(r));
    } catch (e) {
      setJob({
        active: false,
        step: '安装失败',
        detail: String(e && e.message || e),
        speed: 0,
        done: true,
        ok: false
      });
      console.error('[cua-host-bridge] install-hap failed:', e && e.message);
      res.writeHead(500, { 'content-type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify({ ok: false, error: String(e && e.message || e) }));
    }
    return;
  }
  res.writeHead(404); res.end('not found');
}).listen(PORT, '127.0.0.1', () => {
  console.log(`[cua-host-bridge] http://127.0.0.1:${PORT} target=${TARGET} hdc=${HDC}`);
});
