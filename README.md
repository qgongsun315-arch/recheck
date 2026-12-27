# Recheck

[![Verify Recheck](https://github.com/qgongsun315-arch/recheck/actions/workflows/verify.yml/badge.svg)](https://github.com/qgongsun315-arch/recheck/actions/workflows/verify.yml)

A MoonBit library and CLI for checking incremental builds against two clean references. It finds edits that leave stale output behind and extra edits that make the failure disappear.

一次提交里两处改动一起测能过，单独改一处却仍在用旧值。Recheck 比较真实输出，列出最小失败组合、能掩盖该问题的额外改动，以及哪些结论还缺证据。

[中文交互演示](https://qgongsun315-arch.github.io/recheck/?lang=zh) · [Interactive lab](https://qgongsun315-arch.github.io/recheck/?lang=en) · [Mooncakes 0.4.0](https://mooncakes.io/docs/qgongsun315-arch/recheck@0.4.0)

In the browser, select A and then AB. Switch on “Test baseline and full edit only” to see why a passing combined build leaves the result inconclusive. Uploaded JSON is processed locally in the browser.

## Reproduce from a clean checkout · 一键复测

Use MoonBit, Node.js 20+ and CPython 3.10+ from the root of a fresh clone. On Unix use `python3` if needed.

```sh
python -I reproduce.py
```

The offline check rebuilds the JS target, tests a negative control and makes 32 fresh CPython observations. To run two upstream projects as well, install JDK 17+ and run:

```sh
python -I reproduce.py --projects --out runs/first
```

| Project | What changes | What Recheck should find |
|---|---|---|
| [PyPA packaging 26.3](integration/packaging/) | Change the separator in a real name-normalization function under a fixed timestamp. | A alone reads the old value. A second edit changes the source size and masks the problem. Checked-hash validation recovers A. |
| [Apache Commons Lang 3.5 and 3.17.0](integration/commons_lang/) | Change a charset alias and selectively recompile a Java consumer. | Rebuilding the consumer recovers the stale 3.5 output. The 3.17.0 control passes. Cross-version comparisons remain inconclusive. |

Both experiments modify only temporary copies of digest-pinned releases. These are controlled build scenarios, not reports of upstream defects. The scripts never install the upstream projects into your environment. [Reproduction steps, offline mode and anonymous feedback](REPRODUCE.md).

快速复测不需要下载外部项目。完整模式会取固定版本的上游文件，校验后在临时目录重建。默认不会上传任何结果。观察到“双改通过”仍要检查单改，否则会漏掉被掩盖的失败。

## Install from Mooncakes

The published 0.4.0 library remains available. The repository includes later validation fixes, CI and replay tools. Use the source checkout for this review.

From an existing MoonBit module, run

```sh
moon add qgongsun315-arch/recheck@0.4.0
```

Add the import to the consuming package’s `moon.pkg` (merge it with the existing import block if needed).

```moonbit
import {
  "qgongsun315-arch/recheck" @rc,
}
```

Save this as `check_pair.mbt` in the consuming package and run `moon test` there.

```moonbit
pub fn check_pair(table : String) -> (Int32, Int32) {
  let witness = @rc.min_witness(table)
  (witness, @rc.masking_case(table, witness))
}

test "a passing pair can hide a failure" {
  let (witness, passing) = check_pair("=S==")
  assert_eq(witness, 1)
  assert_eq(passing, 3)
}
```

For the current review see [reproduction and feedback](REPRODUCE.md). The [earlier trial thread](https://github.com/qgongsun315-arch/recheck-repro/issues/1) documents the separate prototype.

## Quick start

Run from the repository root with [MoonBit](https://www.moonbitlang.com/download/) installed. CI pins moonc 1.0.0-rc3+59b6157b9.

```sh
moon run cmd/example
moon test
```

The [example consumer](cmd/example/main.mbt) shows the same API another MoonBit package imports.

```text
partial: =S==, witness=1, masking=3
control: ====
comparison: recovered
```

Table order is no edits, A, B, AB. A changes a constant, B touches the client. Seeing AB pass by itself misses the stale A build. A passing strict superset shows masking, not a permanent fix.

## Reproduce and inspect

Use Node.js 20+ for the CLI. The full suite also uses stock CPython 3.10+ and native compiler support. No npm or pip packages are needed.

```sh
node verify.mjs
node cli.mjs plan 3 6
node cli.mjs compare examples/python-time.json examples/python-hash.json
```

The following command **intentionally exits 1** for the stale Java sample.

```sh
node cli.mjs explain examples/java35.json
```

For a structured report, omit `explain`. A read-only CLI invocation never runs commands from the input. A zero exit indicates a complete pass or successful comparison. Exit 1 means a mismatch, regression or unresolved failure. Exit 2 means invalid, incomplete or incomparable evidence. A verified failure on an incomplete matrix still exits 1. Check coverage and proof flags before interpreting it.

- [Acceptance checks and data contract](ACCEPTANCE.md)
- [Seven sanitized cross-language datasets](examples/README.md)
- [Independent reproduction kit](https://github.com/qgongsun315-arch/recheck-repro) for the earlier 0.3 checker. Its CI is separate from this source build.

## Limits and provenance

Input IDs come from the collector. Recheck compares the IDs and supplied observations and cannot authenticate the collection process. Two matching references cannot rule out a common error. Only the observed dimensions are checked. No result here certifies hardware or runtime safety.

The first three commits explicitly import the source subsets of three earlier local snapshots (0.0.1, 0.2.0 and 0.3.0). Their dates are import dates. The subsequent changes include new regression tests and checks for 0.4.0. Development, testing and documentation were assisted by OpenAI Codex. Automated runs are not independent human reviews.

The project is licensed under [Apache-2.0](LICENSE). Third-party names refer to the upstream tools or inputs used for testing. The repository contains sanitized observations and original test fixtures, not those upstream source trees.
