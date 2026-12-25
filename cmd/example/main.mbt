///|
/// The function being observed returns the length of a generated header.
/// A changes the header; B touches a client and forces a fresh compile.
fn point(input : String, length : Double) -> @rc.Observation {
  {
    input,
    context: "isolated-fixture",
    exit_code: 0,
    states: ["ok"],
    values: [length],
  }
}

///|
fn scenario(rebuild : Bool) -> @rc.Suite {
  let cases : Array[@rc.Trial] = []
  for mask in 0..<4 {
    let key = "source-\{mask}"
    let target = if (mask & 1) == 1 { 12.0 } else { 13.0 }
    let value = if mask == 1 && !rebuild { 13.0 } else { target }
    cases.push({
      mask,
      base: point("source-0", 13.0),
      incremental: point(key, value),
      clean_a: point(key, target),
      clean_b: point(key, target),
    })
  }
  {
    schema: "recheck/v2",
    edits: ["alias", "comment"],
    fields: ["length"],
    samples: 1,
    abs_tol: [0.0],
    cases,
  }
}

///|
fn main {
  let before = scenario(false)
  let after = scenario(true)
  let result = @rc.analyze(before).unwrap()
  println(
    "partial: \{result.table}, witness=\{result.witness}, masking=\{result.masking}",
  )
  println("control: \{@rc.analyze(after).unwrap().table}")
  println("comparison: \{@rc.contrast(before,after).status}")
}

///|
test "consumer package checks both intervention directions" {
  let partial = scenario(false)
  let control = scenario(true)
  let r = @rc.analyze(partial).unwrap()
  assert_eq(r.table, "=S==")
  assert_true(r.minimum_proven && r.masking_proven)
  assert_eq(@rc.contrast(partial, control).status, "recovered")
  assert_eq(@rc.contrast(control, partial).status, "regression")
}
