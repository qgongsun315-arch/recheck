///|
/// A recovery claim requires two complete experiments on the same inputs.
/// Unchanged controls are checked as well as the originally failing masks.
#derive(@json.ToJson)
pub(all) struct Comparison {
  status : String
  reason : String
  recovered : Array[Int32]
  regressed : Array[Int32]
  remaining : Array[Int32]
  compared : Int32
}

///|
fn blocked(reason : String) -> Comparison {
  {
    status: "inconclusive",
    reason,
    recovered: [],
    regressed: [],
    remaining: [],
    compared: 0,
  }
}

///|
/// Require cross-pair agreement too: tolerances are not transitive.
fn comparable(x : Trial, y : Trial, tol : Array[Double]) -> String {
  if x.base.context != y.base.context {
    return "context"
  }
  if x.base.input != y.base.input || x.incremental.input != y.incremental.input {
    return "inputs"
  }
  if !compatible(x.base, y.base, tol) {
    return "baseline"
  }
  for p in [x.clean_a, x.clean_b] {
    for q in [y.clean_a, y.clean_b] {
      if !compatible(p, q, tol) {
        return "references"
      }
    }
  }
  let before_ok = compatible(x.incremental, x.clean_a, tol) &&
    compatible(x.incremental, x.clean_b, tol)
  let before_again = compatible(x.incremental, y.clean_a, tol) &&
    compatible(x.incremental, y.clean_b, tol)
  let after_ok = compatible(y.incremental, y.clean_a, tol) &&
    compatible(y.incremental, y.clean_b, tol)
  let after_again = compatible(y.incremental, x.clean_a, tol) &&
    compatible(y.incremental, x.clean_b, tol)
  if before_ok != before_again || after_ok != after_again {
    return "boundary"
  }
  ""
}

///|
fn same_layout(before : Suite, after : Suite) -> Bool {
  before.edits == after.edits &&
  before.fields == after.fields &&
  before.abs_tol == after.abs_tol &&
  before.samples == after.samples
}

///|
pub fn contrast(before : Suite, after : Suite) -> Comparison {
  if !same_layout(before, after) {
    return blocked("layout")
  }
  guard analyze(before) is Some(left) else { return blocked("invalid-before") }
  guard analyze(after) is Some(right) else { return blocked("invalid-after") }
  for r in [left, right] {
    if r.status == "invalid-control" || r.inconclusive > 0 || r.missing > 0 {
      return blocked("coverage")
    }
  }
  let a : Map[Int32, Trial] = Map([])
  let b : Map[Int32, Trial] = Map([])
  for t in before.cases {
    a[t.mask] = t
  }
  for t in after.cases {
    b[t.mask] = t
  }
  for mask in 0..<left.table.length() {
    let why = comparable(a[mask], b[mask], before.abs_tol)
    if why != "" {
      return blocked(why)
    }
  }
  compare_tables(left.table, right.table)
}

///|
/// Called only after the two complete, same-layout tables were aligned.
fn compare_tables(left : String, right : String) -> Comparison {
  let recovered = []
  let regressed = []
  let remaining = []
  for mask in 0..<left.length() {
    let old_ok = left[mask] == b'='.to_uint16()
    let new_ok = right[mask] == b'='.to_uint16()
    if !old_ok && new_ok {
      recovered.push(mask)
    }
    if old_ok && !new_ok {
      regressed.push(mask)
    }
    if !old_ok && !new_ok {
      remaining.push(mask)
    }
  }
  let status = if !regressed.is_empty() {
    "regression"
  } else if !remaining.is_empty() {
    "unresolved"
  } else if !recovered.is_empty() {
    "recovered"
  } else {
    "unchanged"
  }
  {
    status,
    reason: "",
    recovered,
    regressed,
    remaining,
    compared: left.length(),
  }
}

///|
#export_name("compare_runs")
pub fn compare_runs(before : String, after : String) -> String {
  if before.length() > 8388608 || after.length() > 8388608 {
    return @json.to_json(blocked("size")).stringify()
  }
  let result = contrast(decode_suite(before), decode_suite(after)) catch {
    _ => blocked("decode")
  }
  @json.to_json(result).stringify()
}
