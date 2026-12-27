///|
/// Ordinal applies to the submitted edit order, bit 0 is the first edit.
/// The first two probes are the no-edit control and the full edit set.
/// Then cover small subsets first. A passing full set never prunes smaller ones.
pub fn plan(edits : Int32, budget : Int32) -> Array[Int32] {
  if edits < 1 || edits > 16 || budget < 1 {
    return []
  }
  let n = 1 << edits
  let picked = [0]
  if budget > 1 {
    picked.push(n - 1)
  }
  for size in 1..<edits {
    for mask in 1..<(n - 1) {
      if picked.length() >= budget {
        return picked
      }
      if mask.popcnt() == size {
        picked.push(mask)
      }
    }
  }
  picked
}

///|
#derive(@json.ToJson)
pub(all) struct Report {
  status : String
  table : String
  witness : Int32
  masking : Int32
  minimum_proven : Bool
  masking_proven : Bool
  missing : Int32
  inconclusive : Int32
  findings : Array[Finding]
  counterexamples : Array[Counterexample]
}

///|
/// Require a baseline and unique masks, never reinterpret missing evidence as
/// a pass. A minimum is certified only if all smaller subsets are resolved.
pub fn analyze(s : Suite) -> Report? {
  if !valid_layout(s) {
    return None
  }
  let n = 1 << s.edits.length()
  if s.cases.is_empty() || s.cases.length() > n {
    return None
  }
  let index : Map[Int32, Trial] = Map([])
  // Reject accidental aliases on both sides, independent of the row order.
  // Repeated input cannot tell us which independent edits were exercised.
  let counts : Map[String, Int32] = Map([])
  for t in s.cases {
    if t.mask < 0 || t.mask >= n || index.contains(t.mask) {
      return None
    }
    index[t.mask] = t
    if t.mask != 0 {
      let key = t.incremental.input
      counts[key] = counts.get(key).unwrap_or(0) + 1
    }
  }
  guard index.get(0) is Some(zero) else { return None }
  let codes = Array::make(n, '?')
  let findings = []
  let mut unknown = 0
  for mask in 0..<n {
    if index.get(mask) is Some(trial) {
      let measured = inspect_trial(s, trial, zero.base)
      let f = if mask != 0 && counts[trial.incremental.input] > 1 {
        { ..measured, status: "duplicate-input", }
      } else {
        measured
      }
      findings.push(f)
      codes[mask] = outcome_code(f)
      if codes[mask] == '?' {
        unknown += 1
      }
    }
  }
  let table = String::from_array(codes[:])
  let witness = min_witness(table)
  let masking = if witness > 0 { masking_case(table, witness) } else { -1 }
  let gaps = proof_gaps(table)
  let missing = n - s.cases.length()
  let status = verdict(witness, missing + unknown)
  Some({
    status,
    table,
    witness,
    masking,
    minimum_proven: match gaps {
      Some(g) => g.smaller_failures.is_empty()
      None => false
    },
    masking_proven: match gaps {
      Some(g) => masking > 0 && g.nearer_passes.is_empty()
      None => false
    },
    missing,
    inconclusive: unknown,
    findings,
    counterexamples: frontier(table).unwrap_or([]),
  })
}

///|
fn outcome_code(f : Finding) -> Char {
  match f.status {
    "match" => '='
    "stale-suspect" => 'S'
    "diverged" => 'D'
    _ => '?'
  }
}

///|
fn verdict(witness : Int32, unresolved : Int32) -> String {
  if witness == -2 {
    "invalid-control"
  } else if witness > 0 {
    "mismatch"
  } else if unresolved > 0 {
    "incomplete"
  } else {
    "match"
  }
}

///|
fn decode_value(raw : String) -> @json.Json raise {
  let v = @json.parse(
    raw[:],
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  )
  if !sound_numbers(v, false) {
    fail("non-integral build metadata or a number outside the supported range")
  }
  v
}

///|
fn decode_suite(raw : String) -> Suite raise {
  @json.from_json(decode_value(raw))
}

///|
/// A bounded read-only entry point. No paths or commands are accepted.
#export_name("review")
pub fn review(raw : String) -> String {
  let invalid = "{\"status\":\"invalid-evidence\"}"
  if raw.length() > 8388608 {
    return invalid
  }
  guard (Some(decode_suite(raw)) catch { _ => None }) is Some(s) else {
    return invalid
  }
  guard analyze(s) is Some(r) else { return invalid }
  @json.to_json(r).stringify()
}

///|
#export_name("budget_plan")
pub fn budget_plan(edits : Int32, budget : Int32) -> String {
  @json.to_json(plan(edits, budget)).stringify()
}
