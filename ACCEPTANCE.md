# Acceptance checks · source checkout

从干净检出开始，在根目录执行 `node verify.mjs`。测试包含应当失败的输入，只有判定结果和退出码都符合预期，整体验证才会通过。

| Check | Command after checkout | Expected evidence |
|---|---|---|
| Package API | `moon run cmd/example` | A fails alone, AB passes and the corrected policy recovers A |
| Portable library | `moon test --target wasm-gc`, repeat with js, wasm, native | Same suite on all four backends |
| Build CLI library | `moon build --target js` | Rebuild from the local MoonBit source |
| Exact masking | `node crosscheck.mjs` | 16,384 tables and 57,344 superset queries |
| Whole frontier | `node verify-frontier.mjs` | Brute force small tables plus a 65,536-mask stress case |
| Partial evidence | `node verify-proof.mjs` | Fill each unknown slot in turn and compare possible improvements with the computed gaps |
| Archived evidence | `node verify-examples.mjs` | 7 matrices, 112 recorded observations, plus intervention and duplicate checks |
| Command contract | `node verify-cli.mjs` | CLI exit codes for success, detected failure and inconclusive evidence |
| Independent requirements | `node verify-expected.mjs` | Compare 7,203 small integer cases to a separate direct calculation, then check bad inputs, CLI diagnostics and attribution |
| Fresh experiment | `python3 -I integration/cache.py` | 32 new observations under a temporary directory, one isolated stale mask and a checked-hash control |
| Cross-platform CI | Check with warnings denied, build, test debug and release, then run the CLI and oracle checks | Windows and Linux run all four backends. Intel macOS uses JS and Wasm GC. Each job fetches the pinned toolchain and builds Recheck from source. |
| Adaptive plan | `node verify-next.mjs` | 16,384 partial tables, each checked at three limits and across a combined 279,936 completions |
| File comparison | `node verify-artifacts.mjs` | Independent output bytes, aliases, disagreement, empty artifacts and late changes |
| Neighbor effects and factor interactions | `node verify-effects.mjs` | Enumerate 65,536 partial and complete profiles, 512 randomized observation suites and the 16-factor limit |
| Minimum reproduction conditions | `node verify-conditions.mjs` | Explicitly enumerate completions at 17,496 observed failures and check every returned blocker |
| Compiler case | `python -I integration/typescript/replay.py --out runs/ts --factorial --styles` | Real runtime exports plus the emitted files list, with 16 settings and eight formatting controls |
| Standalone distribution | `python -I build-cli.py --out runs/release` | Build, extract and run the ZIP in a separate directory, including source parity and a single-file demonstration |
| Large evidence | `node verify-streams.mjs --large` | Seven bundled matrices, 49 paired checks, two generated 65,536-row streams and a single recovered mask |
| Package import | `python -I verify-consumer.py` | Compare a new Mooncakes archive with tracked files, then use its public API from another module |
| Point coverage | `python -I verify-coverage.py` | Collect fresh Wasm GC instrumentation logs and run the example separately |
| Extended integration | `python -I reproduce.py --all --out runs/full` | 48 observations of the [generator](integration/moon/) and 32 for [doit](integration/doit/) in addition to the original checks |
| Upstream cases | `python3 -I reproduce.py --projects` | 32 observations on packaging and 48 on Commons Lang. A changed build policy recovers A on identical inputs. Comparison across library versions is refused. |

The exhaustive checks use overlapping tables and should not be counted as distinct build runs. The live cache experiment keeps generated files in a new temporary folder. On Windows use `python` for the interpreter.

## How to read the numbers

The point report prints totals for the tests alone and for those tests plus the checked example process. It checks the file list against the library and command sources. It measures instrumented MoonBit locations on Wasm GC. It does not measure the host scripts, every possible path, speed, external usage or a competition score. The package and coverage scripts expect a clean source checkout. The consumer uses a separate module in a temporary local workspace. Installation from the public registry is a separate check.

## Download verification

With the pinned compiler, two generated power-of-ten arrays can spell the same number as `1e+012` on Windows and `1e+12` on Linux. The packer recognizes the full initializers and removes exponent padding only there. Other generated text and every user input retain their original spelling. The CLI is then exercised against the unbundled implementation. Archive digests remain the authority for byte identity.

The generated JS may differ across compiler builds even when the tested outputs agree. Each host builds its own archive from the same sources. A separate manual workflow verifies the **published** ZIP against one pinned SHA-256 before testing it on clean hosts without MoonBit. Run the same check locally with `python -I verify-download.py --sha256 DIGEST`, substituting the reviewed digest. To avoid downloading, append `--file PATH` for a local ZIP.

## macOS coverage

The default Intel job uses the [official Wasm compiler](https://www.moonbitlang.com/blog/moonbit-wasm-toolchain) at the same compiler revision as the native distributions. It builds `moon` and `moonrun` from the revision named by the verified release archive. This route includes the two live upstream experiments. It excludes native C and linear-memory Wasm because the portable distribution lacks the native runtime and `moon-wasm-opt`.

The Intel job also tests the public API from a new consumer module against the source file set. Windows and Linux build the actual Mooncakes archive and test the consumer against its extracted contents. Compare the printed SHA-256 manifests across the three jobs. They use sorted file names and file digests with LF line endings.

Choose **Actions → Verify Recheck → Run workflow → apple_silicon** for a full native macOS run when an ARM runner is available. A job canceled before acquiring a runner gives no test result. Report the runner architecture and target list alongside each result.

## Input contract

See [a complete dataset](examples/python-time.json). The wire schema remains `recheck/v2`. Each case has an integer mask and four observations named `base`, `incremental`, `clean_a`, `clean_b`.

- `edits` defines 1–16 independent toggles. The first toggle is bit 0. Mask 0 is mandatory. Use content-based input identities, with the same baseline across all masks. Reusing an input for two nonzero masks is inconclusive. If changes cancel, choose independent toggles or report unresolved coverage.
- `fields` are distinct column names, `samples` is the number of rows, and `abs_tol` is a finite nonnegative absolute tolerance per column. The standard JSON reader accepts files up to 8 MiB each. The [streaming commands](GUIDE.md) accept up to 256 MiB per input, with 8 MiB per line. Up to 512 fields and one million numeric values per observation are supported within those limits.
- Set `input` to the source snapshot ID and `context` to a stable environment ID. Include the platform, toolchain, probe and invariant configuration. Record the intervention separately. Do not encode the output in the input ID. Keys cannot be blank or padded.
- Include `exit_code`, an array of exact strings in `states`, and row-major numbers in `values`. Comparisons use IEEE binary64. Magnitudes above 9,007,199,254,740,991 are refused. Represent exact IDs and nanosecond timestamps as strings in `states`. For decimal amounts use safe integer units.
- Build failures, differing clean references, shape errors and invalid controls cannot yield a clean pass. Validate the unedited incremental output directly against its baseline because closeness is not transitive.

The source checker rejects keys padded with Unicode whitespace, control characters, a byte-order mark, U+200B or U+2060. Internal spaces retain their identity. Use integer literals for masks, counts and exit codes. The JSON decoder checks the original numeric spelling, even for equivalent decimal or exponent notation. A fractional token that rounds to an integer, a nonzero token that underflows to zero, or a nonfinite number invalidates the input. Exact decimal data still needs an application-level encoding such as scaled safe integers or strings. Typed callers provide already-converted values.

When floating-point subtraction lands exactly on a tolerance, the checker also examines the sign of the rounding residual. The displayed peak is rounded to binary64 and can equal the tolerance despite a strictly larger difference between the two represented inputs.

For dense 15- or 16-edit runs, choose ordered JSON Lines or the MoonBit row API. A compact summary is enough for probe selection. Partial evidence cannot certify a recovery.

## Interpreting results

The optional [independent check](GUIDE.md#expect) requires a full aligned specification. The `expect` command tests stated requirements and build agreement together. A plain `match` only reports agreement. In the [generator experiment](integration/moon/) the intentionally broken third policy passes the agreement check and violates the price specification on masks 1 and 3.

`=` agrees with both clean runs. `S` is a mismatch consistent with the old baseline. `D` is another difference. `?` means missing or unresolved. A mismatch is evidence, not a root-cause claim.

The global witness has the fewest edits among observed failures, breaking ties by mask ID. `minimum_proven` concerns its size. `masking_proven` concerns the size of the closest observed passing strict superset for that witness. A certified failure need not have a proven nearest passing superset. Frontier entries are minimal by inclusion. Their `certified` flag refers only to proper subsets. See [proof gaps](proof.mbt) and [the subset transform](frontier.mbt). The transform uses O(k·2^k) time and O(2^k) space, independent of observation collection costs.

`compare` requires compatible layouts, full coverage, the same input IDs and execution context, and agreement across clean references. It refuses to attribute an improvement to a policy change if the references move across tolerance boundaries. New failures take priority over recovered cases. The generator must still establish which policy actually changed.
