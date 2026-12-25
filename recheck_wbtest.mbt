///|
test "unchanged and updated controls" {
  assert_eq(classify("7", "7", "7", "7"), "match")
  assert_eq(classify("7", "9", "9", "9"), "match")
}

///|
test "differential observation is not proof of cause" {
  assert_eq(classify("7", "7", "9", "9"), "stale-suspect")
  assert_eq(classify("7", "8", "9", "9"), "diverged")
}

///|
test "unstable reference takes precedence" {
  assert_eq(classify("a", "a", "a", "b"), "unstable")
  assert_eq(classify("a", "a", "b", "a"), "unstable")
}

///|
test "a later change can mask an earlier bug" {
  assert_eq(min_witness("=S=="), 1)
  assert_eq(min_witness("===DS==="), 4)
  assert_eq(min_witness("=DS="), 1)
  assert_eq(min_witness("===S"), 3)
}

///|
test "inconclusive and invalid observations" {
  assert_eq(min_witness("=?=="), -1)
  assert_eq(min_witness("===="), -1)
  assert_eq(min_witness(""), -2)
  assert_eq(min_witness("S==="), -2)
  assert_eq(min_witness("=DD"), -2)
  assert_eq(min_witness("=S=Z"), -2)
}

///|
test "masking evidence must contain the failing edits" {
  assert_eq(masking_case("=S===S==", 1), 3)
  assert_eq(masking_case("=S=?==?=", 1), 5)
  assert_eq(masking_case("=S=D", 1), -1)
  assert_eq(masking_case("=S==", 2), -2)
  assert_eq(masking_case("=S==", 4), -2)
  assert_eq(masking_case("=S==", -1), -2)
}
