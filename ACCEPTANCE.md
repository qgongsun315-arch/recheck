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
| Fresh experiment | `python3 -I integration/cache.py` | 32 new observations under a temporary directory, one isolated stale mask and a checked-hash control |
| Cross-platform CI | Check with warnings denied, build, test debug and release, then run the CLI and oracle checks | Windows and Linux run all four backends. Intel macOS uses JS and Wasm GC. Each job fetches the pinned toolchain and builds Recheck from source. |
| Upstream cases | `python3 -I reproduce.py --projects` | 32 observations on packaging and 48 on Commons Lang. A changed build policy recovers A on identical inputs. Comparison across library versions is refused. |

The three exhaustive checks use overlapping tables and should not be counted as distinct build runs. The live cache experiment keeps generated files in a new temporary folder. On Windows use `python` for the interpreter.

## macOS coverage

The default Intel job uses the [official Wasm compiler](https://www.moonbitlang.com/blog/moonbit-wasm-toolchain) at the same compiler revision as the native distributions. It builds `moon` and `moonrun` from the revision named by the verified release archive. This route includes the two live upstream experiments. It excludes native C and linear-memory Wasm because the portable distribution lacks the native runtime and `moon-wasm-opt`.

Choose **Actions → Verify Recheck → Run workflow → apple_silicon** for a full native macOS run when an ARM runner is available. A job canceled before acquiring a runner gives no test result. Report the runner architecture and target list alongside each result.

## Input contract

See [a complete dataset](examples/python-time.json). The wire schema remains `recheck/v2`. Each case has an integer mask and four observations named `base`, `incremental`, `clean_a`, `clean_b`.

- `edits` defines 1–16 independent toggles. The first toggle is bit 0. Mask 0 is mandatory. Use content-based input identities, with the same baseline across all masks. Reusing an input for two nonzero masks is inconclusive. If changes cancel, choose independent toggles or report unresolved coverage.
- `fields` are distinct column names, `samples` is the number of rows, and `abs_tol` is a finite nonnegative absolute tolerance per column. The CLI accepts files up to 8 MiB each. Up to 512 fields and one million numeric values per observation are supported within those limits.
- Set `input` to the source snapshot ID and `context` to a stable environment ID. Include the platform, toolchain, probe and invariant configuration. Record the intervention separately. Do not encode the output in the input ID. Keys cannot be blank or padded.
- Include `exit_code`, an array of exact strings in `states`, and row-major numbers in `values`. Comparisons use IEEE binary64. Magnitudes above 9,007,199,254,740,991 are refused. Represent exact IDs and nanosecond timestamps as strings in `states`. For decimal amounts use safe integer units.
- Build failures, differing clean references, shape errors and invalid controls cannot yield a clean pass. Validate the unedited incremental output directly against its baseline because closeness is not transitive.

The source checker rejects keys with leading or trailing Unicode whitespace, control characters, or a byte-order mark. It preserves internal spaces and does not silently normalize identities. Use canonical integer literals for masks, counts and exit codes. Number validation sees the parsed value, so fractional tokens rounded to integers or underflowed to zero by the JSON decoder cannot be reliably distinguished.

The 16-edit limit describes the algorithm. The CLI also applies an 8 MiB per-file limit. A complete 15- or 16-edit wire matrix exceeds that cap even with short identifiers. Use the MoonBit API for large complete matrices, or explicitly report partial coverage. Partial evidence cannot certify a recovery.

## Interpreting results

`=` agrees with both clean runs. `S` is a mismatch consistent with the old baseline. `D` is another difference. `?` means missing or unresolved. A mismatch is evidence, not a root-cause claim.

The global witness has the fewest edits among observed failures, breaking ties by mask ID. `minimum_proven` concerns its size. `masking_proven` concerns the size of the closest observed passing strict superset for that witness. A certified failure need not have a proven nearest passing superset. Frontier entries are minimal by inclusion. Their `certified` flag refers only to proper subsets. See [proof gaps](proof.mbt) and [the subset transform](frontier.mbt). The transform uses O(k·2^k) time and O(2^k) space, independent of observation collection costs.

`compare` requires compatible layouts, full coverage, the same input IDs and execution context, and agreement across clean references. It refuses to attribute an improvement to a policy change if the references move across tolerance boundaries. New failures take priority over recovered cases. The generator must still establish which policy actually changed.
