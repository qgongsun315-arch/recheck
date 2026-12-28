# Recheck Windows 试用版复测记录

2026-12-28 · MoonBit 比对内核 0.7.0 · 本机验证

[Windows x64 试用版 2.3](https://github.com/qgongsun315-arch/recheck/releases/download/windows-v2.3/recheck-windows-x64-2.3.zip) · [脱敏证据与 CMake 示例 ZIP](https://github.com/qgongsun315-arch/recheck/releases/download/windows-v2.3/recheck-windows-2.3-evidence.zip) · [校验值](https://github.com/qgongsun315-arch/recheck/releases/download/windows-v2.3/SHA256SUMS.txt)

**Scope.** DeepSeek Harness (DSH) tested Windows trial 2.2 on the same computer. The project team checked the 2.3 fixes locally. The paired CMake experiment uses synthetic projects. The scores below are the AI agent’s assessment of 2.2. These runs do not count as independent human adoption or contest scores.

## 一、DSH 对试用版 2.2 的测试

DeepSeek Harness 受托在同一台 Windows 电脑操作界面。它是另一款 AI 代理，使用了开发过程中也测过的三个项目，未增加独立真人或跨日使用记录。以下分数只代表该代理对 2.2 版的评价。

| 实用性 | 稳定性 | 易用性 |
|---:|---:|---:|
| 88/100 | 92/100 | 90/100 |

对照压缩包外部 SHA-256 清单和内部 CRC，431 项检查通过。软件目录里 4 个文件与 2.2 原包逐字节一致。两份工程清单中 145 个文件的路径、长度和哈希逐一相同。已核对 7 张不同的结果图、29 个操作截图文件（按文件内容去重后 26 张）。22 份构建日志记录了 29 次链接，分别对应 7 组四轮和 1 组首轮中止。链接次数只能证明构建活动，不能单独证明每次程序运行。

| 项目 | 2.2 版观察 |
|---|---|
| 员工分配 | 随机分配时输出不稳定，工具保留不确定结论。改为按序分配后，三次改后输出一致。 |
| 循环比较大小 | 指定修改后最大值由 30 变为 25。遗漏结束值时超时中止，没有生成成功图，补齐后可以重跑。 |
| 三角形计算 | 手动将周长计算加 1 后，输出由 12.00 变为 13.00。它验证改动传播，不评价公式是否正确。 |

DSH 只覆盖小型 C/C++ 项目。三组自动标记、三组指定替换和一次恢复共生成 7 张卡。额外超时测试单独记录，未计入成功比对次数。没有据此推断大型工程准确率或竞赛得分。

## 二、收到反馈后对 2.3 版的本地复核

| 反馈 | 更改及检查 |
|---|---|
| 修改输入后旧报错仍显示 | 输入和时限发生变化时清除旧报错、旧摘要和诊断，提示尚未重跑。 |
| B 轮名称不同 | 统一为“增量编译”，说明复用构建目录。 |
| 屏幕阅读器可能读到上一次结果 | 切换时清除旧状态，仅保留当前页面。用解压后的程序核验成功、返回、运行、超时、改输入、重跑、改时限 7 个状态的 WPF 自动化树。未测试具体读屏软件的语音。 |
| C/C++ 重复加入 stdio.h | 复用入口前已无条件包含的头文件。对直接包含、注释、条件编译等 6 例检查通过。 |

## 三、本地补做的 CMake 对照实验

本节使用自行构造的两个最小 C++ 工程，使用 CMake 和 Ninja 真实编译。原价 A 独立构建核对，改价后直接重跑 B、C、D 的二进制并检查生成的头文件。两工程只相差一行依赖声明。2.2 和 2.3 得到相同结论。

| 构建规则 | A 改前 | B 增量 | C 从头 | D 从头 | 判断 |
|---|---:|---:|---:|---:|---|
| 未声明生成头文件的输入依赖 | 100 | 100 | 200 | 200 | 增量仍使用旧值 |
| 补上 DEPENDS 依赖 | 100 | 200 | 200 | 200 | 结果一致 |

这是可复现的构建配置故障。它不代表在外部项目中发现了缺陷，也不能单凭输出差异断定其他项目的原因。

## 四、在 Windows 上复现

1. 下载并完整解压上面的两个 ZIP。使用 Windows x64、.NET Framework 4.8、CMake 3.20 或更高版本、Ninja 和 C++ 编译器。Windows 试用版未签名。只运行可信项目，构建脚本和程序会使用当前账户的权限。
2. 运行工具包内的 `Recheck.exe`，选择证据包中的 `本地合成案例/漏写依赖`。运行入口保留 `main.cpp`，选择「自己指定一处修改」，在 `value.in.h` 中将 `100` 换成 `200`。键盘输入留空。
3. 点击「开始自动比对」。第一组预期编号为 `1 / 1 / 2 / 2`。B 与 A 一样，C 与 D 一样，B 与 C 不同。
4. 改选 `本地合成案例/补齐依赖`，设置相同替换并重跑。第二组预期编号为 `1 / 2 / 2 / 2`。两次都可对照上表核查实际价格。结果图仅显示按标准输出逐字节比较得到的分组编号。

**为什么只改一行就够了？** 两个工程都通过 CMake 的自定义命令把 `value.in.h` 复制为构建目录里的 `value.h`。漏写输入依赖时，增量构建仍能使用旧头文件。声明 `DEPENDS "${src}"` 后，输入文件的变化会触发复制，调用方随之重新编译。

证据包的 `构建对照.json` 中，`check_sha256` 标识本地回归测试驱动，`core_sha256` 标识内核。校验下载包请使用 Release 附件 `SHA256SUMS.txt`。
