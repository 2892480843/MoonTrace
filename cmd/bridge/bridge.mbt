///|
/// Per-worker state. A failed import never replaces the last usable report.
let current : Ref[@core.Report?] = Ref(None)

///|
let baseline : Ref[@core.Report?] = Ref(None)

///|
fn error_json(message : String) -> String {
  Json::object({ "error": Json::string(message) }).stringify()
}

///|
pub fn load_trace(source : String, slot : Int, all : Int) -> String {
  match @core.analyze(source, all_events=all != 0) {
    Err(e) => error_json(e)
    Ok(r) => {
      if slot == 0 {
        current.val = Some(r)
      } else {
        baseline.val = Some(r)
      }
      r.to_json().stringify()
    }
  }
}

///|
fn comparison() -> Result[@core.Comparison, String] {
  match (baseline.val, current.val) {
    (Some(a), Some(b)) => @core.compare(a, b)
    _ => Err("Missing trace or baseline")
  }
}

///|
pub fn diff() -> String {
  match comparison() {
    Ok(c) => c.to_json().stringify()
    Err(e) => error_json(e)
  }
}

///|
pub fn simulate(id : Int, percent : Double) -> String {
  guard current.val is Some(report) && report.graph is Some(plan) else {
    return error_json("No worker dependency graph")
  }
  match plan.simulate(id, percent) {
    Ok(forecast) => forecast.to_json().stringify()
    Err(e) => error_json(e)
  }
}

///|
fn optional_comparison(
  with_baseline : Int,
) -> Result[@core.Comparison?, String] {
  if with_baseline == 0 {
    return Ok(None)
  }
  comparison().map(fn(c) { Some(c) })
}

///|
pub fn gate(
  with_baseline : Int,
  duration : Double,
  growth : Double,
  strict : Int,
) -> String {
  gate_with_tasks(with_baseline, duration, growth, strict, -1)
}

///|
pub fn gate_with_tasks(
  with_baseline : Int,
  duration : Double,
  growth : Double,
  strict : Int,
  task_delta : Double,
) -> String {
  guard current.val is Some(report) else { return error_json("Missing trace") }
  let c = match optional_comparison(with_baseline) {
    Err(e) => return error_json(e)
    Ok(value) => value
  }
  let max_ms = if duration == -1 { None } else { Some(duration) }
  let max_growth = if growth == -1 { None } else { Some(growth) }
  let max_task_delta_ms = if task_delta == -1 { None } else { Some(task_delta) }
  match
    @core.evaluate(
      report,
      c,
      max_ms?,
      max_growth?,
      max_task_delta_ms?,
      strict=strict != 0,
    ) {
    Ok(failures) => Json::object({ "failures": failures.to_json() }).stringify()
    Err(e) => error_json(e)
  }
}

///|
pub fn markdown(with_baseline : Int) -> String {
  guard current.val is Some(report) else { return error_json("Missing trace") }
  match optional_comparison(with_baseline) {
    Err(e) => error_json(e)
    Ok(c) =>
      Json::object({ "text": Json::string(@core.markdown(report, c)) }).stringify()
  }
}
