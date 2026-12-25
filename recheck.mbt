///|
/// Compare observable output. Build failures must be rejected by the caller.
#export_name("classify")
pub fn classify(
  base : String,
  incremental : String,
  clean_a : String,
  clean_b : String,
) -> String {
  if clean_a != clean_b {
    "unstable"
  } else if incremental == clean_a {
    "match"
  } else if incremental == base {
    "stale-suspect"
  } else {
    "diverged"
  }
}

///|
/// Index = subset bitmask. 0 is the unchanged control, never a witness.
/// '=' match, 'S' suspect, 'D' other mismatch, '?' unstable or unavailable.
/// Non-monotone failures require checking subsets even if the full set passes.
/// -1: no observed mismatch; -2: invalid table or failed baseline.
#export_name("min_witness")
pub fn min_witness(table : String) -> Int32 {
  let n = table.length()
  if n < 2 || n > 65536 || n.popcnt() != 1 || table[0] != b'='.to_uint16() {
    return -2
  }
  let mut best = -1
  for mask in 1..<n {
    let flag = table[mask]
    if flag == b'S'.to_uint16() || flag == b'D'.to_uint16() {
      if best == -1 || mask.popcnt() < best.popcnt() {
        best = mask
      }
    } else if flag != b'='.to_uint16() && flag != b'?'.to_uint16() {
      return -2
    }
  }
  best
}

///|
/// Smallest observed strict superset with a match, for an observed mismatch.
/// -1 means none observed; -2 means the table or the witness is invalid.
#export_name("masking_case")
pub fn masking_case(table : String, witness : Int32) -> Int32 {
  if min_witness(table) < 0 || witness <= 0 || witness >= table.length() {
    return -2
  }
  let flag = table[witness]
  if flag != b'S'.to_uint16() && flag != b'D'.to_uint16() {
    return -2
  }
  let mut best = -1
  for mask in (witness + 1)..<table.length() {
    if (mask & witness) == witness && table[mask] == b'='.to_uint16() {
      if best == -1 || mask.popcnt() < best.popcnt() {
        best = mask
      }
    }
  }
  best
}
