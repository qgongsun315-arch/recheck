"""Build our archive from a clean checkout and exercise the API in a separate module."""
import argparse
import hashlib
from pathlib import Path
import json
import os
import re
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent
MODULE = "qgongsun315-arch/recheck"
# Exercise the documented code verbatim, then cover API boundaries separately.
EXTRA = '''
///|
test "consumer can distinguish interactions from a main effect" {
  let p = @rc.profile("=SD=").unwrap()
  assert_eq(p.interactions[0].crossovers, 1)
  assert_eq(p.settings[0].to_pass, 1)
  assert_eq(p.settings[0].to_failure, 1)
  assert_eq(@rc.condition("SS==SS====SS==SS", 0).unwrap().fixed_mask, 10)
  assert_true(@rc.effects_json("{}").contains("invalid-evidence"))
}

///|
test "public API selects an earlier tied failure" {
  let plan = @rc.recommend("=?S=", 1).unwrap()
  assert_eq(plan.witness, 2)
  assert_eq(plan.next, [1])
  assert_false(plan.selection_proven)
  assert_eq(next_probe("=?S="), Some(1))
}

///|
test "public API fails closed on malformed rows" {
  let r = @rc.begin_rows("null")
  assert_false(@rc.append_row(r, "{}"))
  assert_true(@rc.summarize_rows(r, 1) is None)
  assert_eq(@rc.classify("a", "a", "b", "b"), "stale-suspect")
  assert_true(@rc.expect_json("{}", "{}").contains("inconclusive"))
  let spec = @rc.Expectations::{
    schema: "recheck/expect-v1", context: "consumer",
    edits: ["A"], fields: ["price"], samples: 1, abs_tol: [0.0], cases: [],
  }
  let data = @rc.Suite::{
    schema: "recheck/v2", edits: spec.edits, fields: spec.fields,
    samples: 1, abs_tol: spec.abs_tol, cases: [],
  }
  let base = @rc.Observation::{
    input: "start", context: "consumer", exit_code: 0, states: [], values: [100.0],
  }
  for i in 0..<2 {
    let input = if i == 0 { "start" } else { "edit" }
    let observed = { ..base, input, }
    data.cases.push({mask: i, base, incremental: observed, clean_a: observed, clean_b: observed})
    spec.cases.push({mask: i, input, states: [], values: [if i == 0 {100.0} else {200.0}]})
  }
  assert_eq(@rc.analyze(data).unwrap().status, "match")
  let verdict = @rc.check_expected(data, spec)
  assert_eq(verdict.status, "violated")
  assert_eq(verdict.shared_misses, 1)
  assert_eq(verdict.examples[0].mask, 1)
}
'''


def require(condition, problem):
    if not condition:
        raise RuntimeError(problem)


def version():
    m = re.search(r'(?m)^version\s*=\s*"(\d+\.\d+\.\d+)"', (ROOT / "moon.mod").read_text("utf-8"))
    require(m and m[1] == json.loads((ROOT / "package.json").read_text("utf-8"))["version"],
            "Mismatched package versions")
    return m[1]


def make_consumer(dest, release):
    dest.mkdir()
    (dest / "moon.mod").write_text(
        'name = "trial/consumer"\nversion = "0.1.0"\nimport {\n  "' +
        MODULE + "@" + release + '",\n}\n', encoding="utf-8")
    blocks = re.findall(r"```moonbit\n(.*?)```", (ROOT / "README.md").read_text("utf-8"), re.S)
    require(len(blocks) == 2, "Expected an import and a consumer in the README")
    (dest / "moon.pkg").write_text(blocks[0], encoding="utf-8")
    (dest / "consumer.mbt").write_text(blocks[1] + EXTRA, encoding="utf-8")


def run(directory, *args):
    proc = subprocess.run(args, cwd=directory, timeout=240, capture_output=True)
    if proc.returncode:
        raise RuntimeError(f"{args[:2]} returned {proc.returncode}\n"
                           + proc.stderr.decode("utf-8", "replace")[-1200:])
    return proc.stdout


def unpack(release, dest, from_source):
    # Never run a package supplied by the caller. Only extract files whose
    # names and contents agree with this checkout. Hidden CI files stay out.
    listing = run(ROOT, "git", "ls-files", "-z").decode("utf-8").split("\0")
    expected = {p for p in listing if p and not p.startswith(".")}
    require("LICENSE" in expected and "moon.mod" in expected and "next.mbt" in expected,
            "Run from the root of a complete source checkout")
    if from_source:
        # Intel's portable compiler ships without the native registry client.
        # Exercise a second module against the release file set in this case.
        for name in expected:
            target = dest / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes((ROOT / name).read_bytes())
    else:
        run(ROOT, "moon", "package")
        archive = ROOT / "_build" / "publish" / (MODULE.replace("/", "-") + "-" + release + ".zip")
        with zipfile.ZipFile(archive) as z:
            require(z.testzip() is None, "Archive checksum failure")
            names = z.namelist()
            require(set(names) == expected and len(names) == len(expected),
                    f"Unexpected archive contents ({len(set(names) ^ expected)} differences)")
            z.extractall(dest)
    pairs = []
    for path in sorted(expected):
        data = (dest / path).read_bytes().replace(b"\r\n", b"\n")
        require(data == (ROOT / path).read_bytes().replace(b"\r\n", b"\n"),
                "Release content differs from source")
        pairs.append((path, hashlib.sha256(data).hexdigest()))
    manifest = hashlib.sha256(json.dumps(pairs, separators=(",", ":")).encode()).hexdigest()
    print("Release file manifest SHA-256", manifest)
    return len(pairs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from-source", action="store_true",
                        help="test the source file set when the portable toolchain lacks mooncake")
    args = parser.parse_args()
    release = version()
    work = Path(tempfile.mkdtemp(prefix="rc-consumer-", dir=os.environ.get("RUNNER_TEMP")))
    files = unpack(release, work / "library", args.from_source)
    make_consumer(work / "client", release)
    run(work, "moon", "work", "init", "library", "client")
    for backend in ("js", "wasm-gc"):
        res = run(work / "client", "moon", "test", ".", "--target", backend, "--deny-warn")
        require(b"Total tests: 4, passed: 4, failed: 0." in res, "Expected all four consumer checks")
    mode = "source" if args.from_source else "archive"
    print(f"PASS {MODULE}@{release}, {files} verified {mode} files, "
          "external module imported and tested on JS and Wasm GC")


if __name__ == "__main__":
    main()
