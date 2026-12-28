# Recheck 0.7.0 原生 ARM64 测试记录

2026 年 12 月 28 日 · [固定源码](https://github.com/qgongsun315-arch/recheck/tree/6a594ab5af3d3ced58af800423c65acbe251218f) · [Mooncakes 模块](https://mooncakes.io/docs/qgongsun315-arch/recheck@0.7.0)

**Ubuntu ARM64 和 Mac mini M2 均通过原生测试。** 验证脚本单独存放，编译时另取 0.7.0 发布提交。两端使用 moonc 1.0.0-rc3+59b6157b9 和 `--target native`。测试工作由项目维护者发起，Codex 协助执行和核对。

| 实验 | 普通版 | Release | 证据 |
|---|---:|---:|---|
| Ubuntu 24.04 ARM64 | 76/76 | 76/76 | [首次运行](https://github.com/qgongsun315-arch/recheck/actions/runs/52261800901/job/161617267680) · [修正检查脚本后复跑](https://github.com/qgongsun315-arch/recheck/actions/runs/52268933837/job/161640794525) |
| macOS Apple Silicon | 76/76 | 76/76 | [M2 脱敏回执](apple-silicon.json) · [操作步骤](https://github.com/qgongsun315-arch/recheck/blob/6764f22bf833bd960bc5db1844b2355fddeabf25/codemagic.yaml) |
| 独立项目从打包内容导入 | 每端 4/4 | 每端 4/4 | 核对 92 个文件后，在单独的 MoonBit 模块中测试公共接口 |
| Ubuntu ARM64 从空缓存安装 | 4/4 | 4/4 | [Mooncakes 安装及正式 ZIP 下载检查](https://github.com/qgongsun315-arch/recheck/actions/runs/52262375685/job/161619174493) |

普通版和 Release 运行同一批测试。表中各行不相加计算独立用例数。公开 ZIP 在 ARM64 Node.js 中另行运行，原生结果取自编译后的测试程序和示例程序。

## 核对架构

- Linux 宿主报告 `aarch64`，测试程序和示例的文件头为 ELF64 AArch64。
- M2 的进程与内核均报告 `arm64`，硬件标志为 1，转译标志为 0。编译器、十个测试程序和两个直接运行的示例都通过 Mach-O arm64 文件头检查。
- 首次 M2 运行在普通版测试之后中止。macOS 生成的调试符号目录中存在同名文件。修正后的[脚本](https://github.com/qgongsun315-arch/recheck/blob/6764f22bf833bd960bc5db1844b2355fddeabf25/.github/scripts/arm64_proof.py)要求调试符号具备对应的可执行文件，分别核对两种文件类型。表中结果来自第二次完整运行。

## 在 ARM64 电脑上重跑

准备 MoonBit 原生工具链及系统 C 编译器，使用一个新目录。先确认 `uname -m` 输出为 `aarch64` 或 `arm64`。macOS 另检查 `sysctl -n hw.optional.arm64` 和 `sysctl -in sysctl.proc_translated`。

```sh
git clone --depth 1 --branch v0.7.0 https://github.com/qgongsun315-arch/recheck.git
cd recheck
git rev-parse HEAD
moon version --all
moon check --target native --deny-warn
moon test --target native --deny-warn
moon test --target native --release --deny-warn
moon run cmd/example --target native
moon run cmd/example --target native --release
```

两种模式下的示例都应输出下列三行。第一行显示只改 A 时出现差异，A 和 B 一起改则掩盖差异。第二行是修正后的四组对照，第三行给出修复结论。

```text
partial: =S==, witness=1, masking=3
control: ====
comparison: recovered
```

### 证据范围

Linux 作业日志由 GitHub 托管。Apple Silicon 的测试在 Codemagic 个人工作区完成，完整日志需要账号访问。这里提供的是核验脚本打印的 JSON，含测试计数、架构、程序摘要与示例输出。读者可检查版本与复现步骤。回执没有平台签名，不代表第三方用户采用或硬件安全认证。

- 发布源码提交为 `6a594ab5af3d3ced58af800423c65acbe251218f`。
- 统一行尾并按文件名排序后的模块清单 SHA-256 为 `9b8f7166b3be5457fef06c51c7b2cd3caaf6e055027ad6a99dd6e00f1dcc4f58`。
- 对紧凑、键名排序、无尾换行的回执 JSON 计算 SHA-256，结果为 `e3c6e23da9b83fd15ef8810b25e0d10b887f96854ee9891f2b56a0b385471a74`。
