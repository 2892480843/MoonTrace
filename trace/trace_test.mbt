///|
test "reorder before matching, isolate processes and resolve late metadata" {
  let input =
    #|{"traceEvents":[
    #| {"ph":"E","ts":11.25,"tid":3,"pid":1},
    #| {"ph":"B","ts":1,"tid":3,"pid":1,"name":"outer"},
    #| {"ph":"B","ts":1,"tid":3,"pid":2,"name":"other"},
    #| {"ph":"X","ts":2,"dur":3,"tid":3,"pid":1,"name":"inner"},
    #| {"ph":"X","ts":3,"dur":1,"tid":3,"pid":1,"name":"leaf"},
    #| {"ph":"E","ts":5,"tid":3,"pid":2},
    #| {"ph":"M","pid":1,"tid":3,"name":"thread_name","args":{"name":"driver"}},
    #| {"ph":"i","ts":99,"name":"log"}
    #|]}
  guard @trace.decode(input) is Ok(t) else { fail("failed to decode") }
  assert_eq(t.records, 8)
  assert_eq(t.ignored, 1)
  assert_eq(t.problems, 0)
  assert_eq(t.end - t.start, 10.25)
  assert_eq(t.slices[0].thread, "driver")
  assert_eq(t.slices[0].self_us, 7.25)
  assert_eq(t.slices[1].self_us, 4.0)
  assert_eq(t.slices[2].self_us, 2.0)
  assert_eq(t.slices[3].depth, 2)
}

///|
test "equal endpoints, LIFO and adjacent siblings" {
  let input =
    #|[{"ph":"B","name":"outer","ts":0},
    #| {"ph":"B","name":"inner","ts":0},
    #| {"ph":"E","ts":5},{"ph":"E","ts":5},
    #| {"ph":"X","ts":5,"dur":1,"name":"last"}]
  guard @trace.decode(input) is Ok(t) else { fail("failed to decode") }
  assert_eq(t.slices[0].name, "outer")
  assert_eq(t.slices[0].self_us, 0.0)
  assert_eq(t.slices[1].self_us, 5.0)
  assert_eq(t.slices[2].depth, 0)
}

///|
test "malformed records are diagnosed without dropping good slices" {
  let input =
    #|[false,{},{"ph":"X","name":"bad","dur":-1,"ts":1},
    #| {"ph":"E","ts":1},{"ph":"B","ts":2,"name":"unclosed"},
    #| {"ph":"X","ts":1,"dur":1,"name":"ok"},
    #| {"ph":"X","ts":null,"name":"bad"},{"ph":"X","pid":true},
    #| {"ph":"X","ts":1,"dur":5},{"ph":"X","name":"z","ts":0,"dur":0},
    #| 1,2,3]
  guard @trace.decode(input) is Ok(t) else { fail("failed to decode") }
  assert_eq(t.slices.length(), 1)
  assert_eq(t.problems, 12)
  assert_eq(t.warnings.length(), 10)
}

///|
test "crossing intervals never double-count time on one thread" {
  let input =
    #|[{"ph":"X","ts":0,"dur":10,"name":"x"},
    #| {"ph":"X","ts":4,"dur":10,"name":"y"},
    #| {"ph":"X","ts":6,"dur":2,"name":"z"}]
  guard @trace.decode(input) is Ok(t) else { fail("failed to decode") }
  assert_eq(t.problems, 1)
  assert_eq(t.slices[0].self_us, 4.0)
  assert_eq(t.slices[1].self_us, 8.0)
  assert_eq(t.slices[2].self_us, 2.0)
}

///|
test "bad roots and empty traces do not invent durations" {
  for input in ["[", "null", "[]", "{}", "[{\"ph\":\"B\"}]"] {
    assert_true(@trace.decode(input) is Err(_))
  }
}
