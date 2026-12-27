///|
/// The input identity includes source bytes, not file dates. Context includes
/// the toolchain, test fixture and runtime inputs, but never the output binary.
#derive(@json.FromJson, @json.ToJson)
pub(all) struct Observation {
  input : String
  context : String
  exit_code : Int32
  states : Array[String]
  values : Array[Double]
}

///|
#derive(@json.FromJson, @json.ToJson)
pub(all) struct Trial {
  mask : Int32
  base : Observation
  incremental : Observation
  clean_a : Observation
  clean_b : Observation
}

///|
#derive(@json.FromJson, @json.ToJson)
pub(all) struct Suite {
  schema : String
  edits : Array[String]
  fields : Array[String]
  samples : Int32
  abs_tol : Array[Double]
  cases : Array[Trial]
}

///|
#derive(@json.ToJson)
pub(all) struct Finding {
  mask : Int32
  status : String
  changed : Array[Int32]
  first : Int32
  peak : Double
  state_changed : Bool
}

///|
fn valid_key(key : String) -> Bool {
  // Reject padding rather than normalizing IDs: two snapshots must never
  // become equal because a producer added whitespace or a byte-order mark.
  key.length() > 0 &&
  key
  .trim_by(ch => {
    ch.is_whitespace() ||
    ch.is_control() ||
    ch == '\u{FEFF}' ||
    ch == '\u{200B}' ||
    ch == '\u{2060}'
  })
  .length() ==
  key.length()
}

///|
fn valid_names(names : Array[String]) -> Bool {
  let seen : Map[String, Bool] = Map([])
  for name in names {
    if !valid_key(name) || seen.contains(name) {
      return false
    }
    seen[name] = true
  }
  true
}

///|
fn valid_layout(s : Suite) -> Bool {
  let n = s.fields.length()
  if s.schema != "recheck/v2" ||
    n < 1 ||
    n > 512 ||
    s.abs_tol.length() != n ||
    s.samples < 1 ||
    s.samples > 1000000 / n ||
    s.edits.length() < 1 ||
    s.edits.length() > 16 ||
    !valid_names(s.edits) ||
    !valid_names(s.fields) {
    return false
  }
  for v in s.abs_tol {
    if !v.is_finite() || v < 0.0 || v > 9007199254740991.0 {
      return false
    }
  }
  true
}

///|
/// All operands are finite and bounded by 2^53 - 1. When the rounded
/// subtraction lands on the tolerance, recover the sign of the residual
/// using FastTwoSum in descending magnitude order. This compares the
/// represented operands, not arbitrary-precision decimal inputs.
fn outside(a : Double, b : Double, tolerance : Double) -> Bool {
  let (hi, lo) = if a >= b { (a, b) } else { (b, a) }
  let delta = hi - lo
  if delta != tolerance {
    return delta > tolerance
  }
  if hi.abs() >= lo.abs() {
    hi - delta > lo
  } else {
    delta + lo < hi
  }
}

///|
fn compatible(a : Observation, b : Observation, tol : Array[Double]) -> Bool {
  if a.states != b.states || a.values.length() != b.values.length() {
    return false
  }
  for i, v in a.values {
    if outside(v, b.values[i], tol[i % tol.length()]) {
      return false
    }
  }
  true
}

///|
/// Both clean observations are checked. Closeness is not transitive.
fn inspect_trial(s : Suite, t : Trial, control : Observation) -> Finding {
  let n = s.fields.length()
  let changed = Array::make(n, 0)
  let blank = Finding::{
    mask: t.mask,
    status: "invalid",
    changed,
    first: -1,
    peak: 0.0,
    state_changed: false,
  }
  let a = t.clean_a
  let b = t.clean_b
  let x = t.incremental
  if !valid_key(a.input) ||
    !valid_key(t.base.input) ||
    a.input != b.input ||
    a.input != x.input ||
    t.base.input != control.input ||
    (t.mask == 0 && a.input != control.input) ||
    (t.mask != 0 && a.input == control.input) {
    return { ..blank, status: "input-mismatch", }
  }
  for r in [a, b, x, t.base, control] {
    if !valid_key(r.context) || r.context != control.context {
      return { ..blank, status: "context-mismatch", }
    }
    if r.exit_code != 0 {
      return { ..blank, status: "execution-error", }
    }
    if r.values.length() != n * s.samples {
      return { ..blank, status: "bad-shape", }
    }
    for v in r.values {
      if !v.is_finite() {
        return { ..blank, status: "nonfinite", }
      }
      // JSON numbers use binary64. Keep IDs and nanosecond stamps in states.
      if v.abs() > 9007199254740991.0 {
        return { ..blank, status: "unsafe-magnitude", }
      }
    }
  }
  if !compatible(a, b, s.abs_tol) {
    return { ..blank, status: "unstable", }
  }
  if !compatible(t.base, control, s.abs_tol) ||
    (
      t.mask == 0 &&
      (
        !compatible(a, control, s.abs_tol) ||
        !compatible(b, control, s.abs_tol) ||
        !compatible(x, control, s.abs_tol)
      )
    ) {
    return { ..blank, status: "baseline-drift", }
  }
  let mut peak = 0.0
  let mut first = -1
  for i, v in x.values {
    let da = (v - a.values[i]).abs()
    let db = (v - b.values[i]).abs()
    let delta = if da > db { da } else { db }
    // Both inputs passed the finite and magnitude checks above. Their
    // difference is at most 2 * (2^53 - 1) and cannot overflow binary64.
    if delta > peak {
      peak = delta
    }
    let column = i % n
    let limit = s.abs_tol[column]
    if delta > limit ||
      (
        delta == limit &&
        (outside(v, a.values[i], limit) || outside(v, b.values[i], limit))
      ) {
      changed[column] += 1
      if first == -1 {
        first = i
      }
    }
  }
  let state_changed = x.states != a.states
  let status = if first == -1 && !state_changed {
    "match"
  } else if compatible(x, t.base, s.abs_tol) &&
    !compatible(t.base, a, s.abs_tol) &&
    !compatible(t.base, b, s.abs_tol) {
    "stale-suspect"
  } else {
    "diverged"
  }
  { mask: t.mask, status, changed, first, peak, state_changed, }
}
