///|
fn motion() -> Suite {
  let base = {
    ..obs(0.0, "rest"),
    states: ["ready"],
    values: Array::make(14, 0.0),
  }
  let goal = {
    ..obs(0.0, "step"),
    states: ["tracking", "v2"],
    values: Array::make(14, 10.0),
  }
  let inc = {
    ..goal,
    states: ["tracking", "stale", "extra"],
    values: [
      10.0, 10.0, 12.0, 10.5, 13.0, 10.0, 10.0, 20.0, 8.0, 10.0, 8.0, 10.0, 10.0,
      10.0,
    ],
  }
  {
    schema: "recheck/v2",
    edits: ["update"],
    fields: ["hip", "knee"],
    samples: 7,
    abs_tol: [1.0, 0.5],
    cases: [
      { mask: 1, base, incremental: inc, clean_a: goal, clean_b: goal, },
      { mask: 0, base, incremental: base, clean_a: base, clean_b: base, },
    ],
  }
}

///|
test "row-major telemetry, ties, tolerance and state-only differences" {
  let run = motion()
  let r = locate(run, 1).unwrap()
  assert_eq(r.status, "mismatch")
  assert_eq(r.case_status, "diverged")
  assert_eq(r.comparison, "incremental-vs-clean")
  assert_eq(r.changed_states, 2)
  assert_eq(r.first_state, 1)
  assert_eq(r.fields.length(), 2)
  let hip = r.fields[0]
  assert_eq(hip.field, 0)
  assert_eq(hip.samples_outside, 4)
  assert_eq(hip.first_sample, 1)
  assert_eq(hip.last_sample, 5)
  assert_eq(hip.longest_start, 1)
  assert_eq(hip.longest_length, 2)
  assert_eq(hip.peak_sample, 2)
  assert_eq(hip.peak_abs, 3.0)
  assert_eq(r.fields[1].samples_outside, 1)
  assert_eq(r.fields[1].first_sample, 3)
  assert_eq(r.fields[1].peak_abs, 10.0)
  let t = run.cases[0]
  run.cases[0] = { ..t, incremental: { ..t.clean_a, states: ["tracking"], }, }
  let only = locate(run, 1).unwrap()
  assert_eq(only.first_state, 1)
  assert_eq(only.changed_states, 1)
  assert_true(only.fields.is_empty())
  let zero = locate(run, 0).unwrap()
  assert_eq(zero.case_status, "match")
  assert_eq(zero.status, "mismatch")
  assert_eq(zero.first_state, -1)
}

///|
test "unstable references never blame the incremental build" {
  let s = motion()
  let t = s.cases[0]
  let c = { ..t.clean_b, values: Array::make(14, 10.0), }
  c.values[11] = 15.0
  s.cases[0] = { ..t, clean_b: c, }
  let r = locate(s, 1).unwrap()
  assert_eq(r.status, "incomplete")
  assert_eq(r.comparison, "clean-vs-clean")
  assert_eq(r.changed_states, 0)
  assert_eq(r.fields.length(), 1)
  assert_eq(r.fields[0].field, 1)
  assert_eq(r.fields[0].first_sample, 5)
  assert_eq(r.fields[0].peak_abs, 5.0)
  let near = { ..t.clean_b, values: Array::make(14, 10.0), }
  near.values[3] = 9.5
  near.values[7] = 10.5
  s.cases[0] = { ..t, clean_b: near, }
  let both = locate(s, 1).unwrap()
  assert_eq(both.fields[1].samples_outside, 2)
  assert_eq(both.fields[1].first_sample, 1)
  assert_eq(both.fields[1].peak_abs, 10.0)
}

///|
test "invalid, missing and rejected data cannot produce a localization" {
  let bad = "{\"status\":\"invalid-evidence\"}"
  let raw = @json.to_json(motion()).stringify()
  assert_eq(locate_json(raw, -1), bad)
  assert_eq(locate_json(raw, 2), bad)
  assert_eq(locate_json("[", 1), bad)
  assert_eq(locate_json(String::make(8388609, 'x'), 1), bad)
  let report = locate_json(raw, 1)
  assert_true(report.contains("peak_sample"))
  assert_false(report.contains("tracking"))
  assert_false(report.contains("knee"))
  let partial = suite([trial(0)])
  assert_eq(locate(partial, 1).unwrap().case_status, "missing")
  let s = complete()
  let broken_row = {
    ..trial(1),
    incremental: { ..trial(1).incremental, exit_code: 9, },
  }
  s.cases[1] = broken_row
  assert_eq(locate(s, 1).unwrap().comparison, "none")
  s.cases[0] = { ..trial(0), incremental: obs(1.0, "v0"), }
  assert_eq(locate(s, 2).unwrap().comparison, "none")
}
