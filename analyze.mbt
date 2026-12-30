///|
priv struct Lane {
  pid : String
  tid : String
  name : String
  mut rows : Int
  mut busy : Double
  mut end : Double
}

///|
priv struct Utilization {
  work : Double
  busy : Double
  peak : Int
  levels : Array[Level]
  distribution : Array[Double]
}

///|
/// Combine all changes at the same timestamp before measuring concurrency.
/// Adjacent tasks on different threads must not generate a fictitious peak.
fn sweep(points : Array[(Double, Int)], wall : Double) -> Utilization {
  points.sort()
  let levels : Array[Level] = []
  let distribution = [0.0]
  let mut active = 0
  let mut peak = 0
  let mut last = 0.0
  let mut busy = 0.0
  let mut work = 0.0
  let mut i = 0
  while i < points.length() {
    let instant = points[i].0
    if distribution.length() <= active {
      distribution.resize(active + 1, 0.0)
    }
    distribution[active] += instant - last
    if active > 0 {
      busy += instant - last
      work += (instant - last) * active.to_double()
    }
    let previous = active
    while i < points.length() && points[i].0 == instant {
      active += points[i].1
      i += 1
    }
    if previous != active {
      levels.push({ start_us: instant, active, })
    }
    peak = peak.max(active)
    last = instant
  }
  // Include the driver tail after the final worker has finished.
  distribution[0] += (wall - last).max(0.0)
  { work, busy: busy.min(wall), peak, levels, distribution, }
}

///|
fn classify(name : String) -> String {
  let word = name.to_lower().split(" ").next().unwrap_or("")
  match word {
    "build" | "compile" | "build-package" | "build_mbt" => "build"
    "check" | "typecheck" | "check_package" => "check"
    "link" | "link-core" | "link_core" | "link-exe" => "link"
    "generate" | "codegen" | "pre-build" | "gen" => "generate"
    "test" | "run_test" | "run" => "test"
    _ => "other"
  }
}

///|
fn task_label(name : String, kind : String) -> String {
  if kind != "other" && name.split_once(" ") is Some((_, rest)) {
    let short = rest.split(" ").next().unwrap_or(rest).to_owned()
    let last = short.rev_after("/").unwrap_or(short)
    if !last.is_empty() {
      return last.to_owned()
    }
  }
  name
}

///|
fn aggregate(tasks : Array[Task]) -> Array[Hotspot] {
  let map : Map[(String, String), Hotspot] = Map([])
  for task in tasks {
    let key = (task.kind, task.name)
    map[key] = match map.get(key) {
      None =>
        {
          name: task.name,
          kind: task.kind,
          count: 1,
          total_us: task.duration_us,
          self_us: task.self_us,
          max_us: task.duration_us,
          worst_id: task.id,
        }
      Some(h) =>
        {
          ..h,
          count: h.count + 1,
          total_us: h.total_us + task.duration_us,
          self_us: h.self_us + task.self_us,
          max_us: h.max_us.max(task.duration_us),
          worst_id: if task.duration_us > h.max_us {
            task.id
          } else {
            h.worst_id
          },
        }
    }
  }
  let result = map.values().to_array()
  result.sort_by(fn(a, b) {
    if a.self_us == b.self_us {
      a.name.compare(b.name)
    } else {
      b.self_us.compare(a.self_us)
    }
  })
  result
}

///|
/// A real n2 worker cannot execute two jobs at once. Fall back to the
/// interval view for a malformed or ambiguous worker layout.
fn overlapping_workers(slices : Array[@trace.Slice]) -> Bool {
  let ends : Map[(String, String), Double] = Map([])
  for s in slices {
    if s.name != "n2.task" {
      continue
    }
    let worker = (s.pid, s.tid)
    if ends.get(worker) is Some(previous) && s.start < previous {
      return true
    }
    ends[worker] = s.end
  }
  false
}

///|
/// Analyze measured duration events. With all_events enabled, keep the
/// driver's nested spans as well as the worker tasks and charge self time
/// to the innermost interval. Otherwise prefer complete worker jobs.
pub fn analyze(
  source : String,
  all_events? : Bool = false,
) -> Result[Report, String] {
  let trace = match @trace.decode(source) {
    Ok(t) => t
    Err(message) => return Err(message)
  }
  let overlap = !all_events && overlapping_workers(trace.slices)
  let workers = !all_events &&
    !overlap &&
    trace.slices.any(fn(s) { s.name == "n2.task" })
  let wall = trace.end - trace.start
  let points : Array[(Double, Int)] = []
  let tasks : Array[Task] = []
  let jobs : Array[@graph.Job] = []
  let lanes : Array[Lane] = []
  let indices : Map[(String, String), Int] = Map([])
  for s in trace.slices {
    if workers && s.name != "n2.task" {
      continue
    }
    let thread = indices.get_or_init((s.pid, s.tid), fn() {
      lanes.push({
        pid: s.pid,
        tid: s.tid,
        name: s.thread,
        rows: 1,
        busy: 0.0,
        end: 0.0,
      })
      lanes.length() - 1
    })
    let lane = lanes[thread]
    let start = s.start - trace.start
    // Subtract the same origin from both endpoints so that coincident B/E
    // boundaries stay bit-identical after normalization.
    let end = s.end - trace.start
    let depth = if workers { 0 } else { s.depth }
    lane.rows = lane.rows.max(depth + 1)
    // Merge overlapping intervals on this thread before the global sweep.
    if end > lane.end {
      let uncovered = start.max(lane.end)
      points.push((uncovered, 1))
      points.push((end, -1))
      lane.busy += end - uncovered
      lane.end = end
    }
    let name = if s.name == "n2.task" && !s.description.is_empty() {
      s.description
    } else {
      s.name
    }
    let kind = classify(name)
    tasks.push({
      id: tasks.length(),
      name,
      kind,
      label: task_label(name, kind),
      category: s.category,
      thread,
      depth,
      start_us: start,
      duration_us: s.duration,
      self_us: if workers {
        s.duration
      } else {
        s.self_us
      },
    })
    if workers {
      jobs.push({ start, duration: s.duration, command: s.command, })
    }
  }
  let threads = lanes.map(fn(l) {
    Thread::{
      pid: l.pid,
      tid: l.tid,
      name: l.name,
      rows: l.rows,
      busy_us: l.busy,
    }
  })
  let usage = sweep(points, wall)
  let graph = if workers {
    let processes = tasks.map(t => threads[t.thread].pid)
    match @graph.infer(jobs, processes~) {
      Err(err) => return Err(err)
      Ok(plan) => Some(plan)
    }
  } else {
    None
  }
  let warnings = trace.warnings.copy()
  if overlap {
    warnings.push(
      "Overlapping n2.task jobs on a single thread. Showing all events.",
    )
  }
  let rejected = match graph {
    Some(plan) => plan.rejected
    None => 0
  }
  if rejected > 0 {
    warnings.push(
      "Dropped \{rejected} ambiguous or time-inconsistent artifact matches",
    )
  }
  let summary : Summary = {
    mode: if workers {
      "jobs"
    } else {
      "events"
    },
    wall_us: wall,
    work_us: usage.work,
    busy_us: usage.busy,
    idle_us: wall - usage.busy,
    peak: usage.peak,
    average: usage.work / wall,
    tasks: tasks.length(),
    threads: threads.length(),
    intervals: trace.slices.length(),
    records: trace.records,
    ignored: trace.ignored,
    problems: trace.problems + rejected + (if overlap { 1 } else { 0 }),
  }
  Ok({
    summary,
    tasks,
    threads,
    graph,
    activity: usage.levels,
    concurrency_us: usage.distribution,
    hotspots: aggregate(tasks),
    warnings,
  })
}
