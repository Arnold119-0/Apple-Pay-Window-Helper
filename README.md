# Apple Pay Window Helper · Apple Pay 窗口助手

[简体中文](README.zh-CN.md) · [Reproduction / 复现报告](docs/REPORT.md) · [All 16 versions / 全部版本](versions/README.md) · [Codex App issue #66446](https://github.com/openai/codex/issues/66446) · [Our test results / 本次反馈](https://github.com/openai/codex/issues/66446#issuecomment-8087971411)

A macOS experiment for a specific Safari symptom. With ChatGPT’s floating pet **Dot** visible, Apple Pay can show the card and total, finish loading and leave the fingerprint area blank. This project measures the overlay, moves it out of the way and checks what happens when you cancel.

**Latest finding** — 3.1 found Dot after a ChatGPT restart and restored both windows on all three cancellations. **The Touch ID prompt appeared in 0 of 3 trials**, including the trial that separated the windows before opening Apple Pay.

**中文摘要**　ChatGPT 的悬浮宠物可能影响 Safari 显示付款指纹提示。3.1 能在重启后自动找回宠物，三次取消后两个窗口都复原了，但三次均未出现触控 ID。手动隐藏宠物曾让提示恢复。[查看中文使用说明与技术难点](README.zh-CN.md)

## If you just need the prompt back

Cancel the sheet and hide the pet using ChatGPT’s own controls. Keep ChatGPT open. Try [Apple’s no-charge demo](https://applepaydemo.apple.com/) and check for **Pay with Touch ID** after the spinner disappears. Cancel without touching the sensor. This worked in a manual comparison on the test Mac. No utility is needed for that check.

## What did the experiment measure?

The window hosting Dot was **1,138 × 1,867 points**, much larger than the visible pet. That makes the transparent margins worth investigating. Even after the measured panel and Safari were 20 physical pixels apart, PassKit still reported occlusion. Its diagnostic gives no window ID for the obstruction. The precise cause remains open.

![A diagram showing the 10-point gap between the overlay and Safari.](docs/layout.svg)

| Local 3.1 test | Result |
| --- | --- |
| Restart ChatGPT without pointing at Dot again | Reacquired a new process and window after one previous calibration |
| Move the overlay and resize Safari | Safari went from 1,512 × 879 to 1,013 × 879 pt |
| Check the system sheet after processing | Prompt missing in two reactive trials and one pre-positioned trial |
| Cancel | Original Dot panel position and Safari frame confirmed in all three trials |
| Authenticate or complete a purchase | Untested |

The [bilingual report](docs/REPORT.md) separates manual observations from UI-assisted tests. The live results came from the local 3.1 build before renaming. The public builds were recompiled and checked offline.

## Build 3.1

Use Apple silicon, macOS 26 or later, and Xcode Command Line Tools with the macOS 26 SDK. The publishing checks used Apple Swift 6.3.3. Review the source before giving an app Accessibility permissions.

```sh
git clone https://github.com/Arnold119-0/Apple-Pay-Window-Helper.git
cd Apple-Pay-Window-Helper
bash versions/3.1/build.sh
```

The script runs the included checks, creates an ad hoc signed app under `versions/3.1/build.*/` and prints its path. It does not install, start or authorize the app. Only run one version at a time. The [archive](builds/README.md) also includes historical builds. They are **unnotarized**. Prefer a local build and leave macOS security protections in place.

## Use the demo safely

The controls are in Chinese. Start the new build only after the previous helper has finished restoring its windows and quit.

1. **辅助功能** — Accessibility. If you choose to run this experiment, allow the build you reviewed in System Settings → Privacy & Security → Accessibility. A different build may require new approval and calibration.
2. **定位 Dot** — Locate Dot. With the pet visible, hover over its center for three seconds. This path needs no Screen Recording permission. **已自动找回 Dot** means a replacement window has been identified.
3. **试运行 3 秒** — Preview. Use a normal Safari window on the same display. Check the overlay movement and return before trying the demo.
4. **免扣费演示页** — Open the Apple demo. Minimize the helper panel. Check for the Touch ID prompt and click Cancel. **提前避让 60 秒** moves the windows first for a separate comparison.
5. **立即恢复** — Restore now. If needed, bring the original windows back to the same display and retry. Verify both positions before quitting. Revoke Accessibility access when you no longer use the helper.

## Engineering challenges

| Challenge | Implementation and remaining limit |
| --- | --- |
| A pet can sit inside a huge transparent panel | [Pair.swift](versions/3.1/Pair.swift) intersects the measured frame with the display and converts pixels to points. This cannot reveal which surface PassKit considers obstructive. |
| Restarting ChatGPT invalidates window IDs | [PanelMatch.swift](versions/3.1/PanelMatch.swift) checks one stable candidate, its geometry, level and Accessibility characteristics. If there are several plausible windows, it waits. |
| Payment events and window changes arrive at different times | [Events.swift](versions/3.1/Events.swift) filters local diagnostics. [Safari.swift](versions/3.1/Safari.swift) checks the host. The diagnostic format can change. |
| A successful move can still be followed by a failed return | [Journey.swift](versions/3.1/Journey.swift) and [Session.swift](versions/3.1/Session.swift) track independent returns, delayed writes and user adjustments. Force-quitting can lose Safari’s in-memory frame. |

## Privacy and scope

3.1 adjusts window positions and Safari’s size. It does not authenticate, click payment buttons or submit transactions. It filters local PassKit lifecycle and occlusion messages. It stores calibration settings and a temporary position record for the pet. The legacy image path can capture one frame of the selected pet window when configured and permitted. Pointer-based matching requires no capture. No payment screenshots, raw logs, saved preferences or pet images are distributed here.

This is an independent experiment. Apple and OpenAI have not endorsed it. [Version history](versions/README.md) · [Build checks and SHA-256](builds/README.md) · [Test details](docs/REPORT.md)
