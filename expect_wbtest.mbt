///|
fn fixture_spec() -> Expectations {
  let cases = []
  for mask in 0..<4 {
    cases.push(ExpectedCase::{
      mask,
      input: "v" + mask.to_string(),
      states: ["ok"],
      values: [mask.to_double()],
    })
  }
  {
    schema: "recheck/expect-v1",
    context: "fixture",
    edits: ["A", "B"],
    fields: ["x"],
    samples: 1,
    abs_tol: [0.125],
    cases,
  }
}

///|
test "all three builds can miss the same requirement" {
  let s = complete()
  let spec = fixture_spec()
  assert_eq(check_expected(s, spec).status, "verified")
  let stale = obs(0.0, "v1")
  s.cases[1] = {
    ..trial(1),
    incremental: stale,
    clean_a: stale,
    clean_b: stale,
  }
  assert_eq(analyze(s).unwrap().status, "match")
  let r = check_expected(s, spec)
  assert_eq(r.status, "violated")
  assert_eq(r.compared, 4)
  assert_eq(r.failed, 1)
  assert_eq(r.shared_misses, 1)
  assert_eq(r.outputs_differ, 0)
  let x = r.examples[0]
  assert_true(x.incremental_wrong && x.clean_a_wrong && x.clean_b_wrong)
  assert_false(x.base_wrong || x.outputs_differ)
  assert_eq(x.mask, 1)
}

///|
test "expectations follow identity rather than submitted row order" {
  let fixture = fixture_spec()
  let spec = { ..fixture, cases: Array::makei(4, i => fixture.cases[3 - i]), }
  let s = suite([trial(2), trial(3), trial(0), broken(1).cases[1]])
  let r = check_expected(s, spec)
  assert_eq(r.status, "violated")
  assert_eq(r.failed, 1)
  assert_eq(r.shared_misses, 0)
  assert_eq(r.outputs_differ, 1)
  assert_true(r.examples[0].incremental_wrong)
  assert_false(r.examples[0].clean_a_wrong)
  spec.cases[0] = { ..spec.cases[0], input: "wrong", }
  let invalid = check_expected(s, spec)
  assert_eq(invalid.reason, "input")
  assert_eq(invalid.at_mask, 3)
  assert_eq(invalid.compared, 0)
}

///|
test "do not transfer tolerance through an intermediate observation" {
  let spec = fixture_spec()
  let s = complete()
  let a = obs(1.125, "v1")
  let x = obs(0.875, "v1")
  s.cases[1] = { ..trial(1), incremental: x, clean_a: a, clean_b: a, }
  let r = check_expected(s, spec)
  assert_eq(r.status, "violated")
  assert_eq(r.shared_misses, 0)
  let issue = r.examples[0]
  assert_true(issue.outputs_differ)
  assert_false(
    issue.clean_a_wrong || issue.clean_b_wrong || issue.incremental_wrong,
  )
  s.cases[1] = {
    ..trial(1),
    clean_a: obs(1.25, "v1"),
    clean_b: a,
    incremental: a,
  }
  let b = check_expected(s, spec)
  assert_eq(b.status, "violated")
  assert_eq(b.outputs_differ, 0)
  assert_true(b.examples[0].clean_a_wrong)
  assert_false(b.examples[0].clean_b_wrong)
}

///|
test "all baselines are checked directly against the control target" {
  let spec = fixture_spec()
  spec.cases[0] = { ..spec.cases[0], values: [-0.125], }
  let s = complete()
  s.cases[3] = { ..trial(3), base: obs(0.125, "v0"), }
  let r = check_expected(s, spec)
  assert_eq(r.failed, 1)
  assert_true(r.examples[0].base_wrong)
  assert_eq(r.examples[0].mask, 3)
}

///|
test "exact string states and every sample are part of the requirement" {
  let spec = fixture_spec()
  spec.cases[2] = { ..spec.cases[2], states: ["not ok"], }
  assert_eq(check_expected(complete(), spec).shared_misses, 1)
  let s = motion()
  let e = Expectations::{
    schema: "recheck/expect-v1",
    context: "fixture",
    edits: s.edits,
    fields: s.fields,
    samples: s.samples,
    abs_tol: s.abs_tol,
    cases: [
      {
        mask: 0,
        input: "rest",
        states: ["ready"],
        values: Array::make(14, 0.0),
      },
      {
        mask: 1,
        input: "step",
        states: ["tracking", "v2"],
        values: Array::make(14, 10.0),
      },
    ],
  }
  let r = check_expected(s, e)
  assert_eq(r.failed, 1)
  assert_false(r.examples[0].clean_b_wrong)
  e.cases[1].values[13] = 10.75
  assert_true(check_expected(s, e).examples[0].clean_b_wrong)
}

///|
test "reject missing trials, failed runs, repeated targets, shifted context and layouts" {
  let spec = fixture_spec()
  let s = complete()
  assert_eq(check_expected(suite([]), spec).reason, "invalid-evidence")
  assert_eq(check_expected(suite([trial(0)]), spec).reason, "coverage")
  let t = trial(2)
  let failed = complete()
  failed.cases[2] = { ..t, clean_b: { ..t.clean_b, exit_code: 1, }, }
  assert_eq(check_expected(failed, spec).reason, "coverage")
  let unstable = complete()
  unstable.cases[2] = { ..t, clean_b: obs(8.0, "v2"), }
  assert_eq(check_expected(unstable, spec).reason, "coverage")
  assert_eq(check_expected(s, { ..spec, context: "other", }).reason, "context")
  assert_eq(check_expected(s, { ..spec, cases: [], }).reason, "target-coverage")
  for
    invalid in [
      { ..spec, schema: "x", },
      { ..spec, edits: ["B", "A"], },
      { ..spec, fields: ["z"], },
      { ..spec, samples: 3, },
      { ..spec, abs_tol: [0.5], },
    ] {
    assert_eq(check_expected(s, invalid).reason, "layout")
  }
  let a = spec.cases[1]
  for m in [-1, 0, 4] {
    spec.cases[1] = { ..a, mask: m, }
    assert_eq(check_expected(s, spec).reason, "target-mask")
  }
  spec.cases[1] = { ..a, values: [], }
  assert_eq(check_expected(s, spec).reason, "target-shape")
  for v in [9007199254740992.0, -9007199254740992.0, 0.0 / 0.0] {
    spec.cases[1] = { ..a, values: [v], }
    assert_eq(check_expected(s, spec).reason, "target-number")
  }
}

///|
test "cap diagnostic examples without hiding totals" {
  let rows = []
  let expected = []
  for m in 0..<32 {
    rows.push(trial(m))
    expected.push(ExpectedCase::{
      mask: m,
      input: "v" + m.to_string(),
      states: ["ok"],
      values: [-1.0],
    })
  }
  let s = { ..suite(rows), edits: ["A", "B", "C", "D", "E"], }
  let r = check_expected(s, {
    ..fixture_spec(),
    edits: s.edits,
    cases: expected,
  })
  assert_eq(r.failed, 32)
  assert_eq(r.shared_misses, 32)
  assert_eq(r.examples.length(), 16)
  assert_eq(r.examples[15].mask, 15)
}

///|
test "strict input schema, numeric spelling, bounded JSON and compact errors" {
  let data = @json.to_json(complete()).stringify()
  let spec = @json.to_json(fixture_spec()).stringify()
  assert_true(expect_json(data, spec).contains("verified"))
  for
    bad in [
      "{}",
      "null",
      spec.replace(old="\"mask\":0", new="\"mask\":0,\"extra\":1"),
    ] {
    assert_true(expect_json(data, bad).contains("keys"))
  }
  for
    bad in [
      "bad",
      spec.replace(old="\"samples\":1", new="\"samples\":1.00000000000000001"),
      spec.replace(old="\"mask\":0", new="\"mask\":0,\"mask\":1"),
    ] {
    assert_true(expect_json(data, bad).contains("decode"))
  }
  let extra = data.replace(
    old="\"exit_code\":0",
    new="\"exit_code\":0,\"exitCode\":1",
  )
  assert_true(expect_json(extra, spec).contains("keys"))
  let huge = " ".repeat(8388609)
  assert_true(expect_json(huge, spec).contains("size"))
  assert_true(expect_json(data, huge).contains("size"))
}
