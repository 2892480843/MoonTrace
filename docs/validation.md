# 验证记录与复现实验

## 本地复现环境

本次验证使用 macOS arm64、moon 0.1.20260920（914d7da）、moonc v0.10.14+7d59c7ec9、Node.js v22.23.2。可用 `moon version --all` 和 `node --version` 核对版本。计时受设备和缓存影响，不应把下列真实样本数值当作其他机器的速度指标。

| 命令或操作 | 本地结果 |
| --- | --- |
| `moon fmt --check`、`moon check --deny-warn` | 通过 |
| `moon test --target js --deny-warn` | 24 项通过 |
| `moon test --target wasm-gc --deny-warn` | 24 项通过 |
| `moon test --target wasm --deny-warn` | 24 项通过 |
| `moon test --target native --deny-warn` | 24 项通过 |
| `npm test` | 重新执行 JS 与 Wasm GC 测试，另有 8 项命令行与打包测试通过 |
| `npm run test:real` | 新建临时副本并编译，直接对照原始任务边界，识别出 5 个任务和 7 条依赖 |
| Chrome 浏览器 | 本地文件打开成功。验证桌面和手机尺寸、导入、最长链筛选、缩放、搜索、切换事件、对比与导出 |

[GitHub Actions 配置](../.github/workflows/ci.yml)会在推送或拉取请求时执行。上表只记录本地执行结果。

## 实验一 · 真实记录

```sh
npm run build
node dist/moontrace.cjs --strict examples/self-build.json
node dist/moontrace.cjs --all-events --json examples/self-build.json
```

这份样本来自本项目使用 `moon --trace build --target js --release` 采集的一次构建。原始记录有 956 条，节选保留 35 条事件，包含驱动程序的外层边界、全部工作任务和内部的执行区间。命令行中的工作目录与用户目录分别换成了 `/work` 和 `/home/user`。节选保留任务投影下的时间与依赖关系，不能用来复原被移除的驱动程序细节。

| 指标 | 预期结果 |
| --- | ---: |
| 工作任务 / 工作线程 | 5 / 2 |
| 总耗时 | 1055.530833 ms |
| 线程累计忙碌时间 | 1090.013249 ms |
| 推断的依赖数 / 最长链任务数 | 7 / 4 |
| 最长链耗时 | 998.093291 ms |
| 切换到全部事件后的区间数 | 16 |

网页与 CLI 核对方法如下。在网页中导入这份文件并切换到「全部事件」，下载 JSON。将两端输出的 `report` 对象做结构相等比较，忽略键顺序及缩进。本次比较全部一致。

要独立采集新记录，运行 `npm run test:real`。脚本会复制本地源代码到临时目录。独立校验量是所有 `n2.task` 结束时间戳之和减去开始时间戳之和，允许误差 0.001 微秒。它同时检查总任务数、路径匹配、诊断数量与链长上界，不依赖上述固定计时值。

## 实验二 · 模拟优化与版本回退

在网页中打开「Atlas 并行构建示例」，选择 `compiler`，将模拟缩短比例调至 50%。原始最长链与备选链可以逐项手算。

| 路径 | 优化前 | 优化后 |
| --- | ---: | ---: |
| tokens → syntax → types → compiler → atlas → atlas-cli → smoke | 7.420 s | 6.395 s |
| core → parser → nodes → optimizer → atlas → atlas-cli → smoke | 7.190 s | 7.190 s |

最长链从第一条切换至第二条。测算差额为 7.420 − 7.190 = 0.230 秒。演示数据可通过 `node scripts/fixtures.mjs` 重新生成，合成命令中的输入输出用来表述已知依赖，不需要实际执行这些命令。

```sh
node dist/moontrace.cjs examples/atlas-build.json -b examples/atlas-base.json --max-growth 10
node dist/moontrace.cjs examples/atlas-build.json -b examples/atlas-base.json --max-growth 5
```

两次输入的总耗时分别为 7580.8 ms 和 8240 ms，增幅约 8.70%。第一条命令返回 0，第二条返回 1。将增长预算用于没有基线的命令时应返回 2。

## 实验三 · 独立参考实现

- [逐格占用模型](../oracle_test.mbt)将 128 组事件分别写入 3 条线程、12 个离散时刻的布尔网格，按列求并发和忙碌时间，校验排序扫描算法及自身耗时总和。包含重叠、并列和断续区间。
- [小图穷举](../graph/oracle_test.mbt)固定四个节点的顺序，枚举六条可能边的全部 64 个子集。再枚举非空顶点子集判断路径是否合法。对照最长链、每个节点的时差余量和 4 × 3 × 64 次缩短模拟。
- [集成测试](../scripts/cli.test.mjs)还覆盖缺失值、无效参数、标准输入、严格诊断、预算边界、失败导入后保留原报告、离线页面内嵌引擎和示例一致性。
