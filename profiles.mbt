///|
/// A pair of runs differs only in one setting. Counts are directional:
/// "+" means changing the setting from level zero to level one.
#derive(@json.ToJson)
pub(all) struct Setting {
  bit : Int32
  to_failure : Int32
  to_pass : Int32
  unchanged : Int32
  unresolved : Int32
}

///|
/// Each square holds all other settings fixed. In a crossover, toggling
/// either setting alone flips the outcome, and toggling both restores it.
#derive(@json.ToJson)
pub(all) struct Interaction {
  bit_a : Int32
  bit_b : Int32
  observed : Int32
  unresolved : Int32
  crossovers : Int32
  first_corner : Int32
}

///|
#derive(@json.ToJson)
pub(all) struct Profile {
  failures : Int32
  passes : Int32
  unresolved : Int32
  settings : Array[Setting]
  interactions : Array[Interaction]
}

///|
/// Compare a fixed probe across a factorial experiment. Here index 0
/// denotes the first *configuration*, not the unedited control. Every
/// cell must come from a separate checked run of the same probe.
/// S and D both denote a difference. '?' leaves every incident edge
/// and square unresolved. There is no extrapolation to other settings.
pub fn profile(cells : String) -> Profile? {
  let n = cells.length()
  if n < 2 || n > 65536 || n.popcnt() != 1 {
    return None
  }
  let k = (n - 1).popcnt()
  let mut failures = 0
  let mut passes = 0
  let mut unresolved = 0
  let values = Array::make(n, 0)
  for i in 0..<n {
    let ch = cells[i]
    if ch == b'='.to_uint16() {
      passes += 1
    } else if ch == b'S'.to_uint16() || ch == b'D'.to_uint16() {
      failures += 1
      values[i] = 1
    } else if ch == b'?'.to_uint16() {
      unresolved += 1
      values[i] = -1
    } else {
      return None
    }
  }
  let settings = []
  let interactions = []
  for a in 0..<k {
    let x = 1 << a
    let mut up = 0
    let mut down = 0
    let mut same = 0
    let mut missing = 0
    for m in 0..<n {
      if (m & x) != 0 {
        continue
      }
      let left = values[m]
      let right = values[m | x]
      if left < 0 || right < 0 {
        missing += 1
      } else if left == right {
        same += 1
      } else if left == 0 {
        up += 1
      } else {
        down += 1
      }
    }
    settings.push({
      bit: a,
      to_failure: up,
      to_pass: down,
      unchanged: same,
      unresolved: missing,
    })
    for b in (a + 1)..<k {
      let y = 1 << b
      let both = x | y
      let mut holes = 0
      let mut crosses = 0
      let mut first = -1
      for m in 0..<n {
        if (m & both) != 0 {
          continue
        }
        let v = values[m]
        let vx = values[m | x]
        let vy = values[m | y]
        let vxy = values[m | both]
        if v < 0 || vx < 0 || vy < 0 || vxy < 0 {
          holes += 1
        } else if v == vxy && vx == vy && v != vx {
          crosses += 1
          if first < 0 {
            first = m
          }
        }
      }
      interactions.push({
        bit_a: a,
        bit_b: b,
        observed: n / 4 - holes,
        unresolved: holes,
        crossovers: crosses,
        first_corner: first,
      })
    }
  }
  Some({ failures, passes, unresolved, settings, interactions, })
}

///|
#export_name("profile_json")
pub fn profile_json(cells : String) -> String {
  guard profile(cells) is Some(p) else { return "null" }
  @json.to_json(p).stringify()
}
