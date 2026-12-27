///|
fn head_of(s : Suite) -> String {
  @json.to_json({ ..s, cases: [s.cases[0]], }).stringify()
}

///|
test "the size cap applies to the stream header and to every later record" {
  let huge = String::make(8388609, ' ')
  assert_true(summarize_rows(begin_rows(huge), 1) is None)
  let reader = begin_rows(head_of(complete()))
  assert_false(append_row(reader, huge))
  assert_true(summarize_rows(reader, 1) is None)
}

///|
fn line_of(s : Suite, mask : Int32) -> String {
  @json.to_json(s.cases[mask]).stringify()
}

///|
test "stream snapshots distinguish unresolved rows from gaps" {
  let s = broken(1)
  let reader = begin_rows(head_of(s))
  let initial = summarize_rows(reader, 2).unwrap()
  assert_eq(initial.table, "=???")
  assert_eq(initial.plan.unwrap().next, [1, 2])
  assert_true(append_row(reader, line_of(s, 1)))
  assert_true(append_row(reader, line_of(s, 3)))
  let partial = summarize_rows(reader, 2).unwrap()
  assert_eq(partial.table, "=S?=")
  assert_eq(partial.status, "mismatch")
  assert_true(partial.plan.unwrap().selection_proven)
  assert_eq(partial.missing, 1)
  assert_eq(partial.inconclusive, 0)
  assert_false(append_row(reader, line_of(s, 2)))
  assert_false(append_row(reader, line_of(s, 3)))
  assert_true(summarize_rows(reader, 2) is None)
  assert_eq(initial.table, "=???")
}

///|
test "aliases invalidate both sides even when separated" {
  let s = complete()
  let reader = begin_rows(head_of(s))
  s.cases[3] = { ..s.cases[1], mask: 3, }
  for i in 1..<4 {
    assert_true(append_row(reader, line_of(s, i)))
  }
  let out = summarize_rows(reader, 4).unwrap()
  assert_eq(out.table, "=?=?")
  assert_eq(out.inconclusive, 2)
  assert_eq(out.table, analyze(s).unwrap().table)
  assert_true(finish_rows(reader, 4).contains("incomplete"))
  assert_true(summarize_rows(reader, 0) is None)
}

///|
test "stream refuses bad headers, failed controls and malformed tails" {
  let s = complete()
  let head = head_of(s)
  for
    raw in [
      "",
      "{}",
      @json.to_json(s).stringify(),
      line_of(s, 0),
      head.replace(old="\"mask\":0", new="\"mask\":1"),
    ] {
    assert_true(finish_rows(begin_rows(raw), 4).contains("invalid-evidence"))
  }
  for
    line in [
      "",
      "null",
      line_of(s, 0),
      line_of(s, 1).replace(old="\"mask\":1", new="\"mask\":4"),
      line_of(s, 1).replace(old="\"exit_code\":0", new="\"exit_code\":1e-999"),
    ] {
    let reader = begin_rows(head)
    assert_false(append_row(reader, line))
    assert_true(summarize_rows(reader, 1) is None)
  }
  let invalid = head.replace(old="\"exit_code\":0", new="\"exit_code\":1")
  let r = summarize_rows(begin_rows(invalid), 1).unwrap()
  assert_eq(r.status, "invalid-control")
  assert_true(r.plan is None)
}

///|
test "row comparison agrees with the full intervention and rejects trailing junk" {
  for
    pair in [
      (complete(), complete()),
      (broken(1), complete()),
      (complete(), broken(1)),
      (broken(1), broken(1)),
      (broken(1), broken(2)),
    ] {
    let (left, right) = pair
    let session = begin_pair(head_of(left), head_of(right))
    for i in 1..<4 {
      assert_eq(summarize_pair(session).reason, "coverage")
      assert_true(append_pair(session, line_of(left, i), line_of(right, i)))
    }
    assert_eq(
      finish_pair(session),
      @json.to_json(contrast(left, right)).stringify(),
    )
    assert_false(append_pair(session, "null", "null"))
    assert_eq(summarize_pair(session).reason, "invalid-before")
  }
}

///|
test "row comparison rejects misalignment and drift before comparing outputs" {
  let s = complete()
  let head = head_of(s)
  let row = line_of(s, 1)
  assert_eq(summarize_pair(begin_pair("bad", head)).reason, "invalid-before")
  assert_eq(summarize_pair(begin_pair(head, "bad")).reason, "invalid-after")
  let layout = head_of({ ..s, fields: ["height"], })
  assert_eq(summarize_pair(begin_pair(head, layout)).reason, "layout")
  let failed = head.replace(old="\"exit_code\":0", new="\"exit_code\":9")
  assert_eq(summarize_pair(begin_pair(head, failed)).reason, "coverage")
  for
    item in [
      (line_of(s, 2), "coverage"),
      ("bad", "invalid-after"),
      (row.replace_all(old="v1", new="v7"), "inputs"),
      (row.replace(old="\"exit_code\":0", new="\"exit_code\":3"), "coverage"),
    ] {
    let session = begin_pair(head, head)
    let (other, reason) = item
    assert_false(append_pair(session, row, other))
    assert_false(append_pair(session, row, row))
    let res = summarize_pair(session)
    assert_eq(res.reason, reason)
    assert_eq(res.compared, 0)
  }
}
