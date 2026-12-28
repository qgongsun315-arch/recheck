"""Replay controlled CharEncoding edits against two pinned Commons Lang releases."""
import argparse
import hashlib
import http.client
import io
import json
from pathlib import Path
import platform
import re
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile


ROOT = Path(__file__).resolve().parents[2]
CENTRAL = "https://repo.maven.apache.org/maven2/org/apache/commons/commons-lang3"
PINS = {
    "3.5": "1f7adeee4d483a6ca8d479d522cb2b07e39d976b758f3c2b6e1a0fed20dcbd2d",
    "3.17.0": "5fdcac21ad329766054a95367d7583dfcdca737d221d5e01a5f2a198c04c6b18",
}
MEMBER = "org/apache/commons/lang3/CharEncoding.java"
TAGS = {"3.5": "LANG_3_5", "3.17.0": "rel/commons-lang-3.17.0"}
# The tagged file and the single member of the source JAR must match byte for byte.
SOURCE_PINS = {
    "3.5": "32d83ccde53e11d2dd769272c99f1ae9f57d1d40336600ab8f76d59cb20af313",
    "3.17.0": "f15fee3e9ae843a13de586fea2d96974d5aa2a936b221c98e2034d8c6cc2e53c",
}
FLAGS = ["--release", "17", "-proc:none", "-encoding", "UTF-8",
         "-classpath", "classes", "-sourcepath", "classes", "-d", "classes"]
PROBE = Path(__file__).with_name("Header.java").read_bytes()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def identity(data):
    return digest(json.dumps(data, sort_keys=True).encode())


def check(ok, message):
    if not ok:
        raise RuntimeError(message)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise RuntimeError("Unexpected redirect. Use --jars for local files.")


def download(url, limit):
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect)
    with opener.open(url, timeout=25) as stream:
        data = stream.read(limit + 1)
    check(len(data) <= limit, "Unexpected response size")
    return data


def source(version, jars):
    name = f"commons-lang3-{version}-sources.jar"
    url = f"{CENTRAL}/{version}/{name}"
    limit = 1024 * 1024
    if jars is not None:
        path = jars / name
        check(path.is_file() and path.stat().st_size <= limit, f"Invalid local {name}")
        with path.open("rb") as stream:
            data = stream.read(limit + 1)
        origin = "local-jar"
    else:
        direct = f"https://raw.githubusercontent.com/apache/commons-lang/{TAGS[version]}/src/main/java/{MEMBER}"
        try:
            return download(direct, 64 * 1024), direct, "tagged-file", SOURCE_PINS[version]
        except (OSError, http.client.HTTPException):
            # Only a transport error uses the alternate source. A successfully
            # downloaded, unexpected payload fails verification immediately.
            try:
                data = download(url, limit)
            except urllib.error.HTTPError as err:
                raise RuntimeError(f"Source download {version} HTTP {err.code}. Use --jars.") from None
            except (OSError, http.client.HTTPException) as err:
                raise RuntimeError(f"Source download {version} {type(err).__name__}. Use --jars.") from None
        origin = "maven-jar"
    check(digest(data) == PINS[version], f"Wrong SHA-256 for {name}")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        return archive.read(MEMBER), url, origin, PINS[version]


def release(version, jars):
    original, url, origin, checksum = source(version, jars)
    check(digest(original) == SOURCE_PINS[version], f"Wrong SHA-256 for CharEncoding.java {version}")
    if version == "3.5":
        old, new = b'"UTF-8"', b'"UTF8"'
    else:
        old = b"StandardCharsets.UTF_8.name()"
        new = old + b'.replace("-", "")'
    prefix = b"public static final String UTF_8 = "
    check(original.count(prefix + old + b";") == 1, f"Unexpected edit site in {version}")
    changed = original.replace(prefix + old, prefix + new)
    return (original, changed), dict(url=url, origin=origin, sha256=checksum,
                                     source_sha256=digest(original))


def run(cwd, *args, expected=0):
    result = subprocess.run(args, cwd=cwd, capture_output=True, timeout=30)
    check(result.returncode == expected, f"{args[0]} exited {result.returncode}, expected {expected}")
    return result.stdout.decode("utf-8").splitlines()


def tool_version(tool, minimum):
    lines = run(ROOT, tool, "--version")
    check(lines, f"Cannot identify {tool} version")
    line = lines[0]
    match = re.search(r"\bv?(\d+)", line)
    check(match and int(match[1]) >= minimum, f"Use {tool} {minimum}+")
    return line


def observe(folder, sources, context, mask, *, warm=False, rebuild=False):
    files = {"CharEncoding.java": sources[mask & 1],
             "Header.java": PROBE + (b"\n// Recheck consumer edit\n" if mask & 2 else b"")}
    if not warm:
        (folder / "classes").mkdir(parents=True)
    for name, data in files.items():
        path = folder / name
        if not warm or path.read_bytes() != data:
            path.write_bytes(data)

    # Only explicit sources are compiled. The classpath contains no Java source.
    targets = []
    if not warm or mask & 1:
        targets.append("CharEncoding.java")
    if not warm or mask & 2 or (rebuild and mask & 1):
        targets.append("Header.java")
    if targets:
        run(folder, "javac", *FLAGS, *targets)
    lines = run(folder, "java", "-cp", "classes", "Header")
    check(len(lines) == 1 and lines[0].count("\t") == 1, "Unexpected Header output")
    loaded, header = lines[0].split("\t")
    check(loaded == ("UTF8" if mask & 1 else "UTF-8"), "Wrong provider at runtime")
    if not warm:
        check(header == "charset=" + loaded, "Unexpected baseline or clean consumer")
    for name, data in files.items():
        check((folder / name).read_bytes() == data, f"{name} changed during measurement")
    snapshot = identity({name: digest(data) for name, data in files.items()})
    return dict(input=snapshot, context=context, exit_code=0,
                states=[header], values=[len(header)])


def collect(folder, sources, context, rebuild):
    cases = []
    for mask in range(4):
        warm = folder / f"warm-{mask}"
        cases.append(dict(
            mask=mask,
            base=observe(warm, sources, context, 0),
            incremental=observe(warm, sources, context, mask, warm=True, rebuild=rebuild),
            clean_a=observe(folder / f"clean-a-{mask}", sources, context, mask),
            clean_b=observe(folder / f"clean-b-{mask}", sources, context, mask),
        ))
    return dict(schema="recheck/v2", edits=["alias", "consumer_comment"],
                fields=["header_chars"], samples=1, abs_tol=[0], cases=cases)


def cli(code, *args):
    return json.loads("\n".join(run(ROOT, "node", "cli.mjs", *args, expected=code)))


def verify(suite, review, stale):
    for case in suite["cases"]:
        mask = case["mask"]
        clean = "charset=UTF8" if mask & 1 else "charset=UTF-8"
        warm = "charset=UTF-8" if stale and mask == 1 else clean
        check(case["incremental"]["states"] == [warm] and case["clean_a"]["states"] == [clean]
              and case["clean_a"] == case["clean_b"], f"Unexpected JVM output at mask {mask}")
    check(review["table"] == ("=S==" if stale else "====")
          and review["status"] == ("mismatch" if stale else "match")
          and review["missing"] == review["inconclusive"] == 0, "Unexpected CLI review")
    if stale:
        check(review["witness"] == 1 and review["masking"] == 3
              and review["minimum_proven"] and review["masking_proven"],
              "Expected an A failure masked by AB")


def save(path, payload):
    data = (json.dumps(payload, indent=2, sort_keys=True) + "\n").encode()
    with path.open("xb") as output:
        output.write(data)
    return digest(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jars", type=Path, help="directory with both sources JARs, no network")
    parser.add_argument("--out", type=Path, help="new directory for JSON evidence only")
    args = parser.parse_args()
    check(sys.version_info >= (3, 10) and sys.flags.isolated, "Use Python 3.10+ with -I")
    check(args.out is None or not args.out.exists(), "--out must be a new directory")
    check((ROOT / "_build/js/debug/build/recheck.js").is_file(),
          "First run moon build --target js in the repository root")
    env = dict(platform=sys.platform, machine=platform.machine(), compile_flags=FLAGS,
               java=tool_version("java", 17), javac=tool_version("javac", 17),
               probe_sha256=digest(PROBE))
    report = dict(environment=env, node=tool_version("node", 20), releases={}, runs={})
    sources = {}
    for version in PINS:
        sources[version], report["releases"][version] = release(version, args.jars)
        print("Verified Apache Commons Lang", version, report["releases"][version]["origin"], flush=True)

    scratch = Path(tempfile.mkdtemp(prefix="rc-lang-")).resolve()
    out = args.out.resolve() if args.out else scratch / "evidence"
    out.mkdir(parents=True)
    for name, version, rebuild in [("java35", "3.5", False), ("java35-rebuild", "3.5", True),
                                   ("java317", "3.17.0", False)]:
        # Keep the consumer rebuild policy separate from the invariant context.
        context = identity(dict(environment=env, archive=PINS[version]))
        suite = collect(scratch / name, sources[version], context, rebuild)
        path = out / f"{name}.json"
        sha = save(path, suite)
        stale = name == "java35"
        review = cli(1 if stale else 0, path)
        verify(suite, review, stale)
        report["runs"][name] = dict(version=version, rebuild_consumer=rebuild,
                                    context=context, sha256=sha, review=review)
        row = suite["cases"][1]
        print(name, review["table"], "A incremental", row["incremental"]["states"][0],
              "clean", row["clean_a"]["states"][0], flush=True)

    for key, before, after, code, status, recovered, regressed in [
        ("comparison", "java35", "java35-rebuild", 0, "recovered", [1], []),
        ("reverse", "java35-rebuild", "java35", 1, "regression", [], [1]),
        ("cross_version", "java35", "java317", 2, "inconclusive", [], []),
    ]:
        result = cli(code, "compare", out / f"{before}.json", out / f"{after}.json")
        check(result["status"] == status and result["recovered"] == recovered
              and result["regressed"] == regressed and result["remaining"] == []
              and result["compared"] == (0 if code == 2 else 4)
              and result["reason"] == ("context" if code == 2 else ""), f"Unexpected {key}")
        report[key] = result
    save(out / "report.json", report)
    print("PASS Commons Lang 3.5 and 3.17.0, 48 fresh observations, "
          "rebuild recovered A, cross-version inconclusive")


if __name__ == "__main__":
    try:
        main()
    except FileNotFoundError:
        sys.exit("Missing input or tool. Check JDK 17+, Node.js 20+ and local sources JARs.")
    except subprocess.TimeoutExpired:
        sys.exit("Timed out running a compiler, JVM or CLI process.")
    except (json.JSONDecodeError, KeyError, TypeError):
        sys.exit("Unexpected Recheck CLI response. Check the local JS build.")
    except OSError as error:
        sys.exit(f"{type(error).__name__} accessing sources or writing evidence. "
                 "Check permissions or use --jars for an offline run.")
    except RuntimeError as error:
        sys.exit(str(error))
