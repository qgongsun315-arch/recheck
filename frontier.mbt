///|
/// Minimal by inclusion, not just the fewest edits in the entire table.
/// certified means every proper subset was actually observed to pass.
#derive(@json.ToJson)
pub(all) struct Counterexample {
  mask : Int32
  certified : Bool
  nearest_pass : Int32
}

///|
/// For each mask carry two bits up the Boolean lattice (failure/unknown in
/// any subset), and the cheapest passing superset down it. Skip known
/// non-minimal failures. O(k * 2^k) time and O(2^k) space, k <= 16.
pub fn frontier(table : String) -> Array[Counterexample]? {
  if min_witness(table) == -2 {
    return None
  }
  let n = table.length()
  let below = Array::make(n, 0)
  let above = Array::make(n, -1)
  for m in 0..<n {
    let f = table[m]
    if f == b'='.to_uint16() {
      above[m] = m
    } else if f == b'?'.to_uint16() {
      below[m] = 2
    } else {
      below[m] = 1
    }
  }
  let mut bit = 1
  while bit < n {
    for m in 0..<n {
      if (m & bit) != 0 {
        continue
      }
      let parent = m | bit
      below[parent] = below[parent] | below[m]
      let u = above[parent]
      let v = above[m]
      if u >= 0 &&
        (
          v < 0 ||
          u.popcnt() < v.popcnt() ||
          (u.popcnt() == v.popcnt() && u < v)
        ) {
        above[m] = u
      }
    }
    bit = bit << 1
  }
  let out = []
  for m in 1..<n {
    if table[m] != b'S'.to_uint16() && table[m] != b'D'.to_uint16() {
      continue
    }
    let mut bits = m
    let mut flags = 0
    while bits != 0 {
      let low = bits & -bits
      flags = flags | below[m - low]
      bits = bits - low
    }
    if (flags & 1) == 0 {
      out.push({ mask: m, certified: flags == 0, nearest_pass: above[m], })
    }
  }
  Some(out)
}

///|
#export_name("frontier_json")
pub fn frontier_json(table : String) -> String {
  guard frontier(table) is Some(items) else { return "null" }
  @json.to_json(items).stringify()
}
