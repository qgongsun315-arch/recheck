# When a comment restores a missing TypeScript export

[Microsoft TypeScript issue 65962](https://github.com/microsoft/TypeScript/issues/65962) describes a stale re-export when a type becomes a class. We adapted the idea to a new three-file example and examined a second question. **Why was the failure reproducible on one machine and absent on another?**

```sh
moon build --target js
python -I integration/typescript/replay.py --out runs/ts --factorial --styles
```

Run from the source root with Node 20+ and CPython 3.10+. On Unix use `python3` where appropriate. The script downloads the official [TypeScript 5.9.3 npm tarball](https://registry.npmjs.org/typescript/-/typescript-5.9.3.tgz), checks SHA-256 `10e108c9cf7d5f2879053dff18515fb405abf2ccef63eaaf017d9c571687a1d3` and extracts only the required library files into a fresh temporary directory. No npm lifecycle hooks are invoked. Use `--tarball /path/to/typescript-5.9.3.tgz` for offline runs. The compiler is distributed by Microsoft under [Apache-2.0](https://github.com/microsoft/TypeScript/blob/v5.9.3/LICENSE.txt). No compiler files are bundled here.

## 1 · Type-only export or usable class?

A small CommonJS project defines `Fare` in pricing.ts and re-exports it through through.ts and client.ts. The probe loads all three outputs in a fresh Node process. It reports a missing runtime binding as `absent` instead of trying to construct a missing value. Successful execution of the probe and successful compilation are checked separately.

- A replaces a type with a class whose instance has a price of 259 cents.
- B appends a comment to the outer client.
- The warm build reuses its build state. Each reference starts in a separate new directory. The comparison policy uses `tsc -b --force` in place of the incremental command. No timestamps are set by the collector.

| Edit | Warm client | Both clean clients | Forced client |
| --- | --- | --- | --- |
| No edit | absent | absent | absent |
| A | **absent** | cents=259 | cents=259 |
| B | absent | absent | absent |
| A+B | cents=259 | cents=259 | cents=259 |

All four incremental compiles exited 0 in our run. Under A, the inner two modules exported the class, yet the compiler's emitted files list did not include client.js. A+B changed the caller, and its emitted binding became usable. `effects` labels this transition `stable-target` because the two clean results agree across A and A+B. The final comparison recovered only A. A forced build is an experimental control, not a proposed compiler patch.

```sh
node cli.mjs effects runs/ts/incremental.json
node cli.mjs compare runs/ts/incremental.json runs/ts/forced.json
```

On the affected configuration the first command intentionally exits 1 and the second exits 0. On a platform without the discrepancy the script records the observed outcome. It verifies that Recheck agrees with the runtime readings rather than requiring stale output.

## 2 · Hold the edit fixed, cross the settings

For `--factorial`, the collector repeats A in 16 configurations. Bits 0, 1 and 2 select the line endings of the definition, middle and client source files. Bit 3 sets the compiler's `newLine` option. Each zero means LF and each one means CRLF. Every configuration has its own no-edit control, a fresh warm run and two independent clean references per mask. Only A's post-edit status enters the profile.

The local pilot used Node 22.23.4 and 24.24.0 on Windows x64 and WSL Linux x64. All four combinations returned `SS==SS====SS==SS`. We also saw the following pattern in the 16 configurations on each host.

| Middle module | Compiler LF | Compiler CRLF |
| --- | --- | --- |
| LF | 4 of 4 stale | 0 of 4 stale |
| CRLF | 0 of 4 stale | 4 of 4 stale |

Each individual setting shows 4 failures in 8 trials at **either** level. A comparison of marginal failure rates would miss the interaction. Holding the other two settings fixed, flipping either bit 1 or bit 3 reverses the result, and flipping both restores it. There are four such squares out of four for this pair and zero for each other pair.

```sh
node cli.mjs profile "SS==SS====SS==SS"
node cli.mjs condition "SS==SS====SS==SS" 0
```

The argument summarizes independently controlled configurations. Here the first cell can legitimately fail. Both commands exit 1. At anchor 0 the minimum sufficient mask is 10 (bits 1 and 3) with levels 0. All four configurations matching it fail. At anchor 10 the minimum mask is again 10 with levels 10. The conclusion only applies to this source style and these four settings.

## 3 · Check the limits of that explanation

With both settings fixed to LF, `--styles` checks eight middle-module source variations. It measures a separately emitted declaration in another directory, without feeding that artifact into the incremental build. On both local Node 22 hosts, two variations reproduced the discrepancy. In those two cases the middle source and emitted declaration were byte-identical. The six others, including an extra space or a removed semicolon, did not reproduce it.

This association narrows a reproduction condition. It does not establish the compiler's internal cause. The source layout, TypeScript version and module settings are part of the experiment. A different compiler version must be reported separately.

The main run has 32 compiler-and-runtime observations. The 16 configurations add 128, for 160 total. Style controls are separate, with eight declaration probes and 24 runtime probes. The JSON report records inputs by digest, runtime outcomes, emitted file names, a paired comparison and optional profiles. These are author-run or CI experiments, never independent user reviews.

## 中文复核要点

先看单改 A 的输出。编译成功时，前两层都能构造类，最外层却没有运行时导出。再看加注释的 A+B，外层文件被重新生成，错误随之消失。四种换行因素的单独失败率相同，成对分析才能看到中间层和编译输出之间的交互。调整源码格式后，换行设置相同也可能不再复现。不要把此处的条件推广到所有项目或版本。

## 4 · External baseline and independent checks

After the factorial run, with Git available on PATH, run

```sh
node integration/typescript/baseline.mjs runs/ts
```

The script independently compares the recorded outer export of each incremental build with both clean readings using `git diff --no-index`. It checks the two references against each other and compares the baseline output with the incremental one. These are the same measurements, with no re-compilation. It also enumerates the 16 possible subsets of fixed bits and checks every returned counterexample.

| Question in our local run | Observed result |
| --- | --- |
| Did the compiler signal failure? | 0 of 16 incremental probes |
| Did the runtime export differ from both references? | Git and Recheck agreed on the same 8 of 16 probes |
| Could either setting alone separate the failures? | Each level of every individual setting had 4 failures in 8 probes |
| What did the structured analysis add? | One crossover pair, two sufficient settings per failing anchor and a passing example for dropping either setting |

Git is a byte-equality baseline for this exact output alphabet. We make no speed or detection advantage claim over Git for a single file pair. Recheck relates the results across edits and settings. Only these controlled combinations are covered.
