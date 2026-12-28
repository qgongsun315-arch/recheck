# Reproduction guide · 第三方复测

A reviewer can reproduce this project without access to the author's machine, credentials or collected datasets. Start with a clean checkout. Do not copy an existing `_build` directory.

```sh
git clone https://github.com/qgongsun315-arch/recheck.git
cd recheck
git rev-parse HEAD
python -I reproduce.py
```

Use `python3` instead of `python` on systems that require it. For a fixed review, check out the full commit named in the review request first. Prerequisites are [MoonBit](https://www.moonbitlang.com/download/), Node.js 20+ and CPython 3.10+. The commands do not require npm, pip, a token or a GitHub login.

## What to check

1. Read the code at the revision you are reviewing. The default run needs no upstream downloads after the tools and source are present.
2. Check the final JSON. `example` should be `=S==`, `control` should be `====` and `recovery` should be `[1]`. A project that only tests AB would miss the failure. A blank context must give `inconclusive`.
3. For the upstream workflows add JDK 17+ and run the command below. Use a new output directory each time. The Python input comes from PyPI. [Commons Lang](integration/commons_lang/README.md) uses Apache's tagged source files with a Maven Central fallback. Every input is checked against a fixed digest.
4. For a CI-only trial, fork the repository, allow Actions on your own fork and use **Actions → Verify Recheck → Run workflow**. A fork run is useful automation evidence. Please indicate whether you actually ran the local commands yourself.

```sh
python -I reproduce.py --projects --out runs/first
```

For the original four extended integrations introduced in 0.5.0, replace `--projects` with `--all`. This adds the pinned doit wheel and the two-package MoonBit application. The expanded receipt uses `recheck-trial/v2`. It includes the first suggested probe and both direct file verdicts. The quick and original project commands retain the v1 format. Always report the actual revision. An older invitation using a fixed commit should be reproduced at that commit.

The raw inputs and comparisons are in `runs/first/packaging/` and `runs/first/commons_lang/`. The compact summary is `runs/first/receipt.json`. Each case uses four observations, including two fresh references. The runner also repeats the original 32-observation local control. Individually generated compiler outputs stay in fresh system temporary directories. The tool never publishes anything.

To run offline with previously obtained packages, supply all requested inputs:

```sh
python -I reproduce.py --projects --wheel /path/to/packaging-26.3-py3-none-any.whl --jars /path/to/jars --out runs/offline
```

For the extended offline run, also supply the [doit wheel](integration/doit/).

```sh
python -I reproduce.py --all --wheel /path/to/packaging-26.3-py3-none-any.whl --jars /path/to/jars --doit-wheel /path/to/doit-0.37.0-py3-none-any.whl --out runs/offline-all
```

Use an output path outside the checkout or inside the ignored `runs/` directory. Keep the checkout unchanged until the receipt is produced. A dirty checkout is marked `+changes`. The report intentionally omits user names and local paths.

See [Python source and checks](integration/packaging/README.md) and [Java source and checks](integration/commons_lang/README.md) for the release URLs, required filenames, expected observations and limitations.

## Optional TypeScript experiment and standalone CLI

The separate [compiler experiment](integration/typescript/) provides a fresh comparison, a 16-configuration table and eight formatting controls. It does not modify the original receipt format. Run `moon build --target js` first. The command downloads one pinned TypeScript distribution unless you pass a local `--tarball` file.

```sh
python -I integration/typescript/replay.py --out runs/ts --factorial --styles
python -I build-cli.py --out runs/release
```

To rebuild the standalone ZIP, set `MOON_HOME` to the toolchain root containing the standard library's LICENSE and NOTICE. The packer uses the JS release target, performs no registry uploads and runs the CLI in a fresh directory. Users of the [0.7.0 bundle](https://github.com/qgongsun315-arch/recheck/releases/tag/v0.7.0) only need Node.js 20+. Compare its SHA-256 with the accompanying checksum before opening it.

For the new independent target check, run `node cli.mjs expect runs/full/moon/shared.json runs/full/moon/expected.json` after the full experiment. It should exit 1 and report two shared errors. Replace `shared.json` with `declared.json` to get exit 0. The v2 receipt stays compatible. The additional 16 runs and target digest are recorded in `runs/full/moon/report.json`.

## Test the release without relying on the registry

Run `python -I verify-consumer.py` in a clean Git checkout with a native MoonBit distribution. This builds the archive, checks the manifest and imports the package from a second workspace member. `--from-source` exercises the tracked files on platforms without the native registry client. Neither method publishes anything.

## Return only what you choose

Reply on the [project's issue tracker](https://github.com/qgongsun315-arch/recheck/issues) with your OS, source revision, quick/full mode and whether it matched. On success you may paste the final JSON line. On failure, share the step, exit code and a short redacted error. Omit local paths, private project data, names, emails, tokens and full logs. A receipt is a self-report, not proof of human identity or independent review.

## 中文速查

在干净目录检出指定提交。先运行最上面的快速命令，核对第一个表只有 A 单改失败，修正后全部通过。若已安装 JDK 17 或更高版本，可使用 `python -I reproduce.py --all --out runs/full` 对照真实项目的受控实验。只想复现单价例子时，先执行 `moon build --target js`，再执行 `python -I integration/moon/replay.py --out runs/demo`，无需额外的网络下载。默认不上传回执，分享前先检查内容。

欢迎在本仓库的复测邀请下说明你是亲自运行、在自己的 fork 上运行，还是只查看了示例。可以只说系统、版本和哪一步与预期不符。不需要上传原始工程。仓库自有 CI、其他机器的自动化结果、真人使用反馈分开记录。
