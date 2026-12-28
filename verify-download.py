"""Exercise the exact release ZIP on a host without a MoonBit installation."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parent
ALLOWED = {"recheck.mjs", "README.md", "LICENSE", "CORE-NOTICE", "CORE-LICENSE",
           "examples/price-shared.json", "examples/price-expected.json",
           "examples/price-before.json", "examples/price-after.json", "examples/telemetry.json"}


def check(value, message):
    if not value:
        raise RuntimeError(message)


def smoke(directory, version):
    def call(status, *args):
        p = subprocess.run(["node", "recheck.mjs", *args], cwd=directory,
                           capture_output=True, timeout=20)
        check(p.returncode == status and not p.stderr, "CLI exit contract")
        return p.stdout.decode("utf-8").strip()

    check(call(0, "--version") == version, "CLI version")
    check("recovered mask 1 across 8 cases" in call(0, "demo"), "Demo")
    left, right = "examples/price-before.json", "examples/price-after.json"
    fx = json.loads(call(1, "effects", left))
    check(fx["edits"][1]["stable_target"] == 1 and fx["edits"][2]["unchanged_output"] == 1, "Effects")
    check(json.loads(call(0, "compare", left, right))["recovered"] == [1], "Recovery")
    spec, shared = "examples/price-expected.json", "examples/price-shared.json"
    check(json.loads(call(0, shared))["status"] == "match", "Common-mode fixture")
    outcome = json.loads(call(1, "expect", shared, spec))
    check(outcome["shared_misses"] == 2 and outcome["outputs_differ"] == 0
          and [item["mask"] for item in outcome["examples"]] == [1, 3], "Expected prices")
    check(json.loads(call(0, "expect", right, spec))["status"] == "verified", "Good targets")
    check(json.loads(call(2, "expect", right, left))["status"] == "inconclusive", "Bad targets")
    profile = json.loads(call(1, "profile", "SS==SS====SS==SS"))
    case = json.loads(call(1, "condition", "SS==SS====SS==SS", "0"))
    check(case["fixed_mask"] == 10 and case["matched_failures"] == 4, "Minimum settings")
    cfg = directory / "settings.txt"
    cfg.write_bytes(b"SS==SS====SS==SS" * 4096 + b"\r\n")
    large = json.loads(call(1, "condition", "--file", cfg, "0"))
    check(large["matched_failures"] == 16384, "Full-size profile through a file")
    check([(p["bit_a"], p["bit_b"], p["crossovers"]) for p in profile["interactions"]
           if p["crossovers"]] == [(1, 3, 4)], "Interaction")
    check(json.loads(call(2, "profile", "=?"))["unresolved"] == 1, "Incomplete matrix")
    loc = json.loads(call(1, "locate", "examples/telemetry.json", "1"))
    check(loc["fields"][0]["longest_length"] == 2, "Localization")
    names = []
    for i, output in enumerate((b"old", b"old", b"new", b"new")):
        path = directory / f"sample-{i}.bin"
        path.write_bytes(output)
        names.append(path)
    check(json.loads(call(1, "files", *names))["status"] == "stale-suspect", "File comparison")
    check(json.loads(call(2, "files", *names[:3], names[2]))["status"] == "invalid-files", "Aliasing")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--sha256", required=True, help="Expected digest from the approved release build")
    p.add_argument("--file", type=Path, help="Test a local copy instead of downloading")
    args = p.parse_args()
    check(re.fullmatch("[0-9a-f]{64}", args.sha256), "Expected a lowercase SHA-256")
    version = json.loads((ROOT / "package.json").read_text("utf-8"))["version"]
    check(re.fullmatch(r"\d+\.\d+\.\d+", version), "Version")
    url = ("https://github.com/qgongsun315-arch/recheck/releases/download/"
           f"v{version}/recheck-{version}-node.zip")
    limit = 4 * 1024 * 1024
    stage = Path(tempfile.mkdtemp(prefix="recheck-zip-"))
    archive = stage / "download.zip"
    if args.file:
        check(args.file.stat().st_size <= limit, "Unexpected archive size")
        data = args.file.read_bytes()
    else:
        with urllib.request.urlopen(url, timeout=90) as response:
            check(response.geturl().startswith("https://"), "Expected HTTPS")
            data = response.read(limit + 1)
    check(len(data) <= limit and hashlib.sha256(data).hexdigest() == args.sha256, "Archive mismatch")
    archive.write_bytes(data)
    folder = stage / "client"
    with zipfile.ZipFile(archive) as z:
        check(sorted(z.namelist()) == sorted(ALLOWED), "Unexpected file set")
        check(sum(x.file_size for x in z.infolist()) <= 8 * 1024 * 1024, "Archive expands too far")
        check(z.testzip() is None, "Damaged archive")
        z.extractall(folder)
    smoke(folder, version)
    print("PASS CLI release", version, args.sha256, "local" if args.file else "public")


if __name__ == "__main__":
    main()
