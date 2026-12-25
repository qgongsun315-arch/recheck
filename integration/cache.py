"""Collect a real timestamp-pyc mismatch and a checked-hash control.

No network, installed packages or project paths are needed. Run with a standard
CPython and -I. Each measurement uses a new interpreter and isolated sources.
"""
import hashlib
import importlib.util
import json
import os
import platform
import py_compile
from pathlib import Path
import subprocess
import sys
import tempfile


def key(data):
    return hashlib.sha256(data).hexdigest()


def observe(directory, mask, validation, warm=False):
    directory.mkdir(exist_ok=warm)
    file = directory / "policy.py"
    source = b"LIMIT = 41\n" if mask & 1 else b"LIMIT = 17\n"
    if mask & 2:
        source += b"# extra line\n"
    if warm and not file.exists():
        raise RuntimeError("missing baseline")
    file.write_bytes(source)
    os.utime(file, (1700000000, 1700000000))
    if not warm:
        py_compile.compile(str(file), dfile=file.name, doraise=True,
                           invalidation_mode=validation)
    cache = Path(importlib.util.cache_from_source(str(file)))
    if not cache.is_file():
        raise RuntimeError("missing bytecode cache")
    output = subprocess.check_output(
        [sys.executable, "-I", "-S", "-c",
         "import sys;sys.path.insert(0,'.');import policy;print(policy.LIMIT)"],
        cwd=directory, text=True, timeout=15,
    )
    if file.read_bytes() != source:
        raise RuntimeError("input changed during run")
    return dict(input=key(source), context="cpython-"+platform.python_version(),
                values=[int(output)], exit_code=0, states=[])


def collect(scratch, validation):
    cases = []
    for mask in range(4):
        warm = scratch / f"warm-{mask}"
        cases.append(dict(
            mask=mask,
            base=observe(warm, 0, validation),
            incremental=observe(warm, mask, validation, warm=True),
            clean_a=observe(scratch / f"ref-a-{mask}", mask, validation),
            clean_b=observe(scratch / f"ref-b-{mask}", mask, validation),
        ))
    return dict(schema="recheck/v2", edits=["limit", "comment"],
                fields=["limit"], abs_tol=[0], samples=1, cases=cases)


def main():
    if sys.implementation.name != "cpython" or sys.pycache_prefix is not None:
        raise SystemExit("Use stock CPython 3.10+ with -I")
    modes = py_compile.PycInvalidationMode
    root = Path(tempfile.mkdtemp(prefix="recheck-live-"))
    for name, validation in (("timestamp", modes.TIMESTAMP),
                             ("checked", modes.CHECKED_HASH)):
        folder = root / name
        folder.mkdir()
        payload = collect(folder, validation)
        path = root / (name+".json")
        path.write_text(json.dumps(payload, sort_keys=True), encoding="utf-8")
        print(name, key(path.read_bytes()), flush=True)
        expected = 1 if name == "timestamp" else 0
        result = subprocess.run(["node", "cli.mjs", "explain", str(path)],
                                capture_output=True, text=True, timeout=20)
        print(result.stdout, end="")
        if result.returncode != expected:
            raise RuntimeError("unexpected CLI exit code: "+str(result.returncode))
    result = subprocess.check_output(
        ["node", "cli.mjs", "compare", str(root/"timestamp.json"),
         str(root/"checked.json")], text=True, timeout=20)
    summary = json.loads(result)
    if (summary["status"] != "recovered" or summary["recovered"] != [1]
            or summary["compared"] != 4):
        raise RuntimeError(result)
    print("PASS 32 fresh observations; checked-hash recovered A")


if __name__ == "__main__":
    main()
