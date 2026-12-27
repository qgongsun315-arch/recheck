"""Install a digest-checked MoonBit distribution in a fresh runner directory."""
import argparse
import hashlib
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile
import zipfile

VERSION = "1.0.0-rc3+59b6157b9"
ROOT = "https://cli.moonbitlang.com"
TOOLCHAINS = {
    ("Linux", "x86_64"): ("linux-x86_64.tar.gz",
                          "578dae6dfa7abb5d2a3e7c5072457daeacfeb0ae025623a987a576d43cc10e74"),
    ("Darwin", "arm64"): ("darwin-aarch64.tar.gz",
                          "a9cd546ac6b2580eb84a897d47e4796089521678b9ff52c2a1f753619238bcda"),
    ("Windows", "amd64"): ("windows-x86_64.zip",
                           "185e2d51d0e8f64fbd08b78927f5f3ef10c88b7207adcb3771ecd3222edae1b2"),
}
CORE = {
    "tar.gz": "29b5deb23d0deee17dfac59f71a68e74df41d5c6fc3a94a8029a50404c88c5e8",
    "zip": "c296c4cc51ad9f683c655687c7675af5aee628d781f499fe08b64330d9dc01ff",
}


def unpack(url, digest, destination, cache):
    filename = url.rsplit("/", 1)[1]
    archive = (cache or destination.parent) / filename
    if not cache:
        subprocess.run(["curl", "--proto", "=https", "--proto-redir", "=https",
                        "--retry", "2", "--max-time", "180", "-fsSL", url, "-o", str(archive)],
                       check=True)
    h = hashlib.sha256()
    with archive.open("rb") as source:
        for block in iter(lambda: source.read(1048576), b""):
            h.update(block)
    if h.hexdigest() != digest:
        raise SystemExit("Unexpected SHA-256 for " + filename)
    print("Verified", filename, digest, flush=True)
    destination.mkdir(exist_ok=True)
    if filename.endswith(".zip"):
        with zipfile.ZipFile(archive) as z:
            z.extractall(destination)
    else:
        subprocess.run(["tar", "-xzf", str(archive), "-C", str(destination)], check=True)


def install_portable(root, version, cache):
    """Official Wasm compiler and matching source-built CLI for Intel Mac."""
    archive = "https://github.com/moonbitlang/moonbit-compiler/releases/download"
    digest = "030375a9bc2639bbcb8ce38edb91d21a22460bf8a3318010c6cc14991ff4a8f1"
    build = "5275a5f3b1b6d3b1427efd332bbc20e5edcf601a"
    unpack(f"{archive}/v{version}/moonbit-wasm.tar.gz", digest, root, cache)
    if (root / "moon_version").read_text().strip() != build:
        raise SystemExit("Unexpected moon revision")
    src = root.parent / "moon-src"
    src.mkdir()

    def run(*args):
        subprocess.run(args, cwd=src, check=True)

    run("git", "init", "-q")
    run("git", "fetch", "--depth=1", "https://github.com/moonbitlang/moon.git", build)
    run("git", "checkout", "--detach", build)
    run("rustup", "toolchain", "install", "1.95.0", "--profile", "minimal")
    run("cargo", "+1.95.0", "build", "--locked", "--bin", "moon", "--bin", "moonrun",
        "--config", "profile.dev.debug=0", "--config", "profile.dev.incremental=false")
    bin_dir = root / "bin"
    bin_dir.mkdir()
    for name in ("moon", "moonrun"):
        shutil.copy2(src / "target/debug" / name, bin_dir / name)
    for name in ("moonc", "moonfmt", "mooninfo"):
        exe = bin_dir / name
        exe.write_bytes(b"#!/usr/bin/env -S node --stack-size=4096\n" +
                        (root / (name + ".js")).read_bytes())
        exe.chmod(0o755)
        shutil.copytree(root / (name + ".assets"), bin_dir / (name + ".assets"))
    run("tar", "-xzf", str(root / "core.tar.gz"), "-C", str(root / "lib"))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cache", type=Path, help="Offline archive directory")
    args = parser.parse_args()
    key = (platform.system(), platform.machine().lower())
    portable = key == ("Darwin", "x86_64")
    if not portable and key not in TOOLCHAINS:
        raise SystemExit("Unsupported build host: " + repr(key))
    print("Runner", *key, flush=True)
    ext = "zip" if os.name == "nt" else "tar.gz"
    version = VERSION.replace("+", "%2B")
    root = Path(tempfile.mkdtemp(dir=os.environ.get("RUNNER_TEMP"), prefix="rc-")) / "moon"
    if portable:
        install_portable(root, version, args.cache)
    else:
        name, digest = TOOLCHAINS[key]
        unpack(f"{ROOT}/binaries/{version}/moonbit-{name}", digest, root, args.cache)
        unpack(f"{ROOT}/cores/core-{version}.{ext}", CORE[ext], root / "lib", args.cache)
    if os.name != "nt":
        for p in [*(root / "bin").iterdir(), root / "bin/internal/tcc"]:
            if p.is_file():
                p.chmod(0o755)
    os.environ["MOON_HOME"] = str(root)
    os.environ["PATH"] = str(root / "bin") + os.pathsep + os.environ["PATH"]
    moon = str(root / "bin" / ("moon.exe" if os.name == "nt" else "moon"))
    versions = subprocess.check_output([moon, "version", "--all"], text=True)
    print(versions, flush=True)
    if "moonc v" + VERSION not in versions:
        raise SystemExit("Unexpected compiler")
    if portable:
        bundles = [["--target", t] for t in ("js", "wasm-gc")]
    else:
        bundles = [["--all"], ["--target", "wasm-gc", "--quiet"]]
    for opts in bundles:
        subprocess.run([moon, "bundle", "--warn-list", "-a", *opts],
                       cwd=root / "lib/core", check=True)
    for key, value in [("GITHUB_ENV", f"MOON_HOME={root}"), ("GITHUB_PATH", str(root / "bin"))]:
        if os.environ.get(key):
            with open(os.environ[key], "a", encoding="utf-8") as f:
                print(value, file=f)


if __name__ == "__main__":
    main()
