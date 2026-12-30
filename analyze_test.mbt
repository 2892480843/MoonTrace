///|
let build =
  #|[
  #| {"ph":"X","name":"run_build","ts":100,"dur":10000},
  #| {"ph":"B","name":"n2.task","tid":1,"ts":1100,
  #|  "args":{"desc":"\"build foo/a (js)\"","cmdline":"moonc build-package -o /private/a.core"}},
  #| {"ph":"X","name":"task.exec","tid":1,"ts":1110,"dur":3980},
  #| {"ph":"E","tid":1,"ts":5100},
  #| {"ph":"X","name":"n2.task","tid":2,"ts":2100,"dur":3000,
  #|  "args":{"desc":"check foo/b (js)"}},
  #| {"ph":"X","name":"n2.task","tid":3,"ts":5100,"dur":4000,
  #|  "args":{"desc":"link foo/app (js)","cmdline":"moonc link-core /private/a.core -o app.js"}}
  #|]

///|
test "worker view skips nested exec, measures full wall time, not just jobs" {
  guard @moontrace.analyze(build) is Ok(r) else { fail("bad trace") }
  assert_eq(r.summary.wall_us, 10000.0)
  assert_eq(r.summary.work_us, 11000.0)
  assert_eq(r.summary.idle_us, 2000.0)
  assert_eq(r.summary.average, 1.1)
  assert_eq(r.summary.peak, 2)
  assert_eq(r.tasks.length(), 3)
  assert_eq(r.tasks[0].label, "a")
  assert_eq(r.tasks[0].start_us, 1000.0)
  assert_eq(r.activity.length(), 4)
  assert_eq(r.activity[2].active, 1)
  guard r.graph is Some(g) else { fail("no plan") }
  assert_eq(g.length_us, 8000.0)
  assert_false(r.to_json().stringify().contains("/private/"))
}

///|
test "full projection charges self time once per thread" {
  guard @moontrace.analyze(build, all_events=true) is Ok(r) else {
    fail("bad trace")
  }
  assert_eq(r.summary.work_us, 21000.0)
  assert_eq(r.summary.idle_us, 0.0)
  assert_eq(r.summary.peak, 3)
  assert_eq(r.tasks[1].self_us, 20.0)
  assert_true(r.graph is None)
  guard @moontrace.analyze(build) is Ok(j) else { fail("bad trace") }
  assert_true(@moontrace.compare(r, j) is Err(_))
}

///|
test "delta align repeated names despite different threads, added and removed items" {
  let before =
    #|[{"ph":"X","name":"a","ts":0,"dur":4},
    #| {"ph":"X","name":"gone","ts":4,"dur":6}]
  let after =
    #|[{"ph":"X","name":"a","tid":2,"ts":0,"dur":4},
    #| {"ph":"X","name":"a","tid":3,"ts":0,"dur":6},
    #| {"ph":"X","name":"new","ts":8,"dur":4}]
  guard @moontrace.analyze(before) is Ok(a) &&
    @moontrace.analyze(after) is Ok(b) else {
    fail("bad trace")
  }
  guard @moontrace.compare(a, b) is Ok(c) else { fail("bad comparison") }
  assert_eq(c.growth, 20.0)
  assert_eq(c.changes[0].after_count, 2)
  assert_true(c.changes[0].percent == Some(150.0))
  assert_true(c.changes[1].percent is None)
  assert_eq(c.changes[2].delta_us, -6.0)
  assert_true(
    @moontrace.evaluate(b, Some(c), max_growth=20, max_ms=0.012) is Ok([]),
  )
  assert_true(
    @moontrace.evaluate(b, Some(c), max_growth=19, max_ms=0.011) is Ok([_, _]),
  )
  assert_true(@moontrace.evaluate(b, None, max_growth=0) is Err(_))
}

///|
test "budget does not accept a partial trace" {
  let bad =
    #|[{"ph":"X","name":"a","ts":0,"dur":4},{"ph":"E","ts":10}]
  guard @moontrace.analyze(bad) is Ok(r) else { fail("no trace") }
  assert_true(@moontrace.evaluate(r, None) is Ok([]))
  assert_true(@moontrace.evaluate(r, None, max_ms=1000) is Err(_))
  assert_true(@moontrace.evaluate(r, None, strict=true) is Err(_))
}

///|
test "overlapping worker jobs fall back to intervals and a strict diagnostic" {
  let input =
    #|[{"ph":"X","name":"n2.task","ts":1,"dur":8},
    #| {"ph":"X","name":"n2.task","ts":2,"dur":4}]
  guard @moontrace.analyze(input) is Ok(r) else { fail("bad trace") }
  assert_eq(r.summary.mode, "events")
  assert_eq(r.summary.problems, 1)
  assert_eq(r.summary.work_us, 8.0)
  assert_eq(r.tasks[0].self_us, 4.0)
  assert_true(@moontrace.evaluate(r, None, strict=true) is Err(_))
}

///|
test "same relative artifact paths in two processes are separate" {
  let input =
    #|[{"ph":"X","name":"n2.task","pid":1,"ts":0,"dur":3,"args":{"cmdline":"-o lib.mi"}},
    #| {"ph":"X","name":"n2.task","pid":2,"ts":0,"dur":2,"args":{"cmdline":"-o lib.mi"}},
    #| {"ph":"X","name":"n2.task","pid":2,"ts":2,"dur":4,"args":{"cmdline":"-i lib.mi"}}]
  guard @moontrace.analyze(input) is Ok(r) && r.graph is Some(g) else {
    fail("no plan")
  }
  assert_eq(g.edges, 1)
  assert_eq(g.rejected, 0)
  assert_true(g.chain == [1, 2])
}

///|
test "zero self time in baseline has no percent" {
  let original =
    #|[{"ph":"X","ts":0,"dur":10,"name":"parent"},
    #| {"ph":"X","ts":0,"dur":10,"name":"child"}]
  let current =
    #|[{"ph":"X","ts":0,"dur":10,"name":"parent"}]
  guard @moontrace.analyze(original) is Ok(a) &&
    @moontrace.analyze(current) is Ok(b) &&
    @moontrace.compare(a, b) is Ok(diff) else {
    fail("comparison failed")
  }
  assert_eq(diff.changes[0].before_count, 1)
  assert_eq(diff.changes[0].before_us, 0.0)
  assert_true(diff.changes[0].percent is None)
}

///|
test "distribution includes driver setup, tail and adjacent worker transitions" {
  guard @moontrace.analyze(build) is Ok(r) else { fail("bad trace") }
  assert_true(r.concurrency_us == [2000.0, 5000.0, 3000.0])
  assert_true(@moontrace.markdown(r, None).contains("| 1 | 5 | 50% |"))
}

///|
test "simultaneous workers can skip intermediate levels" {
  let source =
    #|[{"name":"a","ph":"X","ts":5,"dur":0.5,"tid":1},
    #| {"name":"b","ph":"X","ts":5,"dur":0.5,"tid":2}]
  guard @moontrace.analyze(source) is Ok(r) else { fail("bad trace") }
  assert_true(r.concurrency_us == [0.0, 0.0, 0.5])
}

///|
test "task budget catches cumulative growth hidden by parallel work" {
  let before =
    #|[{"ph":"X","name":"a","ts":0,"dur":400},
    #| {"ph":"X","name":"long","tid":1,"ts":0,"dur":5000}]
  let after =
    #|[{"ph":"X","name":"a","ts":0,"dur":600},
    #| {"ph":"X","name":"a","tid":2,"ts":0,"dur":500},
    #| {"ph":"X","name":"long","tid":1,"ts":0,"dur":5000},
    #| {"ph":"X","name":"new","tid":3,"ts":0,"dur":3000}]
  guard @moontrace.analyze(before) is Ok(a) &&
    @moontrace.analyze(after) is Ok(b) &&
    @moontrace.compare(a, b) is Ok(c) else {
    fail("comparison")
  }
  assert_true(
    @moontrace.evaluate(b, Some(c), max_growth=0, max_task_delta_ms=0.7)
    is Ok([]),
  )
  assert_true(
    @moontrace.evaluate(b, Some(c), max_task_delta_ms=0.6999) is Ok([_]),
  )
  assert_true(@moontrace.evaluate(b, None, max_task_delta_ms=0) is Err(_))
  assert_true(@moontrace.evaluate(b, Some(c), max_task_delta_ms=-1) is Err(_))
}
