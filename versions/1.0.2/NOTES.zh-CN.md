> 历史说明 / Historical notes · 仅保留各版原有操作说明，名称和路径已按公开版整理。最新实测和权限说明请看[项目主页](../../README.zh-CN.md)。

# Apple Pay Window Helper 1.0.2

这是为当前 Mac 编译的本地菜单栏应用。适用于 Apple Silicon 和 macOS 26。启动后找菜单栏的爪印。没有设置开机自启。

## 运行和验证

1. 在访达按 Shift + Command + G 前往 `~/Applications`，打开 Apple Pay Window Helper。
2. 点爪印，选择“试一下隐藏与恢复（3 秒）”，观察 ChatGPT 和宠物是否一起消失并返回。此项只模拟触发条件，不打开付款窗口。
3. 保持 Dot 显示，选“打开 Apple Pay 免扣费测试页”，在 Safari 前台点 Apple Pay，保持 Safari 在前台。看到触控 ID 后点取消即可。测试页由 Apple 提供，网址为 https://applepaydemo.apple.com/ 。
4. 如果出现三角形，点图标查看原因。窗口仍被遮挡时可以右键隐藏 Dot。点“立即恢复 ChatGPT”结束本轮控制，或在程序坞点 ChatGPT 手动恢复。

## 行为和限制

工具使用 macOS 的 NSRunningApplication 隐藏整个 ChatGPT 应用（com.openai.codex）。不退出应用，不切换账号，不改宠物偏好。若整个应用本来是隐藏的，工具不会主动唤出它。无法单独控制宠物或得知用户自己的宠物显示偏好。如果 ChatGPT 自己又显示窗口，工具仅在它仍处于后台且付款面板仍受遮挡时额外尝试一次。请勿依赖此工具判断扣款是否成功。

本机用 /usr/bin/log stream 按进程、子系统、类别和消息筛选系统付款界面事件。不会截屏、读卡号、保存原始日志、发送按键或点击付款。免扣费测试页只在选择菜单项时由浏览器打开。没有远程服务或第三方依赖。系统诊断事件并非稳定 API，macOS 升级可能改变事件。付款成功后延时约 1.55 秒，取消后约 0.45 秒发出恢复请求。若漏掉结束事件，10 分钟后尝试自动恢复。暂停、正常退出或监听意外断开都会尝试恢复。

## 代码

- Engine.swift 实现付款状态解析、计时与恢复。
- Apple Pay Window Helper.swift 负责菜单栏、系统状态事件和 AppKit 窗口控制。
- Check.swift 包含模拟测试和仅汇总事件数的解析检查。正常运行不调用它。
- Icon.swift 用于生成应用图标。
- 运行 `bash build.sh` 会在新的 build 目录中编译、测试和本机签名，不替换运行中的版本。卸载时请先在菜单栏退出 Apple Pay Window Helper，再将用户应用程序目录内的 Apple Pay Window Helper 1.0.2.app 拖到废纸篓。
