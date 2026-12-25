///|
/// A nearest observed passing superset is not necessarily proven nearest.
/// Buckets contain only missing or unresolved cases that could strictly
/// improve one of the observed costs. Tied masks do not change minimal size.
#derive(@json.ToJson)
pub(all) struct ProofGaps {
  smaller_failures : Array[Int32]
  nearer_passes : Array[Int32]
}

///|
pub fn proof_gaps(table : String) -> ProofGaps? {
  let w = min_witness(table)
  if w <= 0 {
    return None
  }
  let pass = masking_case(table, w)
  let smaller_failures = []
  let nearer_passes = []
  for i in 1..<table.length() {
    if table[i] != b'?'.to_uint16() {
      continue
    }
    if i.popcnt() < w.popcnt() {
      smaller_failures.push(i)
    }
    if (i & w) == w && (pass < 0 || i.popcnt() < pass.popcnt()) {
      nearer_passes.push(i)
    }
  }
  Some({ smaller_failures, nearer_passes, })
}

///|
#export_name("gaps_json")
pub fn gaps_json(table : String) -> String {
  guard proof_gaps(table) is Some(g) else { return "null" }
  @json.to_json(g).stringify()
}
