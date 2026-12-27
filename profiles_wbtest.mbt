///|
test "equal marginal failure rates can hide a full crossover" {
  let p = profile("SS==SS====SS==SS").unwrap()
  assert_eq(p.passes, 8)
  assert_eq(p.failures, 8)
  assert_eq(p.settings.length(), 4)
  assert_eq(p.interactions.length(), 6)
  for bit, s in p.settings {
    if bit == 1 || bit == 3 {
      assert_eq(s.to_failure, 4)
      assert_eq(s.to_pass, 4)
      assert_eq(s.unchanged, 0)
    } else {
      assert_eq(s.unchanged, 8)
    }
  }
  for pair in p.interactions {
    assert_eq(pair.observed, 4)
    assert_eq(pair.unresolved, 0)
    if pair.bit_a == 1 && pair.bit_b == 3 {
      assert_eq(pair.crossovers, 4)
      assert_eq(pair.first_corner, 0)
    } else {
      assert_eq(pair.crossovers, 0)
      assert_eq(pair.first_corner, -1)
    }
  }
}

///|
test "a missing corner cannot certify an interaction" {
  let p = profile("=SD?=DS=").unwrap()
  let squares = p.interactions[0]
  assert_eq(squares.observed, 1)
  assert_eq(squares.unresolved, 1)
  assert_eq(squares.crossovers, 1)
  assert_eq(squares.first_corner, 4)
  assert_eq(p.unresolved, 1)
  assert_eq(p.settings[0].unresolved, 1)
  assert_eq(profile("DDDD").unwrap().interactions[0].crossovers, 0)
  assert_eq(profile("??").unwrap().settings[0].unchanged, 0)
  assert_eq(profile("=S").unwrap().interactions.length(), 0)
  assert_true(profile_json("=SD=").contains("crossovers"))
  for raw in ["", "=", "=SD", "=X", String::make(65537, '=')] {
    assert_eq(profile_json(raw), "null")
  }
}
