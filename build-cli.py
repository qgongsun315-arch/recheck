"""Package the MoonBit JS target and the three small ESM adapter files.

The only imports accepted by this packer are the checked named imports in
this repository. A changed compiler export shape must fail the build.
"""
from pathlib import Path
import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent
EMITTER = re.compile(r"^export \{ ([^\n]+) \};?$", re.M)
IMPORT = re.compile(r"^import\s*\{([A-Za-z0-9_,\s]+)\}\s*from '([^']+)';$", re.M)
MODULES = {"node:fs": "fsAPI", "./artifacts.mjs": "artifactAPI", "./streams.mjs": "streamAPI",
           "./_build/js/debug/build/recheck.js": "moonAPI"}
NAME = r"[a-zA-Z_$][\w$]*"


def require(ok, condition):
    if not ok:
        raise RuntimeError(condition)


def read(name):
    return (ROOT / name).read_text(encoding="utf-8")


def run(cmd, cwd=ROOT, status=0):
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, timeout=180)
    require(p.returncode == status, f"{cmd[0]} returned {p.returncode}, expected {status}")
    return p.stdout.decode("utf-8").strip()


def normalize_tables(source):
    """Normalize only the two known numeric arrays emitted by pinned MoonBit.

    Some Windows compilers print 1e+012 where Linux prints 1e+12. Match
    the entire initializer, never arbitrary string constants or user data.
    Leave unfamiliar compiler output intact.
    """
    lines = source.split("\n")
    prefix = re.compile(r"var _M\w+(?:7strconv5table|4json12pow10__table) = ")
    def series(width):
        values = [str(10 ** i) for i in range(12)]
        values.extend(f"1e+{i:0{width}d}" for i in range(12, 23))
        return "[" + ", ".join(values + ["0"] * 9) + "];"
    padded, canonical = series(3), series(2)
    for i, line in enumerate(lines):
        if line.endswith(padded) and prefix.fullmatch(line[:-len(padded)]):
            lines[i] = line[:-len(padded)] + canonical
    return "\n".join(lines)


def verify_table_formatting():
    # Two byte-distinct forms of the same documented constants.
    powers = [str(10 ** n) for n in range(12)]
    prefix = "var _M0FPC14json12pow10__table = ["
    def table(pad):
        exponents = ["1e+" + pad + str(n) for n in range(12, 23)]
        return prefix + ", ".join(powers + exponents + ["0"] * 9) + "];"
    a, b = table("0"), table("")
    require(normalize_tables(a) == b and normalize_tables(b) == b, "Power table formatting")
    for untouched in ('"' + a + '"', a.replace("1e+012", "2e+012"),
                      a.replace("pow10__table", "user_values")):
        require(normalize_tables(untouched) == untouched, "Unexpected normalization")


def core_js():
    run(["moon", "build", "--target", "js", "--release"])
    js = normalize_tables(read("_build/js/release/build/recheck.js").strip())
    exports = list(EMITTER.finditer(js))
    require(len(exports) == 1 and exports[0].end() == len(js), "Unexpected compiler output")
    pairs = []
    for part in exports[0][1].split(","):
        binding = re.fullmatch(f"({NAME}) as ({NAME})", part.strip())
        require(binding, "Expected named JS exports")
        pairs.append(f"{binding[2]}:{binding[1]}")
    return ("const moonAPI = (() => {\n" + js[:exports[0].start()] +
            "\nreturn {" + ",".join(pairs) + "};\n})();\n")


def adapter(name, namespace, methods):
    def imports(match):
        require(match[2] in MODULES, "Unexpected module")
        return "const {" + match[1].strip() + "} = " + MODULES[match[2]] + ";"

    contents = read(name)
    if contents.startswith("#!"):
        contents = contents.split("\n", 1)[1]
    contents = IMPORT.sub(imports, contents)
    exported = re.findall(r"^export function (\w+)\(", contents, flags=re.M)
    require(exported == methods, "Unexpected adapter exports")
    contents = contents.replace("export function ", "function ")
    if namespace:
        return ("const " + namespace + " = (() => {\n" + contents +
                "\nreturn {" + ", ".join(methods) + "};\n})();\n")
    return "{\n" + contents + "\n}\n"


def bundle():
    source = core_js() + adapter("artifacts.mjs", "artifactAPI", ["checkFiles"])
    source += adapter("streams.mjs", "streamAPI", ["reviewStream", "compareStreams"])
    source += adapter("cli.mjs", "", [])
    require(not re.search(r"^(import |export )", source, re.M), "Unresolved import or export")
    require(not any(t in source for t in ("sourceMappingURL", "child_process", "fetch(",
                                         "XMLHttpRequest", "require(", "import(")), "Unexpected dependency")
    return ("#!/usr/bin/env node\n// Recheck, Apache-2.0. Compiled with MoonBit core. "
            "Bundled with normalized power-table exponents. "
            "See LICENSE, CORE-LICENSE and CORE-NOTICE.\nimport * as fsAPI from 'node:fs';\n" + source)


def archive_contents():
    home = Path(os.environ.get("MOON_HOME", Path.home() / ".moon"))
    core = home / "lib" / "core"
    content = {"recheck.mjs": bundle(), "README.md": read("CLI.md"), "LICENSE": read("LICENSE"),
               "CORE-LICENSE": (core / "LICENSE").read_text(encoding="utf-8"),
               "CORE-NOTICE": (core / "NOTICE").read_text(encoding="utf-8")}
    for filename in ("price-before", "price-after", "price-expected", "price-shared", "telemetry"):
        k = f"examples/{filename}.json"
        content[k] = read(k)
    return {n: text.encode("utf-8") for n, text in content.items()}


def verify(dest, version):
    with zipfile.ZipFile(dest) as z:
        require(z.testzip() is None, "Bad archive")
        work = Path(tempfile.mkdtemp(prefix="recheck-extracted-"))
        z.extractall(work)
    single = Path(tempfile.mkdtemp(prefix="recheck-file-"))
    (single / "recheck.mjs").write_bytes((work / "recheck.mjs").read_bytes())
    node = ["node", "recheck.mjs"]
    require(run(node + ["--version"], single) == version, "Version mismatch")
    require("recovered mask 1 across 8 cases" in run(node + ["demo"], single), "Single-file demo")
    require("node recheck.mjs effects" in run(node + ["--help"], single), "Stale help")
    (single / "settings.txt").write_bytes(b"SS==SS====SS==SS" * 4096 + b"\n")
    report = json.loads(run(node + ["condition", "--file", "settings.txt", "0"], single, 1))
    require(report["matched_failures"] == 16384, "Large profile through file")
    before, after = "examples/price-before.json", "examples/price-after.json"
    spec, shared = "examples/price-expected.json", "examples/price-shared.json"
    for code, args in [(1, ["effects", before]), (0, ["effects", after]), (1, [before]),
                       (0, ["expect", after, spec]), (1, ["expect", shared, spec]),
                       (1, ["expect", before, spec]), (2, ["expect", after, after]),
                       (0, ["compare", before, after]), (1, ["next", before]),
                       (1, ["profile", "SS==SS====SS==SS"]), (1, ["condition", "SS==SS====SS==SS", "0"]),
                       (0, ["plan", "3", "2"]),
                       (1, ["locate", "examples/telemetry.json", "1"]),
                       (2, ["effects", before.replace("price-before.json", "../README.md")])]:
        observed = run(node + args, work, code)
        require(observed == run(["node", "cli.mjs", *args], ROOT, code), "Packaged result differs")
    # File and streaming modes must work without a checkout on disk.
    paths = []
    for index, data in enumerate([b"old", b"old", b"new", b"new"]):
        f = work / f"artifact-{index}"
        f.write_bytes(data)
        paths.append(f)
    require(json.loads(run(node + ["files", *paths], work, 1))["status"] == "stale-suspect",
            "Unexpected artifact result")
    lines = []
    for name in (before, after):
        item = json.loads((work / name).read_bytes())
        cases = item.pop("cases")
        file = work / (Path(name).stem + ".jsonl")
        with file.open("x", encoding="utf-8") as f:
            for row in [dict(item, cases=cases[:1]), *cases[1:]]:
                print(json.dumps(row), file=f)
        lines.append(file)
    require(json.loads(run(node + ["stream", lines[0]], work, 1))["table"] == "=S======", "Stream")
    require(json.loads(run(node + ["compare-stream", *lines], work))["recovered"] == [1], "Recovery")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=Path, help="New directory")
    dest = parser.parse_args().out.resolve()
    dest.mkdir(parents=True)
    version = json.loads(read("package.json"))["version"]
    require(re.fullmatch(r"\d+\.\d+\.\d+", version), "Unexpected version")
    require(f'version = "{version}"' in read("moon.mod"), "Module version")
    require(int(run(["node", "--version"]).split(".")[0][1:]) >= 20, "Use Node 20+")
    verify_table_formatting()
    run(["moon", "build", "--target", "js"])
    target = dest / f"recheck-{version}-node.zip"
    with zipfile.ZipFile(target, "x") as output:
        for name, content in sorted(archive_contents().items()):
            item = zipfile.ZipInfo(name, (2020, 1, 1, 0, 0, 0))
            item.create_system = 3
            item.external_attr = (0o100644 << 16)
            output.writestr(item, content, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    verify(target, version)
    sha = hashlib.sha256(target.read_bytes()).hexdigest()
    with (dest / "SHA256SUMS.txt").open("x", encoding="ascii", newline="\n") as f:
        print(sha + "  " + target.name, file=f)
    print(f"PASS standalone CLI v{version}: demo, JS parity, files and streams")
    print(f"ZIP SHA-256 {sha}")


if __name__ == "__main__":
    main()
