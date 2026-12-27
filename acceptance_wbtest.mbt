///|
test "empty and oversized trial collections cannot certify a build" {
  assert_true(analyze(suite([])) is None)
  assert_true(
    analyze(suite([trial(0), trial(1), trial(2), trial(3), trial(0)])) is None,
  )
  assert_eq(contrast(suite([]), complete()).reason, "invalid-before")
}

///|
test "two complete runs still have to share the same context" {
  let other = complete()
  for i, t in other.cases {
    other.cases[i] = {
      ..t,
      base: { ..t.base, context: "other", },
      incremental: { ..t.incremental, context: "other", },
      clean_a: { ..t.clean_a, context: "other", },
      clean_b: { ..t.clean_b, context: "other", },
    }
  }
  let result = contrast(complete(), other)
  assert_eq(result.status, "inconclusive")
  assert_eq(result.reason, "context")
  assert_eq(result.compared, 0)
}

///|
test "a changed baseline cannot certify a recovery" {
  let other = complete()
  let base = obs(10.0, "v0")
  for i, t in other.cases {
    if i == 0 {
      other.cases[i] = {
        mask: 0,
        base,
        incremental: base,
        clean_a: base,
        clean_b: base,
      }
    } else {
      other.cases[i] = { ..t, base, }
    }
  }
  assert_eq(contrast(broken(1), other).reason, "baseline")
}

///|
test "public JSON helpers reject malformed tables and preserve valid evidence" {
  assert_eq(gaps_json("=S?"), "null")
  assert_eq(frontier_json("=S?"), "null")
  let gaps = gaps_json("=S=?")
  assert_eq(
    @json.parse(gaps[:]),
    @json.parse("{\"smaller_failures\":[],\"nearer_passes\":[3]}"),
  )
  let examples = frontier_json("=S==")
  assert_eq(
    @json.parse(examples[:]),
    @json.parse("[{\"mask\":1,\"certified\":true,\"nearest_pass\":3}]"),
  )
}

///|
test "decoder limits apply before JSON parsing, including either side of a pair" {
  let too_long = String::make(8388609, 'x')
  assert_eq(review(too_long), "{\"status\":\"invalid-evidence\"}")
  assert_true(compare_runs(too_long, "{}").contains("size"))
  assert_true(compare_runs("{}", too_long).contains("size"))
}
