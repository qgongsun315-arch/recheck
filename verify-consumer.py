"""Build our archive from a clean Git checkout and test an unrelated consumer."""
from pathlib import Path
import json
import os
import re
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent
MODULE = "qgongsun315-arch/recheck"
PROBE = '''///|
pub fn next_probe(table : String) -> Int32? {
  guard @rc.recommend(table, 1) is Some(plan) && !plan.next.is_empty() else { return None }
  Some(plan.next[0])
}

///|
test "public API selects an earlier tied failure" {
  let plan = @rc.recommend("=?S=", 1).unwrap()
  assert_eq(plan.witness, 2)
  assert_eq(plan.next, [1])
  assert_false(plan.selection_proven)
  assert_eq(next_probe("=?S="), Some(1))
  assert_true(next_probe("=S==") is None)
  assert_eq(@rc.min_witness("=S=="), 1)
  assert_eq(@rc.masking_case("=S==", 1), 3)
}

///|
test "public API fails closed on malformed rows" {
  let r = @rc.begin_rows("null")
  assert_false(@rc.append_row(r, "{}"))
  assert_true(@rc.summarize_rows(r, 1) is None)
  assert_eq(@rc.classify("a", "a", "b", "b"), "stale-suspect")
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
    (dest / "moon.pkg").write_text('import {\n  "' + MODULE + '" @rc,\n}\n', encoding="utf-8")
    (dest / "consumer.mbt").write_text(PROBE, encoding="utf-8")


def run(directory, *args):
    proc = subprocess.run(args, cwd=directory, timeout=240, capture_output=True)
    if proc.returncode:
        raise RuntimeError(f"{args[:2]} returned {proc.returncode}\n"
                           + proc.stderr.decode("utf-8", "replace")[-1200:])
    return proc.stdout


def unpack(release, dest):
    # Never run a package supplied by the caller. Only extract files whose
    # names and contents agree with this checkout. Hidden CI files stay out.
    listing = run(ROOT, "git", "ls-files", "-z").decode("utf-8").split("\0")
    expected = {p for p in listing if p and not p.startswith(".")}
    require("LICENSE" in expected and "moon.mod" in expected and "next.mbt" in expected,
            "Run from the root of a complete source checkout")
    run(ROOT, "moon", "package")
    archive = ROOT / "_build" / "publish" / (MODULE.replace("/", "-") + "-" + release + ".zip")
    with zipfile.ZipFile(archive) as z:
        require(z.testzip() is None, "Archive checksum failure")
        names = z.namelist()
        require(set(names) == expected and len(names) == len(expected),
                f"Unexpected archive contents ({len(set(names) ^ expected)} differences)")
        for path in names:
            data = z.read(path)
            require(data.replace(b"\r\n", b"\n") == (ROOT / path).read_bytes().replace(b"\r\n", b"\n"),
                    "Archive content differs from source")
        z.extractall(dest)
    return len(expected)


def main():
    release = version()
    work = Path(tempfile.mkdtemp(prefix="rc-consumer-", dir=os.environ.get("RUNNER_TEMP")))
    files = unpack(release, work / "library")
    make_consumer(work / "client", release)
    run(work, "moon", "work", "init", "library", "client")
    for backend in ("js", "wasm-gc"):
        res = run(work / "client", "moon", "test", ".", "--target", backend, "--deny-warn")
        require(b"Total tests: 2, passed: 2, failed: 0." in res, "Expected both consumer checks")
    print(f"PASS {MODULE}@{release}, {files} verified archive files, "
          "external module imported and tested on JS and Wasm GC")


if __name__ == "__main__":
    main()
