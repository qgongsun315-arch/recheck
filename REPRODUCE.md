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
3. For the upstream workflows add JDK 17+ and run the command below. Use a new output directory each time. The two downloads come from PyPI and Maven Central and are checked against fixed digests.
4. For a CI-only trial, fork the repository, allow Actions on your own fork and use **Actions → Verify Recheck → Run workflow**. A fork run is useful automation evidence. Please indicate whether you actually ran the local commands yourself.

```sh
python -I reproduce.py --projects --out runs/first
```

The raw inputs and comparisons are in `runs/first/packaging/` and `runs/first/commons_lang/`. The compact summary is `runs/first/receipt.json`. Each case uses four observations, including two fresh references. The runner also repeats the original 32-observation local control. Individually generated compiler outputs stay in fresh system temporary directories. The tool never publishes anything.

To run offline with previously obtained packages, provide both inputs:

```sh
python -I reproduce.py --projects --wheel /path/to/packaging-26.3-py3-none-any.whl --jars /path/to/jars --out runs/offline
```

See [Python source and checks](integration/packaging/README.md) and [Java source and checks](integration/commons_lang/README.md) for the release URLs, required filenames, expected observations and limitations.

## Return only what you choose

Reply on the [project's issue tracker](https://github.com/qgongsun315-arch/recheck/issues) with your OS, source revision, quick/full mode and whether it matched. On success you may paste the final JSON line. On failure, share the step, exit code and a short redacted error. Omit local paths, private project data, names, emails, tokens and full logs. A receipt is a self-report, not proof of human identity or independent review.

## 中文速查

在干净目录检出指定提交。先运行最上面的快速命令，核对第一个表只有 A 单改失败，修正后全部通过。若能安装 JDK，可跑完整模式，对照真实项目的受控实验。默认不上传回执，分享前先检查内容。

欢迎在本仓库的复测邀请下说明你是亲自运行、在自己的 fork 上运行，还是只查看了示例。可以只说系统、版本和哪一步与预期不符。不需要上传原始工程。仓库自有 CI、其他机器的自动化结果、真人使用反馈分开记录。
