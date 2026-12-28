# Apache Commons Lang · Java 常量回放

A controlled change to `CharEncoding.UTF_8` changes the spelling in a header. Both names denote UTF-8. This tests a build policy on one upstream class and a local consumer. It makes no claim of an upstream defect.

本实验只编译上游 `CharEncoding.java` 和本目录的 [Header.java](Header.java)。受控改动只影响字符集别名的拼写，验证的是调用方重编策略，不能推断上游存在缺陷。

## Run · 运行

From the repository root, use Python 3.10+ (standard library), a JDK 17+ with `java` and `javac` on PATH, Node.js 20+ and MoonBit. On Windows use `python` for `python3`.

```sh
moon build --target js
python3 -I integration/commons_lang/replay.py --out runs/lang
node cli.mjs compare runs/lang/java35.json runs/lang/java35-rebuild.json
```

`--out` must name a new directory. It receives three `recheck/v2` files and `report.json` with versions, digests, reviews and comparisons. Without this option the evidence stays in a new temporary directory with the build files. No existing fixtures are read.

在仓库根目录操作。`--out` 指定新目录，只写三份观测和一份报告。在线时只取 Apache 对应标签中的单个源文件。网络请求失败时再尝试 Maven Central 的源码包。两条路径得到的 Java 源文件必须逐字节相同，摘要不符将停止。离线时将下列两个源码包按原名放在同一目录，使用以下命令。

The online run fetches just the Java file from Apache's [3.5 tag](https://github.com/apache/commons-lang/blob/LANG_3_5/src/main/java/org/apache/commons/lang3/CharEncoding.java) and [3.17.0 tag](https://github.com/apache/commons-lang/blob/rel/commons-lang-3.17.0/src/main/java/org/apache/commons/lang3/CharEncoding.java). A transport failure can fall back to the pinned Maven source archive. Every route must match the same per-version source digest. Jar inputs must also match the archive digest. Integrity failures stop the run. The receipt records which source was used.

```sh
python3 -I integration/commons_lang/replay.py --jars ../lang-cache --out runs/lang-offline
```

`--jars` reads both original filenames from a local directory with no network fallback. The SHA-256 pins in [replay.py](replay.py) apply to both modes. The only upstream member read for compilation is `org/apache/commons/lang3/CharEncoding.java`.

## Evidence · 如何读结果

Each row uses its own baseline, an incremental build reusing those classes, and two independent clean builds. Each observation starts a JVM. Reflection checks the loaded field separately from the header printed by the caller. The input ID hashes both sources. The context includes the release, platform, JDK, probe and compile flags. The intervention is recorded separately.

A changes `UTF-8` to `UTF8`, preserving the runtime lookup in 3.17.0. B appends a comment to the caller, triggering its recompilation. Read the table in order ∅, A, B, AB.

| Suite | Policy | Table | A incremental / clean |
|---|---|---|---|
| `java35` | Compile edited files only | `=S==` | `charset=UTF-8` / `charset=UTF8` |
| `java35-rebuild` | Also rebuild the caller on A | `====` | `charset=UTF8` / `charset=UTF8` |
| `java317` | Compile edited files only | `====` | `charset=UTF8` / `charset=UTF8` |

Across 48 observations, the CLI must prove witness 1 and masking case 3 in the first suite. It must report `recovered` for the 3.5 intervention, `regression` in reverse and `inconclusive` across versions.

每组按无改动、A、B、AB 排列，每行实测基线、增量和两次独立干净构建。3.5 单改 A 会让调用方保留内联旧值。B 仅追加注释，却触发重编并掩盖 A 的失败。3.5 主动重编调用方可确认恢复。3.17.0 运行时读取字段，跨版本对照的环境已变，不能据此归因。

## Sources · 来源

Apache Commons Lang, The Apache Software Foundation, Apache License 2.0. Both Maven Central source archives include `META-INF/LICENSE.txt` and `META-INF/NOTICE.txt`. No upstream source or class files are distributed here.

- [commons-lang3-3.5-sources.jar](https://repo.maven.apache.org/maven2/org/apache/commons/commons-lang3/3.5/commons-lang3-3.5-sources.jar)
- [commons-lang3-3.17.0-sources.jar](https://repo.maven.apache.org/maven2/org/apache/commons/commons-lang3/3.17.0/commons-lang3-3.17.0-sources.jar)
