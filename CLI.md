# Recheck 0.7.0

**Node.js 20+** is the only runtime needed for this bundle. Extract it in a new directory and open a terminal there. No npm install, MoonBit SDK or account is needed. The CLI does not upload or execute your input files.

解压后在当前目录运行第一条命令。只需要 Node.js 20 或更高版本。例子里的价格原来是 100，改价之后应该是 200。重编调用方后，输出变为 200。加上限价规则后，预期改成了 100，程序仍然输出旧值也可以通过。

```sh
node recheck.mjs demo
node recheck.mjs effects examples/price-before.json
node recheck.mjs compare examples/price-before.json examples/price-after.json
node recheck.mjs locate examples/telemetry.json 1
node recheck.mjs profile "SS==SS====SS==SS"
node recheck.mjs condition "SS==SS====SS==SS" 0
```

Run these individually. The expected exit codes are 0, 1, 0, 1, 1, 1. A detected difference exits 1. An invalid or incomplete experiment with no established mismatch exits 2. The final command identifies bits 1 and 3 as a smallest sufficient set in this grid and gives a counterexample for dropping each one.

## When all three builds make the same mistake

```sh
node recheck.mjs examples/price-shared.json
node recheck.mjs expect examples/price-shared.json examples/price-expected.json
node recheck.mjs expect examples/price-after.json examples/price-expected.json
```

The ordinary comparison returns `match` (0). The independent specification exposes two shared misses at masks 1 and 3 (1). The corrected run returns `verified` (0). Run these separately. Use a requirement defined independently of the measured outputs. Missing or inconsistent evidence cannot verify a requirement.

上面三个命令分别核对构建是否一致、三次运行是否符合事先写好的价目表、修正后的价格是否符合要求。第一次即使一致，也可能一起算错。第二条返回 1 代表成功找到了两处错价。无需上传自己的数据。

## Bring your own files

Compare four distinct outputs from successful runs. Save the baseline, apply a change, then collect the incremental output and two independent clean builds of that same change. Use deterministic values with a stable input, probe and environment.

For long configuration tables, use `node recheck.mjs profile --file settings.txt` or `node recheck.mjs condition --file settings.txt 0`. Store the cells on one line to avoid operating-system argument limits.

```sh
node recheck.mjs files baseline.txt incremental.txt clean-a.txt clean-b.txt
```

The `files` command compares bytes without writing the file names or contents to its result. It cannot check the origin of those files. `effects` compares single-edit transitions in a structured experiment. `profile` compares a fixed probe across a grid of configurations. Its first character is a configuration result and may represent a failure.

- [Source, data contract and limits](https://github.com/qgongsun315-arch/recheck/tree/v0.7.0)
- [Walkthrough](https://github.com/qgongsun315-arch/recheck/blob/v0.7.0/GUIDE.md)
- [TypeScript reproduction](https://github.com/qgongsun315-arch/recheck/tree/v0.7.0/integration/typescript)

This bundle contains Recheck and compiled MoonBit core. Retain LICENSE, CORE-LICENSE and CORE-NOTICE when redistributing it. All the example data in this ZIP is synthetic. Development and testing were assisted by AI tools.
