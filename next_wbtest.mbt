///|
test "a size proof alone need not settle the identity of the minimum" {
  let table = "=?S="
  assert_true(proof_gaps(table).unwrap().smaller_failures.is_empty())
  let p = recommend(table, 1).unwrap()
  assert_eq(p.witness, 2)
  assert_eq(p.masking, 3)
  assert_false(p.selection_proven)
  assert_eq(p.witness_blockers, 1)
  assert_eq(p.next, [1])
  assert_eq(recommend("=SS=", 1).unwrap().witness, 1)
}

///|
test "probe the earlier tied pass, never unrelated unknowns" {
  let p = recommend("=S???=?=", 7).unwrap()
  assert_eq(p.masking, 5)
  assert_eq(p.unresolved, 4)
  assert_eq(p.next, [3])
  assert_eq(p.masking_blockers, 1)
  let done = recommend("=S?=????", 7).unwrap()
  assert_eq(done.masking, 3)
  assert_true(done.selection_proven)
  assert_true(done.next.is_empty())
  assert_eq(done.unresolved, 5)
}

///|
test "re-plan after a changed witness, respecting the batch budget" {
  let start = recommend("=??????D", 4).unwrap()
  assert_eq(start.next, [1, 2, 4, 3])
  assert_eq(start.witness_blockers, 6)
  let after = recommend("=?S????D", 9).unwrap()
  assert_eq(after.witness_blockers, 1)
  assert_eq(after.masking_blockers, 2)
  assert_eq(after.next, [1, 3, 6])
  assert_eq(recommend("=?S????D", 2).unwrap().next, [1, 3])
  assert_eq(recommend("=S?????D", 9).unwrap().next, [3, 5])
}

///|
test "invalid control or budget has no plan and no-failure requires all rows" {
  for table in ["", "=", "?S", "D=", "=*==", "=D="] {
    assert_true(recommend(table, 4) is None)
    assert_eq(recommend_json(table, 4), "null")
  }
  for limit in [-1, 0, 65537] {
    assert_true(recommend("=S", limit) is None)
  }
  let p = recommend("=??????=", 65536).unwrap()
  assert_eq(p.next, [1, 2, 4, 3, 5, 6])
  assert_eq(p.witness, -1)
  assert_eq(p.masking, -1)
  assert_false(p.selection_proven)
  let clean = recommend("====", 1).unwrap()
  assert_true(clean.selection_proven)
  assert_true(clean.next.is_empty())
  assert_true(recommend_json("=S", 1).contains("selection_proven"))
}
