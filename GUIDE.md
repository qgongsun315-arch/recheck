# Recheck 0.6 · 实际接入

在源码根目录先执行 `moon build --target js`。命令行不执行证据中的脚本、路径或命令。除非另有说明，0 代表通过，1 代表观察到差异，2 代表输入无效或无法作出可靠判定。已知存在差异的非完整矩阵仍返回 1，此时必须同时看缺失数和结论范围。

## Did the extra edit actually restore the expected output?

Use `node cli.mjs effects examples/price-before.json`. The example intentionally exits 1. Hold every other edit fixed and toggle just one bit. There are k × 2^(k−1) neighboring pairs. The report counts the directions separately for each bit. Missing or invalid observations are unresolved. A rejected control suppresses all edit comparisons.

| Failure → pass | What the observations allow you to say |
| --- | --- |
| `stable-target` | The two clean pairs agree across both edits, and exchanging reference pairs preserves both verdicts. |
| `unchanged-output` | The targets are separated. The old output agrees with the new output and passes against the new references. It may have stayed stale. |
| `changed-target` | Both the target and the incremental output differ. Inspect the edit before attributing the pass. |
| `boundary` | The reference bands overlap only partly, or swapping evidence changes the verdict. The attribution remains ambiguous. |

“Agree” means matching states and numeric differences within the configured tolerances. These are associations, not proof of a causal mechanism. Each category shows one representative pair per edit by the smallest starting set and then mask ID. The counts include every eligible pair.

单改 A 时期待 200，增量仍是 100。加 B 后目标仍是 200，增量变为 200。加 C 后目标回到 100，增量也为 100。两种组合都显示通过，含义不同。对照前后完整矩阵才能判断修复是否成立。

## Compare configurations · 配置交互

`node cli.mjs profile "SS==SS====SS==SS"` examines a fixed probe across four binary settings. Index zero now means configuration zero, **not** the unedited control. Each configuration needs its own checked control. Collect the same probe with all settings except the chosen factors held fixed. Use `?` for an absent or inconclusive run. The command summarizes a supplied table and cannot authenticate its origin.

A square holds all but two settings fixed. If changing either one flips the verdict and changing both restores it, the square is a crossover. Both S and D count as failure. A missing corner excludes that square from the observed total. `first_corner` is the first mask with both bits zero in an observed crossover, or −1 if none was seen. This search costs O(k² × 2^k) time for up to 16 settings. No crossover does not rule out other interactions.

[TypeScript 的完整例子](integration/typescript/)中，16 项依次对应配置编号 0 至 15。位 1 和位 3 组成四个可比方格，每个方格里都出现了结果翻转。部分记录不足时，未判定的方格单独统计。这个分析只适用于每个因素有两个水平的实验。

## Smallest sufficient condition · 最小复现条件

```sh
node cli.mjs condition "SS==SS====SS==SS" 0
```

Start from an observed failure at configuration 0. The result fixes bits 1 and 3 at zero. Configurations 0, 1, 4 and 5 all fail. Releasing bit 1 admits a passing example at 2. Releasing bit 3 admits one at 8. These counterexamples establish that this set is irreducible. To establish **minimum cardinality** the solver also compares every other subset of settings.

The condition matches a configuration i when `(i & fixed_mask) == levels`. Among sufficient masks containing the chosen anchor, prefer fewer fixed bits, then the smaller mask ID. A free set is safe to report only if it contains no differences leading from the anchor to a pass or an unknown. Recheck indexes each such difference by its XOR mask, then propagates blockers over subsets. The cost is O(k × 2^k) time and O(2^k) space, including for tables with nonmonotone failures.

The upper bound `minimum_bits` counts the fixed bits in the best fully measured condition. The lower bound allows every unknown to fail. Equal bounds establish the minimum size, while `selection_proven` additionally requires the same mask under both assumptions. A missing blocker signals absent evidence. This describes **the measured grid**. It cannot identify a universal cause. The command exits 1 on an observed failing anchor, 2 for invalid or unobserved anchors.

Before the subset fold, Recheck checks mandatory settings. If a one-bit neighbor passes, every sufficient condition must fix that bit. The conservative bound must also fix a bit leading to an unobserved neighbor. When both sets of mandatory bits suffice, one linear scan certifies the answer without materializing the subset table. The general algorithm handles interactions that require wider changes.

For large tables or shells with argument-length limits, store the cells as one line of UTF-8 text and use the file option. A single final LF or CRLF is accepted. Blank lines and padded cells are invalid.

```sh
node cli.mjs profile --file settings.txt
node cli.mjs condition --file settings.txt 0
```

可以把这个命令理解为「从一次失败出发，最少固定几个设置，剩下的随便换仍然会失败？」。如果有缺测项，报告会把最乐观和已验证的结果分开。这里的「随便换」只限表中列出的水平与范围。

## Four files · 单次改动

```sh
node cli.mjs files base.txt incremental.txt clean-a.txt clean-b.txt
```

1. 保存改动前的稳定输出。修改源码，在已有构建目录运行同一测试并另存输出。
2. 将修改后的同一份源码放进两个空目录，各自从头构建，分别运行同一测试。
3. 只有四次命令都成功才比较。用四个独立普通文件保存完整输出，避免复用路径和硬链接。不要把摘要、日志路径或时间戳当成实际业务输出。

| Status | Exit | Meaning |
| --- | ---: | --- |
| `match` | 0 | The incremental result agrees with both clean outputs. If `baseline_equal` is also true, make sure the chosen output actually responds to the edit. |
| `stale-suspect` | 1 | The incremental output still matches the baseline while the two clean runs agree on something else. |
| `diverged` | 1 | Incremental output differs from the baseline and the agreed references. |
| `unstable` | 2 | The clean runs disagree. Resolve nondeterminism first. |
| `invalid-files` | 2 | Missing, unreadable, aliased or changing files, or no usable file identity. |

The CLI compares binary chunks of 64 KiB, with four buffers. It neither strips line endings nor interprets the contents. It checks file identity, size and timestamps before and after reading. These checks cannot guarantee a snapshot in the presence of concurrent writers. Compare immutable files. Copies of one build result do not provide independent references.

## Locate the drift · 定位连续采样的偏差

```sh
node cli.mjs locate examples/telemetry.json 1
```

This synthetic two-channel example exits 1. Mask 1 has four hip samples outside tolerance. Its longest run starts at index 1 and lasts two samples. The knee differs at index 3. The hip peak is at index 2. State tags have two differences, starting at tag index 1. The CLI gives zero-based indices and the maximum absolute delta for each affected column. It omits raw state tags, field labels and absolute sample values.

The `status` field describes the entire suite. `case_status` describes the selected mask. A disagreement between the two clean references switches the comparison to `clean-vs-clean`. Absent trials, failed preconditions and invalid controls cannot establish an incremental difference. The command returns 0 only for a passing suite, 1 for a mismatching suite with a valid selected trial, and 2 for unavailable comparisons.

这是合成的两路关节数据，没有真机测量。按行展开数值，字段 0 是髋关节，字段 1 是膝关节。多个最长区间并列时取最早一个。若两次全量构建自己就不一致，先排查参考结果。状态标签的索引与采样帧号相互独立。

## Plan and adapt · 多次改动

```sh
node cli.mjs plan 3 6
node cli.mjs examples/python-time.json
node cli.mjs explain examples/python-time.json
node cli.mjs next examples/python-time.json 2
node cli.mjs compare examples/python-time.json examples/python-hash.json
```

For three edits the first command emits `[0,7,1,2,4,3]`. The three commands reading the stale file each return 1. The final command returns 0 for recovery. See [the build walkthrough](integration/moon/README.md) for an example where the next batch is nonempty.

从左到右的第 i 格对应掩码 i，从 0 开始。A 是最低位。比如掩码 5 代表 A 和 C。等号表示通过，S 表示疑似旧值，D 表示其他差异，问号表示缺失或证据不稳定。`next` 会为每个推荐项给出编辑位、检查目的和缺失或重试原因。先修复执行环境或采集问题，再补测。使用同一输入生成规则，不能把不同版本的结果拼在一起。

### What exactly is proved?

Among failing masks choose the one with fewest edits, breaking ties by smaller mask ID. For that witness choose a passing strict superset with the same ordering. The older proof flags describe **sizes**. The new `selection_proven` concerns **both exact IDs**, including ties. A value of –1 means that the corresponding mask has not been observed.

For example, `=?S=` proves the minimum failure size is one. The exact selected mask can still change from 2 to 1. In `=S?=`, mask 1 is already first and its only strict superset passes. Testing mask 2 cannot change this pair. It could still reveal an additional failure.

With existing cells fixed, filling an unknown with failure can displace the witness only if it ranks earlier. With that witness fixed, filling an unknown with a pass can displace the selected passing mask only if it is an earlier strict superset. Every such cell admits a completion that changes the relevant selection. If neither set contains a cell, no completion can change the selected pair. This reasoning assumes independent possible completions. It does not assert a cause or prove an unmeasured build clean.

The planner lists witness blockers first. Within a group it uses edit count, then mask ID. The search is linear in table length. The limit is 1–65,536, default 4. **Rerun after each batch.** If the witness changes, the relevant passing supersets can change too. Empty `next` means no further probe is required for this pair. A full recovery still requires complete evidence.

## Large runs · 逐行输入

The regular JSON reader accepts up to 8 MiB per file. For larger matrices use UTF-8 JSON Lines with a maximum of 8 MiB per line and 256 MiB per input file.

- Line 1 is a complete `recheck/v2` suite with exactly one case, mask 0.
- Each following line is a single trial object with a strictly increasing positive mask. Do not insert blank lines. End with a newline if desired. Missing masks remain unresolved.
- Use the same order on both sides of a comparison. A missing, malformed, repeated or extra line cannot produce a successful recovery.

For the included small integer examples, the following Python script shows how to produce the format. Real collectors can emit lines as observations arrive. Avoid reserializing unvalidated numbers through a lossy parser.

```python
import json
from pathlib import Path

for name in ("python-time", "python-hash"):
    suite = json.loads(Path("examples", name + ".json").read_text(encoding="utf-8"))
    zero, *trials = suite["cases"]
    with Path(name + ".jsonl").open("x", encoding="utf-8") as out:
        print(json.dumps(dict(suite, cases=[zero])), file=out)
        for trial in trials:
            print(json.dumps(trial), file=out)
```

```sh
node cli.mjs stream python-time.jsonl 2
node cli.mjs compare-stream python-time.jsonl python-hash.jsonl
```

The first command intentionally exits 1, the second exits 0. The stream summary retains the outcome table, unresolved counts and the current plan. Per-field findings remain available from the regular JSON reader. Memory includes the current line, the control, one flag per mask and the distinct input IDs. Use short content identities. The format supports at most 16 edits or 65,536 masks. The large test generates observations and does not run that many compilers.

### MoonBit API

Use `@rc.begin_rows(header)`, then `@rc.append_row(reader, line)` for each trial. Call `@rc.summarize_rows(reader, limit)` to obtain an optional summary. For two runs use `@rc.begin_pair(a, b)`, `@rc.append_pair(pair, x, y)` and `@rc.summarize_pair(pair)`. A rejected record permanently invalidates that reader. Check every append, read both sources through end of file, and reject I/O errors. A caller that stops reading early cannot validate trailing content.

## Review a repair

A paired comparison returns `recovered` only when the same inputs and stable references support a recovery with no newly failing or remaining failing masks. It returns `unchanged` for two complete passing tables, `regression` for any new failure, `unresolved` when failures remain and `inconclusive` for incomparable evidence. See [the data contract](ACCEPTANCE.md) before collecting your own results.
