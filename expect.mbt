///|
/// Independently specified outcome for one input, with the same row-major
/// numeric layout and exact string states as an Observation.
#derive(@json.ToJson, @json.FromJson)
pub(all) struct ExpectedCase {
  mask : Int32
  input : String
  states : Array[String]
  values : Array[Double]
}

///|
/// Keep this specification independent of program output. Pin the context,
/// ordering and tolerances so a collector cannot silently widen the check.
#derive(@json.ToJson, @json.FromJson)
pub(all) struct Expectations {
  schema : String
  context : String
  edits : Array[String]
  fields : Array[String]
  samples : Int32
  abs_tol : Array[Double]
  cases : Array[ExpectedCase]
}

///|
/// A true flag means this output missed the independently specified target.
/// The baseline of every row is checked against the target for mask zero.
#derive(@json.ToJson)
pub(all) struct ExpectationFailure {
  mask : Int32
  base_wrong : Bool
  incremental_wrong : Bool
  clean_a_wrong : Bool
  clean_b_wrong : Bool
  outputs_differ : Bool
}

///|
/// Examples are limited to the first 16 failing masks, in ascending order.
/// Counts include the entire grid. An inconclusive input has no credited rows.
#derive(@json.ToJson)
pub(all) struct ExpectationReport {
  status : String
  reason : String
  at_mask : Int32
  compared : Int32
  failed : Int32
  shared_misses : Int32
  outputs_differ : Int32
  examples : Array[ExpectationFailure]
}

///|
fn expect_blocked(reason : String, mask~ : Int32 = -1) -> ExpectationReport {
  {
    status: "inconclusive",
    reason,
    at_mask: mask,
    compared: 0,
    failed: 0,
    shared_misses: 0,
    outputs_differ: 0,
    examples: [],
  }
}

///|
/// Require complete, aligned evidence first. A shared miss is a differential
/// match where all three post-edit observations miss the expected output.
/// An agreement between two measurements within tolerance is not transitive.
pub fn check_expected(s : Suite, spec : Expectations) -> ExpectationReport {
  guard analyze(s) is Some(r) else { return expect_blocked("invalid-evidence") }
  if r.status == "invalid-control" || r.missing != 0 || r.inconclusive != 0 {
    return expect_blocked("coverage")
  }
  if spec.schema != "recheck/expect-v1" ||
    spec.edits != s.edits ||
    spec.fields != s.fields ||
    spec.samples != s.samples ||
    spec.abs_tol != s.abs_tol {
    return expect_blocked("layout")
  }
  let n = r.table.length()
  if spec.cases.length() != n {
    return expect_blocked("target-coverage")
  }
  let by_mask : Map[Int32, Trial] = Map([])
  for t in s.cases {
    by_mask[t.mask] = t
  }
  if spec.context != by_mask[0].base.context {
    return expect_blocked("context")
  }
  let expected : Map[Int32, Observation] = Map([])
  for c in spec.cases {
    let mask = c.mask
    if mask < 0 || mask >= n || expected.contains(mask) {
      return expect_blocked("target-mask", mask~)
    }
    if c.input != by_mask[mask].incremental.input {
      return expect_blocked("input", mask~)
    }
    if c.values.length() != spec.samples * spec.fields.length() {
      return expect_blocked("target-shape", mask~)
    }
    for value in c.values {
      if !value.is_finite() || value.abs() > 9007199254740991.0 {
        return expect_blocked("target-number", mask~)
      }
    }
    expected[mask] = {
      input: c.input,
      context: spec.context,
      states: c.states,
      values: c.values,
      exit_code: 0,
    }
  }
  let examples = []
  let mut failed = 0
  let mut shared = 0
  let mut different = 0
  for mask in 0..<n {
    let t = by_mask[mask]
    let e = expected[mask]
    let base_wrong = !compatible(t.base, expected[0], spec.abs_tol)
    let incremental_wrong = !compatible(t.incremental, e, spec.abs_tol)
    let clean_a_wrong = !compatible(t.clean_a, e, spec.abs_tol)
    let clean_b_wrong = !compatible(t.clean_b, e, spec.abs_tol)
    let outputs_differ = r.table[mask] != b'='.to_uint16()
    if outputs_differ {
      different += 1
    } else if incremental_wrong && clean_a_wrong && clean_b_wrong {
      shared += 1
    }
    if base_wrong ||
      incremental_wrong ||
      clean_a_wrong ||
      clean_b_wrong ||
      outputs_differ {
      failed += 1
      if examples.length() < 16 {
        examples.push(ExpectationFailure::{
          mask,
          base_wrong,
          incremental_wrong,
          clean_a_wrong,
          clean_b_wrong,
          outputs_differ,
        })
      }
    }
  }
  {
    status: if failed == 0 {
      "verified"
    } else {
      "violated"
    },
    reason: "",
    at_mask: -1,
    compared: n,
    failed,
    shared_misses: shared,
    outputs_differ: different,
    examples,
  }
}

///|
/// FromJson requires all declared fields. Also enforce the exact member
/// counts here to reject extra keys (e.g. a second, misspelled tolerance).
fn strict_expect_shape(raw : @json.Json, target : Bool) -> Bool {
  guard raw is Object(top) &&
    top.length() == (if target { 7 } else { 6 }) &&
    top.get("cases") is Some(Array(rows)) else {
    return false
  }
  for row in rows {
    guard row is Object(fields) &&
      fields.length() == (if target { 4 } else { 5 }) else {
      return false
    }
    if !target {
      for key in ["base", "incremental", "clean_a", "clean_b"] {
        guard fields.get(key) is Some(Object(point)) && point.length() == 5 else {
          return false
        }
      }
    }
  }
  true
}

///|
/// Check one v2 suite against a separate recheck/expect-v1 specification.
/// Neither result data nor collector-controlled names appear in the output.
#export_name("expect_json")
pub fn expect_json(evidence : String, targets : String) -> String {
  let result = if evidence.length() > 8388608 || targets.length() > 8388608 {
    expect_blocked("size")
  } else {
    try {
      let a = decode_value(evidence)
      let b = decode_value(targets)
      if !strict_expect_shape(a, false) || !strict_expect_shape(b, true) {
        expect_blocked("keys")
      } else {
        check_expected(@json.from_json(a), @json.from_json(b))
      }
    } catch {
      _ => expect_blocked("decode")
    }
  }
  @json.to_json(result).stringify()
}
