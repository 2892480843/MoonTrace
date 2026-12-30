import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import api from '../dist/moontrace.cjs';

const fixture = 'examples/self-build.json';
const demo = 'examples/atlas-build.json';
const base = 'examples/atlas-base.json';
const read = file => readFileSync(file,'utf8');
function cli(args, status=0, input='') {
  const res=spawnSync(process.execPath,['dist/moontrace.cjs',...args],{input,encoding:'utf8'});
  assert.equal(res.status,status,res.stderr);
  if (status===2) assert.equal(res.stdout,'');
  return res;
}
function near(actual,expected) { assert.ok(Math.abs(actual-expected)<1e-6,actual+' != '+expected); }

test('self-build fixture matches raw begin/end measurements and CLI output',()=>{
  const raw=JSON.parse(read(fixture));
  const report=JSON.parse(cli(['-j','--strict',fixture]).stdout).report;
  const {summary,graph}=report;
  assert.equal(summary.tasks,5);
  assert.equal(summary.threads,2);
  assert.equal(summary.peak,2);
  assert.equal(graph.edges,7);
  near(summary.wall_us,1055530.833);
  near(graph.length_us,998093.291);
  const jobs=raw.filter(e=>e.name==='n2.task');
  const reference=jobs.reduce((sum,event)=>sum+(event.ph==='E'?event.ts:-event.ts),0);
  near(summary.work_us,reference);
  assert.ok(!JSON.stringify(report).includes('/work/'));
  assert.deepEqual(report,JSON.parse(api.load_trace(read(fixture),0,0)));
});

test('CLI growth and wall time limits include equality, and fail on overrun',()=>{
  const ok=cli([demo,'-b',base,'--max-growth','9','--max-ms','8240']);
  assert.match(ok.stdout,/8.7%/);
  const failed=cli([demo,'-b',base,'--max-growth','5','--max-ms','8000','--json'],1);
  const result=JSON.parse(failed.stdout);
  assert.equal(result.failures.length,2);
  near(result.comparison.wall_delta_us,659200);
  assert.equal(result.comparison.changes[0].before_count,0);
  assert.equal(result.report.graph.length_us,7420000);
});

test('invalid flags, budgets, files and empty traces are input errors',()=>{
  for(const args of [[],['--unknown'],['--max-ms','-1',fixture],['--max-ms','NaN',fixture],
    ['--max-growth','5',fixture],['not-a-trace.json'],['-b','-','-'],['-']]) {
    assert.ok(cli(args,2).stderr.includes('MoonTrace'));
  }
});

test('stdin handles partial traces but budgets reject them even on the baseline side',()=>{
  const bad = '[{"ph":"X","name":"n2.task","ts":0,"dur":3},{"ph":"E","ts":4}]';
  assert.match(cli(['-'],0,bad).stdout,/unmatched E/);
  cli(['--strict','-'],2,bad);
  cli(['--max-ms','10000','-b','-',fixture],2,bad);
});

test('all-events projection preserves inclusive time and never exports commands',()=>{
  const data=JSON.parse(cli(['--all-events','-j','-'],0,read(fixture)).stdout);
  assert.equal(data.report.summary.tasks,16);
  assert.equal(data.report.graph,undefined);
  near(data.report.tasks[0].duration_us,data.report.summary.wall_us);
  assert.ok(!JSON.stringify(data).includes('cmdline'));
});

test('the worker bridge retains the last valid import and forecasts a change of branch',()=>{
  const r=JSON.parse(api.load_trace(read(demo),0,0));
  const id=r.tasks.find(t=>t.label==='compiler').id;
  assert.ok(JSON.parse(api.load_trace('bad',0,0)).error);
  const prediction=JSON.parse(api.simulate(id,50));
  assert.equal(prediction.saved_us,230000);
  assert.ok(!prediction.chain.includes(id));
  assert.equal(JSON.parse(api.simulate(id,0)).saved_us,0);
});

test('offline page embeds the same core, samples and notices and needs no host',()=>{
  const html=read('dist/MoonTrace.html');
  assert.ok(html.includes(read('_build/js/release/build/cmd/bridge/bridge.js')));
  assert.ok(html.includes("connect-src 'none'"));
  assert.ok(!/<script[^>]+src=|<link[^>]+href=/.test(html));
  const data=JSON.parse(html.match(/<script id="resources"[^>]*>(.*?)<\/script>/s)[1]);
  assert.deepEqual(data.examples['atlas-build'],JSON.parse(read(demo)));
  assert.ok(data.notices.includes('Apache License'));
});

test('task budget reports existing regressions, excluding new tasks',()=>{
  const args=[demo,'-b',base,'-j','--max-growth','10','--max-task-delta-ms'];
  const result=cli([...args,'300'],1);
  const {failures}=JSON.parse(result.stdout);
  assert.equal(failures.length,1);
  assert.match(failures[0],/atlas\/compiler.*375\.6 ms/);
  assert.ok(result.stderr.includes(failures[0]));
  cli([...args,'375.6']);
  assert.match(cli([demo,'--max-task-delta-ms','0'],2).stderr,/--baseline/);
  cli([...args,'NaN'],2);
});
