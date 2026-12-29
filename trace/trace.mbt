///|
/// One complete interval. All timings are in microseconds. `command` may
/// contain local paths and is intentionally absent from exported reports.
pub struct Slice {
  name : String
  category : String
  pid : String
  tid : String
  thread : String
  start : Double
  end : Double
  duration : Double
  description : String
  command : String
  depth : Int
  self_us : Double
}

///|
pub struct Trace {
  slices : Array[Slice]
  records : Int
  ignored : Int
  problems : Int
  warnings : Array[String]
  start : Double
  end : Double
}

///|
priv struct Boundary {
  index : Int
  time : Double
  closing : Bool
  fields : Map[String, Json]
}

///|
priv struct Interval {
  begin : Boundary
  end : Double
  thread_id : (String, String)
  mut depth : Int
  mut own : Double
}

///|
priv struct Issues {
  mut count : Int
  examples : Array[String]
}

///|
fn Issues::note(self : Issues, index : Int, reason : String) -> Unit {
  self.count += 1
  if self.examples.length() < 10 {
    self.examples.push("event[\{index}]: \{reason}")
  }
}

///|
fn string_field(fields : Map[String, Json], key : String) -> String {
  match fields.get(key) {
    Some(String(s)) => s
    _ => ""
  }
}

///|
fn argument(fields : Map[String, Json], key : String) -> String {
  match fields.get("args") {
    Some(Object(args)) => string_field(args, key)
    _ => ""
  }
}

///|
fn id(fields : Map[String, Json], key : String) -> String? {
  match fields.get(key) {
    None => Some("0")
    Some(String(s)) => Some(s)
    Some(Number(n, ..)) if !n.is_inf() => Some(n.to_string())
    _ => None
  }
}

///|
/// Reject non-finite values and implausible exponents before subtracting
/// timestamps or accumulating costs.
fn number(fields : Map[String, Json], key : String) -> Double? {
  match fields.get(key) {
    Some(Number(n, ..)) if n.abs() <= 1.0e18 => Some(n)
    _ => None
  }
}

///|
fn pair(
  boundaries : Array[Boundary],
  intervals : Array[Interval],
  thread : (String, String),
  issues : Issues,
) -> Unit {
  boundaries.sort_by(fn(a, b) {
    if a.time == b.time {
      a.index.compare(b.index)
    } else {
      a.time.compare(b.time)
    }
  })
  let open : Array[Boundary] = []
  for point in boundaries {
    if !point.closing {
      open.push(point)
      continue
    }
    guard open.pop() is Some(begin) else {
      issues.note(point.index, "unmatched E")
      continue
    }
    let closing_name = string_field(point.fields, "name")
    if closing_name != "" && closing_name != string_field(begin.fields, "name") {
      issues.note(point.index, "E name differs from most recent B")
    }
    if point.time > begin.time {
      intervals.push({
        begin,
        end: point.time,
        thread_id: thread,
        depth: 0,
        own: 0.0,
      })
    } else {
      issues.note(point.index, "empty B/E interval")
    }
  }
  for b in open {
    issues.note(b.index, "unclosed B")
  }
}

///|
/// Advance a single thread's clock. Only the last-started active slice
/// owns each piece of time, even when malformed X intervals cross.
fn advance(stack : Array[Interval], from : Double, until : Double) -> Unit {
  let mut cursor = from
  while stack.last() is Some(top) {
    let stop = top.end.min(until)
    if stop > cursor {
      top.own += stop - cursor
      cursor = stop
    }
    if top.end > until {
      break
    }
    ignore(stack.pop())
  }
}

///|
fn account(intervals : Array[Interval], issues : Issues) -> Unit {
  // Outermost intervals first at equal timestamps. Source order resolves ties.
  intervals.sort_by(fn(a, b) {
    if a.begin.time != b.begin.time {
      a.begin.time.compare(b.begin.time)
    } else if a.end != b.end {
      b.end.compare(a.end)
    } else {
      a.begin.index.compare(b.begin.index)
    }
  })
  let stacks : Map[(String, String), Array[Interval]] = Map([])
  for slice in intervals {
    let stack = stacks.get_or_init(slice.thread_id, fn() { [] })
    if stack.last() is Some(prev) {
      advance(stack, prev.begin.time, slice.begin.time)
    }
    if stack.last() is Some(parent) && parent.end < slice.end {
      issues.note(slice.begin.index, "crossing intervals on one thread")
    }
    slice.depth = stack.length()
    stack.push(slice)
  }
  for _, stack in stacks {
    if stack.last() is Some(prev) {
      advance(stack, prev.begin.time, 1.0e18)
    }
  }
}

///|
/// Decode the Chrome Trace Event subset used by moon. Accepts a raw event
/// array or an object with traceEvents. Partial data carries diagnostics.
pub fn decode(source : String) -> Result[Trace, String] {
  let value = @json.parse(source) catch {
    err => return Err("Invalid trace JSON: \{err.to_string()}")
  }
  let entries = match value {
    Array(items) | { "traceEvents": Array(items), .. } => items
    _ => return Err("Expected a JSON event array or an object with traceEvents")
  }
  let names : Map[(String, String), String] = Map([])
  let pending : Map[(String, String), Array[Boundary]] = Map([])
  let intervals : Array[Interval] = []
  let issues : Issues = { count: 0, examples: [], }
  let mut ignored = 0
  for index, entry in entries {
    guard entry is Object(fields) else {
      issues.note(index, "expected an event object")
      continue
    }
    let phase = string_field(fields, "ph")
    if phase.is_empty() {
      issues.note(index, "missing ph")
      continue
    }
    if !["B", "E", "X", "M"].contains(phase) {
      ignored += 1
      continue
    }
    let thread = match (id(fields, "pid"), id(fields, "tid")) {
      (Some(pid), Some(tid)) => (pid, tid)
      _ => {
        issues.note(index, "invalid pid or tid")
        continue
      }
    }
    let name = string_field(fields, "name")
    if phase == "M" {
      let label = argument(fields, "name")
      if name == "thread_name" && !label.is_empty() {
        names[thread] = label
      } else {
        ignored += 1
      }
      continue
    }
    guard number(fields, "ts") is Some(time) else {
      issues.note(index, "invalid ts")
      continue
    }
    if phase != "E" && name.trim().is_empty() {
      issues.note(index, "missing name")
      continue
    }
    let begin : Boundary = { index, time, closing: phase == "E", fields, }
    if phase == "X" {
      guard number(fields, "dur") is Some(dur) &&
        time + dur > time &&
        time + dur <= 1.0e18 else {
        issues.note(index, "invalid or nonpositive dur")
        continue
      }
      intervals.push({
        begin,
        end: time + dur,
        thread_id: thread,
        depth: 0,
        own: 0.0,
      })
    } else {
      pending.get_or_init(thread, fn() { [] }).push(begin)
    }
  }
  for thread, points in pending {
    pair(points, intervals, thread, issues)
  }
  if intervals.is_empty() {
    let detail = issues.examples
      .get(0)
      .unwrap_or("no positive-duration X or B/E events")
    return Err("No usable trace intervals: \{detail}")
  }
  account(intervals, issues)
  let start = intervals[0].begin.time
  let mut end = start
  let slices = intervals.map(fn(item) {
    let fields = item.begin.fields
    let (pid, tid) = item.thread_id
    end = end.max(item.end)
    Slice::{
      name: string_field(fields, "name"),
      category: string_field(fields, "cat"),
      pid,
      tid,
      thread: names.get_or_default(item.thread_id, tid),
      start: item.begin.time,
      end: item.end,
      duration: item.end - item.begin.time,
      description: argument(fields, "desc").trim(chars="\" ").to_owned(),
      command: argument(fields, "cmdline"),
      depth: item.depth,
      self_us: item.own,
    }
  })
  Ok({
    slices,
    start,
    end,
    records: entries.length(),
    ignored,
    problems: issues.count,
    warnings: issues.examples,
  })
}
