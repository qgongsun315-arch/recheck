///|
/// A counterexample to dropping one fixed bit. The example agrees with
/// every remaining constraint. An unmeasured blocker is not a passing run.
#derive(@json.ToJson)
pub(all) struct Blocker {
  bit : Int32
  configuration : Int32
  missing : Bool
}

///|
/// Applying a condition means (configuration & fixed_mask) == levels.
/// The lower bound treats every unknown as a potential failure.
/// The certified mask excludes every unknown, not just observed passes.
#derive(@json.ToJson)
pub(all) struct Condition {
  anchor : Int32
  fixed_mask : Int32
  levels : Int32
  matched_failures : Int32
  minimum_bits : Int32
  lower_bound : Int32
  minimum_proven : Bool
  selection_proven : Bool
  blockers : Array[Blocker]
}

///|
/// For every subset of free bits store an example inconsistent with the
/// claim that all matching settings fail. Prefer an observed pass over a
/// missing setting, then the smaller configuration ID.
fn combine_blocker(a : Int32, b : Int32, cells : String) -> Int32 {
  if a < 0 {
    return b
  }
  if b < 0 {
    return a
  }
  let pass_a = cells[a] == b'='.to_uint16()
  let pass_b = cells[b] == b'='.to_uint16()
  if (pass_a && !pass_b) || (pass_a == pass_b && a < b) {
    a
  } else {
    b
  }
}

///|
/// What is the smallest set of settings that suffices for a failure
/// *inside this grid* and contains the given failing anchor?
///
/// A configuration j satisfies the selected levels iff j XOR anchor is
/// a subset of the free bits. Index each non-failure by that difference,
/// then fold over subsets. The resulting array answers all 2^k queries
/// together in O(k * 2^k) time and O(2^k) space.
pub fn condition(cells : String, anchor : Int32) -> Condition? {
  let n = cells.length()
  if n < 2 || n > 65536 || n.popcnt() != 1 || anchor < 0 || anchor >= n {
    return None
  }
  let symptom = cells[anchor]
  if symptom != b'S'.to_uint16() && symptom != b'D'.to_uint16() {
    return None
  }
  let all = n - 1
  let k = all.popcnt()
  // If changing one bit alone breaks the symptom, any sufficient condition
  // must fix it. Missing one-bit neighbors are mandatory only for the
  // conservative bound. Check these bounds before doing the subset fold.
  let mut hard = 0
  let mut soft = 0
  for bit in 0..<k {
    let flag = 1 << bit
    let neighbor = cells[anchor ^ flag]
    if neighbor == b'='.to_uint16() {
      hard = hard | flag
      soft = soft | flag
    } else if neighbor == b'?'.to_uint16() {
      hard = hard | flag
    }
  }
  let mut sufficient = true
  let witnesses = Array::make(k, -1)
  for j in 0..<n {
    let code = cells[j]
    if code == b'='.to_uint16() || code == b'?'.to_uint16() {
      let delta = j ^ anchor
      let forced = delta & hard
      if forced == 0 || (code == b'='.to_uint16() && (delta & soft) == 0) {
        sufficient = false
      } else if forced.popcnt() == 1 {
        let bit = forced.ctz()
        witnesses[bit] = combine_blocker(witnesses[bit], j, cells)
      }
    } else if code != b'S'.to_uint16() && code != b'D'.to_uint16() {
      return None
    }
  }
  if sufficient {
    return Some(condition_result(cells, anchor, hard, soft, witnesses))
  }
  let blockers = Array::make(n, -1)
  for j in 0..<n {
    let code = cells[j]
    if code == b'='.to_uint16() || code == b'?'.to_uint16() {
      blockers[j ^ anchor] = j
    }
  }
  for bit in 0..<k {
    let flag = 1 << bit
    for free in 0..<n {
      if (free & flag) != 0 {
        blockers[free] = combine_blocker(
          blockers[free],
          blockers[free - flag],
          cells,
        )
      }
    }
  }
  // Fixing all bits always isolates the validated failing anchor.
  let mut certified = all
  let mut optimistic = all
  for fixed in 0..<n {
    let index = blockers[all ^ fixed]
    if index < 0 && precedes(fixed, certified) {
      certified = fixed
    }
    if (index < 0 || cells[index] == b'?'.to_uint16()) &&
      precedes(fixed, optimistic) {
      optimistic = fixed
    }
  }
  for bit in 0..<k {
    witnesses[bit] = blockers[(all ^ certified) | (1 << bit)]
  }
  Some(condition_result(cells, anchor, certified, optimistic, witnesses))
}

///|
fn condition_result(
  cells : String,
  anchor : Int32,
  certified : Int32,
  optimistic : Int32,
  witnesses : Array[Int32],
) -> Condition {
  let evidence = []
  let k = witnesses.length()
  for bit in 0..<k {
    let flag = 1 << bit
    if (certified & flag) == 0 {
      continue
    }
    let account = witnesses[bit]
    // Minimality ensures that releasing the bit admits a non-failure.
    evidence.push({
      bit,
      configuration: account,
      missing: cells[account] == b'?'.to_uint16(),
    })
  }
  {
    anchor,
    fixed_mask: certified,
    levels: anchor & certified,
    matched_failures: 1 << (k - certified.popcnt()),
    minimum_bits: certified.popcnt(),
    lower_bound: optimistic.popcnt(),
    minimum_proven: certified.popcnt() == optimistic.popcnt(),
    selection_proven: certified == optimistic,
    blockers: evidence,
  }
}

///|
#export_name("condition_json")
pub fn condition_json(cells : String, anchor : Int32) -> String {
  guard condition(cells, anchor) is Some(c) else { return "null" }
  @json.to_json(c).stringify()
}
