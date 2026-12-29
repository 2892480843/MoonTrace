///|
fn job(start : Double, duration : Double, command : String) -> @graph.Job {
  { start, duration, command, }
}

///|
test "diamond graph switches branches when the slow branch improves" {
  let input = [
    job(0, 2, "moonc build-package -o ./base.core"),
    job(2, 10, "moonc build-package -i base.mi:base -o a.core"),
    job(2, 8, "moonc build-package -i base.mi -o b.core"),
    job(14, 3, "moonc link-core b.core a.core a.core -o result.js"),
  ]
  guard @graph.infer(input) is Ok(p) else { fail("no plan") }
  assert_eq(p.edges, 4)
  assert_eq(p.length_us, 15.0)
  assert_eq(p.slack_us[2], 2.0)
  assert_eq(p.slack_us[0], 0.0)
  assert_true(p.chain == [0, 1, 3])
  guard p.simulate(1, 50) is Ok(after) else { fail("no forecast") }
  assert_true(after.chain == [0, 2, 3])
  assert_eq(after.saved_us, 2.0)
  assert_eq(p.durations[1], 10.0)
  assert_true(p.simulate(-1, 50) is Err(_))
  assert_true(p.simulate(0, 110) is Err(_))
}

///|
test "quoted Unix and Windows paths and aliases" {
  let input = [
    job(0, 2, "moonc build-package -o 'app lib/a.core'"),
    job(0, 3, "moonc check -o C:\\out\\b.mi"),
    job(3, 1, "moonc check -i app\\ lib/a.mi:a -i C:/out/b.mi:b -o c.mi"),
  ]
  guard @graph.infer(input) is Ok(p) else { fail("no plan") }
  assert_eq(p.edges, 2)
  assert_eq(p.length_us, 4.0)
}

///|
test "cached inputs, duplicate producers and temporal contradictions" {
  let input = [
    job(0, 3, "-o same.mi"),
    job(0, 1, "-o same.mi"),
    job(0, 5, "-o other.mi"),
    job(3, 3, "-i cached.mi -i same.mi -i other.mi"),
  ]
  guard @graph.infer(input) is Ok(p) else { fail("no plan") }
  assert_eq(p.edges, 0)
  assert_eq(p.rejected, 2)
  assert_eq(p.length_us, 5.0)
}

///|
test "ties have zero slack and no unilateral saving" {
  guard @graph.infer([job(0, 4, ""), job(1, 4, "")]) is Ok(p) else {
    fail("no plan")
  }
  assert_eq(p.slack_us[1], 0.0)
  assert_true(p.chain == [0])
  guard p.simulate(0, 100) is Ok(f) else { fail("no forecast") }
  assert_eq(f.saved_us, 0.0)
}

///|
test "unsorted and nonpositive inputs rejected" {
  assert_true(@graph.infer([job(2, 1, ""), job(1, 1, "")]) is Err(_))
  assert_true(@graph.infer([job(1, 0, "")]) is Err(_))
}
