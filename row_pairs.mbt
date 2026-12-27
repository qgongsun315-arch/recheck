///|
/// Lockstep reader for interventions. No prefix can certify a repair.
struct RowPair {
  left : RowReader
  right : RowReader
  mut reason : String
}

///|
#export_name("begin_pair")
pub fn begin_pair(before : String, after : String) -> RowPair {
  let left = begin_rows(before)
  let right = begin_rows(after)
  let reason = match (left.header, right.header) {
    (Some(a), Some(b)) =>
      if !same_layout(a, b) {
        "layout"
      } else if left.flags[0] != '=' || right.flags[0] != '=' {
        "coverage"
      } else {
        comparable(a.cases[0], b.cases[0], a.abs_tol)
      }
    (None, _) => "invalid-before"
    (_, None) => "invalid-after"
  }
  { left, right, reason, }
}

///|
#export_name("append_pair")
pub fn append_pair(pair : RowPair, before : String, after : String) -> Bool {
  if pair.reason != "" {
    return false
  }
  guard pair.left.accept(before) is Some(a) else {
    pair.reason = "invalid-before"
    return false
  }
  guard pair.right.accept(after) is Some(b) else {
    pair.reason = "invalid-after"
    return false
  }
  // Only complete trials may enter comparable: it assumes equal vector shapes.
  if a.mask != b.mask ||
    pair.left.flags[a.mask] == '?' ||
    pair.right.flags[b.mask] == '?' {
    pair.reason = "coverage"
    return false
  }
  pair.reason = comparable(a, b, pair.left.header.unwrap().abs_tol)
  pair.reason == ""
}

///|
pub fn summarize_pair(pair : RowPair) -> Comparison {
  if pair.reason != "" {
    return blocked(pair.reason)
  }
  if pair.left.count != pair.left.flags.length() ||
    pair.right.count != pair.right.flags.length() {
    return blocked("coverage")
  }
  compare_tables(
    String::from_array(pair.left.flags[:]),
    String::from_array(pair.right.flags[:]),
  )
}

///|
#export_name("finish_pair")
pub fn finish_pair(pair : RowPair) -> String {
  @json.to_json(summarize_pair(pair)).stringify()
}
