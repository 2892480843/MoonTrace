# MoonTrace

**给 MoonBit 项目维护者的离线构建分析工具。** 导入一次 `moon --trace build` 的结果，查看哪些任务并行、哪些任务存在产物依赖、优化一个任务后最长依赖链能缩短多少。也可以对比两次构建，让 CI 在超出耗时预算时返回非零退出码。

[一页项目说明](output/pdf/MoonTrace.pdf) · [申报文案](docs/entry.md) · [算法与输出约定](docs/design.md) · [复现实验与演示](docs/validation.md) · [开源来源](docs/sources.md) · [MIT 许可](LICENSE)

![MoonTrace 构建时间线，展示六个工作线程和并行度曲线](docs/overview.png)

## 先跑起来

解压带有 `dist/` 的交付包后，可以直接用浏览器打开 **`dist/MoonTrace.html`**。页面包含分析引擎、示例和使用指南，不需要服务器。

从源码构建使用 MoonBit `0.10.14+7d59c7ec9` 和 Node.js 20 或更高版本。可从[工具链版本归档](https://github.com/chawyehsu/moonbit-binaries/releases/tag/v0.10.14%2B7d59c7ec9)获取对应版本。新版编译器的格式及导出语法可能不同，Linux x86_64 的安装和校验步骤见 [CI 配置](.github/workflows/ci.yml)。项目只依赖 MoonBit 标准库和 Node 内置模块，无须安装 npm 包或访问 Mooncakes。

```sh
npm run build
npm run demo
```

构建生成两个独立文件。浏览器打开 `dist/MoonTrace.html`，命令行运行 `node dist/moontrace.cjs --help`。首次编译出现仅 ESM 支持 TypeScript 声明的提示时，可以照常使用这两个文件。

## 用自己的项目检查一次构建

在待分析项目根目录运行下方命令。请先保存已有的 `trace.json`。测量完整构建时，建议为每次采样选择不同的空构建目录。

```sh
moon --target-dir _build/measurement-01 --trace build --target js --release
```

把输出的 `trace.json` 拖入离线页面。点击色块查看起止时间和直接依赖，拖动选区放大，双击空白时间轴复原。点击「最长链」突出显示一条最长依赖链。调整任务详情中的百分比，查看其他分支是否会成为新的限制因素。

- **构建任务**只看 `n2.task`。程序会跳过包裹任务的驱动逻辑及任务内部的 `task.exec`。
- **全部事件**显示按线程还原的嵌套区间。输入没有工作任务时自动启用，适合检查缓存命中的构建。
- **构建对比**按完整任务名和类型对齐两份记录。同名任务多次出现时累计自身耗时。建议固定版本、硬件、构建后端、并行度与缓存条件，重复测量后再下结论。

## 查看并行度分布

Markdown 报告会列出各并行度持续的时间和占比。JSON 中的 `report.concurrency_us[n]` 表示恰好有 n 条所选线程活跃的微秒数。下标 0 包括准备、任务间隙和收尾，下标 1 表示只有一条线程活跃。每段时间只计一次，即使同一线程内存在嵌套事件。将各项按下标加权求和，即可复算线程累计忙碌时间。

## 在 CI 中使用

```sh
# 查看去除本机路径的真实构建样本
node dist/moontrace.cjs examples/self-build.json

# 对比两个教学样本并设置预算，输出 Markdown
node dist/moontrace.cjs examples/atlas-build.json \
  --baseline examples/atlas-base.json --max-growth 10 --max-ms 8500

# 对接脚本，读取标准输入并生成完整时间线
node dist/moontrace.cjs --all-events --json - < examples/self-build.json
```

| 参数 | 含义 |
| --- | --- |
| `-b, --baseline FILE` | 指定旧版本记录，位置参数始终为当前记录 |
| `-j, --json` | 输出 `report`、`comparison` 和 `failures`，时间单位为微秒 |
| `--all-events` | 两份输入均按全部事件统计 |
| `--max-ms N` | 总耗时上限，单位毫秒 |
| `--max-growth N` | 总耗时相对基线的增长上限，单位为百分比，需提供基线 |
| `--max-task-delta-ms N` | 同名同类型任务的累计自身耗时增量上限，单位为毫秒，需提供基线 |
| `--strict` | 出现数据诊断即失败，指定任一预算时自动生效 |

`--max-task-delta-ms` 只检查两次构建中都出现的任务组。每组跨线程累加自身耗时，扣除嵌套子任务的时间。新增或删除的任务仍在对比报告中列出。下面的样本总耗时增幅低于 10%，但 atlas/compiler 增加了 375.6 毫秒，超过 300 毫秒的上限，因此返回 1。

~~~sh
node dist/moontrace.cjs examples/atlas-build.json -b examples/atlas-base.json --max-growth 10 --max-task-delta-ms 300
~~~

退出码 `0` 表示成功，`1` 表示超过至少一项预算，`2` 表示输入、用法或严格检查出错。等于上限时通过。机器可读结果写入标准输出，错误写入标准错误。保留报告时使用 shell 重定向即可。

## 在 MoonBit 包中使用

根包的公共接口见 [pkg.generated.mbti](pkg.generated.mbti)。下面的片段假设调用包将本地模块 `yunshang/moontrace` 导入为 `@moontrace`。

```moonbit
fn print_report(source : String) -> Unit {
  match @moontrace.analyze(source) {
    Ok(report) => println(@moontrace.markdown(report, None))
    Err(message) => println(message)
  }
}
```

项目源码托管在 [2892480843/MoonTrace](https://github.com/2892480843/MoonTrace)，尚未发布到 Mooncakes。`yunshang/moontrace` 为源码中的模块名。

## 验证

```sh
moon fmt --check
moon check --deny-warn
npm test
moon test --target native --deny-warn
npm run test:real
```

`npm test` 运行 JS 和 Wasm GC 测试，重新生成离线工具并检查 CLI、预算与打包。最后一条命令在临时目录独立构建本项目，直接从原始事件复算工作时间，结束后清理临时副本。

## 能力边界

- 输入支持 Chrome Trace Event JSON 的数组和 `traceEvents` 对象，处理 `X`、`B/E` 和 `M/thread_name`。尚不支持 Perfetto 二进制、CPU 采样文件和异步流关系。
- 浏览器单文件上限 32 MiB。解析过程在 Web Worker 中完成。命令行不设该限制，两端都需要在内存中容纳完整记录。
- 依赖来自观测到的编译产物。命令行不完整、缓存、未记录的文件关系或系统负载都可能影响预测。图上的节省量仅表示依赖链长度的变化。
- 页面不请求远程服务。导出文件省略原始命令、源码位置和完整参数，但任务名、线程名和分类仍可能含有敏感信息，分享前应检查。

## 项目结构

| 路径 | 职责 |
| --- | --- |
| [trace/](trace/) | 解析、事件配对、嵌套还原、自身耗时 |
| [graph/](graph/) | 参数分词、产物索引、最长链、时差、提速模拟 |
| [analyze.mbt](analyze.mbt)、[compare.mbt](compare.mbt)、[markdown.mbt](markdown.mbt) | 并行度、热点、对比、预算与报告 |
| [cmd/bridge/](cmd/bridge/) | MoonBit 编译到 JS 的导出接口 |
| [web/](web/)、[scripts/](scripts/) | 交互页面、文件读写、打包与验收 |
| [examples/](examples/) | 一份脱敏实测和两份可再生的教学记录 |
