///|
/// Enumerate paths by nonempty subsets of four topologically ordered
/// vertices. A subset is a path exactly when every adjacent pair is an edge.
fn enumerate(
  adjacent : Array[Array[Bool]],
  costs : Array[Double],
) -> (Double, Array[Double]) {
  let through = Array::make(4, 0.0)
  let mut best = 0.0
  for mask in 1..<16 {
    let mut previous = -1
    let mut sum = 0.0
    let mut valid = true
    for id in 0..<4 {
      if (mask & (1 << id)) == 0 {
        continue
      }
      if previous >= 0 && !adjacent[previous][id] {
        valid = false
        break
      }
      previous = id
      sum += costs[id]
    }
    if valid {
      best = best.max(sum)
      for id in 0..<4 {
        if (mask & (1 << id)) != 0 {
          through[id] = through[id].max(sum)
        }
      }
    }
  }
  (best, through)
}

///|
test "all 64 ordered four-node DAGs agree with exhaustive path enumeration" {
  let costs : Array[Double] = [7, 3, 5, 4]
  for mask in 0..<64 {
    let adjacent = Array::makei(4, _ => Array::make(4, false))
    let jobs : Array[@graph.Job] = []
    let mut bit = 0
    let mut edges = 0
    for id in 0..<4 {
      let mut cmd = "moonc check -o pkg\{id}.mi"
      for p in 0..<id {
        if (mask & (1 << bit)) != 0 {
          adjacent[p][id] = true
          cmd += " -i pkg\{p}.mi:pkg\{p}"
          edges += 1
        }
        bit += 1
      }
      jobs.push({
        start: (id * 10).to_double(),
        duration: costs[id],
        command: cmd,
      })
    }
    guard @graph.infer(jobs) is Ok(plan) else { fail("invalid plan") }
    let (best, through) = enumerate(adjacent, costs)
    assert_eq(plan.edges, edges)
    assert_eq(plan.length_us, best)
    for id in 0..<4 {
      assert_eq(plan.slack_us[id], best - through[id])
      for percent in [0.0, 50.0, 100.0] {
        let next = costs.copy()
        next[id] = next[id] * (1.0 - percent / 100.0)
        let (new_best, _) = enumerate(adjacent, next)
        guard plan.simulate(id, percent) is Ok(prediction) else {
          fail("invalid forecast")
        }
        assert_eq(prediction.length_us, new_best)
        assert_eq(prediction.saved_us, best - new_best)
      }
    }
  }
}
