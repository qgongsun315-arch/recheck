# PyPA packaging 26.3 · CPython 缓存复测

在仓库根目录运行。需 MoonBit、Node.js 20+ 和 CPython 3.10+。Linux 和 macOS 上可将 `python` 换成 `python3`。

Run from the repository root with MoonBit, Node.js 20+ and CPython 3.10+. Use `python3` on Linux or macOS if needed.

```sh
moon build --target js
python -I integration/packaging/replay.py
```

默认从 [PyPI 发布页](https://pypi.org/project/packaging/26.3/#files)对应的文件服务器读取固定 wheel，无需安装。下例完全离线，用新的输出目录保存证据。

The default command fetches the [official wheel](https://files.pythonhosted.org/packages/63/34/ba1c580383c9eada3711951fef0795c80b829a078d72188184bcab9dd527/packaging-26.3-py3-none-any.whl) without installing it. For offline replay, supply the same file and choose a new evidence directory.

```sh
python -I integration/packaging/replay.py --wheel "../packaging-26.3-py3-none-any.whl" --out "../packaging-run"
node cli.mjs compare ../packaging-run/timestamp.json ../packaging-run/checked.json
```

Both modes verify SHA-256 before extraction. 两种方式均先校验摘要再解包。

```text
d7193f7c8e4e93f444fde0262bf90af30e16fa0ad0ad44cb553c87339b23cd1c
```

## 观察结果 · Expected observations

调用 `packaging.utils.canonicalize_name("Demo.Core")`，记录返回值和下划线数量。A 把点号的替换字符从 `-` 改为 `_`，文件长度不变。B 在同一文件末尾追加注释。所有组合固定源码修改时间。

The probe records the returned string and underscore count. A changes the dot replacement from `-` to `_` without changing file size. B appends a comment to the same file. Source mtime stays fixed.

| Edits | Timestamp incremental | Checked-hash incremental | Both clean references |
|---|---|---|---|
| None | `demo-core` | `demo-core` | `demo-core` |
| A | **`demo-core`** | `demo_core` | `demo_core` |
| B | `demo-core` | `demo-core` | `demo-core` |
| AB | `demo_core` | `demo_core` | `demo_core` |

每种策略下，每个组合各有一次基线、一次复用基线缓存的增量运行，以及两次分别解包和编译的干净运行。32 次观测都启动新的 `-I -S -B` 解释器。B 改变文件长度，掩盖了 A 的旧值。实验人为修改临时副本，只检验这一调用和缓存条件，不能据此判定上游有缺陷。

Each policy and mask gets a baseline, an incremental run reusing its cache, and two independently unpacked and compiled clean runs. Each of the 32 observations starts a fresh `-I -S -B` interpreter. B changes the size and masks A's stale result. The controlled edits exercise one API call and cache condition. They do not imply an upstream defect.

## 证据 · Evidence

脚本核对实际值、CLI 判定和退出码。成功时最后一行为下方文本。错误返回非零。默认在系统临时目录的 `rc-pkg-*/evidence` 留存两份矩阵和 `report.json`。指定 `--out` 可另选新目录保存这三份 JSON。上游文件只解压在临时目录，脚本保留该目录供检查。

The script checks actual values, CLI verdicts and exit codes. It expects `=S==` (exit 1), `====` (exit 0), then `recovered` for mask 1 across four comparisons (exit 0). Unexpected results exit nonzero. The two input matrices and `report.json` with context, digests and CLI results go to `rc-pkg-*/evidence` under system temp or a new `--out` directory. Extracted files remain in the temporary workspace for inspection.

```text
PASS packaging 26.3, 32 fresh observations, checked-hash recovered A
```

上游许可 · [packaging 26.3 on PyPI](https://pypi.org/project/packaging/26.3/) · `Apache-2.0 OR BSD-2-Clause`. The wheel includes license texts under `packaging-26.3.dist-info/licenses/`. No upstream distribution is bundled here.
