"""Install the published module into an empty cache, run native code, and test the public ZIP."""
from pathlib import Path
import hashlib
import json
import os
import platform
import runpy
import sys
import tempfile

ROOT = Path.cwd()
SOURCE = "6a594ab5af3d3ced58af800423c65acbe251218f"
ZIP = "935ca615cb98eadd1e5ca9bebddf11fb1996b735662e742a29494ad0b34bb969"
PACKAGE = "qgongsun315-arch/recheck"
VERSION = "0.7.0"
PROOF = runpy.run_path(str(Path(__file__).with_name("arm64_proof.py")))
run, require = PROOF["run"], PROOF["require"]


def trial():
    fixture = runpy.run_path(str(ROOT / "verify-consumer.py"))
    case = Path(tempfile.mkdtemp(prefix="recheck-installed-",dir=os.environ["RUNNER_TEMP"]))
    home = case / "fresh"
    home.mkdir()
    client = case / "consumer"
    fixture["make_consumer"](client, VERSION)
    (client / "moon.mod").write_text('name = "trial/consumer"\nversion = "0.1.0"\n', encoding="utf8")
    require(not any(home.iterdir()) and not (client/".mooncakes").exists(), "Not a cold install")
    previous = os.environ.get("MOON_HOME")
    os.environ.update(MOON_HOME=str(home),MOON_REGISTRY_API="1",NO_COLOR="1")
    try:
        run("moon","add",PACKAGE+"@"+VERSION,cwd=client)
        require(PACKAGE+"@"+VERSION in (client/"moon.mod").read_text("utf8"), "Unexpected version")
        run("moon","check",".","--target","native","--deny-warn",cwd=client)
        src = client/".mooncakes"/PACKAGE
        paths = sorted(p.relative_to(src).as_posix() for p in src.rglob("*") if p.is_file())
        require(len(paths)==92,"Unexpected number of installed files")
        pairs = []
        for name in paths:
            actual = (src/name).read_bytes().replace(b"\r\n", b"\n")
            original = (ROOT/name).read_bytes().replace(b"\r\n", b"\n")
            require(actual == original, "Installed source differs from tag")
            pairs.append((name,hashlib.sha256(actual).hexdigest()))
        digest = hashlib.sha256(json.dumps(pairs,separators=(",",":")).encode()).hexdigest()
        require(digest==PROOF["MANIFEST"], "Installed manifest mismatch")
        print("REGISTRY 92 files verified against tag",digest,flush=True)
        results = {k:PROOF["tests"](client,k,4,client=True) for k in ("debug","release")}
        return results, client
    finally:
        if previous:
            os.environ["MOON_HOME"] = previous
        else:
            os.environ.pop("MOON_HOME",None)


def main():
    host = PROOF["system"]()
    PROOF["checkout"]()
    require(PROOF["REV"]==SOURCE,"Release changed")
    require(PROOF["one"]("node","-p","process.arch")=="arm64","Expected arm64 Node")
    node = PROOF["one"]("node","--version")
    require(int(node[1:].split(".")[0])>=20,"Use Node 20 or newer")
    results, client = trial()
    binaries = {}
    for mode in results:
        folder = client/"_build"/"native"/mode/"test"
        files = sorted(p for p in folder.glob("*") if p.is_file() and "internal_test" in p.name
                       and p.suffix in (".exe",".out",".internal_test"))
        require(len(files)==1, "No independent native consumer executable")
        binaries[mode]=PROOF["check_binary"](files[0],host)
    out, _ = run(sys.executable,"-I","-B","verify-download.py","--sha256",ZIP)
    require(("PASS CLI release 0.7.0 "+ZIP+" public") in out,"Public CLI smoke failed")
    print(out.strip())
    PROOF["checkout"]()
    receipt=dict(schema="recheck/arm64-downstream-v1", version=VERSION, source=SOURCE,
                 manifest=PROOF["MANIFEST"], host=host, cold=True, files=92,
                 binaries=binaries,consumer=results, node=node,node_arch="arm64",public_zip=ZIP,
                 run=os.environ["GITHUB_RUN_ID"],attempt=os.environ["GITHUB_RUN_ATTEMPT"])
    print("RECHECK_ARM64 "+json.dumps(receipt,sort_keys=True,separators=(",",":")),flush=True)
    with open(os.environ["GITHUB_STEP_SUMMARY"],"a",encoding="utf8") as f:
        print("### Recheck 0.7.0 on ARM64 · released files",file=f)
        print("Installed from Mooncakes into an empty cache. All 92 files match the release.",file=f)
        print("Native consumer tests passed in both modes. Checked the actual release ZIP on ARM64 Node.",file=f)


if __name__=="__main__":
    main()
