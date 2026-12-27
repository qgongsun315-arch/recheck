///|
/// A plan for the exact (witness, masking) pair, including the deterministic
/// tie-break on mask ID. This is separate from proving a full build clean.
#derive(@json.ToJson)
pub(all) struct ProbePlan {
  witness : Int32
  masking : Int32
  unresolved : Int32
  witness_blockers : Int32
  masking_blockers : Int32
  selection_proven : Bool
  next : Array[Int32]
}

///|
fn precedes(candidate : Int32, best : Int32) -> Bool {
  best < 0 ||
  candidate.popcnt() < best.popcnt() ||
  (candidate.popcnt() == best.popcnt() && candidate < best)
}

///|
/// Assuming completed cells remain fixed, the selected pair is invariant
/// exactly when both blocker sets are empty. Probe witness blockers first:
/// changing the witness changes which supersets are relevant. Rerun after
/// every batch. Bucketing by popcount keeps time and space linear in rows.
pub fn recommend(table : String, limit : Int32) -> ProbePlan? {
  if limit < 1 || limit > 65536 {
    return None
  }
  let w = min_witness(table)
  if w == -2 {
    return None
  }
  let p = if w > 0 { masking_case(table, w) } else { -1 }
  let mut unknown = 0
  let mut fail_count = 0
  let mut pass_count = 0
  let sizes = 1 + (table.length() - 1).popcnt()
  let buckets : Array[Array[Int32]] = Array::makei(2 * sizes, _ => [])
  for m in 1..<table.length() {
    if table[m] != b'?'.to_uint16() {
      continue
    }
    unknown += 1
    if precedes(m, w) {
      fail_count += 1
      buckets[m.popcnt()].push(m)
    } else if w > 0 && (m & w) == w && precedes(m, p) {
      pass_count += 1
      buckets[sizes + m.popcnt()].push(m)
    }
  }
  let next = []
  for bucket in buckets {
    for m in bucket {
      if next.length() == limit {
        break
      }
      next.push(m)
    }
  }
  Some({
    witness: w,
    masking: p,
    unresolved: unknown,
    witness_blockers: fail_count,
    masking_blockers: pass_count,
    selection_proven: fail_count + pass_count == 0,
    next,
  })
}

///|
#export_name("recommend_json")
pub fn recommend_json(table : String, limit : Int32) -> String {
  guard recommend(table, limit) is Some(plan) else { return "null" }
  @json.to_json(plan).stringify()
}
