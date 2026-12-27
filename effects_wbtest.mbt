///|
fn edge_case(
  mask : Int32,
  inc : Double,
  left : Double,
  right : Double,
) -> Trial {
  let key = "v" + mask.to_string()
  {
    ..trial(mask),
    incremental: obs(inc, key),
    clean_a: obs(left, key),
    clean_b: obs(right, key),
  }
}

///|
test "a change in the expected price is not evidence of a cache refresh" {
  let s = broken(1)
  let a = s.cases[1]
  for
    (target, relation) in [
      (1.0, "stable-target"),
      (0.0, "unchanged-output"),
      (2.0, "changed-target"),
    ] {
    let y = edge_case(3, target, target, target)
    s.cases[3] = y
    let v = effects(s).unwrap()
    assert_eq(v.table, "=S==")
    assert_eq(v.pairs, 4)
    assert_eq(v.edits[0].pass_to_fail, 1)
    assert_eq(v.edits[1].fail_to_pass, 1)
    assert_eq(v.edits[1].pass_to_pass, 1)
    assert_eq(v.examples.length(), 2)
    assert_eq(v.examples[1].from_mask, 1)
    assert_eq(v.examples[1].to_mask, 3)
    assert_eq(v.examples[1].relation, relation)
    assert_eq(masking_relation(a, y, s.abs_tol), relation)
  }
}

///|
test "overlapping tolerance bands remain ambiguous" {
  let t = [1.0]
  let x = edge_case(1, 0.0, 2.0, 2.0)
  for
    y in [
      edge_case(3, 1.0, 1.0, 1.0),
      edge_case(3, 4.0, 3.0, 3.0),
      edge_case(3, 3.0, 3.0, 4.0),
      edge_case(3, 3.0, 4.0, 4.0),
    ] {
    assert_eq(masking_relation(x, y, t), "boundary")
  }
  assert_eq(masking_relation(x, edge_case(3, -1.0, -2.0, -2.0), t), "boundary")
  let s = complete()
  s.cases[1] = x
  s.cases[3] = edge_case(3, 1.0, 1.0, 1.0)
  let r = effects({ ..s, abs_tol: t, }).unwrap()
  assert_eq(r.edits[1].boundary, 1)
  assert_eq(r.examples[1].relation, "boundary")
}

///|
test "failed trials, duplicate inputs and missing cells are unresolved" {
  let s = broken(1)
  s.cases[3] = edge_case(3, 0.0, 3.0, 3.0)
  let r = effects(s).unwrap()
  assert_eq(r.edits[1].fail_to_fail, 1)
  let p = effects(suite([trial(0), s.cases[1]])).unwrap()
  assert_eq(p.edits[0].unresolved, 1)
  assert_eq(p.edits[1].unresolved, 2)
  let t = trial(2)
  s.cases[2] = { ..t, incremental: { ..t.incremental, exit_code: 1, }, }
  assert_eq(effects(s).unwrap().edits[0].unresolved, 1)
  s.cases[2] = { ..s.cases[1], mask: 2, }
  let duplicate = effects(s).unwrap()
  assert_eq(duplicate.edits[1].unresolved, 2)
  assert_eq(duplicate.examples.length(), 0)
}

///|
test "state strings and values remain private and row order has no effect" {
  let s = complete()
  let x = trial(1)
  s.cases[1] = { ..x, incremental: { ..x.incremental, states: ["private"], }, }
  s.cases[3] = edge_case(3, 1.0, 1.0, 1.0)
  let raw = @json.to_json(s).stringify()
  let other = suite([s.cases[3], s.cases[2], s.cases[1], s.cases[0]])
  let out = effects_json(raw)
  assert_false(out.contains("private"))
  assert_eq(out, effects_json(@json.to_json(other).stringify()))
  assert_eq(effects(s).unwrap().edits[1].stable_target, 1)
}

///|
test "a failed control gives no edit comparisons and invalid inputs fail closed" {
  let s = complete()
  s.cases[0] = { ..trial(0), incremental: obs(4.0, "v0"), }
  let r = effects(s).unwrap()
  assert_eq(r.status, "invalid-control")
  assert_true(r.examples.is_empty() && r.edits.is_empty() && r.pairs == 0)
  for
    v in [
      "{}",
      String::make(8388609, 'x'),
      @json.to_json(suite([])).stringify(),
    ] {
    assert_eq(effects_json(v), "{\"status\":\"invalid-evidence\"}")
  }
}
