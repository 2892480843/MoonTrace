///|
fn millis(us : Double) -> String {
  ((us * 10.0).round() / 10000.0).to_string()
}

///|
/// Escape Markdown and HTML syntax in untrusted trace labels.
fn plain(value : String) -> String {
  let result = StringBuilder()
  for c in value {
    match c {
      '&' => result.write_string("&amp;")
      '<' => result.write_string("&lt;")
      '>' => result.write_string("&gt;")
      '|' => result.write_string("&#124;")
      '\n' | '\r' | '\t' => result.write_char(' ')
      '\\' | '`' | '[' | ']' | '*' | '_' | '~' | '!' => {
        result.write_char('\\')
        result.write_char(c)
      }
      _ => result.write_char(c)
    }
  }
  result.to_string()
}

///|
/// Human-readable report suitable for a CI job summary. Keep machine-readable
/// JSON for the complete timeline and untruncated hotspot list.
pub fn markdown(report : Report, comparison : Comparison?) -> String {
  let s = report.summary
  let avg = (s.average * 100.0).round() / 100.0
  let lines = [
    "# MoonTrace 构建报告",
    "",
    "总耗时 **\{millis(s.wall_us)} ms**，共 \{s.tasks} 个区间（\{s.mode}），\{s.threads} 条线程。",
    "平均并行度 \{avg}，峰值 \{s.peak}。线程累计忙碌 \{millis(s.work_us)} ms，所选线程均未活动 \{millis(s.idle_us)} ms。",
    "",
  ]
  for warning in report.warnings {
    lines.push("> ⚠ " + plain(warning))
  }
  lines.push("")
  lines.push("## 并行度分布")
  lines.push("")
  lines.push("| 活跃线程数 | 持续时间 ms | 占总耗时 |")
  lines.push("| ---: | ---: | ---: |")
  for n, us in report.concurrency_us {
    if us > 0.0 {
      let share = (us / s.wall_us * 10000.0).round() / 100.0
      lines.push("| \{n} | \{millis(us)} | \{share}% |")
    }
  }
  if comparison is Some(c) {
    let growth = (c.growth * 100.0).round() / 100.0
    lines.push("")
    lines.push("## 基线对比")
    lines.push("")
    lines.push(
      "总耗时由 \{millis(c.baseline.wall_us)} ms 变为 \{millis(s.wall_us)} ms，变化 \{growth}%。",
    )
    for warning in c.baseline_warnings {
      lines.push("> ⚠ 基线 " + plain(warning))
    }
    lines.push("")
    lines.push("| 任务 | 基线自身 ms | 当前自身 ms | 变化 ms |")
    lines.push("| --- | ---: | ---: | ---: |")
    for item in c.changes {
      lines.push(
        "| \{plain(item.name)} | \{millis(item.before_us)} | \{millis(item.after_us)} | \{millis(item.delta_us)} |",
      )
    }
  }
  if report.graph is Some(g) && g.edges > 0 {
    lines.push("")
    lines.push("## 推断的最长依赖链")
    lines.push("")
    lines.push(
      "共识别 \{g.edges} 条依赖。链上任务耗时合计 \{millis(g.length_us)} ms，未计入等待及未观测到的依赖。",
    )
    lines.push("")
    for id in g.chain {
      let task = report.tasks[id]
      lines.push("- \{plain(task.name)} · \{millis(task.duration_us)} ms")
    }
  }
  lines.push("")
  lines.push("## 按自身耗时排序的前 20 项")
  lines.push("")
  lines.push("| 任务 | 次数 | 自身 ms | 含子项 ms | 最长单次 ms |")
  lines.push("| --- | ---: | ---: | ---: | ---: |")
  for i, h in report.hotspots {
    if i == 20 {
      break
    }
    lines.push(
      "| \{plain(h.name)} | \{h.count} | \{millis(h.self_us)} | \{millis(h.total_us)} | \{millis(h.max_us)} |",
    )
  }
  lines.join("\n") + "\n"
}
