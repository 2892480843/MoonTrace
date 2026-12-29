// Build a private copy, leaving any user trace.json and build cache alone.
// Cross-check observed n2.task boundaries independently of the MoonBit parser.
import { mkdtempSync, copyFileSync, mkdirSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import api from '../dist/moontrace.cjs';

const work=mkdtempSync(join(tmpdir(),'moontrace-'));
try {
  for (const dir of ['.','trace','graph','cmd/bridge']) {
    mkdirSync(join(work,dir),{recursive:true});
    for (const file of readdirSync(dir)) {
      if (file.endsWith('.mbt')||['moon.mod','moon.pkg','README.md','LICENSE'].includes(file)) {
        copyFileSync(join(dir,file),join(work,dir,file));
      }
    }
  }
  execFileSync('moon',['--trace','build','--target','js','--release'],{cwd:work,stdio:'inherit'});
  const input=readFileSync(join(work,'trace.json'),'utf8');
  const rows=JSON.parse(input);
  const tasks=rows.filter(e=>e.name==='n2.task' && (e.ph==='B'||e.ph==='E'));
  const report=JSON.parse(api.load_trace(input,0,0));
  const direct = tasks.reduce((sum,t)=>sum+(t.ph==='B'?-t.ts:t.ts),0);
  assert.equal(report.summary.mode,'jobs');
  assert.equal(report.summary.problems,0,JSON.stringify(report.warnings));
  assert.equal(report.tasks.length,tasks.length/2);
  assert.ok(Math.abs(direct-report.summary.work_us)<0.001);
  assert.ok(report.graph.edges>0);
  assert.ok(report.graph.length_us<=report.summary.wall_us+0.001);
  assert.ok(!JSON.stringify(report).includes(work));
  console.log('Live trace verified', {
    records:rows.length, tasks:report.tasks.length, edges:report.graph.edges,
    wall_ms:report.summary.wall_us/1000, work_ms:direct/1000
  });
} finally {
  rmSync(work,{recursive:true,force:true});
}
