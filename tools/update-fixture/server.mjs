#!/usr/bin/env node
// Local GitHub-release-shaped fixture for testing dsh-ohos in-app updates.
// Usage:
//   node tools/update-fixture/server.mjs
// Env:
//   PORT=8800
//   HAP_PATH=/tmp/dsh-ohos-update-mock-0.2.1.hap
//   MOCK_VERSION=0.2.1
//   NOTES_FILE=release-notes.md   (optional; Markdown release body)
//   THROTTLE_BPS=16777216         (optional; throttle asset download, bytes/s, for progress UI tests)
// Then inside the emulator forward the source port:
//   hdc -t 127.0.0.1:16555 rport tcp:8800 tcp:8800
// In the app Settings pick “自定义源” and keep http://127.0.0.1:8800.
import http from 'node:http';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

const PORT = Number(process.env.PORT || 8800);
const VERSION = process.env.MOCK_VERSION || '0.2.1';
const HAP_PATH = process.env.HAP_PATH || '/tmp/dsh-ohos-update-mock-0.2.1.hap';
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
const DEFAULT_BODY = [
  '测试更新夹具：',
  '- 验证设置页检测更新与自定义源',
  '- 验证更新后保留 DSH 凭据、 Agents Anywhere 登录与用户已安装插件',
  '- 验证随包插件刷新'
].join('\n');

function releaseBody() {
  if (NOTES_FILE && fs.existsSync(NOTES_FILE)) return fs.readFileSync(NOTES_FILE, 'utf8');
  return DEFAULT_BODY;
}

function releaseJson(base) {
  return {
    tag_name: TAG,
    name: `dsh-ohos ${TAG}`,
    html_url: `https://github.com/${REPO}/releases/tag/${TAG}`,
    body: releaseBody(),
    assets: [{
      name: assetName,
      size: stat.size,
      browser_download_url: `${base}/assets/${encodeURIComponent(assetName)}`,
      digest
    }]
  };
}

http.createServer((req, res) => {
  const u = new URL(req.url, 'http://127.0.0.1');
  console.log(`[update-fixture] ${req.method} ${u.pathname}`);
  if (req.method === 'GET' && API_PATHS.has(u.pathname)) {
    const base = `http://${req.headers.host || `127.0.0.1:${PORT}`}`;
    const body = JSON.stringify(releaseJson(base));
    res.writeHead(200, { 'content-type': 'application/json; charset=utf-8', 'content-length': Buffer.byteLength(body) });
    res.end(body);
    return;
  }
  if (req.method === 'GET' && u.pathname === `/assets/${encodeURIComponent(assetName)}`) {
    res.writeHead(200, {
      'content-type': 'application/octet-stream',
      'content-length': stat.size,
      'content-disposition': `attachment; filename="${assetName}"`
    });
    if (THROTTLE_BPS > 0) {
      const fd = fs.openSync(HAP_PATH, 'r');
      let offset = 0;
      let stopped = false;
      const cleanup = () => {
        if (stopped) return;
        stopped = true;
        try { fs.closeSync(fd); } catch (e) {}
      };
      res.on('close', cleanup);
      const chunkSize = 64 * 1024;
      const send = () => {
        if (stopped || res.destroyed) { cleanup(); return; }
        if (offset >= stat.size) { cleanup(); res.end(); return; }
        const n = Math.min(chunkSize, stat.size - offset);
        const buf = Buffer.allocUnsafe(n);
        fs.readSync(fd, buf, 0, n, offset);
        offset += n;
        const ok = res.write(buf);
        const delay = Math.max(1, Math.round(n * 1000 / THROTTLE_BPS));
        const next = () => {
          if (!stopped) setTimeout(send, delay);
        };
        if (ok) next(); else res.once('drain', next);
      };
      send();
    } else {
      fs.createReadStream(HAP_PATH).pipe(res);
    }
    return;
  }
  res.writeHead(404, { 'content-type': 'application/json' });
  res.end(JSON.stringify({ error: 'not found' }));
}).listen(PORT, '127.0.0.1', () => {
  console.log(`[update-fixture] http://127.0.0.1:${PORT} tag=${TAG} hap=${assetName} size=${stat.size} throttleBps=${THROTTLE_BPS}`);
});
