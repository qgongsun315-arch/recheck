"""Rebuild a tiny two-package MoonBit application with and without a generator input."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
MODULE = 'name = "example/replay"\nversion = "0.1.0"\n'
PACKAGE = 'import { "example/replay/pricing" @pricing, }\npkgtype(kind: "executable")\n'
MAIN = 'fn main {\n  println(@pricing.price())\n}\n'
GENERATED = 'pub fn price() -> Int32 {{ {price} }}\n'


def require(cond, text):
    if not cond:
        raise RuntimeError(text)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def write(path, data):
    with path.open("x", encoding="utf-8", newline="\n") as f:
        print(json.dumps(data, indent=2, sort_keys=True), file=f)
    return digest(path.read_bytes())


def run(cmd, root, expected=0, capture=None):
    p = subprocess.run(cmd, cwd=root, capture_output=True, timeout=90)
    require(p.returncode == expected, f"{cmd[0]} returned {p.returncode}, expected {expected}")
    if capture is not None:
        with capture.open("xb") as f:
            f.write(p.stdout)
    return p.stdout.decode("utf-8").strip()


def cli(code, *args):
    return json.loads(run(["node", "cli.mjs", *args], ROOT, code))


def observe(folder, mask, context, watch_price, warm, capture):
    # The only intentional defect is in this wrapper's dependency list.
    if not warm:
        (folder / "pricing").mkdir(parents=True)
        (folder / "app").mkdir()
        (folder / "moon.mod").write_bytes(MODULE.encode())
        (folder / "pricing/moon.pkg").write_bytes(b"")
        (folder / "app/moon.pkg").write_bytes(PACKAGE.encode())
    key = folder / "price.txt"
    source = folder / "app/main.mbt"
    generated = folder / "pricing/generated.mbt"
    inputs = [("100" if mask & 1 == 0 else "200"), MAIN + ("// trigger\n" if mask & 2 else "")]
    for path, content in zip((key, source), inputs):
        if not path.exists() or path.read_bytes() != content.encode():
            path.write_bytes(content.encode())
    watched = [source] + ([key] if watch_price else [])
    signature = digest(b"\0".join(path.read_bytes() for path in watched))
    last = folder / "generator.inputs"
    changed = not last.exists() or last.read_text() != signature
    if changed:
        generated.write_bytes(GENERATED.format(price=int(key.read_text())).encode())
        last.write_bytes(signature.encode())
    expected_source = generated.read_bytes()
    observed = run(["moon", "run", "app", "--target", "js"], folder, capture=capture)
    require(expected_source == generated.read_bytes(), "Generator output changed during compilation")
    require(observed in ("100", "200"), "Unexpected application output")
    require([key.read_bytes(), source.read_bytes()] == [s.encode() for s in inputs], "Input drift")
    if not warm:
        require(observed == inputs[0], "Clean run did not reflect the configured price")
    # Identity is based on the desired inputs, never the generated output.
    return (dict(input=digest(json.dumps(inputs).encode()), context=context,
                 exit_code=0, states=[], values=[int(observed)]), changed)


def collect(root, context, watch_price, outputs):
    cases, regenerated = [], []
    for mask in range(4):
        # Keep the original stdout of mask A for the four-file example.
        files = [outputs / f"{key}.txt" if mask == 1 else None
                 for key in ("base", "incremental", "clean-a", "clean-b")]
        warm = root / f"warm-{mask}"
        base, _ = observe(warm, 0, context, watch_price, False, files[0])
        inc, changed = observe(warm, mask, context, watch_price, True, files[1])
        a, _ = observe(root / f"a-{mask}", mask, context, watch_price, False, files[2])
        b, _ = observe(root / f"b-{mask}", mask, context, watch_price, False, files[3])
        regenerated.append(changed)
        cases.append(dict(mask=mask, base=base, incremental=inc, clean_a=a, clean_b=b))
    return dict(schema="recheck/v2", edits=["price", "comment"], fields=["display"],
                abs_tol=[0], samples=1, cases=cases), regenerated


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, required=True, help="New output directory")
    args = p.parse_args()
    require(sys.flags.isolated and sys.version_info >= (3, 10), "Use CPython 3.10+ with -I")
    out = args.out.resolve()
    out.mkdir(parents=True)
    scratch = Path(tempfile.mkdtemp(prefix="rc-moon-")).resolve()
    versions = run(["moon", "version", "--all"], ROOT).splitlines()
    tools = [line.split()[1] for line in versions if line.startswith(("moon ", "moonc "))]
    require(len(tools) == 2, "Expected a MoonBit toolchain")
    env = dict(os=platform.system(), arch=platform.machine(), tools=tools,
               node=run(["node", "--version"], ROOT), target="js",
               source=digest((MODULE + PACKAGE + MAIN + GENERATED).encode()))
    context = digest(json.dumps(env, sort_keys=True).encode())
    report = dict(environment=env, runs={})
    for policy, watched in [("omitted", False), ("declared", True)]:
        outputs = out / policy
        outputs.mkdir()
        suite, regenerated = collect(scratch / policy, context, watched, outputs)
        path = out / f"{policy}.json"
        sha = write(path, suite)
        result = cli(0 if watched else 1, path)
        require(result["table"] == ("====" if watched else "=S=="), "Unexpected outcome table")
        require(regenerated == [False, watched, True, True], "Unexpected generator runs")
        artifacts = cli(0 if watched else 1, "files", *(outputs / f"{key}.txt" for key in
                        ("base", "incremental", "clean-a", "clean-b")))
        require(artifacts["status"] == ("match" if watched else "stale-suspect"), "File mismatch")
        report["runs"][policy] = dict(sha256=sha, regenerated=regenerated, review=result,
                                       artifacts=artifacts)
        if not watched:
            # Replay partial evidence from the same observations, not new builds.
            for name, keep in [("endpoints", (0, 3)), ("one-more", (0, 1, 3))]:
                view = dict(suite, cases=[suite["cases"][i] for i in keep])
                write(out / f"{name}.json", view)
            plan = cli(2, "next", out / "endpoints.json", "1")
            follow = cli(1, "next", out / "one-more.json", "1")
            require(plan["next"] == [1] and not plan["selection_proven"], "Expected a probe of A")
            require(follow["selection_proven"] and follow["masking"] == 3
                    and follow["unresolved"] == 1, "Masking is settled, coverage is not")
            report["probe"] = dict(first=plan, follow=follow)
    report["comparison"] = cli(0, "compare", out / "omitted.json", out / "declared.json")
    require(report["comparison"]["recovered"] == [1] and report["comparison"]["compared"] == 4,
            "Recovery must be specific to the price edit")
    write(out / "report.json", report)
    print("PASS MoonBit generator, 32 application observations, declaring price recovered A")


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as exc:
        raise SystemExit(f"FAIL {exc}") from None
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as exc:
        raise SystemExit(f"FAIL {type(exc).__name__}: check the toolchain and output directory.") from None
