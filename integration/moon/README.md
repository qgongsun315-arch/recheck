# Which dependency did the generator miss?

The example creates a two-package MoonBit application in new temporary directories. A short wrapper generates a price function from `price.txt`. Policy 1 watches only the caller. Policy 2 also watches the price file. The wrapper deliberately omits that input in the first run. The observed difference comes from the wrapper's policy.

在仓库根目录运行下面的命令。需要 MoonBit、Node.js 20+ 和 CPython 3.10+。整个例子不需要额外下载。输出目录必须是新的。Windows 可用 `python`。

```sh
moon build --target js
python3 -I integration/moon/replay.py --out runs/moon
```

Each row begins with a separate baseline build. It then runs the selected edit in that same directory and in two new directories. Every observation executes `moon run app --target js` and records the displayed price. The suite uses the desired source and price as input identity. The generated file and observed value are consequences of the policy.

| Changes | Watch caller only | Watch caller and price | Both clean builds |
| --- | ---: | ---: | ---: |
| None | 100 | 100 | 100 |
| A changes 100 to 200 | 100 | 200 | 200 |
| B adds a caller comment | 100 | 100 | 100 |
| A and B | 200 | 200 | 200 |

## Walk through the evidence

1. `node cli.mjs next runs/moon/endpoints.json 1` exits 2. The baseline and A+B pass. The next probe is mask 1, the price alone.
2. `node cli.mjs next runs/moon/one-more.json 1` exits 1. A alone fails, and A+B passes. The selected pair is settled. B remains unobserved in this view.
3. `node cli.mjs compare runs/moon/omitted.json runs/moon/declared.json` exits 0. The complete four-mask comparison confirms recovery at mask 1, with no new differences.

The two partial files are views of the measured run. They add no new build observations. The first 32 executions cover the two policies above. To compare the original four stdout files for A alone, run the command below. Exit 1 and `stale-suspect` are expected. Substitute `declared` for all four `omitted` directories to see the corrected run.

```sh
node cli.mjs files runs/moon/omitted/base.txt runs/moon/omitted/incremental.txt runs/moon/omitted/clean-a.txt runs/moon/omitted/clean-b.txt
```

只改价格时，生成器没有看见输入变化，增量结果仍为 100。加一行注释会触发重新生成，反而得到 200。只看首尾两组会误判。补测 A 即可定位这个例子的最小失败和最近通过组合，验证修复仍然要覆盖全部四组。

## What if the generator ignores the price on every build?

Before any build, the collector writes targets of 100, 200, 100 and 200 for masks 0 to 3. The last 16 executions keep the price dependency but deliberately generate a function that always returns 100. Every run still compiles and executes the MoonBit application. The controlled fault is in the example generator.

```sh
node cli.mjs runs/moon/shared.json
node cli.mjs expect runs/moon/shared.json runs/moon/expected.json
node cli.mjs expect runs/moon/declared.json runs/moon/expected.json
```

Run the commands individually. The first returns 0 with `====`. The second exits 1 with two shared misses. The last exits 0. The result file `report.json` keeps the original pair, the third intervention and the digest of the fixed targets separately. Each of the 48 observations comes from a program invocation. The collector does not use observed prices to set expectations.
