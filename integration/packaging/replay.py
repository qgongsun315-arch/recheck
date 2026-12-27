"""Replay the packaging example with the pinned PyPI wheel and local Recheck."""
import argparse
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import platform
import py_compile
import subprocess
import sys
import tempfile
import urllib.request
import zipfile


ROOT = Path(__file__).resolve().parents[2]
URL = ("https://files.pythonhosted.org/packages/63/34/"
       "ba1c580383c9eada3711951fef0795c80b829a078d72188184bcab9dd527/"
       "packaging-26.3-py3-none-any.whl")
SHA256 = "d7193f7c8e4e93f444fde0262bf90af30e16fa0ad0ad44cb553c87339b23cd1c"
MTIME = 1700000000
MODULE = "packaging/utils.py"
PROBE = """
from pathlib import Path
import sys
root = Path.cwd()
sys.path.insert(0, str(root))
import packaging.utils as utils
if Path(utils.__file__).resolve() != root.resolve() / "packaging" / "utils.py":
    raise RuntimeError("Wrong packaging module")
print(utils.canonicalize_name("Demo.Core"))
"""


def digest(data):
    return hashlib.sha256(data).hexdigest()


def check(ok, message):
    if not ok:
        raise RuntimeError(message)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise RuntimeError("Unexpected PyPI redirect. Use --wheel for offline replay.")


def wheel(path):
    if path is None:
        stream = urllib.request.build_opener(NoRedirect).open(URL, timeout=30)
    else:
        stream = path.open("rb")
    with stream:
        content = stream.read(129956 + 1)
    check(digest(content) == SHA256, "Wrong wheel SHA-256. Expected " + SHA256)
    return zipfile.ZipFile(io.BytesIO(content))


def edits(original):
    token = b'.replace(".", "-")'
    check(original.count(token) == 1, "Expected one canonicalize_name edit site")
    changed = original.replace(token, b'.replace(".", "_")')
    extra = b"\n# Recheck size control\n"
    return [original, changed, original + extra, changed + extra]


def observe(directory, source, mode, context, *, warm=False):
    module = directory / MODULE
    module.write_bytes(source)
    os.utime(module, (MTIME, MTIME))
    check(int(module.stat().st_mtime) == MTIME, "Cannot hold mtime fixed")
    if not warm:
        py_compile.compile(str(module), dfile=MODULE, doraise=True,
                           invalidation_mode=mode)
    cache = Path(importlib.util.cache_from_source(str(module)))
    header = cache.read_bytes()[:16]
    flags = 0 if mode == py_compile.PycInvalidationMode.TIMESTAMP else 3
    check(header[:4] == importlib.util.MAGIC_NUMBER
          and int.from_bytes(header[4:8], "little") == flags, "Wrong pyc mode")
    # -B permits reading the primed cache but leaves it intact for inspection.
    value = subprocess.check_output(
        [sys.executable, "-I", "-S", "-B", "-c", PROBE],
        cwd=directory, stderr=subprocess.PIPE, encoding="utf-8", timeout=20,
    ).rstrip("\r\n")
    check(module.read_bytes() == source, "Source changed during observation")
    snapshot = digest(SHA256.encode() + b"\0packaging/utils.py\0" + source)
    return dict(input=snapshot, context=context, exit_code=0,
                states=[value], values=[value.count("_")])


def collect(archive, folder, mode, context):
    sources = edits(archive.read(MODULE))
    cases = []
    for mask, source in enumerate(sources):
        case = {"mask": mask}
        for role in ("base", "clean_a", "clean_b"):
            directory = folder / f"{mask}-{role}"
            directory.mkdir(parents=True)
            archive.extractall(directory)  # Only the verified wheel in a new tree.
            initial = sources[0] if role == "base" else source
            case[role] = observe(directory, initial, mode, context)
            if role == "base":
                case["incremental"] = observe(directory, source, mode, context, warm=True)
        cases.append(case)
    return dict(schema="recheck/v2", edits=["separator", "comment"],
                samples=1, fields=["underscores"], abs_tol=[0], cases=cases)


def cli(expected_exit, *args):
    run = subprocess.run(["node", "cli.mjs", *args], cwd=ROOT, timeout=20,
                         capture_output=True, encoding="utf-8")
    check(run.returncode == expected_exit, f"Unexpected CLI exit {run.returncode}")
    return json.loads(run.stdout)


def verify(suite, review, timestamp):
    for case in suite["cases"]:
        mask = case["mask"]
        clean = "demo_core" if mask & 1 else "demo-core"
        warm = "demo-core" if timestamp and mask == 1 else clean
        check(case["base"]["states"] == ["demo-core"]
              and case["incremental"]["states"] == [warm]
              and case["clean_a"]["states"] == [clean]
              and case["clean_a"] == case["clean_b"], f"Unexpected output at mask {mask}")
    check(review["table"] == ("=S==" if timestamp else "====")
          and review["status"] == ("mismatch" if timestamp else "match")
          and review["missing"] == review["inconclusive"] == 0, "Unexpected review")
    if timestamp:
        check(review["witness"] == 1 and review["masking"] == 3
              and review["minimum_proven"] and review["masking_proven"],
              "Expected proven A failure masked by AB")


def save(path, payload):
    data = (json.dumps(payload, indent=2, sort_keys=True) + "\n").encode()
    with path.open("xb") as output:
        output.write(data)
    return digest(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--wheel", type=Path, help="local packaging 26.3 wheel, no download")
    parser.add_argument("--out", type=Path, help="new directory for JSON evidence only")
    args = parser.parse_args()
    check(sys.implementation.name == "cpython" and sys.version_info >= (3, 10)
          and sys.flags.isolated and sys.pycache_prefix is None, "Use CPython 3.10+ with -I")
    check((ROOT / "_build/js/debug/build/recheck.js").is_file(),
          "First run moon build --target js in the repository root")
    env = dict(cpython=platform.python_version(), platform=sys.platform,
               machine=platform.machine(), abi=sys.implementation.cache_tag,
               wheel_sha256=SHA256, probe_sha256=digest(PROBE.encode()), mtime=MTIME)
    context = digest(json.dumps(env, sort_keys=True).encode())
    report = dict(url=URL, environment=env, context=context, runs={})
    modes = py_compile.PycInvalidationMode
    with wheel(args.wheel) as archive:
        scratch = Path(tempfile.mkdtemp(prefix="rc-pkg-")).resolve()
        out = args.out.resolve() if args.out else scratch / "evidence"
        out.mkdir(parents=True)
        if args.out is None:
            print(f"Evidence under system temp: {scratch.name}/evidence", flush=True)
        for name, mode in [("timestamp", modes.TIMESTAMP), ("checked", modes.CHECKED_HASH)]:
            suite = collect(archive, scratch / name, mode, context)
            path = out / f"{name}.json"
            sha = save(path, suite)
            timestamp = mode == modes.TIMESTAMP
            review = cli(1 if timestamp else 0, path)
            verify(suite, review, timestamp)
            report["runs"][name] = dict(mode=mode.name, sha256=sha, review=review)
            row = suite["cases"][1]
            print(name, review["table"], "A incremental", row["incremental"]["states"][0],
                  "clean", row["clean_a"]["states"][0], flush=True)
    result = cli(0, "compare", out / "timestamp.json", out / "checked.json")
    check(result["status"] == "recovered" and result["recovered"] == [1]
          and result["compared"] == 4 and result["regressed"] == result["remaining"] == [],
          "Unexpected policy comparison")
    report["comparison"] = result
    save(out / "report.json", report)
    print("PASS packaging 26.3, 32 fresh observations, checked-hash recovered A")


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as exc:
        raise SystemExit(f"FAIL {exc}") from None
    except (OSError, subprocess.SubprocessError, ValueError, KeyError) as exc:
        # CI logs should not expose local paths or proxy details.
        raise SystemExit(f"FAIL {type(exc).__name__}. Check the wheel, Node and output directory.") from None
