///|
test "nanosecond-size integers cannot silently collapse into an equal pair" {
  let s = complete()
  let high = obs(1700000000000000000.0, "v1")
  let high_alt = obs(1700000000000000001.0, "v1")
  s.cases[1] = {
    ..trial(1),
    incremental: high,
    clean_a: high_alt,
    clean_b: high_alt,
  }
  let r = analyze(s).unwrap()
  assert_eq(r.status, "incomplete")
  assert_eq(r.findings[1].status, "unsafe-magnitude")
  assert_true(analyze({ ..s, abs_tol: [9007199254740992.0], }) is None)
}

///|
test "large identifiers keep exact identity in states" {
  let s = complete()
  let a = { ..obs(1.0, "v1"), states: ["1700000000000000000"], }
  let b = { ..a, states: ["1700000000000000001"], }
  s.cases[1] = { ..trial(1), incremental: a, clean_a: b, clean_b: b, }
  let r = analyze(s).unwrap()
  assert_eq(r.table, "=D==")
  assert_true(r.findings[1].state_changed)
}

///|
test "metadata cannot use blank or padded keys to evade identity checks" {
  let s = complete()
  assert_true(analyze({ ..s, fields: ["  "], }) is None)
  assert_true(analyze({ ..s, edits: ["A", "A "], }) is None)
  let key = obs(1.0, " \t")
  s.cases[1] = { ..trial(1), incremental: key, clean_a: key, clean_b: key, }
  assert_eq(analyze(s).unwrap().status, "incomplete")
  let t = trial(0)
  let v = { ..t.base, context: " ", }
  let b = suite([{ mask: 0, base: v, incremental: v, clean_a: v, clean_b: v, }])
  assert_eq(analyze(b).unwrap().status, "invalid-control")
}
