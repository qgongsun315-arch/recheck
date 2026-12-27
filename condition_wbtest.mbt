///|
test "minimum sufficient settings hold the other two factors free" {
  let table = "SS==SS====SS==SS"
  for anchor in [0, 1, 4, 5, 10, 11, 14, 15] {
    let c = condition(table, anchor).unwrap()
    assert_eq(c.fixed_mask, 10)
    assert_eq(c.levels, anchor & 10)
    assert_eq(c.matched_failures, 4)
    assert_eq(c.minimum_bits, 2)
    assert_true(c.minimum_proven && c.selection_proven)
    assert_eq(c.blockers.length(), 2)
    for b in c.blockers {
      assert_false(b.missing)
      assert_eq((b.configuration ^ anchor) & c.fixed_mask, 1 << b.bit)
      assert_eq(table[b.configuration], b'='.to_uint16())
    }
  }
  assert_true(condition_json(table, 0).contains("blockers"))
}

///|
test "open configurations cannot be used as evidence of failure" {
  let c = condition("D???", 0).unwrap()
  assert_eq(c.fixed_mask, 3)
  assert_eq(c.minimum_bits, 2)
  assert_eq(c.lower_bound, 0)
  assert_false(c.minimum_proven || c.selection_proven)
  assert_true(c.blockers[0].missing && c.blockers[1].missing)
  let empty = condition("DSSS", 2).unwrap()
  assert_eq(empty.fixed_mask, 0)
  assert_eq(empty.matched_failures, 4)
  assert_true(empty.blockers.is_empty())
  let mixed = condition("S?S=", 0).unwrap()
  assert_eq(mixed.blockers[0].configuration, 3)
  assert_false(mixed.blockers[0].missing)
}

///|
test "a minimum count can be certain even if the mask could change" {
  let c = condition("SS?=", 0).unwrap()
  assert_eq(c.fixed_mask, 2)
  assert_eq(c.minimum_bits, 1)
  assert_eq(c.lower_bound, 1)
  assert_true(c.minimum_proven)
  assert_false(c.selection_proven)
  assert_eq(condition("SSS=", 0).unwrap().fixed_mask, 1)
}

///|
test "two-setting changes can block a cube when every neighbor still fails" {
  let c = condition("SSS=S===", 0).unwrap()
  assert_eq(c.fixed_mask, 3)
  assert_eq(c.matched_failures, 2)
  assert_eq(c.blockers[0].configuration, 5)
  assert_eq(c.blockers[1].configuration, 6)
  let shifted = condition("====S=SS", 7).unwrap()
  assert_eq(shifted.fixed_mask, 6)
  assert_eq(shifted.blockers[1].configuration, 2)
}

///|
test "condition is defined only at a valid failing anchor" {
  for invalid in ["", "S", "S=", "S?", "SDD", "S!", String::make(65537, 'S')] {
    if invalid == "S=" || invalid == "S?" {
      assert_true(condition(invalid, 1) is None)
    } else {
      assert_eq(condition_json(invalid, 0), "null")
    }
  }
  assert_true(condition("SD", -1) is None)
  assert_true(condition("SD", 2) is None)
}
