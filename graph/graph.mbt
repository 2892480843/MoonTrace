///|
/// Jobs must be sorted by start time. Time is measured in microseconds.
pub(all) struct Job {
  start : Double
  duration : Double
  command : String
}

///|
/// Dependencies are indexed by consumer. Only observed artifact matches
/// that agree with the execution order are included.
pub struct Plan {
  parents : Array[Array[Int]]
  durations : Array[Double]
  edges : Int
  rejected : Int
  chain : Array[Int]
  length_us : Double
  slack_us : Array[Double]
} derive(ToJson)

///|
pub struct Forecast {
  chain : Array[Int]
  length_us : Double
  saved_us : Double
} derive(ToJson)

///|
priv struct Path {
  length : Double
  chain : Array[Int]
  prefix : Array[Double]
}

///|
/// Dynamic programming in topological order. Ties keep the earliest job.
fn longest(parents : Array[Array[Int]], costs : Array[Double]) -> Path {
  let prefix = Array::make(costs.length(), 0.0)
  let prev = Array::make(costs.length(), -1)
  let mut last = -1
  let mut length = 0.0
  for id, cost in costs {
    let mut before = 0.0
    for parent in parents[id] {
      if prefix[parent] > before {
        before = prefix[parent]
        prev[id] = parent
      }
    }
    prefix[id] = before + cost
    if prefix[id] > length {
      length = prefix[id]
      last = id
    }
  }
  let chain : Array[Int] = []
  while last >= 0 {
    chain.push(last)
    last = prev[last]
  }
  { length, chain: chain.rev(), prefix, }
}

///|
/// Longest path through a job = prefix to it + longest downstream suffix.
/// Slack is independent of which representative path won a tie.
fn slacks(
  parents : Array[Array[Int]],
  durations : Array[Double],
  path : Path,
) -> Array[Double] {
  let suffix = Array::make(durations.length(), 0.0)
  for id = durations.length() - 1; id >= 0; id = id - 1 {
    let cost = durations[id]
    for parent in parents[id] {
      suffix[parent] = suffix[parent].max(cost + suffix[id])
    }
  }
  path.prefix.mapi(fn(i, p) {
    let gap = path.length - p - suffix[i]
    if gap.abs() < 1.0e-6 {
      0.0
    } else {
      gap.max(0.0)
    }
  })
}

///|
/// Match exact artifact paths across the observed jobs. Missing producers
/// are normal for cached artifacts. Ambiguous or impossible edges are
/// counted as rejected rather than guessed.
pub fn infer(
  jobs : Array[Job],
  processes? : Array[String],
) -> Result[Plan, String] {
  let scopes = processes.unwrap_or(Array::make(jobs.length(), ""))
  if scopes.length() != jobs.length() {
    return Err("Expected one process identifier per job")
  }
  let producers : Map[(String, String), Int] = Map([])
  let reads : Array[Array[String]] = []
  let durations : Array[Double] = []
  for id, job in jobs {
    if !(job.duration > 0.0 &&
      job.duration <= 1.0e18 &&
      job.start.abs() <= 1.0e18) ||
      (id > 0 && jobs[id - 1].start > job.start) {
      return Err("Job \{id} has invalid timing or is out of order")
    }
    let (inputs, outputs) = artifacts(job.command)
    reads.push(inputs)
    durations.push(job.duration)
    for output in outputs {
      if output.is_empty() {
        continue
      }
      let key = (scopes[id], output)
      if producers.get(key).unwrap_or(id) == id {
        producers[key] = id
      } else {
        producers[key] = -1
      }
    }
  }
  let mut edges = 0
  let mut rejected = 0
  let parents : Array[Array[Int]] = []
  for id, inputs in reads {
    let unique : Map[Int, Bool] = Map([])
    for input in inputs {
      guard producers.get((scopes[id], input)) is Some(parent) else { continue }
      if parent < 0 ||
        parent >= id ||
        jobs[parent].start + jobs[parent].duration > jobs[id].start + 1.0e-6 {
        rejected += 1
        continue
      }
      unique[parent] = true
    }
    let deps = unique.keys().to_array()
    deps.sort()
    parents.push(deps)
    edges += deps.length()
  }
  let path = longest(parents, durations)
  Ok({
    parents,
    durations,
    edges,
    rejected,
    chain: path.chain,
    length_us: path.length,
    slack_us: slacks(parents, durations, path),
  })
}

///|
/// Recompute the dependency bound after reducing one task's duration by a
/// percentage. A different branch can become critical. No wall-time promise.
pub fn Plan::simulate(
  self : Plan,
  id : Int,
  reduction : Double,
) -> Result[Forecast, String] {
  if id < 0 ||
    id >= self.durations.length() ||
    !(reduction >= 0.0 && reduction <= 100.0) {
    return Err("Expected an existing job and a reduction from 0 to 100")
  }
  let costs = self.durations.copy()
  costs[id] = costs[id] * (1.0 - reduction / 100.0)
  let next = longest(self.parents, costs)
  Ok({
    chain: next.chain,
    length_us: next.length,
    saved_us: self.length_us - next.length,
  })
}

///|
pub extend Plan with ToJson::{to_json}

///|
pub extend Forecast with ToJson::{to_json}
