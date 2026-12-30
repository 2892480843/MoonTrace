// File handling and argument validation only. The linked MoonBit module
// implements both the analysis and all threshold checks.
const { readFileSync } = require('node:fs');
const { parseArgs } = require('node:util');
const help = [
  'MoonTrace • 离线构建耗时分析',
  'node dist/moontrace.cjs [选项] trace.json',
  '',
  '  -b, --baseline FILE  对比一份基线记录',
  '  -j, --json           输出 JSON（默认 Markdown）',
  '      --all-events     包括驱动程序与嵌套事件',
  '      --max-ms N       总耗时上限，单位毫秒',
  '      --max-growth N   相对基线的总耗时增幅上限，单位 %',
  '      --max-task-delta-ms N  同名同类型任务累计自身耗时增量上限，单位毫秒，需基线',
  '      --strict         遇到数据诊断返回退出码 2',
  '  -h, --help           显示帮助',
  '',
  '文件名为 - 时从标准输入读取。退出码 0 通过，1 超出预算，2 用法或数据错误。',
].join('\n');

function budget(value, flag) {
  if (value === undefined) return -1;
  if (!/^(?:\d+\.?\d*|\.\d+)$/.test(value) || !Number.isFinite(Number(value))) {
    throw new Error('--' + flag + ' 需要非负十进制数');
  }
  return Number(value);
}

function readResult(json) {
  const result = JSON.parse(json);
  if (result.error) throw new Error(result.error);
  return result;
}

function execute(args) {
  const { positionals, values } = parseArgs({ args, allowPositionals: true, options: {
    baseline: { type: 'string', short: 'b' }, json: { type: 'boolean', short: 'j' },
    'all-events': { type: 'boolean' }, 'max-ms': { type: 'string' },
    'max-task-delta-ms': { type: 'string' },
    'max-growth': { type: 'string' }, strict: { type: 'boolean' },
    help: { type: 'boolean', short: 'h' }
  }});
  if (values.help) { console.log(help); return 0; }
  if (positionals.length !== 1) throw new Error('需要一份当前记录。用 --help 查看参数。');
  const hasBase = Number(values.baseline !== undefined);
  if (positionals[0] === '-' && values.baseline === '-') throw new Error('只能从标准输入读取一份记录');
  const duration = budget(values['max-ms'], 'max-ms');
  const growth = budget(values['max-growth'], 'max-growth');
  if (growth >= 0 && !hasBase) throw new Error('--max-growth 需要 --baseline');
  const taskDelta = budget(values['max-task-delta-ms'], 'max-task-delta-ms');
  if (taskDelta >= 0 && !hasBase) throw new Error('--max-task-delta-ms 需要 --baseline');
  const load = (path, slot) => {
    const source = readFileSync(path === '-' ? 0 : path, 'utf8');
    return readResult(exports.load_trace(source, slot, Number(!!values['all-events'])));
  };
  const report = load(positionals[0], 0);
  if (hasBase) load(values.baseline, 1);
  const { failures } = readResult(exports.gate_with_tasks(hasBase, duration, growth, Number(!!values.strict), taskDelta));
  if (values.json) {
    const comparison = hasBase ? readResult(exports.diff()) : null;
    console.log(JSON.stringify({ report, comparison, failures }));
  } else {
    process.stdout.write(readResult(exports.markdown(hasBase)).text);
  }
  for (const message of failures) console.error('MoonTrace: ' + message);
  return failures.length ? 1 : 0;
}

if (require.main === module) {
  try { process.exitCode = execute(process.argv.slice(2)); }
  catch (err) { console.error('MoonTrace: ' + err.message); process.exitCode = 2; }
}
