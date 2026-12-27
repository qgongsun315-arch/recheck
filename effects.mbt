///|
/// Outcomes on the 2^(k-1) pairs differing by one edit. The four masking
/// subcounts partition fail_to_pass. Unknown cells never count as passes.
#derive(@json.ToJson)
pub(all) struct EditEffect {
  bit : Int32
  pass_to_pass : Int32
  pass_to_fail : Int32
  fail_to_fail : Int32
  fail_to_pass : Int32
  unresolved : Int32
  stable_target : Int32
  unchanged_output : Int32
  changed_target : Int32
  boundary : Int32
}

///|
/// One representative of a direction and evidence category for an edit.
/// The minimum starting mask by edit count and then ID is reported.
#derive(@json.ToJson)
pub(all) struct Switch {
  bit : Int32
  from_mask : Int32
  to_mask : Int32
  relation : String
}

///|
#derive(@json.ToJson)
pub(all) struct Effects {
  status : String
  table : String
  pairs : Int32
  edits : Array[EditEffect]
  examples : Array[Switch]
}

///|
fn agrees_with_both(
  x : Observation,
  trial : Trial,
  tol : Array[Double],
) -> Bool {
  compatible(x, trial.clean_a, tol) && compatible(x, trial.clean_b, tol)
}

///|
/// Distinguish a passing output at a stable target from one where the
/// target moved. The two clean pairs can overlap without being mutually
/// interchangeable. In that case we report a boundary, not a cause.
fn masking_relation(x : Trial, y : Trial, tol : Array[Double]) -> String {
  let mut matches = 0
  for left in [x.clean_a, x.clean_b] {
    for right in [y.clean_a, y.clean_b] {
      if compatible(left, right, tol) {
        matches += 1
      }
    }
  }
  let old_passes_new = agrees_with_both(x.incremental, y, tol)
  let new_passes_old = agrees_with_both(y.incremental, x, tol)
  if matches == 4 {
    if old_passes_new || !new_passes_old {
      return "boundary"
    }
    return "stable-target"
  }
  if matches != 0 || new_passes_old {
    return "boundary"
  }
  if compatible(x.incremental, y.incremental, tol) {
    if !old_passes_new {
      return "boundary"
    }
    return "unchanged-output"
  }
  "changed-target"
}

///|
fn effect_for(
  bit : Int32,
  cells : String,
  index : Map[Int32, Trial],
  tol : Array[Double],
  examples : Array[Switch],
) -> EditEffect {
  let flag = 1 << bit
  let mut pp = 0
  let mut pf = 0
  let mut ff = 0
  let mut fp = 0
  let mut unknown = 0
  let mut stable = 0
  let mut same = 0
  let mut moved = 0
  let mut ambiguous = 0
  let seen : Map[String, Int32] = Map([])
  for m in 0..<cells.length() {
    if (m & flag) != 0 {
      continue
    }
    let upper = m | flag
    let x = cells[m]
    let y = cells[upper]
    if x == b'?'.to_uint16() || y == b'?'.to_uint16() {
      unknown += 1
      continue
    }
    let kind = if x == b'='.to_uint16() {
      if y == b'='.to_uint16() {
        pp += 1
        continue
      }
      pf += 1
      "exposed"
    } else {
      if y != b'='.to_uint16() {
        ff += 1
        continue
      }
      fp += 1
      let k = masking_relation(index[m], index[upper], tol)
      match k {
        "stable-target" => stable += 1
        "unchanged-output" => same += 1
        "changed-target" => moved += 1
        _ => ambiguous += 1
      }
      k
    }
    if precedes(m, seen.get(kind).unwrap_or(-1)) {
      seen[kind] = m
    }
  }
  for
    relation in [
      "exposed", "stable-target", "unchanged-output", "changed-target", "boundary",
    ] {
    if seen.get(relation) is Some(m) {
      examples.push({ bit, from_mask: m, to_mask: m | flag, relation, })
    }
  }
  {
    bit,
    pass_to_pass: pp,
    pass_to_fail: pf,
    fail_to_fail: ff,
    fail_to_pass: fp,
    unresolved: unknown,
    stable_target: stable,
    unchanged_output: same,
    changed_target: moved,
    boundary: ambiguous,
  }
}

///|
/// Hold the other edits fixed and toggle one bit. We measure associations
/// in the supplied data, without inferring the behavior of unobserved cases.
pub fn effects(s : Suite) -> Effects? {
  guard analyze(s) is Some(r) else { return None }
  if r.status == "invalid-control" {
    return Some({
      status: r.status,
      table: r.table,
      pairs: 0,
      edits: [],
      examples: [],
    })
  }
  let index : Map[Int32, Trial] = Map([])
  for t in s.cases {
    index[t.mask] = t
  }
  let examples = []
  let edits = []
  for bit in 0..<s.edits.length() {
    edits.push(effect_for(bit, r.table, index, s.abs_tol, examples))
  }
  Some({
    status: r.status,
    table: r.table,
    pairs: edits.length() * (r.table.length() / 2),
    edits,
    examples,
  })
}

///|
#export_name("effects_json")
pub fn effects_json(raw : String) -> String {
  let invalid = "{\"status\":\"invalid-evidence\"}"
  if raw.length() > 8388608 {
    return invalid
  }
  guard (Some(decode_suite(raw)) catch { _ => None }) is Some(s) else {
    return invalid
  }
  guard effects(s) is Some(r) else { return invalid }
  @json.to_json(r).stringify()
}
