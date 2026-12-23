#!/usr/bin/env node
// Local GitHub-release-shaped fixture for testing dsh-ohos in-app updates.
// Usage:
//   node tools/update-fixture/server.mjs
// Env:
//   PORT=8800
//   HAP_PATH=/tmp/dsh-ohos-update-mock-0.2.1.hap
//   MOCK_VERSION=0.2.1
//   MANIFEST_PATH=/tmp/update-manifest.json (optional; enables delta update tests)
//   NOTES_FILE=release-notes.md   (optional; Markdown release body)
//   THROTTLE_BPS=16777216         (optional; throttle asset download, bytes/s)
// Then forward the device source port (reverse port forwarding, device -> Mac):
//   hd.sh rport 8800 8800
// In the app Settings pick “自定义源” and keep http://127.0.0.1:8800.
import http from 'node:http';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

const PORT = Number(process.env.PORT || 8800);
const VERSION = process.env.MOCK_VERSION || '0.2.1';
const HAP_PATH = process.env.HAP_PATH || '/tmp/dsh-ohos-update-mock-0.2.1.hap';
const MANIFEST_PATH = process.env.MANIFEST_PATH || '';
const TAG = process.env.MOCK_TAG || `v${VERSION}`;
const NOTES_FILE = process.env.NOTES_FILE || '';
const THROTTLE_BPS = Number(process.env.THROTTLE_BPS || 0);
const REPO = 'dengxiangtian114-cloud/dsh-ohos';
const API_PATHS = new Set([
  `/repos/${REPO}/releases/latest`,
  `/https://api.github.com/repos/${REPO}/releases/latest`
]);

if (!fs.existsSync(HAP_PATH)) {
  console.error(`[update-fixture] HAP not found: ${HAP_PATH}`);
  process.exit(1);
}
const stat = fs.statSync(HAP_PATH);
const assetName = path.basename(HAP_PATH);
const digest = 'sha256:' + crypto.createHash('sha256').update(fs.readFileSync(HAP_PATH)).digest('hex');

let manifestText = '';
let manifestName = '';
if (MANIFEST_PATH) {
  if (!fs.existsSync(MANIFEST_PATH)) {
    console.error(`[update-fixture] manifest not found: ${MANIFEST_PATH}`);
    process.exit(1);
  }
  manifestText = fs.readFileSync(MANIFEST_PATH, 'utf8');
  const m = JSON.parse(manifestText);
  if (m.version && String(m.version).replace(/^v/, '') !== VERSION.replace(/^v/, '')) {
    console.warn(`[update-fixture] warning: manifest version ${m.version} != MOCK_VERSION ${VERSION}`);
  }
  manifestName = path.basename(MANIFEST_PATH) || 'update-manifest.json';
}
const manifestBuf = Buffer.from(manifestText, 'utf8');
const manifestDigest = manifestText
  ? 'sha256:' + crypto.createHash('sha256').update(manifestBuf).digest('hex')
  : '';

fs.writeFileSync('/tmp/dsh-ohos-update-fixture.pid', String(process.pid));

const DEFAULT_BODY = [
  '测试更新夹具：',
  '- 验证设置页检测更新与自定义源',
  '- 验证更新前资源比对与分块增量下载',
  '- 验证停止/继续/删除下载项',
  '- 验证 `entry.hap` 资源增量与数据保留'
].join('\n');

function releaseBody() {
  if (NOTES_FILE && fs.existsSync(NOTES_FILE)) return fs.readFileSync(NOTES_FILE, 'utf8');
  return DEFAULT_BODY;
}

function releaseJson(base) {
  const assets = [{
    name: assetName,
    size: stat.size,
    browser_download_url: `${base}/assets/${encodeURIComponent(assetName)}`,
    digest
  }];
  if (manifestText) {
    assets.push({
      name: manifestName,
      size: manifestBuf.length,
      browser_download_url: `${base}/assets/${encodeURIComponent(manifestName)}`,
      digest: manifestDigest
    });
  }
  return {
    tag_name: TAG,
    name: `dsh-ohos ${TAG}`,
    html_url: `https://github.com/${REPO}/releases/tag/${TAG}`,
    body: releaseBody(),
    assets
  };
}

function parseRange(header, total) {
  if (!header) return null;
  const m = /^bytes=(\d+)-(\d*)$/.exec(String(header).trim());
  if (!m) return { invalid: true };
  const start = Number(m[1]);
  const hasEnd = m[2].length > 0;
  const end = hasEnd ? Math.min(Number(m[2]), total - 1) : total - 1;
  if (!Number.isFinite(start) || !Number.isFinite(end) || start > end || start >= total) {
    return { invalid: true };
  }
  return { start, end };
}

function serveAsset(req, res, filePath, name, total) {
  const range = parseRange(req.headers.range, total);
  if (range && range.invalid) {
    res.writeHead(416, { 'content-range': `bytes */${total}`, 'accept-ranges': 'bytes' });
    res.end();
    return;
  }
  let start = 0;
  let end = total - 1;
  let code = 200;
  const headers = {
    'content-type': 'application/octet-stream',
    'content-disposition': `attachment; filename="${name}"`,
    'accept-ranges': 'bytes'
  };
  if (range) {
    start = range.start;
    end = range.end;
    code = 206;
    headers['content-range'] = `bytes ${start}-${end}/${total}`;
  }
  const length = end - start + 1;
  headers['content-length'] = length;
  res.writeHead(code, headers);
  if (req.method === 'HEAD' || length <= 0) {
    res.end();
    return;
  }
  const fd = fs.openSync(filePath, 'r');
  const chunkSize = 64 * 1024;
  let offset = start;
  let sent = 0;
  let stopped = false;
  const cleanup = () => {
    if (stopped) return;
    stopped = true;
    try { fs.closeSync(fd); } catch (e) {}
  };
  res.on('close', cleanup);
  const send = () => {
    if (stopped || res.destroyed) { cleanup(); return; }
    if (offset > end) { cleanup(); res.end(); return; }
    const n = Math.min(chunkSize, end - offset + 1);
    const buf = Buffer.allocUnsafe(n);
    const got = fs.readSync(fd, buf, 0, n, offset);
    if (got <= 0) { cleanup(); res.end(); return; }
    offset += got;
    sent += got;
    const ok = res.write(got === n ? buf : buf.subarray(0, got));
    if (THROTTLE_BPS > 0) {
      const delay = Math.max(1, Math.round(got * 1000 / THROTTLE_BPS));
      setTimeout(() => {
        if (!stopped) send();
      }, delay);
    } else if (ok) {
      setImmediate(send);
    } else {
      res.once('drain', send);
    }
  };
  send();
}

http.createServer((req, res) => {
  const u = new URL(req.url, 'http://127.0.0.1');
  const rng = req.headers.range ? ` range=${req.headers.range}` : '';
  console.log(`[update-fixture] ${req.method} ${u.pathname}${rng}`);
  if ((req.method === 'GET' || req.method === 'HEAD') && API_PATHS.has(u.pathname)) {
    const base = `http://${req.headers.host || `127.0.0.1:${PORT}`}`;
    const body = JSON.stringify(releaseJson(base));
    res.writeHead(200, { 'content-type': 'application/json; charset=utf-8', 'content-length': Buffer.byteLength(body) });
    res.end(req.method === 'HEAD' ? undefined : body);
    return;
  }
  const assetPaths = new Map([[`/assets/${encodeURIComponent(assetName)}`, HAP_PATH]]);
  if (manifestText) {
    assetPaths.set(`/assets/${encodeURIComponent(manifestName)}`, 'manifest');
  }
  const hit = assetPaths.get(u.pathname);
  if ((req.method === 'GET' || req.method === 'HEAD') && hit) {
    if (hit === 'manifest') {
      res.writeHead(200, {
        'content-type': 'application/json; charset=utf-8',
        'content-length': manifestBuf.length,
        'accept-ranges': 'bytes'
      });
      res.end(req.method === 'HEAD' ? undefined : manifestBuf);
    } else {
      serveAsset(req, res, HAP_PATH, assetName, stat.size);
    }
    return;
  }
  res.writeHead(404, { 'content-type': 'application/json' });
  res.end(JSON.stringify({ error: 'not found' }));
}).listen(PORT, '127.0.0.1', () => {
  console.log(`[update-fixture] http://127.0.0.1:${PORT} tag=${TAG} hap=${assetName} size=${stat.size} manifest=${manifestName || '-'} throttleBps=${THROTTLE_BPS}`);
});
