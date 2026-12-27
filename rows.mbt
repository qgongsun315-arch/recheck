///|
/// A reader accepts one compact v2 control suite, then individual trials.
/// A malformed record makes the reader permanently invalid.
struct RowReader {
  header : Suite?
  flags : Array[Char]
  inputs : Map[String, Int32]
  mut last : Int32
  mut count : Int32
  mut rejected : Bool
}

///|
/// The header is a v2 suite with only the unchanged control.
#export_name("begin_rows")
pub fn begin_rows(raw : String) -> RowReader {
  let header = if raw.length() > 8388608 {
    None
  } else {
    Some(decode_suite(raw)) catch {
      _ => None
    }
  }
  if header is Some(s) &&
    s.cases.length() == 1 &&
    s.cases[0].mask == 0 &&
    valid_layout(s) {
    let zero = s.cases[0]
    let flags = Array::make(1 << s.edits.length(), '?')
    flags[0] = if inspect_trial(s, zero, zero.base).status == "match" {
      '='
    } else {
      '?'
    }
    return {
      header,
      flags,
      inputs: Map([]),
      last: 0,
      count: 1,
      rejected: false,
    }
  }
  {
    header: None,
    flags: [],
    inputs: Map([]),
    last: 0,
    count: 0,
    rejected: true,
  }
}

///|
fn parse_row(raw : String) -> Trial raise {
  @json.from_json(decode_value(raw))
}

///|
/// Keep only snapshot identities and flags after a trial is inspected.
fn RowReader::accept(self : RowReader, raw : String) -> Trial? {
  if self.rejected {
    return None
  }
  self.rejected = true
  guard self.header is Some(s) && raw.length() <= 8388608 else { return None }
  guard (Some(parse_row(raw)) catch { _ => None }) is Some(t) else {
    return None
  }
  let m = t.mask
  if m <= self.last || m >= self.flags.length() {
    return None
  }
  let key = t.incremental.input
  // A collision invalidates the earlier row too, just as in analyze().
  if self.inputs.get(key) is Some(prior) {
    self.flags[prior] = '?'
  } else {
    self.inputs[key] = m
    self.flags[m] = outcome_code(inspect_trial(s, t, s.cases[0].base))
  }
  self.count += 1
  self.last = m
  self.rejected = false
  Some(t)
}

///|
/// Feed a single trial in increasing mask order. False poisons this reader.
#export_name("append_row")
pub fn append_row(reader : RowReader, raw : String) -> Bool {
  reader.accept(raw) is Some(_)
}

///|
#derive(@json.ToJson)
pub(all) struct RowSummary {
  status : String
  table : String
  missing : Int32
  inconclusive : Int32
  plan : ProbePlan?
}

///|
pub fn summarize_rows(reader : RowReader, limit : Int32) -> RowSummary? {
  if reader.rejected || limit < 1 || limit > 65536 {
    return None
  }
  let table = String::from_array(reader.flags[:])
  let mut unresolved = 0
  for c in reader.flags {
    if c == '?' {
      unresolved += 1
    }
  }
  let missing = reader.flags.length() - reader.count
  Some({
    status: verdict(min_witness(table), unresolved),
    table,
    missing,
    inconclusive: unresolved - missing,
    plan: recommend(table, limit),
  })
}

///|
#export_name("finish_rows")
pub fn finish_rows(reader : RowReader, limit : Int32) -> String {
  guard summarize_rows(reader, limit) is Some(s) else {
    return "{\"status\":\"invalid-evidence\"}"
  }
  @json.to_json(s).stringify()
}
