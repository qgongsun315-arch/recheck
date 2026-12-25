///|
fn obs(v : Double, key : String) -> Observation {
  { input: key, context: "fixture", exit_code: 0, states: ["ok"], values: [v], }
}

///|
fn trial(mask : Int32) -> Trial {
  let base = obs(0.0, "v0")
  let r = obs(mask.to_double(), "v" + mask.to_string())
  { mask, base, incremental: r, clean_a: r, clean_b: r, }
}

///|
fn suite(cases : Array[Trial]) -> Suite {
  {
    schema: "recheck/v2",
    edits: ["A", "B"],
    fields: ["x"],
    samples: 1,
    abs_tol: [0.125],
    cases,
  }
}

///|
test "full pass cannot hide single edit failure" {
  let t = trial(1)
  let r = analyze(
    suite([trial(3), trial(0), trial(2), { ..t, incremental: obs(0.0, "v1"), }]),
  ).unwrap()
  assert_eq(r.table, "=S==")
  assert_eq(r.minimum_proven, true)
  assert_eq(r.masking, 3)
  assert_eq(r.findings[1].first, 0)
}

///|
test "budget never silently becomes coverage" {
  let t = trial(3)
  let r = analyze(suite([trial(0), { ..t, incremental: obs(1.0, "v3"), }])).unwrap()
  assert_eq(r.table, "=??D")
  assert_eq(r.minimum_proven, false)
  assert_eq(r.missing, 2)
  assert_eq(analyze(suite([trial(0), trial(1)])).unwrap().status, "incomplete")
}

///|
test "reject duplicate, negative, out-of-range, missing control and reused input" {
  for
    rows in [
      [trial(0), trial(0)],
      [trial(0), trial(-1)],
      [trial(0), trial(4)],
      [trial(1)],
    ] {
    assert_true(analyze(suite(rows)) is None)
  }
  let reused = { ..trial(0), mask: 1, }
  assert_eq(
    analyze(suite([trial(0), reused])).unwrap().findings[1].status,
    "input-mismatch",
  )
}

///|
test "two references avoid a nontransitive tolerance pass" {
  let t = trial(1)
  let pair = { ..t, clean_b: obs(1.125, "v1"), incremental: obs(0.875, "v1"), }
  let r = analyze(suite([trial(0), pair])).unwrap()
  assert_eq(r.table, "=D??")
  assert_eq(r.findings[1].peak, 0.25)
  let u = analyze(suite([trial(0), { ..t, clean_b: obs(1.25, "v1"), }])).unwrap()
  assert_eq(u.status, "incomplete")
  assert_eq(u.inconclusive, 1)
  assert_eq(u.findings[1].status, "unstable")
}

///|
test "control must pass" {
  let z = trial(0)
  let r = analyze(suite([{ ..z, incremental: obs(2.0, "v0"), }, trial(1)])).unwrap()
  assert_eq(r.status, "invalid-control")
  assert_eq(r.witness, -2)
}

///|
test "metadata, shape and execution failures do not certify agreement" {
  let t = trial(1)
  let x = t.incremental
  let errs = [
    ({ ..x, exit_code: 5, }, "execution-error"),
    ({ ..x, context: "other", }, "context-mismatch"),
    ({ ..x, input: "wrong", }, "input-mismatch"),
    ({ ..x, values: [], }, "bad-shape"),
    ({ ..x, values: [0.0 / 0.0], }, "nonfinite"),
  ]
  for item in errs {
    let (sample, reason) = item
    let r = analyze(suite([trial(0), { ..t, incremental: sample, }])).unwrap()
    assert_eq(r.findings[1].status, reason)
    assert_eq(r.status, "incomplete")
  }
  let drift = { ..t, base: obs(2.0, "v0"), }
  assert_eq(
    analyze(suite([trial(0), drift])).unwrap().findings[1].status,
    "baseline-drift",
  )
}

///|
test "state mismatch with identical numbers" {
  let t = trial(1)
  let bad = { ..t, incremental: { ..t.incremental, states: ["wrong"], }, }
  let r = analyze(suite([trial(0), bad])).unwrap()
  assert_eq(r.table, "=D??")
  assert_true(r.findings[1].state_changed)
}

///|
test "reject bad layout and malformed input" {
  let s = suite([trial(0)])
  assert_true(analyze({ ..s, abs_tol: [-1.0], }) is None)
  assert_true(analyze({ ..s, samples: 0, }) is None)
  assert_true(analyze({ ..s, edits: ["A", "A"], }) is None)
  assert_true(analyze({ ..s, fields: [], }) is None)
  let invalid = "{\"status\":\"invalid-evidence\"}"
  assert_eq(review("{}"), invalid)
  assert_eq(review("["), invalid)
  let raw = @json.to_json(s).stringify()
  assert_true(review(raw) != invalid)
  assert_eq(review("{\"samples\":1," + raw[1:].to_owned()), invalid)
}

///|
test "planner covers subsets once and respects the budget" {
  assert_eq(budget_plan(3, 6), "[0,7,1,2,4,3]")
  assert_eq(budget_plan(17, 1), "[]")
  assert_eq(budget_plan(2, 0), "[]")
  for k in 1..<=9 {
    let n = 1 << k
    let all = plan(k, n + 1)
    assert_eq(all.length(), n)
    let seen = Array::make(n, false)
    for mask in all {
      assert_false(seen[mask])
      seen[mask] = true
    }
  }
}
