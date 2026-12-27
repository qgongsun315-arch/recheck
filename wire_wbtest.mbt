///|
test "rounded metadata never certifies a clean run or an intervention" {
  let good = @json.to_json(complete()).stringify()
  let bad = @json.to_json(broken(1)).stringify()
  for
    pair in [
      ("\"mask\":1", "\"mask\":1.0000000000000001"),
      ("\"samples\":1", "\"samples\":0.99999999999999999"),
      ("\"exit_code\":0", "\"exit_code\":1e-400"),
      ("\"exit_code\":0", "\"exit_code\":-1E-9999"),
      ("\"abs_tol\":[0.125]", "\"abs_tol\":[-1e-400]"),
      ("\"values\":[0]", "\"values\":[1e-400]"),
    ] {
    let (old, repl) = pair
    let changed = good.replace(old~, new=repl)
    assert_true(changed != good)
    assert_eq(review(changed), "{\"status\":\"invalid-evidence\"}")
    for c in [compare_runs(bad, changed), compare_runs(changed, bad)] {
      assert_true(c.contains("inconclusive") && c.contains("decode"))
    }
  }
}

///|
test "exact integers keep equivalent spellings and string states stay opaque" {
  let good = @json.to_json(complete()).stringify()
  let expected = review(good)
  for one in ["1.0", "10e-1", "100.00E-002", "0.001e+3", "1e+0"] {
    let changed = good.replace(old="\"mask\":1", new="\"mask\":" + one)
    assert_true(changed != good)
    assert_eq(review(changed), expected)
  }
  for zero in ["0.00e-9999", "0e9999", "-0", "-0E+0"] {
    let changed = good.replace(
      old="\"exit_code\":0",
      new="\"exit_code\":" + zero,
    )
    assert_true(changed != good)
    assert_eq(review(changed), expected)
  }
  let text = good.replace_all(old="\"ok\"", new="\"1e-9999\"")
  assert_eq(review(text), expected)
}

///|
test "a rounded subtraction cannot shrink a difference to the tolerance" {
  for x in [1.0, -1.0] {
    let y = -x * 1.0e-30
    for pair in [(x, y), (y, x)] {
      let (a, b) = pair
      let s = complete()
      let t = s.cases[1]
      let z = obs(b, "v1")
      s.cases[1] = { ..t, incremental: obs(a, "v1"), clean_a: z, clean_b: z, }
      let report = analyze({ ..s, abs_tol: [1.0], }).unwrap()
      assert_eq(report.status, "mismatch")
      assert_eq(report.findings[1].changed[0], 1)
      s.cases[1] = { ..t, incremental: z, clean_a: obs(a, "v1"), clean_b: z, }
      let unstable = analyze({ ..s, abs_tol: [1.0], }).unwrap()
      assert_eq(unstable.findings[1].status, "unstable")
    }
  }
}

///|
test "zero-width separators cannot stand in for an environment" {
  for key in ["\u{200b}", "\u{2060}", "\u{200b}abc", "abc\u{2060}"] {
    assert_false(valid_key(key))
  }
  assert_true(valid_key("dev👨‍💻"))
}

///|
test "reject absent number spellings, overflows and typed but invalid layouts" {
  // A future parser change that drops lexical evidence must fail closed.
  assert_false(sound_numbers(@json.parse("1"), true))
  let raw = @json.to_json(complete()).stringify()
  let overflow = raw.replace(old="\"values\":[0]", new="\"values\":[1e9999]")
  assert_true(overflow != raw)
  assert_eq(review(overflow), "{\"status\":\"invalid-evidence\"}")
  let wrong = raw.replace(old="recheck/v2", new="recheck/unsupported")
  assert_eq(review(wrong), "{\"status\":\"invalid-evidence\"}")
}

///|
test "switching clean runs cannot change the maximum delta or verdict" {
  for pair in [(1.0, 1.125), (1.125, 1.0)] {
    let s = complete()
    s.cases[1] = {
      ..trial(1),
      clean_a: obs(pair.0, "v1"),
      clean_b: obs(pair.1, "v1"),
      incremental: obs(0.875, "v1"),
    }
    let finding = analyze(s).unwrap().findings[1]
    assert_eq(finding.peak, 0.25)
    assert_eq(finding.status, "diverged")
  }
}
