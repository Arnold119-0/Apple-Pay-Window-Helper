# Apple Pay Window Helper 3.1

[All versions / 版本索引](../README.md) · [Report / 实验报告](../../docs/REPORT.md) · [Verification / 校验说明](../../builds/README.md)

Reacquire a single matching overlay after ChatGPT restarts. Both windows returned in three trials. The prompt was absent in all three.

ChatGPT 重启后自动找回唯一匹配的宠物窗。三次取消后都恢复了两个窗口，但三次均未出现指纹提示。

Pointer calibration uses Accessibility. The optional legacy image path uses Screen Recording when configured. / 鼠标定位需要辅助功能权限。旧版参考图方式在配置后会使用录屏权限。

Build from the repository root on Apple silicon with macOS 26 and its SDK. The script runs this version’s checks and prints the local app path.

在配有 macOS 26 及相应 SDK 的 Apple 芯片 Mac 上，从仓库根目录执行以下命令。脚本会运行本版检查并打印应用路径。

```sh
bash versions/3.1/build.sh
```

[Source build script / 构建脚本](build.sh) · [Historical notes in Chinese / 早期中文操作说明](NOTES.zh-CN.md)

[Archived macOS arm64 app / macOS 历史应用包](../../builds/Apple-Pay-Window-Helper-3.1-macOS-arm64.zip) · Ad hoc signed, unnotarized / 本机临时签名，未经公证
