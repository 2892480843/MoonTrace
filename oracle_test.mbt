///|
/// Reference model using a 12 by 3 boolean occupancy grid. This is slower
/// than an endpoint sweep but independent of its implementation.
test "union, concurrency and self time match discrete occupancy for 128 traces" {
  for seed in 0..<128 {
    let cells = Array::makei(12, _ => Array::make(3, false))
    let events : Array[Json] = []
    for i in 0..<9 {
      let tid = ((seed >> (i % 4)) + i) % 3
      let t = (seed * (i + 1) + i * i) % 10
      let length = 1 + (seed + 5 * i) % (12 - t)
      for tick in t..<(t + length) {
        cells[tick][tid] = true
      }
      events.push(
        Json::object({
          "ph": Json::string("X"),
          "name": Json::string("slice-\{i}"),
          "tid": tid.to_json(),
          "ts": t.to_json(),
          "dur": length.to_json(),
        }),
      )
    }
    let input = Json::array(events).stringify()
    guard @moontrace.analyze(input) is Ok(report) else {
      fail("bad grid input")
    }
    let mut busy = 0
    let mut work = 0
    let mut peak = 0
    let reference = Array::make(4, 0.0)
    for tick in cells {
      let n = tick.filter(v => v).length()
      if n > 0 {
        reference[n] += 1.0
        busy += 1
      }
      work += n
      peak = peak.max(n)
    }
    let sum = report.tasks.fold(init=0.0, (total, task) => total + task.self_us)
    assert_eq(report.summary.busy_us, busy.to_double())
    assert_eq(report.summary.work_us, work.to_double())
    reference[0] = report.summary.wall_us - busy.to_double()
    assert_eq(report.concurrency_us.length(), peak + 1)
    for n, us in report.concurrency_us {
      assert_eq(us, reference[n])
    }
    assert_eq(report.summary.peak, peak)
    assert_eq(sum, work.to_double())
  }
}

///|
test "untrusted labels cannot break a Markdown table or inject HTML" {
  let input =
    #|[{"ph":"X","name":"<b>evil</b>|x\n[ref](uri)","ts":1,"dur":10}]
  guard @moontrace.analyze(input) is Ok(report) else { fail("bad trace") }
  let md = @moontrace.markdown(report, None)
  assert_true(md.contains("&lt;b&gt;evil&lt;/b&gt;&#124;x "))
  assert_false(md.contains("[ref]("))
}

///|
test "select the longest invocation within each hotspot" {
  let input =
    #|[{"ph":"X","name":"foo","ts":3,"dur":4},
    #| {"ph":"X","name":"foo","ts":8,"dur":8},
    #| {"ph":"X","name":"foo","ts":16,"dur":1}]
  guard @moontrace.analyze(input) is Ok(report) else { fail("bad trace") }
  let h = report.hotspots[0]
  assert_eq(h.worst_id, 1)
  assert_eq(h.max_us, 8.0)
  assert_eq(h.count, 3)
  assert_eq(h.self_us, 13.0)
}
