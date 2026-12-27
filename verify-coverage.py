"""Report MoonBit points for fresh tests and the separately executed example."""
import os
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parent
target = Path(tempfile.mkdtemp(prefix="rc-cov-", dir=os.environ.get("RUNNER_TEMP")))


def moon(*args):
    p = subprocess.run(["moon", *args], cwd=root, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                       encoding="utf-8", errors="replace", timeout=240)
    if p.returncode:
        raise RuntimeError(p.stdout[-800:] + p.stderr[-800:])
    return p.stdout


def report(*options):
    # The report subcommand may otherwise discover old traces from _build.
    traces = sorted((target / "wasm-gc/debug/build").rglob("*.trace.source"))
    if not traces:
        raise RuntimeError("No fresh coverage traces")
    return moon("coverage", "report", "-f", "full_summary", *options, *map(str, traces))


def total(report_text):
    m = re.search(r"^Total:\s+(\d+)/(\d+)", report_text, re.M)
    if not m:
        raise RuntimeError("No coverage summary: " + report_text[-400:])
    return tuple(map(int, m.groups()))


def main():
    flags = ("--enable-coverage", "--target", "wasm-gc", "--target-dir", str(target))
    moon("test", *flags)
    logs = sorted(target.glob("moonbit_coverage_*.txt"))
    if not logs:
        raise RuntimeError("No instrumented test logs")
    tests = "\n".join(p.read_text(encoding="utf-8") for p in logs)
    ex = moon("run", "cmd/example", *flags)
    expected = ["partial: =S==, witness=1, masking=3", "control: ====", "comparison: recovered"]
    if ex.splitlines()[:3] != expected or "----- END MOONBIT COVERAGE -----" not in ex:
        raise RuntimeError("Example or coverage output changed")
    test_log = target / "tests.log"
    combined = target / "combined.log"
    test_log.write_text(tests, encoding="utf-8")
    combined.write_text(tests + "\n" + ex, encoding="utf-8")
    a, b = total(report("--runtime-log", str(test_log)))
    print(f"Tests alone: {a}/{b} MoonBit instrumentation points")
    data = report("--runtime-log", str(combined)).replace("\\", "/")
    print("Tests plus cmd/example")
    print(data.strip())
    sources = [p.relative_to(root).as_posix() for p in [*root.glob("*.mbt"), *root.glob("cmd/**/*.mbt")]
               if not p.name.endswith(("_test.mbt", "_wbtest.mbt"))]
    listed = {line.split(":")[0] for line in data.splitlines() if ".mbt:" in line}
    if set(sources) != listed:
        raise RuntimeError("Coverage file list differs from the production sources")
    hits, points = total(data)
    if points != b or hits < a or not points or hits != points:
        raise RuntimeError("Review uncovered MoonBit points")
    print(f"PASS MoonBit point coverage for {len(sources)} source files. Excludes host scripts.")


if __name__ == "__main__":
    main()
