"""Measure a real doit file_dep task against two clean references per mask."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import tempfile
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
WHEEL = "doit-0.37.0-py3-none-any.whl"
SHA = "a9f181566aa90faac515e276f85e6526019554ed7e13c12cf9dc094ffecf3e1b"
URL = ("https://files.pythonhosted.org/packages/9c/38/"
       "3d6dcbf8379cb86d71a2325210ca3469a33767d8254b74d8c343db26ce87/" + WHEEL)
RUN = "import runpy,sys;sys.path.insert(0,sys.argv.pop(1));runpy.run_module('doit',run_name='__main__')"
TASK = '''from pathlib import Path

def render():
    tag = Path("version").read_text() + "-" + Path("channel").read_text()
    Path("report").write_text(tag)
    with open("executions", "a") as log:
        log.write("x")

def task_report():
    return dict(actions=[render], file_dep=["version", "channel"], targets=["report"])
'''
T = 1700000000


def digest(data):
    return hashlib.sha256(data).hexdigest()


def require(ok, why):
    if not ok:
        raise RuntimeError(why)


def save(file, data):
    with file.open("x", encoding="utf-8", newline="\n") as f:
        print(json.dumps(data, sort_keys=True, indent=2), file=f)


def measure(folder, mask, command, context, warm=False, force=False):
    if not warm:
        folder.mkdir()
        (folder / "dodo.py").write_bytes(TASK.encode())
    inputs = [("version", "41" if mask & 1 else "17", T),
              ("channel", "rel" if mask & 2 else "dev", T + (10 if mask & 2 else 0))]
    for bit, (name, value, stamp) in enumerate(inputs):
        if not warm or mask & (1 << bit):
            src = folder / name
            src.write_bytes(value.encode())
            os.utime(src, (stamp, stamp))
    log = folder / "executions"
    count = log.stat().st_size if warm else 0
    args = command + (["--always-execute"] if force else []) + ["report"]
    proc = subprocess.run(args, cwd=folder, capture_output=True, timeout=25)
    require(proc.returncode == 0, f"doit mask {mask} failed, exit {proc.returncode}")
    for name, value, stamp in inputs:
        src = folder / name
        require(src.read_bytes() == value.encode() and src.stat().st_mtime == stamp,
                "Input changed or filesystem did not retain the timestamp")
    require((folder / "dodo.py").read_bytes() == TASK.encode(), "Task definition changed")
    actual = (folder / "report").read_text()
    ran = log.stat().st_size - count
    require(ran in (0, 1), "Unexpected task execution count")
    if not warm:
        require(ran == 1 and actual == inputs[0][1] + "-" + inputs[1][1], "Invalid fresh build")
    obs = dict(input=digest(json.dumps(inputs).encode()), context=context, exit_code=proc.returncode,
               states=[actual], values=[int(actual.split("-")[0])])
    return obs, ran


def collect(root, command, context, force):
    cases, counts = [], []
    for mask in range(4):
        warm = root / f"warm-{mask}"
        base, _ = measure(warm, 0, command, context)
        inc, ran = measure(warm, mask, command, context, warm=True, force=force)
        counts.append(ran)
        left, _ = measure(root / f"a-{mask}", mask, command, context)
        right, _ = measure(root / f"b-{mask}", mask, command, context)
        cases.append(dict(mask=mask, base=base, incremental=inc, clean_a=left, clean_b=right))
    return dict(schema="recheck/v2", edits=["version", "channel"], fields=["version"],
                samples=1, abs_tol=[0], cases=cases), counts


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, required=True, help="New directory for sanitized evidence")
    ap.add_argument("--wheel", type=Path, help="Offline copy of the pinned doit wheel")
    args = ap.parse_args()
    cli = ROOT / "cli.mjs"
    js = cli.parent / "_build/js/debug/build/recheck.js"
    require(sys.flags.isolated and sys.version_info >= (3, 10), "Use CPython 3.10+ with -I")
    require(js.is_file(), "Build Recheck with moon build --target js first")
    node = subprocess.check_output(["node", "--version"], text=True, timeout=10).strip()
    require(int(node[1:].split(".")[0]) >= 20, "Use Node.js 20+")
    out = args.out.resolve()
    out.mkdir(parents=True)
    scratch = Path(tempfile.mkdtemp(prefix="rc-doit-")).resolve()
    wheel = scratch / WHEEL
    if args.wheel:
        raw = args.wheel.read_bytes()
    else:
        with urllib.request.urlopen(URL, timeout=30) as resp:
            raw = resp.read(1_000_000)
    require(digest(raw) == SHA, "Unexpected wheel SHA-256")
    wheel.write_bytes(raw)
    command = [sys.executable, "-I", "-B", "-S", "-c", RUN, str(wheel), "run", "--backend=json"]
    info = dict(os=platform.system(), arch=platform.machine(), python=platform.python_version(),
                implementation=platform.python_implementation(), doit="0.37.0", wheel_sha256=SHA,
                task_sha256=digest(TASK.encode()), checker="default", backend="json",
                node=node)
    context = digest(json.dumps(info, sort_keys=True).encode())

    def review(expected, *args):
        cmd = subprocess.run(["node", str(cli), *args], cwd=out, capture_output=True, timeout=20)
        require(cmd.returncode == expected, f"Unexpected Recheck exit {cmd.returncode}")
        return json.loads(cmd.stdout)

    evidence = {}
    for mode, force in [("default", False), ("forced", True)]:
        root = scratch / mode
        root.mkdir()
        data, counts = collect(root, command, context, force)
        save(out / (mode + ".json"), data)
        result = review(0 if force else 1, mode + ".json")
        evidence[mode] = dict(incremental_executions=counts, review=result,
                              sha256=digest((out / (mode + ".json")).read_bytes()))
    delta = review(0, "compare", "default.json", "forced.json")
    save(out / "report.json", dict(environment=info, comparison=delta, runs=evidence))
    before, after = evidence["default"], evidence["forced"]
    r = before["review"]
    require(r["table"] == "=S==" and r["witness"] == 1 and r["masking"] == 3
            and r["minimum_proven"] and r["masking_proven"]
            and before["incremental_executions"] == [0, 0, 1, 1]
            and after["review"]["table"] == "====" and after["incremental_executions"] == [1]*4
            and delta["status"] == "recovered" and delta["compared"] == 4
            and delta["recovered"] == [1] and not delta["regressed"], "Unexpected outcome")
    print("PASS doit 0.37.0, 32 fresh observations, forced execution recovered A")


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as exc:
        raise SystemExit(f"FAIL {exc}") from None
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as exc:
        raise SystemExit(f"FAIL {type(exc).__name__}: check the wheel and output directory.") from None
