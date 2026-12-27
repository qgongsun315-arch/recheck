"""Collect real TypeScript export observations with stock npm release 5.9.3."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import re
import subprocess
import sys
import tarfile
import tempfile
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
URL = "https://registry.npmjs.org/typescript/-/typescript-5.9.3.tgz"
PIN = "10e108c9cf7d5f2879053dff18515fb405abf2ccef63eaaf017d9c571687a1d3"
PROBE = """const get = file => {
  const ctor = require('./built/' + file).Fare;
  if (typeof ctor === 'undefined') return 'absent';
  if (typeof ctor !== 'function') throw Error('Unexpected export type');
  return 'cents=' + new ctor().cents;
};
console.log(JSON.stringify(['pricing','through','client'].map(get)));"""
ORIGIN = "https://github.com/microsoft/TypeScript/issues/65962"
NAMES = ("pricing.ts", "through.ts", "client.ts")
AXES = ("definition", "middle", "client", "compiler")
LIMIT = 8 * 1024 * 1024


def require(ok, reason):
    if not ok:
        raise RuntimeError(reason)


def digest(b):
    return hashlib.sha256(b).hexdigest()


def store(path, item):
    data = (json.dumps(item, indent=2, sort_keys=True) + "\n").encode()
    with path.open("xb") as f:
        f.write(data)
    return digest(data)


def run(argv, cwd, codes=(0,)):
    job = subprocess.run(argv, cwd=cwd, capture_output=True, timeout=60)
    require(job.returncode in codes, f"{argv[0]} exited {job.returncode}")
    return job.stdout.decode("utf-8").strip(), job.returncode


def compiler(root, provided):
    archive = root / "typescript-5.9.3.tgz"
    if provided:
        require(provided.stat().st_size <= LIMIT, "Oversized tarball")
        data = provided.read_bytes()
    else:
        with urllib.request.urlopen(URL, timeout=90) as response:
            data = response.read(LIMIT + 1)
    require(digest(data) == PIN, "TypeScript release digest mismatch")
    archive.write_bytes(data)
    lib = root / "compiler"
    lib.mkdir()
    # Select a flat allow-list from the verified archive. No install hooks.
    with tarfile.open(archive, "r:gz") as tar:
        for item in tar:
            match = re.fullmatch(r"package/lib/((?:_?tsc|typescript)\.js|lib[.a-zA-Z0-9_-]*\.d\.ts)", item.name)
            if match and item.isfile():
                with (lib / match[1]).open("xb") as dest:
                    dest.write(tar.extractfile(item).read())
    tsc = lib / "tsc.js"
    require(run(["node", tsc, "--version"], root)[0] == "Version 5.9.3", "Unexpected compiler")
    return tsc


def sources(mask, setting):
    files = ["export class Fare { cents = 259; }\n" if mask & 1 else
             "export type Fare = { cents: number };\n",
             'import { Fare } from "./pricing";\nexport { Fare };\n',
             'import { Fare } from "./through";\nexport { Fare };\n' +
             ("// UI release\n" if mask & 2 else "")]
    result = {name: files[i].replace("\n", "\r\n" if setting & (1 << i) else "\n").encode()
              for i, name in enumerate(NAMES)}
    opts = dict(target="es2022", module="nodenext", incremental=True, outDir="built",
                skipLibCheck=True, types=[], newLine="crlf" if setting & 8 else "lf")
    result["tsconfig.json"] = json.dumps({"compilerOptions": opts}, sort_keys=True).encode()
    result["package.json"] = b'{"private":true,"type":"commonjs"}'
    return result


def measure(folder, tsc, context, setting, mask, warm=False, force=False):
    if not warm:
        folder.mkdir()
    inputs = sources(mask, setting)
    for name, content in inputs.items():
        f = folder / name
        if not f.is_file() or f.read_bytes() != content:
            f.write_bytes(content)
    identity = digest(json.dumps({n: digest(v) for n, v in inputs.items()}, sort_keys=True).encode())
    mode = ["-b", "--force"] if force else ["-p", "."]
    emitted, compile_exit = run(["node", tsc, *mode, "--listEmittedFiles"], folder)
    js_files = {Path(line.split(": ", 1)[1].strip()).name for line in emitted.splitlines()
                if line.startswith("TSFILE: ")}
    require((folder / "built/tsconfig.tsbuildinfo").is_file(), "Missing incremental state")
    raw, exit_code = run(["node", "-e", PROBE], folder)
    values = json.loads(raw)
    expected = "cents=259" if mask & 1 else "absent"
    require(len(values) == 3 and values[:2] == [expected] * 2, "Definition or middle export changed")
    require(values[2] in {"absent", "cents=259"}, "Unexpected runtime value")
    if not warm or force:
        require(values[2] == expected, "Clean or forced reference disagrees with the source")
    require(all((folder / name).read_bytes() == value for name, value in inputs.items()),
            "Compiler modified an input")
    obs = dict(input=identity, context=context, states=[values[2]],
               exit_code=exit_code, values=[int(values[2] != "absent")])
    info = dict(exports=values, emitted=[name for name in ("pricing.js", "through.js", "client.js")
                                       if name in js_files], build_exit=compile_exit)
    return obs, info


def collect(root, tsc, environment, setting, forced, count):
    root.mkdir()
    context = digest(json.dumps([environment, setting], sort_keys=True).encode())
    cases, steps = [], []
    for mask in range(count):
        warm = root / f"warm-{mask}"
        def sample(path, m, **kw):
            return measure(path, tsc, context, setting, m, **kw)
        base, _ = sample(warm, 0)
        inc, trace = sample(warm, mask, warm=True, force=forced)
        a, _ = sample(root / f"left-{mask}", mask)
        b, _ = sample(root / f"right-{mask}", mask)
        cases.append(dict(mask=mask, base=base, incremental=inc, clean_a=a, clean_b=b))
        steps.append(trace)
    edits = ["type-to-class"] + (["client-comment"] if count == 4 else [])
    return dict(schema="recheck/v2", edits=edits, fields=["available"],
                abs_tol=[0], samples=1, cases=cases), steps


def cli(codes, *args):
    raw, code = run(["node", ROOT / "cli.mjs", *args], ROOT, codes)
    return json.loads(raw), code


def verify_one(out, name, dataset, traces):
    file = out / (name + ".json")
    fingerprint = store(file, dataset)
    # Direct runtime oracle, independent of Recheck's classification.
    expected = "".join("=" if c["incremental"]["states"] == c["clean_a"]["states"]
                       else "S" for c in dataset["cases"])
    require(expected[0] == "=" and expected[2:] in ("", "=="), "Unexpected control or B result")
    status = int("S" in expected)
    summary, _ = cli((status,), file)
    require(summary["table"] == expected, "Runtime and MoonBit disagree")
    if len(expected) == 4:
        edges, _ = cli((status,), "effects", file)
        require(edges["edits"][1]["stable_target"] == status, "Incorrect masking relation")
    return dict(table=expected, sha256=fingerprint, incremental=traces)


def style_controls(work, tsc):
    """A separate sensitivity check. The generated declaration is a measurement only."""
    standard = sources(0, 0)["through.ts"]
    variants = {
        "standard": standard,
        "no-final-newline": standard.rstrip(),
        "extra-space": standard.replace(b" Fare }", b"  Fare }"),
        "no-semicolons": standard.replace(b";", b""),
        "compact": standard.replace(b"{ Fare }", b"{Fare}"),
        "joined-lines": standard.replace(b"\nexport", b" export"),
        "blank-line": standard.replace(b"\nexport", b"\n\nexport"),
        "single-quotes": standard.replace(b'"', b"'"),
    }

    def new_project(key, style, mask):
        folder = work / key
        folder.mkdir()
        inputs = sources(mask, 0)
        inputs["through.ts"] = style
        for name, data in inputs.items():
            (folder / name).write_bytes(data)
        return folder

    def build(folder):
        listing, _ = run(["node", tsc, "-p", ".", "--listEmittedFiles"], folder)
        output = json.loads(run(["node", "-e", PROBE], folder)[0])
        emitted = any(line.startswith("TSFILE: ") and line.endswith("/client.js")
                      for line in listing.replace("\\", "/").splitlines())
        return output, emitted

    results = {}
    for name, text in variants.items():
        decl = new_project(name + "-declaration", text, 1)
        run(["node", tsc, "-p", ".", "--declaration", "--emitDeclarationOnly"], decl)
        equal = (decl / "built/through.d.ts").read_bytes() == text
        warm = new_project(name + "-warm", text, 0)
        require(build(warm)[0] == ["absent"] * 3, "Unexpected style baseline")
        (warm / "pricing.ts").write_bytes(sources(1, 0)["pricing.ts"])
        actual, emitted = build(warm)
        clean, _ = build(new_project(name + "-clean", text, 1))
        require(clean == ["cents=259"] * 3 and actual[:2] == clean[:2], "Style reference failed")
        results[name] = dict(identical_to_declaration=equal, client_emitted=emitted,
                             observed=actual[2], reference=clean[2], mismatch=actual != clean)
    return results


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--tarball", type=Path, help="Pinned TypeScript npm tarball for offline use")
    p.add_argument("--factorial", action="store_true", help="Also vary four binary newline settings")
    p.add_argument("--styles", action="store_true", help="Also measure eight middle-module styles")
    opt = p.parse_args()
    require(sys.flags.isolated and sys.version_info >= (3, 10), "Use python -I with Python 3.10+")
    out = opt.out.resolve()
    require(not out.exists(), "Use a new output path")
    work = Path(tempfile.mkdtemp(prefix="rc-ts-"))
    tsc = compiler(work, opt.tarball)
    out.mkdir(parents=True)
    env = dict(node=run(["node", "--version"], work)[0], platform=platform.system(),
               machine=platform.machine(), compiler="5.9.3", archive_sha256=PIN,
               probe_sha256=digest(PROBE.encode()))
    summary = dict(environment=env, reference=ORIGIN, trials={}, observations=0)
    for forced, key in enumerate(("incremental", "forced")):
        data, observed = collect(work / key, tsc, env, 0, bool(forced), 4)
        trial = verify_one(out, key, data, observed)
        summary["trials"][key] = trial
        summary["observations"] += 16
        print(key, trial["table"], "A exports", observed[1]["exports"], flush=True)
    comparison, _ = cli((0,), "compare", out / "incremental.json", out / "forced.json")
    expected = [1] if summary["trials"]["incremental"]["table"] == "=S==" else []
    require(comparison["recovered"] == expected and comparison["compared"] == 4, "Comparison mismatch")
    summary["comparison"] = comparison
    if opt.factorial:
        settings = []
        for i in range(16):
            key = f"factor-{i:02}"
            data, trace = collect(work / key, tsc, env, i, False, 2)
            sample = verify_one(out, key, data, trace)
            settings.append(dict(id=i, table=sample["table"], sha256=sample["sha256"],
                                 build_exit=trace[1]["build_exit"],
                                 exports=trace[1]["exports"], emitted=trace[1]["emitted"]))
            summary["observations"] += 8
        cells = "".join(item["table"][1] for item in settings)
        profile, _ = cli((int("S" in cells),), "profile", cells)
        require(profile["failures"] == cells.count("S") and not profile["unresolved"], "Profile drift")
        conditions = {}
        for i, flag in enumerate(cells):
            if flag == "S":
                condition, _ = cli((1,), "condition", cells, str(i))
                require(condition["selection_proven"], "Incomplete conditions")
                conditions[str(i)] = condition
        summary["factorial"] = dict(axes=AXES, levels=["lf", "crlf"], cells=cells,
                                    configurations=settings, analysis=profile, conditions=conditions)
        print("Profile", cells, flush=True)
    if opt.styles:
        controls = style_controls(work, tsc)
        summary["style_controls"] = controls
        print("Style control mismatches", sum(x["mismatch"] for x in controls.values()),
              "of", len(controls), "with declarations measured separately", flush=True)
    store(out / "report.json", summary)
    print("TS receipt " + json.dumps(dict(
        node=env["node"], system=env["platform"], observations=summary["observations"],
        cells=summary.get("factorial", {}).get("cells"), styles=summary.get("style_controls", {}),
        fixed_masks=[v["fixed_mask"] for v in summary.get("factorial", {}).get("conditions", {}).values()],
        outcomes={k: trial["table"] for k, trial in summary["trials"].items()},
        intervention=comparison["status"]), sort_keys=True, separators=(",", ":")))
    print("PASS TypeScript 5.9.3", summary["observations"], "observations,",
          summary["trials"]["incremental"]["table"], "to", summary["trials"]["forced"]["table"])


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as exc:
        raise SystemExit(f"FAIL {exc}") from None
    except (OSError, KeyError, ValueError, tarfile.TarError, subprocess.SubprocessError) as exc:
        raise SystemExit(f"FAIL {type(exc).__name__}. Check Node, the tarball and the output directory.") from None
