"""Produce a small, opt-in review receipt. No uploading or GitHub login."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent


def run(args, expected=0, timeout=180, stage=None):
    label = stage or Path(args[0]).name
    try:
        p = subprocess.run(args, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           timeout=timeout, encoding="utf-8", errors="replace")
    except (OSError, subprocess.TimeoutExpired) as e:
        raise RuntimeError(f"{label} unavailable or timed out ({type(e).__name__})") from None
    if p.returncode != expected:
        hints = []
        if stage:
            # Keep public diagnostics limited to known categories. Avoid
            # echoing local paths, user input or arbitrary child output.
            for word in ("Wrong SHA-256", "Unexpected response size", "Unexpected redirect",
                         "Missing input or tool", "Timed out", "Invalid local", "Unexpected CLI",
                         "Source download", "PermissionError", "URLError", "TimeoutError",
                         "javac exited", "java exited", "Use JDK", "Unexpected JVM output"):
                if word in p.stdout:
                    hints.append(word)
            hints.extend(re.findall(r"\bHTTP [45][0-9]{2}\b", p.stdout))
            if stage == "commons_lang":
                verified = re.findall(r"^Verified Apache Commons Lang (3\.5|3\.17\.0) ", p.stdout, re.M)
                hints.append(f"{len(verified)}/2 verified Java inputs")
        detail = " (" + ", ".join(hints) + ")" if hints else ""
        raise RuntimeError(f"{label}: expected exit {expected}, got {p.returncode}{detail}")
    return p.stdout


def require(condition, name):
    if not condition:
        raise RuntimeError("Unexpected result: " + name)


def revision():
    try:
        commit = run(["git", "rev-parse", "HEAD"]).strip()
        if not re.fullmatch(r"[a-f0-9]{40}", commit):
            return "unavailable"
        if run(["git", "status", "--porcelain"]).strip():
            return commit + "+changes"
        return commit
    except RuntimeError:
        return "unavailable"


def cli(code, *argv):
    return json.loads(run(["node", "cli.mjs", *argv], expected=code))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def exercise(work, args):
    require(sys.implementation.name == "cpython" and sys.version_info >= (3, 10), "CPython 3.10+")
    versions = run(["moon", "version", "--all"])
    compiler = re.search(r"(?m)^moonc v?([0-9A-Za-z.+-]+)", versions)
    node = run(["node", "--version"]).strip()
    require(compiler and re.fullmatch(r"v\d+\.\d+\.\d+", node) and int(node[1:].split(".")[0]) >= 20,
            "MoonBit and Node.js 20+")
    receipt = dict(schema="recheck-trial/v1", revision=revision(), system=platform.system(),
                   arch=platform.machine(), moonc=compiler[1], node=node, python=platform.python_version())
    run(["moon", "test", "--target", "js"])
    run(["moon", "build", "--target", "js"])
    stale = "examples/python-time.json"
    clean = "examples/python-hash.json"
    bad = cli(1, stale)
    good = cli(0, clean)
    pair = cli(0, "compare", stale, clean)
    require((bad["table"], bad["witness"], bad["masking"], good["table"]) ==
            ("=S==", 1, 3, "===="), "example and witness")
    require(pair["status"] == "recovered" and pair["recovered"] == [1] and pair["compared"] == 4,
            "controlled intervention")
    # A common blank ID must not turn a comparison into certified recovery.
    for name in (stale, clean):
        data = json.loads((ROOT / name).read_text(encoding="utf-8"))
        for case in data["cases"]:
            for key in ("base", "incremental", "clean_a", "clean_b"):
                case[key]["context"] = "\u3000"
        (work / Path(name).name).write_text(json.dumps(data), encoding="utf-8")
    blank = cli(2, "compare", work / Path(stale).name, work / Path(clean).name)
    require(blank["status"] == "inconclusive", "blank-context negative control")
    live = run([sys.executable, "-I", "integration/cache.py"])
    require("PASS 32 fresh observations" in live, "live cache control")
    receipt.update(example=bad["table"], control=good["table"], recovery=pair["recovered"],
                   blank_context=blank["status"], fresh_cache=32)
    if args.projects or args.all:
        projects = [("packaging", ["--wheel", args.wheel] if args.wheel else []),
                    ("commons_lang", ["--jars", args.jars] if args.jars else [])]
        if args.all:
            receipt["schema"] = "recheck-trial/v2"
            projects += [("doit", ["--wheel", args.doit_wheel] if args.doit_wheel else []),
                         ("moon", [])]
        for name, flags in projects:
            dest = work / name
            output = run([sys.executable, "-I", f"integration/{name}/replay.py",
                          "--out", dest, *flags], timeout=600 if name == "moon" else 300, stage=name)
            require("PASS " in output, name)
            report = json.loads((dest / "report.json").read_text(encoding="utf-8"))
            require(report["comparison"]["recovered"] == [1], "recovered mask")
            for key, entry in report["runs"].items():
                require(re.fullmatch(r"[a-z0-9-]+", key) and
                        entry["sha256"] == digest(dest / (key + ".json")), "evidence digest")
            receipt[name] = {key: entry["review"]["table"] for key, entry in report["runs"].items()}
            if name == "moon":
                require(report["expected_sha256"] == digest(dest / "expected.json")
                        and report["common_fault"]["sha256"] == digest(dest / "shared.json")
                        and report["common_fault"]["expectations"]["shared_misses"] == 2
                        and report["runs"]["declared"]["expectations"]["status"] == "verified",
                        "independent price requirements")
                receipt["probe"] = report["probe"]["first"]["next"]
                receipt["files"] = {k: v["artifacts"]["status"] for k, v in report["runs"].items()}
            print(output.strip().splitlines()[-1], flush=True)
    require(revision() == receipt["revision"], "working tree changed")
    return receipt


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--projects", action="store_true", help="also run packaging and Commons Lang")
    p.add_argument("--all", action="store_true", help="also run all projects, doit and MoonBit builds")
    p.add_argument("--doit-wheel", type=Path, help="offline doit wheel for --all")
    p.add_argument("--wheel", type=Path, help="offline packaging wheel")
    p.add_argument("--jars", type=Path, help="offline directory with both sources JARs")
    p.add_argument("--out", type=Path, help="new output directory; never reused")
    a = p.parse_args()
    if not (a.projects or a.all) and (a.wheel or a.jars):
        p.error("--wheel and --jars require --projects or --all")
    if a.doit_wheel and not a.all:
        p.error("--doit-wheel requires --all")
    if a.doit_wheel:
        a.doit_wheel = a.doit_wheel.resolve()
    if a.wheel:
        a.wheel = a.wheel.resolve()
    if a.jars:
        a.jars = a.jars.resolve()
    if a.out:
        work = a.out.resolve()
        work.mkdir(parents=True, exist_ok=False)
    else:
        work = Path(tempfile.mkdtemp(prefix="rc-trial-"))
    receipt = exercise(work, a)
    text = json.dumps(receipt, sort_keys=True, ensure_ascii=True, separators=(",", ":"))
    with (work / "receipt.json").open("x", encoding="ascii") as f:
        f.write(text + "\n")
    print("PASS Recheck reproduction")
    print(text)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError, KeyError) as error:
        print("FAIL", str(error) if isinstance(error, RuntimeError) else type(error).__name__,
              file=sys.stderr)
        sys.exit(1)
