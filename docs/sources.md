# 来源与开发记录

## 设计参考

| 项目 | 参考内容 | 许可证与使用方式 |
| --- | --- | --- |
| [Perfetto](https://github.com/google/perfetto) · [外部 Trace 格式说明](https://perfetto.dev/docs/getting-started/other-formats) | 按线程组织区间，识别 Chrome Trace Event JSON 的常见字段 | Apache-2.0。仅参考公开文档与交互概念 |
| [ClangBuildAnalyzer](https://github.com/aras-p/ClangBuildAnalyzer) | 将零散编译记录按任务聚合为可操作的耗时排行 | Unlicense。仅参考分析思路 |
| [Moon 构建工具](https://github.com/moonbitlang/moon) · [命令帮助](https://docs.moonbitlang.com/en/latest/toolchain/moon/commands.html) | 实际运行 `moon --trace build` 获取记录，核对事件参数与产物路径 | 外部工具，由用户单独安装。没有将 Moon 的源码或程序打入发行包 |

项目为独立实现，未复制上述工程的代码或图形资源。没有声称完整实现 Chrome、Perfetto 或其他工具的全部输入语义。

## 运行时和许可

- 项目原创代码采用 [MIT](../LICENSE)。
- 使用 [moonbitlang/core](https://github.com/moonbitlang/core) 作为标准库。生成的 HTML 和 CLI 包含编译链接后的相关代码，并附 [LICENSE](../third_party/moonbit-core.LICENSE) 和 [NOTICE](../third_party/moonbit-core.NOTICE)。源码仓库保留本机测试工具链随附的这两份文件。升级工具链发布前应核对许可变更。
- Node.js 提供文件读写、参数解析和进程管理。页面使用原生浏览器 API、内置样式和自行绘制的 SVG 图标。浏览器无需安装第三方包。
- `examples/self-build.json` 从本项目的一次真实构建中选择部分原始事件，移除本机路径和无关参数。`examples/atlas-*.json` 为本项目生成的教学样本，不代表实际运行性能。截图来自本项目。

## AI 辅助与质量控制

使用 Codex 辅助调研选题、设计接口、实现 MoonBit 核心、编写浏览器和 CLI、生成回归用例并整理文档。保留每个阶段的本地 Git 提交，没有补造之前的开发记录。

- 直接观察到 `n2.task` 与 `task.exec` 在同一线程嵌套。采用双投影并用独立的原始边界求和检查，防止重复统计。
- 菱形依赖图测试发现逆序遍历索引使用错误。改为显式从末尾遍历，并对 64 种有序小图逐一穷举验证。
- 网页导出与 CLI 集成检查发现空的可选字段会被省略，对比页按缺失值处理，增加零基线测试。
- 更多证据见[复现实验](validation.md)。评审时可以选取任一小图手算，无需依赖 AI 对结果的判断。

赛事选题与验收信息来自 [MoonBit 线上开源黑客松官网](https://moonbitlang.github.io/Hackathon2026/)。申报及验收以[正式章程](https://bxup9uklfcb.feishu.cn/wiki/Dx4Bwd6D1i3GfHkajQCcF7SznEd)和当期通知为准。
