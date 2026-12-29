// Deterministic teaching trace. Durations are fictional, in milliseconds.
// Different task types use synthetic commands with explicit input artifacts.
import { writeFileSync } from 'node:fs';
const jobs = [
  [
    ['generate','tokens',80,770],
    ['build','syntax',860,1860,'tokens'],
    ['check','types',1980,2830,'syntax'],
    ['build','compiler',2960,5010,'parser types lexer'],
    ['build','atlas',5140,6460,'compiler optimizer runtime'],
    ['link','atlas-cli',6560,7590,'atlas'],
    ['test','smoke',7680,8160,'atlas-cli']
  ],
  [
    ['check','base',170,1020],
    ['build','parser',1140,2730,'base core'],
    ['generate','nodes',2840,3440,'parser'],
    ['build','optimizer',3560,4820,'nodes'],
    ['check','cli',5210,5850,'compiler'],
    ['link','tools',5970,7120,'cli'],
  ],
  [
    ['build','core',60,970],
    ['generate','grammar',1080,1610,'core'],
    ['build','lexer',1750,2570,'grammar'],
    ['build','runtime',2980,4270,'parser'],
    ['link','runtime-lib',4370,5140,'runtime'],
    ['test','integration',5480,6950,'runtime-lib'],
  ],
  [
    ['check','model',440,1280],
    ['generate','routes',1430,2230,'model'],
    ['check','router',2370,3110,'routes'],
    ['build','server',3290,4650,'router storage'],
    ['link','api',4830,5930,'server'],
    ['test','api-test',6100,7480,'api'],
  ],
  [
    ['generate','assets',960,2110,'tokens'],
    ['build','view',2190,3390,'assets syntax'],
    ['check','styles',3520,4170,'view'],
    ['build','renderer',4620,5780,'styles runtime'],
    ['link','web',5920,6710,'renderer'],
  ],
  [
    ['check','io',1030,1650,'core'],
    ['build','storage',1790,2980,'io'],
    ['generate','bindings',3140,4060,'storage'],
    ['build','native',4170,5580,'bindings'],
    ['test','bench',5800,7190,'native']
  ]
];

function trace(base) {
  const scale = t => Math.round(1000 * (base ? t * 0.92 : t));
  const records = [
    {ph:'M',pid:1,tid:0,name:'thread_name',args:{name:'main'}},
    {ph:'X',pid:1,tid:0,name:'run_build',ts:0,dur:scale(8240),cat:'moon::cli::build'}
  ];
  for (const [index, tasks] of jobs.entries()) {
    const tid = index+1;
    records.push({ph:'M',pid:1,tid,name:'thread_name',args:{name:String(tid)}});
    for (const [action, label, start, end, inputs=''] of tasks) {
      if (base && label==='bench') continue;
      const ts = scale(start);
      const adjustment = base ? ({compiler:-230, server:105, parser:70, styles:290, renderer:-165}[label] || 0) : 0;
      const dur = scale(end+adjustment) - ts;
      const deps = inputs.split(' ').filter(Boolean).map(t => '-i '+t+'.mi:'+t).join(' ');
      const args = {
        desc: action+' atlas/'+label+' (wasm-gc)',
        cmdline:'atlas-'+action+' '+deps+' -o '+label+'.mi'
      };
      records.push({ph:'X',pid:1,tid,name:'n2.task',ts,dur,cat:'n2::task',args});
      records.push({ph:'X',pid:1,tid,name:'task.exec',ts:ts+500,dur:dur-1000,cat:'n2::task'});
    }
  }
  return {traceEvents:records};
}
for (const base of [true,false]) {
  const file = base ? 'atlas-base' : 'atlas-build';
  writeFileSync('examples/'+file+'.json',JSON.stringify(trace(base),null,2)+'\n');
}
