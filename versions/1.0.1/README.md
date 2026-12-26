# Apple Pay Window Helper 1.0.1

[All versions / 版本索引](../README.md) · [Report / 实验报告](../../docs/REPORT.md) · [Verification / 校验说明](../../builds/README.md)

Hide and restore the whole ChatGPT app on payment events. The floating panel could remain visible.

根据付款事件隐藏、恢复整个 ChatGPT。主窗口消失后，悬浮窗仍可能留在前台。

This generation tries application-level hiding without Accessibility permission. / 这一代通过应用级隐藏进行尝试，无需辅助功能权限。

Build from the repository root on Apple silicon with macOS 26 and its SDK. The script runs this version’s checks and prints the local app path.

在配有 macOS 26 及相应 SDK 的 Apple 芯片 Mac 上，从仓库根目录执行以下命令。脚本会运行本版检查并打印应用路径。

```sh
bash versions/1.0.1/build.sh
```

[Source build script / 构建脚本](build.sh) · [Historical notes in Chinese / 早期中文操作说明](NOTES.zh-CN.md)

[Archived macOS arm64 app / macOS 历史应用包](../../builds/Apple-Pay-Window-Helper-1.0.1-macOS-arm64.zip) · Ad hoc signed, unnotarized / 本机临时签名，未经公证
