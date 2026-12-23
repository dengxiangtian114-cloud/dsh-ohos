import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = process.env.MARKET_FIXTURE_ROOT || path.dirname(fileURLToPath(import.meta.url));
const port = Number(process.env.MARKET_FIXTURE_PORT || 8801);
const base = `http://127.0.0.1:${port}`;
const names = ['dsh-ohos-market-probe', 'dsh-ohos-model-probe'];
const titles = {
  'dsh-ohos-market-probe': { title: 'Ohos Market Probe', desc: '用于验证 dsh-ohos 插件市场安装的新插件。' },
  'dsh-ohos-model-probe': { title: 'Ohos Model Install Probe', desc: '用于验证 DeepSeek 通过 plugin_manager 自行安装的新插件。' },
};
const tarballs = {};
const shas = {};
const now = Math.floor(Date.now() / 1000);
for (const name of names) {
  const file = path.join(root, 'tarballs', `${name}-0.1.0.tgz`);
  const buf = fs.readFileSync(file);
  tarballs[name] = buf;
  shas[name] = {
    shasum: crypto.createHash('sha1').update(buf).digest('hex'),
    integrity: 'sha512-' + crypto.createHash('sha512').update(buf).digest('base64'),
  };
}
const index = {
  format: 1,
  title: { en: 'DSH-ohos test plugin index', zh: 'DSH-ohos 测试插件索引' },
  metadata: { description: 'Local fixture registry for dsh-ohos install tests' },
  plugins: names.map((name) => {
    const t = titles[name];
    return {
      name,
      title: t.title,
      description: t.desc,
      versions: [{ version: '0.1.0', publishTimestamp: now - 60, source: { type: 'npm', registry: base + '/' }, engines: {} }],
    };
  }),
};
const logFile = process.env.MARKET_FIXTURE_LOG || '/tmp/dsh-test-registry.log';
const pidFile = process.env.MARKET_FIXTURE_PID || '/tmp/dsh-test-registry.pid';
function log(line) { fs.appendFileSync(logFile, `${new Date().toISOString()} ${line}\n`); }
function packument(name) {
  const meta = JSON.parse(fs.readFileSync(path.join(root, 'packages', name, 'package', 'package.json'), 'utf8'));
  const dist = { tarball: `${base}/pkg/${name}/-/${name}-0.1.0.tgz`, ...shas[name] };
  return {
    _id: name, name, description: meta.description, 'dist-tags': { latest: '0.1.0' },
    versions: { '0.1.0': { ...meta, dist, _id: `${name}@0.1.0` } },
    time: { created: new Date((now - 60) * 1000).toISOString(), modified: new Date((now - 60) * 1000).toISOString(), '0.1.0': new Date((now - 60) * 1000).toISOString() },
  };
}
const server = http.createServer((req, res) => {
  const u = new URL(req.url, base);
  log(`${req.method} ${u.pathname}`);
  const send = (code, body, type = 'application/json') => { res.writeHead(code, { 'content-type': type, 'cache-control': 'no-store' }); res.end(body); };
  if (u.pathname === '/ping') return send(200, JSON.stringify({ ok: true, service: 'dsh-ohos-test-plugin-registry' }));
  if (u.pathname === '/index.json') return send(200, JSON.stringify(index));
  if (u.pathname === '/health' || u.pathname === '/-/ping') return send(200, JSON.stringify({ ok: true }));
  const pkgRe = /^\/pkg\/([^/]+)\/-\/([^/]+)\.tgz$/;
  let m = pkgRe.exec(u.pathname);
  if (m && tarballs[m[1]]) return send(200, tarballs[m[1]], 'application/octet-stream');
  const name = decodeURIComponent(u.pathname.replace(/^\//, ''));
  if (names.includes(name)) return send(200, JSON.stringify(packument(name)));
  send(404, JSON.stringify({ error: 'Not found' }));
});
server.listen(port, '127.0.0.1', () => { fs.writeFileSync(pidFile, String(process.pid)); console.log(`test registry listening on ${base}`); });
