"""Check the tagged Recheck source, native executable headers and actual test results."""
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import runpy
import shutil
import subprocess
import sys
import tempfile

REV = "6a594ab5af3d3ced58af800423c65acbe251218f"
MANIFEST = "9b8f7166b3be5457fef06c51c7b2cd3caaf6e055027ad6a99dd6e00f1dcc4f58"
LINUX_ARCHIVE = "239f401389abe4130bae7c5c9f354e2282ec5de938823ffaecc6bd3d9bec4dfc"
VERSION = "1.0.0-rc3+59b6157b9"
EXPECTED = ["partial: =S==, witness=1, masking=3", "control: ====", "comparison: recovered"]
ROOT = Path.cwd().resolve()


def require(flag, reason):
    if not flag:
        raise RuntimeError(reason)


def run(*args, cwd=ROOT, timeout=240):
    result = subprocess.run(args, cwd=cwd, text=True, encoding="utf8", errors="replace",
                            timeout=timeout, capture_output=True)
    if result.returncode:
        print("Command failed", Path(args[0]).name, result.returncode, flush=True)
        print((result.stdout + result.stderr)[-1200:], flush=True)
        raise RuntimeError("Build, test or verification failed")
    return result.stdout, result.stderr


def one(*args):
    return run(*args)[0].strip()


def checkout():
    require(one("git", "rev-parse", "HEAD") == REV, "Wrong commit")
    require(not one("git", "status", "--porcelain"), "Expected a clean checkout")
    require('version = "0.7.0"' in (ROOT / "moon.mod").read_text("utf8"), "Wrong version")


def system():
    os_name, arch = platform.system(), platform.machine().lower()
    runner = os.environ.get("RUNNER_ARCH")
    require(runner == "ARM64", "Runner is not ARM64")
    require((os_name, arch) in {("Linux","aarch64"),("Darwin","arm64")}, "Wrong OS or CPU")
    require(one("uname", "-m") == arch, "Kernel and process disagree")
    info = dict(os=os_name, arch=arch, runner=runner, uname=one("uname", "-m"))
    if os_name == "Darwin":
        info["hw_arm64"] = one("sysctl", "-n", "hw.optional.arm64")
        info["translated"] = one("sysctl", "-in", "sysctl.proc_translated") or "unavailable"
        require(info["hw_arm64"] == "1" and info["translated"] in ("0","unavailable"),
                "Apple Silicon required, no translated process")
    else:
        require(one("dpkg","--print-architecture") == "arm64", "Expected ARM64 Linux userspace")
    print("HOST", json.dumps(info,sort_keys=True), flush=True)
    return info


def install(host):
    checkout()
    setup = runpy.run_path(str(ROOT / ".github/scripts/install_moon.py"))
    require(setup["VERSION"] == VERSION, "Unexpected installer revision")
    setup["TOOLCHAINS"][("Linux","aarch64")] = ("linux-aarch64.tar.gz", LINUX_ARCHIVE)
    sys.argv = [sys.argv[0]]
    setup["main"]()


def cpu(data):
    # Only thin native machine code qualifies. Do not infer the CPU from a name.
    if data[:6] == b"\x7fELF\x02\x01" and len(data) >= 20:
        if int.from_bytes(data[16:18], "little") in (2,3) and int.from_bytes(data[18:20], "little") == 183:
            return "ELF64 AArch64"
    if data[:4] == b"\xcf\xfa\xed\xfe" and len(data) >= 16:
        if int.from_bytes(data[4:8], "little") == 0x0100000C and int.from_bytes(data[12:16], "little") == 2:
            return "Mach-O arm64"
    return None


def check_binary(path, host):
    require(path.is_file(), "Missing " + path.name)
    raw = path.read_bytes()
    tag = cpu(raw[:32])
    target = "ELF64 AArch64" if host["os"] == "Linux" else "Mach-O arm64"
    require(tag == target, "Wrong binary architecture for " + path.name)
    return dict(name=path.name, format=tag, size=len(raw), sha256=hashlib.sha256(raw).hexdigest())


def tests(directory, mode, count, *, client=False):
    args = ["moon", "test"]
    if client:
        args.append(".")
    args.extend(["--target", "native", "--deny-warn"])
    if mode == "release":
        args.append("--release")
    out, err = run(*args, cwd=directory)
    expected = f"Total tests: {count}, passed: {count}, failed: 0."
    require(expected in out+err, "Missing complete native test result for " + mode)
    print("TEST", "consumer" if client else "source", mode, expected, flush=True)
    return count


def example(mode, host):
    args = ["moon","build","--target","native"]
    if mode == "release":
        args.append("--release")
    run(*args)
    root = ROOT / "_build/native" / mode / "build/cmd/example"
    files = [f for f in root.glob("example*") if f.is_file() and f.name in ("example","example.exe","example.out")]
    require(len(files) == 1, "Expected a single built example")
    info = check_binary(files[0],host)
    output, _ = run(str(files[0]))
    require(output.splitlines() == EXPECTED, "Unexpected native example output")
    print("DIRECT",mode,info["format"]," / ".join(EXPECTED),flush=True)
    return info


def test_products(folder, host):
    """A macOS dSYM directory can contain DWARF data with the executable's name."""
    programs = []
    symbols = []
    for path in sorted(folder.rglob("*")):
        if not path.is_file() or not re.fullmatch(
                r"[\w.-]+(?:whitebox_test|internal_test|blackbox_test)(?:\.exe|\.out)?",path.name):
            continue
        rel = path.relative_to(folder)
        with path.open("rb") as stream:
            head = stream.read(32)
        if any(part.endswith(".dSYM") for part in rel.parts):
            require(host["os"]=="Darwin" and len(rel.parts)>=5 and
                    rel.parts[-5:-1]==(path.name+".dSYM","Contents","Resources","DWARF"),
                    "Unexpected layout inside symbol bundle")
            # MH_DSYM cannot stand in for a test. Require its real sibling too.
            require(head[:4]==b"\xcf\xfa\xed\xfe" and
                    int.from_bytes(head[4:8],"little")==0x0100000C and
                    int.from_bytes(head[12:16],"little")==10, "Invalid Apple debug symbol")
            bundle = next(parent for parent in path.parents if parent.name==path.name+".dSYM")
            symbols.append(bundle.parent/path.name)
            print("SYMBOL",rel.as_posix(),"Mach-O arm64 MH_DSYM",flush=True)
            continue
        print("PRODUCT",rel.as_posix(),cpu(head) or "unrecognized",head[:16].hex(),flush=True)
        require(os.access(path,os.X_OK),"Test binary is not executable")
        programs.append(path)
    require(all(original in programs for original in symbols), "Debug symbol without executable")
    return programs


def test_programs(mode, host):
    programs = test_products(ROOT / "_build/native" / mode / "test",host)
    require(any("whitebox_test" in p.name for p in programs), "No compiled whitebox test binary")
    return [check_binary(p,host) for p in programs]


def consumer():
    app = runpy.run_path(str(ROOT / "verify-consumer.py"))
    temp = Path(tempfile.mkdtemp(dir=os.environ["RUNNER_TEMP"],prefix="rc-test-"))
    library = temp / "library"
    size = app["unpack"](app["version"](),library,False)
    entries = sorted((p.relative_to(library).as_posix(),hashlib.sha256(
        p.read_bytes().replace(b"\r\n",b"\n")).hexdigest())
        for p in library.rglob("*") if p.is_file())
    digest = hashlib.sha256(json.dumps(entries,separators=(",",":")).encode()).hexdigest()
    require(size == 92 and digest == MANIFEST, "Package file set differs from the reviewed release")
    app["make_consumer"](temp/"client","0.7.0")
    run("moon","work","init","library","client",cwd=temp)
    print("PACKAGE",size,digest,flush=True)
    return {mode:tests(temp/"client",mode,4,client=True) for mode in ("debug","release")}


def native(host):
    checkout()
    require(not (ROOT/"_build").exists(), "Fresh build directory required")
    version = one("moon","version","--all")
    require("moonc v"+VERSION in version,"Wrong compiler")
    compiler = check_binary(Path(shutil.which("moonc")).resolve(),host)
    run("moon","check","--target","native","--deny-warn")
    checks, examples, programs = {},{},{}
    for mode in ("debug","release"):
        examples[mode] = example(mode,host)
        checks[mode] = tests(ROOT,mode,76)
        programs[mode] = test_programs(mode,host)
    client = consumer()
    checkout()
    receipt = dict(schema="recheck/arm64-proof-v1",version="0.7.0",source=REV,
                   manifest=MANIFEST,host=host,moonc=VERSION,compiler=compiler,tests=checks,
                   programs=programs,examples=examples,output=EXPECTED,consumer=client,
                   run=os.environ["GITHUB_RUN_ID"],attempt=os.environ["GITHUB_RUN_ATTEMPT"])
    print("RECHECK_ARM64 "+json.dumps(receipt,separators=(",",":"),sort_keys=True),flush=True)
    with open(os.environ["GITHUB_STEP_SUMMARY"],"a",encoding="utf8") as f:
        print("### Recheck 0.7.0 · native ARM64",file=f)
        print(host["os"],host["arch"],"·",compiler["format"],"·",REV,file=f)
        print("\nNative debug and release each passed 76 tests. A separate module passed 4 per mode.",file=f)
        print("\nBoth native example binaries executed directly. Output:",file=f)
        print("\n" + chr(96)*3 + "\n" + "\n".join(EXPECTED) + "\n" + chr(96)*3,file=f)


if __name__ == "__main__":
    if len(sys.argv)!=2 or sys.argv[1] not in ("install","native"):
        raise SystemExit("Choose install or native")
    (install if sys.argv[1]=="install" else native)(system())
