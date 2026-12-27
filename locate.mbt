///|
/// Per-column summary for one selected edit mask. All offsets start at zero.
/// Equal-length runs and equal rounded peaks keep the earliest start.
#derive(@json.ToJson)
pub(all) struct FieldDrift {
  field : Int32
  samples_outside : Int32
  first_sample : Int32
  last_sample : Int32
  longest_start : Int32
  longest_length : Int32
  peak_sample : Int32
  peak_abs : Double
}

///|
/// Suite and case verdicts are distinct. A passing row in an incomplete
/// experiment cannot establish a pass for the experiment.
#derive(@json.ToJson)
pub(all) struct Location {
  status : String
  mask : Int32
  case_status : String
  comparison : String
  fields : Array[FieldDrift]
  changed_states : Int32
  first_state : Int32
}

///|
fn field_drift(
  layout : Suite,
  field : Int32,
  observed : Observation,
  left : Observation,
  right : Observation,
) -> FieldDrift? {
  let tol = layout.abs_tol[field]
  let mut count = 0
  let mut first = -1
  let mut last = -1
  let mut streak = 0
  let mut longest = 0
  let mut start = -1
  let mut peak = 0.0
  let mut peak_at = -1
  for row in 0..<layout.samples {
    let i = row * layout.fields.length() + field
    let x = observed.values[i]
    let a = left.values[i]
    let b = right.values[i]
    if !outside(x, a, tol) && !outside(x, b, tol) {
      streak = 0
      continue
    }
    count += 1
    streak += 1
    if first < 0 {
      first = row
    }
    last = row
    if streak > longest {
      longest = streak
      start = row + 1 - streak
    }
    let da = (x - a).abs()
    let db = (x - b).abs()
    let delta = if da > db { da } else { db }
    if delta > peak {
      peak = delta
      peak_at = row
    }
  }
  if count == 0 {
    return None
  }
  Some({
    field,
    samples_outside: count,
    first_sample: first,
    last_sample: last,
    longest_start: start,
    longest_length: longest,
    peak_sample: peak_at,
    peak_abs: peak,
  })
}

///|
/// Locate the differences that matter for a single probe. If the two clean
/// references disagree we can describe their disagreement, but no conclusion
/// about the incremental output follows. No raw values or strings are copied.
pub fn locate(s : Suite, mask : Int32) -> Location? {
  guard analyze(s) is Some(report) && mask >= 0 && mask < report.table.length() else {
    return None
  }
  let empty : Location = {
    status: report.status,
    mask,
    case_status: "missing",
    comparison: "none",
    fields: [],
    changed_states: 0,
    first_state: -1,
  }
  guard report.findings.iter().find_first(f => f.mask == mask) is Some(f) else {
    return Some(empty)
  }
  let item = { ..empty, case_status: f.status, }
  if report.status == "invalid-control" && mask != 0 {
    return Some(item)
  }
  let trial = s.cases.iter().find_first(t => t.mask == mask).unwrap()
  let (observed, left, right, comparison) = match f.status {
    "unstable" =>
      (trial.clean_a, trial.clean_b, trial.clean_b, "clean-vs-clean")
    "match" | "stale-suspect" | "diverged" =>
      (trial.incremental, trial.clean_a, trial.clean_b, "incremental-vs-clean")
    _ => return Some(item)
  }
  for field in 0..<s.fields.length() {
    if field_drift(s, field, observed, left, right) is Some(d) {
      item.fields.push(d)
    }
  }
  let mut states = 0
  let mut first = -1
  let x = observed.states
  let y = left.states
  // State tags apply to the whole observation. Their indices are not frames.
  let n = if x.length() > y.length() { x.length() } else { y.length() }
  for i in 0..<n {
    if i >= x.length() || i >= y.length() || x[i] != y[i] {
      states += 1
      if first < 0 {
        first = i
      }
    }
  }
  Some({ ..item, comparison, changed_states: states, first_state: first, })
}

///|
#export_name("locate_json")
pub fn locate_json(raw : String, mask : Int32) -> String {
  let invalid = "{\"status\":\"invalid-evidence\"}"
  if raw.length() > 8388608 {
    return invalid
  }
  guard (Some(decode_suite(raw)) catch { _ => None }) is Some(s) else {
    return invalid
  }
  guard locate(s, mask) is Some(result) else { return invalid }
  @json.to_json(result).stringify()
}
