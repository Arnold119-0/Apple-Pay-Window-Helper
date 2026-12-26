# Apple Pay Window Helper 3.0.0

[All versions / 版本索引](../README.md) · [Report / 实验报告](../../docs/REPORT.md) · [Verification / 校验说明](../../builds/README.md)

Match a reference image to one frame of a selected overlay. Animation and transparent padding made the contour unreliable.

从指定宠物窗口取一帧，与参考图匹配。动画姿态和透明边距会影响轮廓识别。

The image-matching path needs Accessibility and Screen Recording. No reference image is included. / 图像匹配方式需要辅助功能和录屏权限，未附用户参考图。

Build from the repository root on Apple silicon with macOS 26 and its SDK. The script runs this version’s checks and prints the local app path.

在配有 macOS 26 及相应 SDK 的 Apple 芯片 Mac 上，从仓库根目录执行以下命令。脚本会运行本版检查并打印应用路径。

```sh
bash versions/3.0.0/build.sh
```

[Source build script / 构建脚本](build.sh) · [Historical notes in Chinese / 早期中文操作说明](NOTES.zh-CN.md)

[Archived macOS arm64 app / macOS 历史应用包](../../builds/Apple-Pay-Window-Helper-3.0.0-macOS-arm64.zip) · Ad hoc signed, unnotarized / 本机临时签名，未经公证
