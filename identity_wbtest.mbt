///|
test "Unicode whitespace cannot stand for an input or pad a label" {
  for
    pad in [
      "\u{B}", "\u{C}", "\u{85}", "\u{A0}", "\u{1680}", "\u{2003}", "\u{2009}", "\u{2028}",
      "\u{2029}", "\u{202F}", "\u{205F}", "\u{3000}",
    ] {
    let s = complete()
    assert_true(analyze({ ..s, edits: [pad + "A", "B"], }) is None)
    assert_true(analyze({ ..s, fields: ["size" + pad], }) is None)
    let changed = obs(1.0, pad)
    s.cases[1] = {
      ..trial(1),
      incremental: changed,
      clean_a: changed,
      clean_b: changed,
    }
    assert_eq(analyze(s).unwrap().status, "incomplete")
    let bad = { ..obs(0.0, "v0"), context: pad, }
    let base = {
      ..trial(0),
      base: bad,
      incremental: bad,
      clean_a: bad,
      clean_b: bad,
    }
    assert_eq(analyze(suite([base])).unwrap().status, "invalid-control")
  }
}

///|
test "labels with non-Latin text and internal spaces retain their identity" {
  let s = complete()
  let good = {
    ..s,
    fields: ["阶段 内耗时"],
    edits: ["重编译 A", "更新 B"],
  }
  assert_eq(analyze(good).unwrap().status, "match")
  assert_true(valid_key("🚀 release"))
  assert_false(valid_key("\u{FEFF}release"))
  assert_false(valid_key("release\u{0000}"))
}
