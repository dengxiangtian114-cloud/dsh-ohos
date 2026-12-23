import fs from 'node:fs';
import path from 'node:path';
export const name = 'market-probe';
export const inject = [];
export function apply(ctx) {
  const line = '[' + 'market-probe' + '] ACTIVE version=0.1.0 pid=' + process.pid + ' time=' + new Date().toISOString() + '\n';
  const homes = [process.env.DSH_HOME, process.env.HOME, '/data/storage/el2/base/haps/entry/files', '/data/storage/el2/base/files'].filter(Boolean);
  for (const h of new Set(homes)) {
    try { fs.appendFileSync(path.join(h, 'payload', 'node.log'), line); } catch {}
  }
  try { ctx.logger?.info?.('[market-probe] active'); } catch {}
}
