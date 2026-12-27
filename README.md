# Recheck

[![Verify Recheck](https://github.com/qgongsun315-arch/recheck/actions/workflows/verify.yml/badge.svg)](https://github.com/qgongsun315-arch/recheck/actions/workflows/verify.yml)

**Why does a second edit make the first bug disappear?** Recheck compares incremental builds with two separate clean builds. It finds a small failing edit set, identifies a passing superset that hides it, and tells you what to test next.

把单价从 100 改成 200，增量构建却还显示 100。加一行注释后，它又对了。Recheck 用 MoonBit 比较每次构建的输出，标出哪组改动出错、哪组让错误消失，以及哪些结果仍缺证据。

[浏览器快检](https://qgongsun315-arch.github.io/recheck/try/) · [Interactive matrix](https://qgongsun315-arch.github.io/recheck/?lang=en) · [Mooncakes](https://mooncakes.io/docs/qgongsun315-arch/recheck) · [验收与报告](ACCEPTANCE.md)

## Try it in under a minute

Download the [standalone ZIP and checksum](https://github.com/qgongsun315-arch/recheck/releases/tag/v0.6.0), extract it and run the commands below. Only Node.js 20+ is needed. The ZIP contains the MoonBit engine compiled to JavaScript. [Standalone guide](CLI.md)

```sh
node recheck.mjs demo
node recheck.mjs effects examples/price-before.json
node recheck.mjs compare examples/price-before.json examples/price-after.json
```

The first command runs a synthetic example. The second intentionally exits 1. In one passing combination the output updates to 200. In another the price cap changes the expected result back to 100 while the old output stays in place. The last command checks the actual intervention across all eight cases.

快速试用只需 Node。解压后运行第一条命令即可。第二条命令会区分「预期不变，输出更新」和「输出未变，预期改了」。第三条命令用完整证据检查修复。若还没有下载包，也可用源码执行下方步骤，将命令中的 `recheck.mjs` 换成 `cli.mjs`。

## A real compiler case

A class exists in the definition and the middle re-export, but is missing from the final JavaScript module. The TypeScript compiler exits 0. A comment in the final module can hide the discrepancy. We reproduced the behavior reported in [TypeScript #65962](https://github.com/microsoft/TypeScript/issues/65962) using our own fixture and compared 16 configurations.

**One setting at a time, both levels had the same failure rate.** Looking at pairs revealed an interaction between the middle source file's line endings and the compiler output option. Source formatting also matters. [Reproduce the experiment, read the controls and see the limits](integration/typescript/).

```sh
moon build --target js
python -I integration/typescript/replay.py --out runs/ts --factorial --styles
node integration/typescript/baseline.mjs runs/ts
```

**Git as an independent baseline.** Each of the 16 incremental compiles succeeded. For the outer runtime binding, `git diff --no-index` and Recheck identified the same eight mismatches. Recheck also identifies the settings they have in common and the observations that rule out simpler explanations. The baseline script requires Git.

The following query starts from a failing configuration. It finds the smallest set of settings that guarantees a discrepancy across the measured grid and returns a counterexample for dropping each setting.

```sh
node cli.mjs condition "SS==SS====SS==SS" 0
```

The result fixes bits 1 and 3 to LF. The other two bits can vary. Configuration 2 or 8 shows why neither selected bit can be dropped. This query intentionally exits 1. [Proof, missing observations and interpretation](GUIDE.md).

## Try a real build

Check out the source and use the repository root. Prerequisites are MoonBit, Node.js 20+ and CPython 3.10+. CI pins `moonc 1.0.0-rc3+59b6157b9`. On Unix use `python3` if needed. Choose a fresh output directory on each run.

```sh
moon build --target js
python -I integration/moon/replay.py --out runs/demo
node cli.mjs compare runs/demo/omitted.json runs/demo/declared.json
```

This runs a two-package MoonBit application **32 times**. The generator watches the caller. Initially it misses the price input. The corrected policy watches both. Nothing is downloaded by this example.

| Edits | Old rule | Clean runs | Corrected rule |
| --- | ---: | ---: | ---: |
| None | 100 | 100, 100 | 100 |
| A · change price | **100** | **200, 200** | 200 |
| B · edit caller comment | 100 | 100, 100 | 100 |
| A + B | 200 | 200, 200 | 200 |

The table changes from `=S==` to `====`. The recovery is at mask 1. A clean A+B result alone would miss the failure. The deliberately incomplete rule belongs to the sample generator. [How the experiment works](integration/moon/README.md).

### Decide what to run next

Start with the two endpoints. The following views come from the same run. The first command returns exit 2 for incomplete evidence. The second returns exit 1 for an observed mismatch. Run them separately in a shell configured to stop on errors.

```sh
node cli.mjs next runs/demo/endpoints.json 1
node cli.mjs next runs/demo/one-more.json 1
```

The first recommendation is `[1]`, A alone. Once A fails and AB passes, the selected pair is settled even though B is still unobserved. A recovery verdict still requires all rows. [Planner and streaming format](GUIDE.md).

### Check your own artifacts

Save four separate output files from successful builds. Keep the baseline stable. Use the same edited source, probe, input and toolchain for the last three outputs. Start both clean builds in fresh directories.

```sh
node cli.mjs files baseline.bin incremental.bin clean-a.bin clean-b.bin
```

This reads bytes locally and reports the outcome without file paths or contents. It does not run the files or authenticate your build process. Compare deterministic outputs, such as normalized generated headers. For floating-point channels and multiple edits use [structured evidence](ACCEPTANCE.md).

For multiple samples, `node cli.mjs locate examples/telemetry.json 1` reports the first deviation, longest consecutive run and peak sample in each affected channel. This synthetic fixture intentionally returns exit 1. [Read the result](GUIDE.md).

## Install the MoonBit library

Use a separate consumer module. The following example is compiled against the release file set in CI.

```sh
moon add qgongsun315-arch/recheck@0.6.0
```

Merge this import into the consumer's `moon.pkg`.

```moonbit
import {
  "qgongsun315-arch/recheck" @rc,
}
```

Save this as `check_pair.mbt` and run `moon test` in that package.

```moonbit
pub fn next_probe(table : String) -> Int32? {
  guard @rc.recommend(table, 1) is Some(plan) && !plan.next.is_empty() else { return None }
  Some(plan.next[0])
}

test "a passing pair can hide a failure" {
  assert_eq(next_probe("=??="), Some(1))
  let witness = @rc.min_witness("=S==")
  assert_eq(witness, 1)
  assert_eq(@rc.masking_case("=S==", witness), 3)
  assert_true(next_probe("=S?=") is None)
}
```

## Reproduction and integration

```sh
python -I reproduce.py
python -I reproduce.py --all --out runs/full
```

The first command uses local tools and repeats 32 CPython observations. The second also runs the four integrations below. TypeScript is an independent, opt-in command above. It needs JDK 17+ and network access or [pinned offline inputs](REPRODUCE.md). The original `--projects` option still runs just the two original upstream integrations plus the quick checks.

| Integration | Controlled change | Observations |
| --- | --- | ---: |
| [PyPA packaging 26.3](integration/packaging/) | Same timestamp and size compared with checked-hash invalidation | 32 |
| [Apache Commons Lang](integration/commons_lang/) | Inlined Java constant compared with a rebuilt consumer and a runtime lookup | 48 |
| [doit 0.37.0](integration/doit/) | Two declared dependencies with a preserved timestamp and a forced execution control | 32 |
| [MoonBit generator](integration/moon/) | Omitted price dependency compared with an explicit dependency | 32 |

These controlled examples exercise selected behavior. They do not establish defects or adoption by the upstream teams. The optional [browser page](https://qgongsun315-arch.github.io/recheck/try/) is pinned to the earlier 3d0db9d build. Use this checkout for the new input checks and CLI features.

## Review the evidence

- [CLI commands, exit codes and practical limits](GUIDE.md)
- [Test matrix, coverage and data contract](ACCEPTANCE.md)
- [Seven archived examples](examples/README.md)
- [Independent reproduction and voluntary reporting](REPRODUCE.md)
- [Earlier 0.3 synthetic kit](https://github.com/qgongsun315-arch/recheck-repro)

## Limits and provenance

Input IDs come from the collector. Recheck compares the IDs and supplied observations and cannot authenticate the collection process. Two matching references cannot rule out a common error. Only the observed dimensions are checked. No result here certifies hardware or runtime safety.

The first three commits explicitly import the source subsets of three earlier local snapshots (0.0.1, 0.2.0 and 0.3.0). Their dates are import dates. Later work includes artifact comparison, streaming, drift localization, effect classification and a standalone CLI. Development, testing and documentation were assisted by OpenAI Codex. Automated runs are not independent human reviews.

The project is licensed under [Apache-2.0](LICENSE). Third-party names refer to the upstream tools or inputs used for testing. The repository contains sanitized observations and original test fixtures, not those upstream source trees.
