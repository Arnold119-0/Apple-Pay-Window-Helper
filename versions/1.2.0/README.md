# Apple Pay Window Helper 1.2.0

[All versions / 版本索引](../README.md) · [Report / 实验报告](../../docs/REPORT.md) · [Verification / 校验说明](../../builds/README.md)

Add a control window for Macs where the menu-bar icon is hard to find. A return from the screen edge could fail.

新增独立控制面板，解决菜单栏图标难找的问题。移至边缘后曾出现无法回位的情况。

Window adjustments require macOS Accessibility permission. / 操作窗口需要 macOS 辅助功能权限。

Build from the repository root on Apple silicon with macOS 26 and its SDK. The script runs this version’s checks and prints the local app path.

在配有 macOS 26 及相应 SDK 的 Apple 芯片 Mac 上，从仓库根目录执行以下命令。脚本会运行本版检查并打印应用路径。

```sh
bash versions/1.2.0/build.sh
```

[Source build script / 构建脚本](build.sh) · [Historical notes in Chinese / 早期中文操作说明](NOTES.zh-CN.md)

**Known limitation.** Edge movement can strand the panel off screen. Keep this version for code review only.

**已知限制。** 移到屏幕边缘后可能无法复原，建议只查看这一版的源码。

[Archived macOS arm64 app / macOS 历史应用包](../../builds/Apple-Pay-Window-Helper-1.2.0-macOS-arm64.zip) · Ad hoc signed, unnotarized / 本机临时签名，未经公证
