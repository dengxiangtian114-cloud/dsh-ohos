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
async function downloadAndInstall(url, expectedSha) {
  fs.mkdirSync(UPDATE_DIR, { recursive: true });
  const file = path.join(UPDATE_DIR, `update-${Date.now()}-${process.pid}.hap`);
  let size = 0;
  try {
    const response = await fetch(url, { redirect: 'follow' });
    if (!response.ok || !response.body) throw new Error(`download HTTP ${response.status}`);
    const hash = crypto.createHash('sha256');
    const meter = new Transform({
      transform(chunk, _enc, cb) {
        size += chunk.length;
        hash.update(chunk);
        cb(null, chunk);
      }
    });
    await pipeline(Readable.fromWeb(response.body), meter, fs.createWriteStream(file));
    const sha256 = hash.digest('hex');
    if (expectedSha && sha256.toLowerCase() !== expectedSha.toLowerCase()) {
      throw new Error(`sha256 mismatch: expected ${expectedSha}, got ${sha256}`);
    }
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
  if (u.pathname === '/install-hap') {
    const url = u.searchParams.get('url') || '';
    if (!/^https?:\/\//i.test(url)) { res.writeHead(400); res.end('missing or invalid url'); return; }
    try {
      const r = await downloadAndInstall(url, u.searchParams.get('sha256') || '');
      console.log(`[cua-host-bridge] install-hap ok=${r.ok} size=${r.size} sha256=${r.sha256}`);
      res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify(r));
    } catch (e) {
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
