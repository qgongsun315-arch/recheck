# Recheck examples

The [three-edit price case](price-before.json) and its [corrected run](price-after.json) are synthetic examples for the effects command. The [shared-error case](price-shared.json) keeps every price at 100. The [independent price schedule](price-expected.json) calls for 200 at masks 1 and 3. Compare them with the [expect command](../GUIDE.md#expect). The [telemetry example](telemetry.json) also uses synthetic values.

## Seven archived four-mask observations

The seven archived four-mask datasets are listed below. A separate [synthetic two-mask telemetry sample](telemetry.json) demonstrates [per-channel localization](../GUIDE.md). It contains no hardware observations and is excluded from the archived observation count.

Each file in this table records a sanitized local run with four rows (no edit, A, B, AB). Every row has its own baseline, incremental run and two clean runs. The 112 observations cover controlled edits. They establish neither upstream defects nor physical robot trials.

| Files | A / B | Expected behavior |
|---|---|---|
| python-time, python-hash | In a copy of [packaging 26.3](https://github.com/pypa/packaging/blob/26.3/src/packaging/utils.py), replace the dot separator output with an underscore / append a comment, keeping the timestamp fixed | Timestamp plus size accepts the old equal-length input. Checked-hash mode observes the change. |
| java35, java35-rebuild | Replace UTF-8 with UTF8 in the public constant of [CharEncoding 3.5](https://github.com/apache/commons-lang/blob/LANG_3_5/src/main/java/org/apache/commons/lang3/CharEncoding.java) / append a comment in the caller | An inlined header is stale until the dependent is rebuilt. Only the spelling of an alias changes. |
| java317 | A comparable alias change with runtime lookup in [CharEncoding 3.17.0](https://github.com/apache/commons-lang/blob/rel/commons-lang-3.17.0/src/main/java/org/apache/commons/lang3/CharEncoding.java) / edit the caller | All four pass. A cross-version comparison to 3.5 must remain inconclusive. |
| moon-js, moon-wasm-gc | In the 0.3.0 library change the tie-break among equally small witnesses / append a comment in the dependent package | The consumer observes a mask change from 1 to 2 on both backends. |

The source and context IDs are opaque labels from collection. They are compared for equality, not authenticated. The separate [synthetic kit](https://github.com/qgongsun315-arch/recheck-repro/tree/6287bfcfbccd5ba7c2c786118a8c71de54cdea85) lets a reviewer regenerate analogous Python and Java cases without these stored results. That kit uses the earlier 0.3 engine.
