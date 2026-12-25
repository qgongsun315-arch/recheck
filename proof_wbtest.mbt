///|
test "a confirmed singleton failure can have an unconfirmed masking cost" {
  let t = trial(1)
  let s = {
    ..suite([trial(0), { ..t, incremental: obs(0.0, "v1"), }, trial(7)]),
    edits: ["A", "B", "C"],
  }
  let r = analyze(s).unwrap()
  assert_true(r.minimum_proven)
  assert_false(r.masking_proven)
  assert_eq(r.masking, 7)
  let g = proof_gaps(r.table).unwrap()
  assert_eq(g.nearer_passes.length(), 2)
  assert_eq(g.nearer_passes[0], 3)
  assert_eq(g.nearer_passes[1], 5)
  s.cases.push(trial(3))
  assert_true(analyze(s).unwrap().masking_proven)
}

///|
test "unknown subsets cannot certify a larger failure" {
  let g = proof_gaps("=??S???=").unwrap()
  assert_eq(g.smaller_failures.length(), 3)
  assert_true(g.nearer_passes.is_empty())
  assert_true(proof_gaps("====") is None)
  assert_true(proof_gaps("S===") is None)
  assert_eq(proof_gaps("=S??").unwrap().nearer_passes.length(), 1)
}
