///|
/// JSON syntax has already been validated. Check the decimal spelling before
/// Int32 conversion. An integral binary64 value may come from a fractional
/// token. Never convert a nonzero measurement into a zero by underflow.
fn representable_number(n : Double, raw : String, integer : Bool) -> Bool {
  if !n.is_finite() {
    return false
  }
  if !integer && n != 0.0 {
    return true
  }
  let mut nonzero = false
  let mut fraction = false
  let mut decimals = 0
  let mut trailing = 0
  let mut exponent = 0
  let mut negative = false
  let mut in_exponent = false
  for c in raw {
    if in_exponent {
      if c == '-' {
        negative = true
      } else if c != '+' && exponent < raw.length() {
        // Beyond the token length even the longest mantissa cannot cancel
        // this shift. The input cap keeps the last multiply in Int32 range.
        exponent = exponent * 10 + (c.to_int() - '0'.to_int())
      }
    } else if c == 'e' || c == 'E' {
      in_exponent = true
    } else if c == '.' {
      fraction = true
    } else if c != '-' {
      if fraction {
        decimals += 1
      }
      if c == '0' {
        trailing += 1
      } else {
        nonzero = true
        trailing = 0
      }
    }
  }
  if !nonzero {
    return true
  }
  if n == 0.0 {
    return false
  }
  let shift = if negative { -exponent } else { exponent }
  shift >= decimals - trailing
}

///|
/// Validate the tokens the same parser consumed. String contents, including
/// escaped JSON and numeric identifiers, are never treated as numbers.
fn sound_numbers(value : @json.Json, integer : Bool) -> Bool {
  match value {
    Number(n, repr=Some(raw)) => representable_number(n, raw, integer)
    Number(_, repr=None) => false
    Object(entries) => {
      for name, item in entries {
        let exact = name == "samples" || name == "mask" || name == "exit_code"
        if !sound_numbers(item, exact) {
          return false
        }
      }
      true
    }
    Array(items) => {
      for item in items {
        if !sound_numbers(item, false) {
          return false
        }
      }
      true
    }
    _ => true
  }
}
