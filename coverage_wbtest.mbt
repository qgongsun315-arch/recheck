///|
test "a second copy of AB cannot stand in for evidence about A" {
  let ab = trial(3)
  let a = { ..ab, mask: 1, }
  for rows in [[trial(0), a, trial(2), ab], [ab, trial(2), a, trial(0)]] {
    let r = analyze(suite(rows)).unwrap()
    assert_eq(r.table, "=?=?")
    assert_eq(r.status, "incomplete")
    assert_eq(r.inconclusive, 2)
    assert_eq(r.findings[1].status, "duplicate-input")
    assert_eq(r.findings[3].status, "duplicate-input")
    assert_eq(contrast(suite(rows), complete()).status, "inconclusive")
  }
}

///|
test "duplicate snapshots cannot certify a passing superset" {
  let s = broken(1)
  s.cases[3] = { ..trial(2), mask: 3, }
  let r = analyze(s).unwrap()
  assert_eq(r.table, "=S??")
  assert_eq(r.masking, -1)
  assert_eq(r.counterexamples[0].nearest_pass, -1)
}
