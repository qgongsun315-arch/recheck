///|
fn complete() -> Suite {
  suite([trial(0), trial(1), trial(2), trial(3)])
}

///|
fn broken(mask : Int32) -> Suite {
  let s = complete()
  let t = s.cases[mask]
  s.cases[mask] = { ..t, incremental: { ..t.incremental, values: [0.0], }, }
  s
}

///|
test "certifies recoveries and distinguishes reverse regression" {
  let x = contrast(broken(1), complete())
  assert_eq(x.status, "recovered")
  assert_eq(x.compared, 4)
  assert_eq(x.recovered[0], 1)
  assert_eq(contrast(complete(), broken(1)).status, "regression")
  assert_eq(contrast(complete(), complete()).status, "unchanged")
  assert_eq(contrast(broken(2), broken(2)).status, "unresolved")
}

///|
test "one fix does not cancel a new failure" {
  let r = contrast(broken(1), broken(2))
  assert_eq(r.status, "regression")
  assert_eq(r.recovered[0], 1)
  assert_eq(r.regressed[0], 2)
}

///|
test "do not credit missing controls or moving tolerances" {
  let a = broken(1)
  let b = complete()
  assert_eq(contrast(a, { ..b, abs_tol: [5.0], }).reason, "layout")
  assert_eq(contrast(a, { ..b, edits: ["B", "A"], }).reason, "layout")
  assert_eq(contrast(a, suite([trial(0)])).reason, "coverage")
  assert_eq(contrast(a, suite([trial(1)])).reason, "invalid-after")
  let t = b.cases[1]
  let changed = { ..t.incremental, input: "other", }
  b.cases[1] = {
    ..t,
    incremental: changed,
    clean_a: changed,
    clean_b: changed,
  }
  assert_eq(contrast(a, b).reason, "inputs")
}

///|
test "reference changes and near-tolerance flips are ambiguous" {
  let b = complete()
  let t = b.cases[1]
  let changed = obs(1.5, "v1")
  b.cases[1] = {
    ..t,
    incremental: changed,
    clean_a: changed,
    clean_b: changed,
  }
  assert_eq(contrast(broken(1), b).reason, "references")
  let nearby = obs(1.125, "v1")
  b.cases[1] = {
    ..t,
    incremental: obs(1.25, "v1"),
    clean_a: nearby,
    clean_b: nearby,
  }
  assert_eq(contrast(broken(1), b).reason, "boundary")
}

///|
test "strict pair decoder" {
  let malformed = compare_runs("null", "{}")
  assert_true(malformed.contains("inconclusive"))
  assert_true(malformed.contains("decode"))
  let a = @json.to_json(broken(2)).stringify()
  let b = @json.to_json(complete()).stringify()
  assert_true(compare_runs(a, b).contains("recovered"))
}
