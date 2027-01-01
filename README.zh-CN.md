# Mac Pulse

[English](README.md) · [ไทย](README.th.md) · **简体中文**

实时查看 Mac 的运行状况：CPU、GPU、内存、风扇、磁盘、网络、电池和温度。
原生 SwiftUI App，不使用第三方库，也不需要 sudo。支持英文、泰文和简体中文。

![Mac Pulse in Simplified Chinese](screenshots/zh-dark.png)

| 浅色 | 菜单栏面板 |
| --- | --- |
| ![](screenshots/zh-light.png) | ![](screenshots/zh-panel.png) |

其他机型上的显示效果，使用**模拟数据**：32 核 Ultra 和双 GPU 的 Intel Mac，均为最小窗口尺寸。

| ![](screenshots/simulated/ultra.png) | ![](screenshots/simulated/intel.png) |
| --- | --- |

## 系统要求

- macOS 13 或更高版本，支持 Apple 芯片和 Intel（请参阅[实际测试过的机型](#支持的机型)）
- 构建需要带有 Swift 6 的 Xcode Command Line Tools

目前没有现成的下载文件，需要从源代码构建。

## 从源代码构建

```sh
./build.sh
```

构建结果是 `dist/Mac Pulse.app`，可在 Apple 芯片和 Intel Mac 上运行。

## 打开与退出

- **打开：** 双击 `dist/Mac Pulse.app`，或运行 `open "dist/Mac Pulse.app"`
- **仅关闭窗口：** 点按红色按钮或按 ⌘W。App 仍留在菜单栏，点按其中的数字可查看简要信息或重新打开窗口。
- **退出：** 按 ⌘Q，或在菜单栏面板中点按“退出”
- **语言：** 在“设置”（⌘,）或菜单栏面板中切换。首次启动为英文，更改立即生效并会被记住。属于 macOS 的右键菜单会在下次启动时更新。
- **浅色或深色：** 在“显示”菜单中选择，默认跟随系统。

### 如果 macOS 阻止打开

App 采用 ad hoc 签名，没有 Apple 开发者证书，也未经公证。自己构建的版本可以正常打开；从其他电脑拷贝来的版本首次打开时可能会被阻止：

- **macOS 15 或更高版本：** 先尝试打开一次，然后前往“系统设置”>“隐私与安全性”，选择“仍要打开”。
- **macOS 13 或 14：** 按住 Control 键点按 App，选择“打开”，再次点按“打开”。

请仅在信任文件来源时这样做。

## 看懂界面

所有动态效果都来自真实读数：空闲时缓慢或静止，负载越高越快、越密。

| 部分 | 含义 |
| --- | --- |
| CPU 管 | 一根管代表一个核心。超过 60% 后，颜色由绿色逐渐变为铜色和红色。 |
| GPU 方格 | 一格代表整个 GPU 的 1%，共 100 格，分为 10 组，每组 10%。有多个 GPU 时，每个各有 100 格。 |
| 内存方格 | 16 格平分全部内存（16 GB 的 Mac 每格 1 GB）。 |
| 风扇 | 百分比为当前转速与硬件报告的最高转速之比。画面转速为实际的 1/60。0% 表示风扇停转，温度较低时属正常现象。 |
| 铜线上的光点 | 速度随所围部分的负载变化。磁盘、网络和内存采用对数刻度。 |

- 磁盘百分比是整个容器的已用空间，包含系统和交换文件，因此可能比 `df` 高约 1%。
- 内存的计算方式与“活动监视器”中的“已使用内存”相同。
- 网络只统计物理接口（Wi-Fi、以太网），因此不会重复计算 VPN 流量。
- CPU 和 GPU 温度来自 Apple 未公开说明的传感器。App 只使用已知名称的传感器，芯片没有这些传感器时会显示无法读取。
- 没有风扇或电池的 Mac 不显示相应部分，由相邻部分占用其空间。
- 读不到的数据会显示“无法读取”，绝不估算。

## 隐私

- 只有在“报告问题”中点按“发送”时，App 才会连接互联网。没有统计分析、账户或更新检查。
- 读数只留在你的 Mac 上。App 只保存设置：语言、外观和窗口位置。
- 报告包含你输入的内容，以及以下信息（可以关闭）：App 版本、Mac 型号标识符、芯片、macOS 版本、语言，以及哪些传感器无法读取。
- 绝不附加序列号、用户名、电脑名称、文件路径或 IP 地址。与任何网络连接一样，发送时服务器会看到你的 IP 地址；报告服务仅在内存中用它防止滥用，不会保存。
- **报告会以 GitHub issue 的形式公开发布。** 你填写的联系方式不会公开，仅开发者可见，并会在 issue 创建 30 天后随已保存的报告一起删除。

## 报告问题

选择“帮助”>“报告问题”，或点按菜单栏面板中的按钮。不需要 GitHub 账户。

目前尚未开放在 App 内发送，窗口会改为提供“拷贝报告”。你可以把内容粘贴到[新的 issue](https://github.com/chayanutTh/mac-pulse/issues/new) 中（这种方式需要 GitHub 账户）。

接收报告的服务位于 [`report-relay`](report-relay/README.md)。使用 `REPORT_LIVE=yes ./build.sh` 构建的版本可以发送。

## 查看原始读数

```sh
"dist/Mac Pulse.app/Contents/MacOS/MacPulse" --dump 10
```

输出十秒的原始读数，可与 `top`、`vm_stat`、`df`、`iostat`、`ioreg` 和 `pmset` 对照。

## 支持的机型

| 测试方式 | 机型 |
| --- | --- |
| 真机测试 | 搭载 M5 的 MacBook Pro（macOS 26），以及在同一台 Mac 上通过 Rosetta 运行的 Intel 版程序 |
| 仅用模拟数据测试 | 无风扇的 MacBook Air、Mac mini、双风扇 MacBook Pro、32 核 Ultra、双 GPU 的 Intel MacBook Pro |
| 从未测试 | 真正的 Intel Mac、macOS 13 至 15、其他 Apple 芯片 |

## 参与贡献

非常欢迎报告问题和提出想法：可以使用 App 内的报告窗口，也可以[提交 issue](https://github.com/chayanutTh/mac-pulse/issues)。目前暂不接受代码贡献（pull request），感谢理解。

## 许可证

Copyright (C) 2027 chayanutTh

Mac Pulse 是自由软件，采用 [GNU 通用公共许可证第 3 版（仅此版本）](LICENSE)（`GPL-3.0-only`）。你可以使用、研究、修改和分享它；分享原版或修改版时，须以同一许可证提供源代码。本软件不提供任何担保。
