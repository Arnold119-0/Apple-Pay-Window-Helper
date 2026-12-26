# macOS builds · 历史应用包

[Version index and downloads / 版本及下载](../versions/README.md) · [SHA-256](SHA256SUMS) · [English](../README.md) · [简体中文](../README.zh-CN.md)

## What is in this archive?

16 Apple silicon app packages for macOS 26 or later. All use ad hoc signatures and have no Apple notarization. The packages are historical experiments. **No version is established as a reliable fix for the missing prompt.** Prefer reviewing and building the source. Keep macOS security checks enabled.

- **1.0.0** is the only binary-only archive. Its surviving executable was repackaged under the public bundle name and signed locally. Internal strings can reflect the earlier build.
- **1.0.1 through 3.1** were rebuilt from the 15 included source trees using Apple Swift 6.3.3. The 2.2.0 code came from the saved working directory. The other 14 came from source archives. Each build script completed its included checks.
- Public project names, bundle identifiers, filenames and local support paths were standardized. The release ZIPs differ from the original private copies. The renamed apps can require fresh Accessibility approval and calibration. The original installations were left alone.
- 3.1’s tests include 82 panel-matching assertions, 10,000 randomized layouts, simulated cancellation and recovery, and synthetic image checks. These checks cannot verify live Touch ID availability. See the [separate live observations](../docs/REPORT.md#english).

## 归档内容

共 16 个适用于 Apple 芯片和 macOS 26 及以上系统的应用包，均为本机临时签名，未经苹果公证。**现有证据无法证明任何一个版本能稳定恢复指纹提示。** 建议阅读源码后在本机编译，保留系统的安全检查。

- **1.0.0** 是唯一只有应用包的版本。使用留存的可执行程序，以公开名称重新封装并做本机签名。程序内编译过的文字仍可能使用早期名称。
- **1.0.1 至 3.1** 的 15 份源码使用 Apple Swift 6.3.3 重新编译，各版构建脚本附带的检查均已通过。2.2.0 来自保存的工作目录，其余 14 份来自源码归档。
- 发布时统一了项目名、应用标识、文件名和本地数据目录。因此公开压缩包与最初的本地文件不同，首次运行可能需要重新授权和校准。原有安装未改动。
- 3.1 测试包括 82 项匹配断言、10,000 组随机布局、取消与恢复模拟和合成图像检查。测试无法代替真实指纹提示验证。详见[真机观察](../docs/REPORT.md#中文)。

## Verify locally · 本地校验

Run from the repository root. No app will be launched. The first command checks the ZIP files against this checkout’s manifest. The second also checks the package structure, bundle versions and documentation links. On macOS it verifies arm64 architecture and signature integrity. An ad hoc signature cannot establish publisher identity.

在仓库根目录运行以下命令，校验过程不会启动任何应用。第一条按清单检查 ZIP 文件，第二条还会检查包结构、版本和文档链接。在 macOS 上还会检查 arm64 架构和签名完整性。本机临时签名无法证明发布者身份。

```sh
(cd builds && shasum -a 256 -c SHA256SUMS)
python3 scripts/check_archive.py
```

To rebuild one version locally, run its script. The last line prints the app path.
单独重建某一版时，运行该目录中的脚本，最后一行会输出应用路径。

```sh
bash versions/3.1/build.sh
```
