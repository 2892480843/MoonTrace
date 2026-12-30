///|
/// Change in cumulative self time for one name and kind across all threads.
pub struct Change {
  name : String
  kind : String
  before_us : Double
  after_us : Double
  before_count : Int
  after_count : Int
  delta_us : Double
  percent : Double?
} derive(ToJson)

///|
pub extend Change with ToJson::{to_json}

///|
pub struct Comparison {
  baseline : Summary
  current : Summary
  wall_delta_us : Double
  growth : Double
  changes : Array[Change]
  baseline_warnings : Array[String]
} derive(ToJson)

///|
pub extend Comparison with ToJson::{to_json}

///|
/// Align by stable names, not worker IDs, and include both new and removed
/// entries. Different projections must not silently compare.
pub fn compare(
  baseline : Report,
  current : Report,
) -> Result[Comparison, String] {
  if baseline.summary.mode != current.summary.mode {
    return Err("Trace modes differ. Reopen both in all-events mode.")
  }
  let old : Map[(String, String), Hotspot] = Map([])
  let now : Map[(String, String), Hotspot] = Map([])
  let keys : Map[(String, String), Bool] = Map([])
  for h in baseline.hotspots {
    old[(h.kind, h.name)] = h
    keys[(h.kind, h.name)] = true
  }
  for h in current.hotspots {
    now[(h.kind, h.name)] = h
    keys[(h.kind, h.name)] = true
  }
  let changes : Array[Change] = []
  for key, _ in keys {
    let (kind, name) = key
    let (before, n1) = match old.get(key) {
      Some(h) => (h.self_us, h.count)
      None => (0.0, 0)
    }
    let (after, n2) = match now.get(key) {
      Some(h) => (h.self_us, h.count)
      None => (0.0, 0)
    }
    let delta = after - before
    changes.push({
      name,
      kind,
      before_us: before,
      after_us: after,
      before_count: n1,
      after_count: n2,
      delta_us: delta,
      percent: if before > 0.0 {
        Some(delta * 100.0 / before)
      } else {
        None
      },
    })
  }
  changes.sort_by(fn(a, b) {
    if a.delta_us == b.delta_us {
      a.name.compare(b.name)
    } else {
      b.delta_us.compare(a.delta_us)
    }
  })
  let delta = current.summary.wall_us - baseline.summary.wall_us
  Ok({
    baseline: baseline.summary,
    current: current.summary,
    wall_delta_us: delta,
    growth: delta * 100.0 / baseline.summary.wall_us,
    changes,
    baseline_warnings: baseline.warnings,
  })
}

///|
/// Gate checks are strict upper bounds. An incomplete trace can never
/// produce a passing verdict when a budget or strict mode is requested.
pub fn evaluate(
  report : Report,
  comparison : Comparison?,
  max_ms? : Double,
  max_growth? : Double,
  max_task_delta_ms? : Double,
  strict? : Bool = false,
) -> Result[Array[String], String] {
  let failures : Array[String] = []
  if strict ||
    max_ms is Some(_) ||
    max_growth is Some(_) ||
    max_task_delta_ms is Some(_) {
    if report.summary.problems > 0 ||
      (comparison is Some(c) && c.baseline.problems > 0) {
      return Err(
        "A trace has diagnostics. Resolve them before checking budgets.",
      )
    }
  }
  if max_ms is Some(limit) {
    if limit.is_nan() || limit.is_inf() || limit < 0.0 {
      return Err("Expected a finite nonnegative duration budget")
    }
    if report.summary.wall_us / 1000.0 > limit {
      failures.push("Wall time exceeds \{limit} ms")
    }
  }
  if max_growth is Some(limit) {
    if limit.is_nan() || limit.is_inf() || limit < 0.0 {
      return Err("Expected a finite nonnegative growth budget")
    }
    guard comparison is Some(c) else {
      return Err("A growth budget requires a baseline")
    }
    if c.growth > limit {
      failures.push("Wall time growth exceeds \{limit}%")
    }
  }
  if max_task_delta_ms is Some(limit) {
    if limit.is_nan() || limit.is_inf() || limit < 0.0 {
      return Err("Expected a finite nonnegative task delta budget")
    }
    guard comparison is Some(c) else {
      return Err("A task delta budget requires a baseline")
    }
    for item in c.changes {
      if item.before_count == 0 || item.after_count == 0 {
        continue
      }
      let delta_ms = item.delta_us / 1000.0
      if delta_ms > limit {
        let name = item.name.to_json().stringify()
        failures.push(
          "Task \{name} self time increased by \{delta_ms} ms (limit \{limit} ms)",
        )
      }
    }
  }
  Ok(failures)
}
