import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { readFileSync, mkdirSync, writeFileSync } from 'node:fs';

process.chdir(fileURLToPath(new URL('../', import.meta.url)));
const read = path => readFileSync(path, 'utf8');
execFileSync('moon', ['build', '--target', 'js', '--release', '--deny-warn'], { stdio: 'inherit' });
const engine = read('_build/js/release/build/cmd/bridge/bridge.js');
const license = ['LICENSE', 'third_party/moonbit-core.NOTICE', 'third_party/moonbit-core.LICENSE']
  .map(read).join('\n');
const notices = '/*\n' + license.replaceAll('*/', '* /') + '\n*/\n';
mkdirSync('dist', { recursive: true });
writeFileSync('dist/moontrace.cjs', '#!/usr/bin/env node\n' + notices + engine + '\n' + read('scripts/cli.cjs'), { mode: 0o755 });
console.log('dist/moontrace.cjs');

const resources = {notices:license, examples:{}};
for (const key of ['self-build','atlas-build','atlas-base']) {
  resources.examples[key] = JSON.parse(read('examples/'+key+'.json'));
}
const app = ['ui','timeline','details','app'].map(name => read('web/'+name+'.js')).join('\n');
const worker = 'const exports = {};\n' + engine + '\n' + read('web/worker.js');
const chunks = {
  STYLE: read('web/style.css'), APP:app, WORKER:worker,
  RESOURCES: JSON.stringify(resources).replaceAll('<','\\u003c')
};
const html = read('web/index.html').replace(/\/\* ([A-Z]+) \*\//g, (_,key) =>
  chunks[key].replaceAll(/<\/script/gi, '<\\/script'));
writeFileSync('dist/MoonTrace.html', html);
console.log('dist/MoonTrace.html');
