# When the Apple Pay sheet loses its Touch ID prompt
# Apple Pay 弹窗为什么没有指纹提示？

[English](#english) · [简体中文](#中文) · [Project / 项目主页](../README.md) · [openai/codex #66446](https://github.com/openai/codex/issues/66446) · [Test comment / 实测评论](https://github.com/openai/codex/issues/66446#issuecomment-8087971411)

## English

**Hiding the floating pet restored the prompt in a manual test. Moving its window away from Safari did not reliably reproduce that result.** This distinction is the most useful clue from the experiment.

### Reproduce without installing a helper

Use a Mac already configured for Touch ID and Apple Pay. Keep the same Safari window and display throughout the first comparison.

1. Leave ChatGPT running and show its floating pet, Dot. Open [Apple’s no-charge demo](https://applepaydemo.apple.com/) in a normal Safari window on the same display. Use **Basic details** and **Request no additional information**.
2. Click Apple Pay. Wait for the processing indicator to disappear. Look for the fingerprint icon and “Pay with Touch ID” at the bottom. Cancel without authenticating.
3. Hide the pet using the app’s own control, leaving ChatGPT open. Repeat the same demo at the same window size. Cancel again.
4. Show the pet again. Compare a wide Safari window with a narrower window on the other side of the screen. Change one thing at a time and record the prompt separately from the position of each window.

**Expected.** When the Mac is otherwise eligible, a decorative companion should leave the normal system authorization controls available.

**Observed manually.** The card selector, total and Cancel button appeared. Processing ended with a blank area where Touch ID normally appears. Touch ID still unlocked the Mac. Hiding Dot brought back the prompt. In one side-by-side layout the prompt also appeared with Dot visible. The manual observations were separate from the three trials below.

### Measured comparison after restarting ChatGPT

The test machine was an Apple silicon Mac running macOS 26.6.2 (25G83), Safari 26.6.2 and ChatGPT desktop 26.1218.51550 (48034, `com.openai.codex`). The window experiment used the local 3.1 build before the public naming changes. The regenerated packages were checked separately.

ChatGPT restarted with a new process and window ID. The helper found the replacement automatically using the existing calibration. It did not require a new pointer selection or a screen recording for this path. The tests used UI automation to open the demo and cancel, and the system sheet’s accessibility text to check for the prompt. No fingerprint was provided.

| Trial | When windows moved | PassKit reported occlusion | Touch ID prompt after processing | Both windows restored after Cancel |
| --- | --- | --- | --- | --- |
| A | On sheet open | Yes | Absent | Yes |
| B | On sheet open, demo brought forward again | Yes | Absent | Yes |
| C | Before clicking Apple Pay | Yes | Absent | Yes |

Each trial used the same Mac. This small series describes three observations, not a population failure rate. No successful authorization, merchant charge or post-purchase restoration was tested.

![Measured positions on a 1512-point-wide work area. The overlay ends at x 489 and Safari starts at x 499.](layout.svg)

The helper measured a **1,138 × 1,867 pt** transparent window. Its upper-left corner moved from **(−661, −690)** to **(−649, −850)** in the global Accessibility coordinate system. A negative origin is possible because most of this window lies outside the usable display. The character’s outline was estimated from calibration. Its exact pixels were not measured.

- The panel’s right edge landed at −649 + 1,138 = **489 pt**.
- Safari’s left edge moved to **499 pt**. The gap was **10 pt**, or **20 physical pixels** at 2×. Width fell from 1,512 to 1,013 pt. Height stayed at 879 pt.
- After Cancel, the helper confirmed the original panel origin and Safari frame. The demo window measured 3,024 × 1,758 px again. The temporary position record cleared.

### What the experiment tells us

The [event parser](../versions/3.1/Events.swift) maps the PassKit diagnostic `Payment UI is occluded: true` to a blocked state. That signal does not identify the obstructing window. The [layout calculation](../versions/3.1/Pair.swift) uses the measured panel frame. It has no access to the system’s own protected region.

The large transparent area could explain why the visible character can be far from the sheet when the prompt disappears. **A gap between the two measured windows was insufficient**, even when created before the click. A simple overlap rule or a late reaction alone cannot explain all observations. Other companion surfaces, focus changes and the timing of occlusion updates remain possible contributors. Automated interaction is also a variable to control.

### What to test in the desktop app

Compare the same Safari session with the pet shown, with the sprite visually hidden, and with every companion panel removed from the screen. Record panel bounds, level, display, visibility and the order of events at sheet presentation. Test a tightly sized idle panel that expands only while a bubble is needed. Keep the system’s payment protections intact. Confirm both the authorization prompt and the pet’s position after dismissing the sheet.

Related reports include [the active app and pets issue](https://github.com/openai/codex/issues/66446) and [the display-specific Safari report](https://github.com/openai/codex/issues/67153). Those reports describe other machines.

## 中文

**手动隐藏宠物时，指纹提示恢复了。把宠物窗口和 Safari 移开后，提示仍可能缺失。** 这两种操作的结果不同，值得优先排查。

### 不安装助手也能复现

在已经设置好触控 ID 和 Apple Pay 的 Mac 上测试。第一组对照保持 Safari 窗口大小、位置和显示器不变。

1. 保持 ChatGPT 运行，显示悬浮宠物 Dot。在同一块屏幕的普通 Safari 窗口打开[苹果免扣费演示页](https://applepaydemo.apple.com/)，选择 **Basic details** 和 **Request no additional information**。
2. 点击 Apple Pay，等「正在处理」消失。观察底部有没有指纹图标和「用触控 ID 支付」。直接取消，无需按指纹。
3. 在 ChatGPT 内隐藏宠物，保持主程序运行。在同一位置重复演示并取消。
4. 再次显示宠物。分别测试宽窗口和缩到屏幕另一侧的窄窗口。每次只改变一个条件，分开记录弹窗提示和两个窗口的位置。

**预期结果**　在设备满足支付条件时，桌面宠物不应妨碍系统显示正常的授权控件。

**手动观察**　卡片、金额和取消按钮可见，「正在处理」结束后，底部指纹提示区域留空。Mac 仍可用指纹解锁。隐藏宠物后，指纹提示重新出现。也有一次将 Safari 和宠物左右分开放置后，两者同时可见且正常出现指纹提示。以上手动观察与下方三次测试分开记录。

### 重启 ChatGPT 后的三次对照

测试环境为 Apple 芯片 Mac、macOS 26.6.2（25G83）、Safari 26.6.2、ChatGPT 桌面版 26.1218.51550（48034，`com.openai.codex`）。真机测试用的是公开改名前的本地 3.1。改名后重新构建的包另行做了编译和完整性检查。

ChatGPT 重启后，进程和窗口编号均改变。助手沿用此前的定位记录，自动识别了新窗口。这条路径无需重新用鼠标定位，也无需录屏。测试通过界面自动化打开并取消演示，通过系统付款弹窗的辅助功能文本核对指纹提示，全程没有验证指纹。

| 测试 | 何时避让 | PassKit 报告有遮挡 | 加载完成后出现触控 ID | 取消后两窗复原 |
| --- | --- | --- | --- | --- |
| A | 弹窗出现时 | 是 | 否 | 是 |
| B | 再次将演示页置前，弹窗出现时 | 是 | 否 | 是 |
| C | 点击 Apple Pay 前已完成避让 | 是 | 否 | 是 |

三次测试都在同一台 Mac 上完成。样本不足以估计其他用户的失败率。没有验证真实授权、扣款或付款成功后的回位情况。

![实测可用桌面宽 1512 点。透明窗右缘在 489 点，Safari 左缘在 499 点。](layout.svg)

透明悬浮窗实测为 **1,138 × 1,867 点**。按辅助功能全局坐标计算，其左上角从 **(−661, −690)** 移到 **(−649, −850)**。由于透明窗大部分位于屏幕外，左上角坐标可以为负。小黄鸡本身的位置由校准信息推算，未逐像素测量。

- 移位后，透明窗右边缘为 −649 + 1,138 = **489 点**。
- Safari 左边缘为 **499 点**，两者相隔 **10 点**，在 2 倍屏上等于 **20 个物理像素**。Safari 宽度从 1,512 点缩到 1,013 点，高度保持 879 点。
- 取消后，助手确认透明窗回到起点，Safari 恢复原始位置和大小。演示窗口也重新测得 3,024 × 1,758 像素，临时位置记录已清除。

### 成因和证据边界

[事件解析代码](../versions/3.1/Events.swift)将 PassKit 的 `Payment UI is occluded: true` 诊断事件标为「有遮挡」。这条事件无法指出具体是哪个窗口造成遮挡。[布局代码](../versions/3.1/Pair.swift)使用透明窗实测边框计算避让位置，无法获取系统内部用于保护支付界面的判定区域。

透明窗远大于宠物本体，可能解释了为什么肉眼看不到遮盖，系统仍会报告遮挡。**即使在点击前就把两个实测窗口分开，仍未恢复指纹提示。** 因此，只考虑两个窗口的边框相交，或只归因于移动太晚，都不足以解释全部现象。其他悬浮面板、焦点切换、遮挡状态更新时机以及界面自动化本身的影响仍需排查。

### 建议桌面端团队核查

保持同一 Safari 会话，对比正常显示宠物、只隐藏宠物图像、把所有相关悬浮面板完全移出屏幕显示层三种状态。记录弹窗出现前后各个面板的边框、层级、所属显示器、可见性和事件顺序。可试验让空闲窗口贴合宠物，只在需要显示气泡时扩展。保持系统支付保护机制不变，分别检查指纹提示和关闭弹窗后的宠物位置。

相关记录见[官方跟踪问题](https://github.com/openai/codex/issues/66446)和[另一台设备的 Safari 分屏报告](https://github.com/openai/codex/issues/67153)。这些记录与本机实测分开计算。
