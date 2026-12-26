# Version history · 版本演进

[English guide](../README.md) · [中文说明](../README.zh-CN.md) · [Checksums / 校验](../builds/README.md)

Select a version to inspect the Swift implementation and its own build script. The public copies use consistent naming. Version 1.0.0 has only an archived app and bundle metadata.

点击版本号可查看对应的 Swift 源码、测试和构建脚本。公开版统一了命名。1.0.0 只有历史应用包和应用元数据。

> Early releases are for comparison. In particular, older edge-movement experiments could leave the pet difficult to recover. Prefer the source for 3.1.

> 早期版本供研究对照，尤其是移到屏幕边缘的方案，曾导致宠物难以找回。建议优先阅读 3.1 源码。

| Version / 版本 | What changed | 主要变化 | Archive / 应用包 |
| --- | --- | --- | --- |
| [3.1](3.1/) | Reacquire a single matching overlay after ChatGPT restarts. Both windows returned in three trials. The prompt was absent in all three. | ChatGPT 重启后自动找回唯一匹配的宠物窗。三次取消后都恢复了两个窗口，但三次均未出现指纹提示。 | [ZIP](../builds/Apple-Pay-Window-Helper-3.1-macOS-arm64.zip) |
| [3.0.4](3.0.4/) | Use the whole landed panel plus a 20-pixel gap. Recheck the return to catch rebound and offset errors. | 改用移位后的整个透明窗，额外留出 20 像素。多次回读位置，处理回弹和固定偏差。 | [ZIP](../builds/Apple-Pay-Window-Helper-3.0.4-macOS-arm64.zip) |
| [3.0.3](3.0.3/) | Tighten the payment-sheet host check and recognize the payment-sheet accessibility identifier. | 加强付款弹窗所属窗口的核验，识别 payment-sheet 辅助功能标识。 | [ZIP](../builds/Apple-Pay-Window-Helper-3.0.3-macOS-arm64.zip) |
| [3.0.2](3.0.2/) | Move the pet, then narrow Safari using an estimated distance from the pet’s center. | 先移动宠物，再按宠物中心与 Safari 之间的估算距离缩小浏览器。 | [ZIP](../builds/Apple-Pay-Window-Helper-3.0.2-macOS-arm64.zip) |
| [3.0.1](3.0.1/) | Move only the selected pet to the upper left and journal its original position. Leave Safari in place. | 单独把指定宠物移至左上角，记录原始位置，保持 Safari 不动。 | [ZIP](../builds/Apple-Pay-Window-Helper-3.0.1-macOS-arm64.zip) |
| [3.0.0](3.0.0/) | Match a reference image to one frame of a selected overlay. Animation and transparent padding made the contour unreliable. | 从指定宠物窗口取一帧，与参考图匹配。动画姿态和透明边距会影响轮廓识别。 | [ZIP](../builds/Apple-Pay-Window-Helper-3.0.0-macOS-arm64.zip) |
| [2.3.0](2.3.0/) | Recover Safari’s size when detaching a sheet resets only the window origin. Preserve manual adjustments where possible. | 处理弹窗消失后 Safari 只恢复位置、没有恢复尺寸的情况，尽量保留用户手动调整。 | [ZIP](../builds/Apple-Pay-Window-Helper-2.3.0-macOS-arm64.zip) |
| [2.2.0](2.2.0/) | Use sheet identifiers and geometry when the host is hard to identify. A similar sheet can cause ambiguity. | 增加表单标识与几何位置判断。相似的表单仍可能干扰识别。 | [ZIP](../builds/Apple-Pay-Window-Helper-2.2.0-macOS-arm64.zip) |
| [2.1.0](2.1.0/) | Look for the payment sheet’s host when Safari yields focus. Retry while the sheet appears. | 当 Safari 失去焦点时，通过付款表单容器识别所属窗口，并在弹窗出现期间重试。 | [ZIP](../builds/Apple-Pay-Window-Helper-2.1.0-macOS-arm64.zip) |
| [2.0.0](2.0.0/) | Keep the pet still. Compare the space on all four sides and adjust only the Safari window. | 固定宠物，比较四边可用空间，只移动或缩小 Safari。 | [ZIP](../builds/Apple-Pay-Window-Helper-2.0.0-macOS-arm64.zip) |
| [1.2.1](1.2.1/) | Start paused and remove position writes. Only try minimizing a panel that supports it. | 默认暂停，移除位置写入，只对支持最小化的窗口尝试操作。 | [ZIP](../builds/Apple-Pay-Window-Helper-1.2.1-macOS-arm64.zip) |
| [1.2.0](1.2.0/) | Add a control window for Macs where the menu-bar icon is hard to find. A return from the screen edge could fail. | 新增独立控制面板，解决菜单栏图标难找的问题。移至边缘后曾出现无法回位的情况。 | [ZIP](../builds/Apple-Pay-Window-Helper-1.2.0-macOS-arm64.zip) |
| [1.1.0](1.1.0/) | Select one companion panel with the pointer. Try minimizing it or moving it to an edge. | 用鼠标指认一个宠物窗口，尝试最小化或移至屏幕边缘。 | [ZIP](../builds/Apple-Pay-Window-Helper-1.1.0-macOS-arm64.zip) |
| [1.0.2](1.0.2/) | Handle a delayed occlusion event and avoid undoing a later manual hide. | 处理迟到的遮挡事件，避免误撤销用户随后手动执行的隐藏。 | [ZIP](../builds/Apple-Pay-Window-Helper-1.0.2-macOS-arm64.zip) |
| [1.0.1](1.0.1/) | Hide and restore the whole ChatGPT app on payment events. The floating panel could remain visible. | 根据付款事件隐藏、恢复整个 ChatGPT。主窗口消失后，悬浮窗仍可能留在前台。 | [ZIP](../builds/Apple-Pay-Window-Helper-1.0.1-macOS-arm64.zip) |
| [1.0.0](1.0.0/) | First macOS menu-bar build. Only the compiled app survived. | 最早的菜单栏应用。只找回了编译后的应用包。 | [ZIP](../builds/Apple-Pay-Window-Helper-1.0.0-macOS-arm64.zip) |
