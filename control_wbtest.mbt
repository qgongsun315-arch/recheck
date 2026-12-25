///|
test "control must also agree directly with the unchanged baseline" {
  let s = complete()
  let z = trial(0)
  let mid = obs(0.125, "v0")
  s.cases[0] = {
    ..z,
    incremental: obs(0.25, "v0"),
    clean_a: mid,
    clean_b: mid,
  }
  let r = analyze(s).unwrap()
  assert_eq(r.status, "invalid-control")
  assert_eq(r.findings[0].status, "baseline-drift")
  assert_eq(contrast(s, complete()).reason, "coverage")
}

///|
test "a control exactly on its absolute tolerance is allowed" {
  let s = complete()
  s.cases[0] = { ..trial(0), incremental: obs(0.125, "v0"), }
  assert_eq(analyze(s).unwrap().status, "match")
}
