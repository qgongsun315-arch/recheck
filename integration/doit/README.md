# Replaying a timestamp shortcut in doit

[doit 0.37.0](https://pypi.org/project/doit/0.37.0/) declares two inputs in `file_dep`. A changes `version` from 17 to 41 at a fixed timestamp. B changes `channel` from dev to rel and advances its timestamp. The [default file checker](https://github.com/pydoit/doit/blob/0.37.0/doit/dependency.py#L385-L410) can skip a dependency whose modification time was preserved. This is a controlled demonstration of that documented assumption.

Run from the repository root with Node 20+ and CPython 3.10+.

```sh
moon build --target js
python3 -I integration/doit/replay.py --out runs/doit
```

The script downloads the pinned [MIT-licensed release](https://github.com/pydoit/doit/blob/0.37.0/LICENSE) and verifies SHA-256 `a9f181566aa90faac515e276f85e6526019554ed7e13c12cf9dc094ffecf3e1b` before running it directly from the wheel in isolated Python processes. For offline use, add `--wheel /path/to/doit-0.37.0-py3-none-any.whl`. No system installation or upstream files are bundled. Each run uses a new directory. The filesystem must preserve the specified integer mtimes.

| Edit | Incremental | Action ran | Both clean runs | Forced incremental |
| --- | --- | --- | --- | --- |
| None | 17-dev | No | 17-dev | 17-dev |
| A | 17-dev | No | 41-dev | 41-dev |
| B | 17-rel | Yes | 17-rel | 17-rel |
| AB | 41-rel | Yes | 41-rel | 41-rel |

The collector starts four processes per mask. The first two share a working directory, while each of the other two starts clean. Both policies use JSON task metadata. The intervention adds `--always-execute` to the incremental command. The action appends one byte to a separate execution counter. See `report.json` for counts, tables and the paired comparison. Forcing the action trades reuse for freshness.

在固定时间戳条件下，单改第一个文件仍会看到旧标签。改动第二个输入会触发整条任务重跑。该实验覆盖两个策略、四种组合和每组四次观测，共 32 次。全量重跑提供对照，不能据此断言所有使用场景都要关掉缓存。
