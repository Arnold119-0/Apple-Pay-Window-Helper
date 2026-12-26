import AppKit
import UniformTypeIdentifiers

extension App {
    var blockedByOld: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier:"io.github.Arnold119-0.WindowHelper.AX.Safari23")
            .contains(where:{!$0.isTerminated})
    }
    var configuring: Bool { picking || locating }
    var busy:Bool { session.busy || flow.outstanding || configuring }
    var setUp: Bool { reference != nil && locator.hasPin && trusted && screenAllowed && !older }
    var ready:Bool { setUp && !paused && !busy && stream != nil && !error }
    var headline:String {
        if session.mode == .retry { return "等待恢复 Safari" }
        if locating { return "请把鼠标停在 Dot 上" }
        if flow.outstanding { return "正在本机匹配 Dot" }
        switch session.mode {
        case .preview: return "试运行 · 剩余 \(session.remaining(now)) 秒"
        case .armed: return "提前避让 · 剩余 \(session.remaining(now)) 秒"
        case .payment: return "Apple Pay 已打开"
        case .closing: return "正在恢复 Safari"
        default: break
        }
        if reference == nil { return "先选一张 Dot 的局部截图" }
        if !locator.hasPin { return "接下来，定位 Dot 悬浮窗" }
        if !trusted || !screenAllowed { return "请检查两项系统权限" }
        if older { return "2.3 仍在运行，3.0 正在待命" }
        if error { return "监听中断，请重新连接" }
        if paused { return "自动避让已暂停" }
        return stream == nil ? "准备中" : "Safari 自动避让已开启"
    }
    var hint:String {
        if locating { return "请停留 3 秒，不用点击。仅记录这一个 ChatGPT 悬浮窗口的编号。" }
        if reference == nil { return "用 ⇧⌘4 框住一只完整的 Dot，四周留少量干净背景。选择这张截图后，仅在本机保存缩略图。" }
        if !locator.hasPin { return "点「定位 Dot」，马上把鼠标停在宠物身上 3 秒。更换宠物窗口后，请重新定位。" }
        if !trusted || !screenAllowed { return "辅助功能用于移动 Safari。录屏权限用于截取已定位的 Dot 窗口。按系统提示操作，必要时重新打开 3.0。" }
        if older { return "请在 2.3 控制窗口中点「退出工具」。3.0 会在退出后自动接管，两个版本不会一起调整窗口。" }
        if session.mode == .armed { return "兼容模式按整个悬浮窗避让。60 秒内回到同一 Safari 窗口打开 Apple Pay，超时自动还原。" }
        return "上半屏只从顶部收窄，底边与宽度不变。若仍看不到触控 ID，取消付款后可先点「提前避让」。"
    }
    func refresh() {
        let oldTrusted = trusted
        trusted=AXIsProcessTrusted()
        older=blockedByOld
        if reference != nil && !session.busy { screenAllowed=CGPreflightScreenCaptureAccess() }
        if !oldTrusted && trusted && session.mode == .retry { session.release(now) }
        if !setUp || sleeping || paused || quitting {
            if stream != nil || flow.outstanding { stop() }
        } else if stream == nil && !error && !busy { listen() }
        update()
    }
    @objc func chooseFile() {
        guard !busy, let panel else { return }
        picking=true; info="只选择宠物局部截图，不要选择整个屏幕。"; update()
        let picker=NSOpenPanel()
        picker.title="选择 Dot 的参考截图"
        picker.message="请选择单只 Dot 的局部图片。参考缩略图只保存在这台 Mac，付款时的画面不会保存。"
        picker.allowedContentTypes=[.png,.jpeg,.heic,.tiff]
        picker.allowsMultipleSelection=false
        picker.canChooseDirectories=false
        picker.prompt="用作参考图"
        picker.beginSheetModal(for:panel.window) { [weak self] response in
            guard let self else { return }
            defer { self.picking=false; self.refresh() }
            guard response == .OK, let url=picker.url else { self.info="未更改参考图。";return }
            guard let ref=PetReference(file:url) else {
                self.info="图片不适合匹配，请选择清晰的单只宠物局部截图。"; return
            }
            do {
                try ref.save()
                self.reference=ref
                self.locator.clearPin()
                self.info="参考图已保存到本机。请定位宠物所在的窗口。"
            } catch { self.info="未能保存参考图，请检查磁盘空间或目录权限。" }
        }
    }
    @objc func forget() {
        guard !busy else { return }
        do {
            try PetReference.forget()
            reference=nil; locator.clearPin(); info="已移除本机参考缩略图。原图未改动。"
        } catch { info="未能移除本机参考图。" }
        refresh()
    }
    @objc func askScreen() {
        guard !busy,reference != nil else { return }
        screenAllowed=CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        if !screenAllowed { info="请在系统设置的「录屏与系统录音」中允许 3.0，完成后按提示重启。" }
        refresh()
    }
    @objc func preview() {
        guard ready else { return }
        begin(VisionFlow.preview)
    }
    @objc func arm() {
        guard ready, !blockedByOld, let box=locator.selected() else { return }
        if case .window(let host) = SafariTarget.prepare(automatic:false,locator:locator) {
            choice=host.makePlan(box,outline:nil,automatic:false)
            info="兼容模式 · 按整个悬浮窗口提前避让"
            session.start(.armed,now:now)
            choice = .skip("等待下次操作")
        } else { info="请先打开本桌面上的普通 Safari 窗口。" }
        update()
    }
    func signal(_ event:PayEvent,_ id:Int) {
        guard !quitting, !paused, !sleeping, !configuring else { return }
        if event == .start {
            if flow.source == VisionFlow.preview { abandon() }
            if session.busy {
                if session.mode != .payment && session.mode != .retry { session.event(.start,now:now,source:id) }
                return
            }
            if flow.source == nil { begin(id) }
            return
        }
        if flow.source != nil {
            let awaiting = flow.outstanding
            let deliver=flow.forward(event,source:id)
            if awaiting && !flow.outstanding { info="付款窗口已关闭，本次未调整。" }
            if !flow.outstanding { pendingHost=nil; pendingBox=nil }
            if !deliver { return }
        }
        session.event(event,now:now,source:id)
    }
    func abandon() {
        flow.reset(); pendingHost=nil; pendingBox=nil
    }
    func begin(_ id:Int) {
        guard setUp, !blockedByOld, !session.busy, !configuring, !paused,
              flow.start(id,now:now) != nil else { return }
        info="正在检查 Safari 和已定位的悬浮窗…"
        advance(); update()
    }
    func advance() {
        guard let ticket=flow.token,let id=flow.source else { return }
        if let result=flow.expire(now) {
            deliver(result,.failed("识别超时"));return
        }
        guard !flow.issued,let ref=reference else { return }
        let automatic = id != VisionFlow.preview
        switch SafariTarget.prepare(automatic:automatic,locator:locator) {
        case .wait(let why):
            info=why
        case .skip(let why):
            if let result=flow.finish(ticket,now:now) { deliver(result,.failed(why)) }
        case .window(let host):
            guard let b=locator.selected() else {
                info=locator.label; abandon();return
            }
            guard !host.dragging, flow.valid(ticket,now:now), flow.markIssued(ticket) else { return }
            pendingHost=host; pendingBox=b
            guard CGPreflightScreenCaptureAccess() else {
                screenAllowed=false; abandon(); info="录屏权限已关闭。"; return
            }
            info="仅截取已定位的悬浮窗一次"
            WindowShot.take(b,matcher:ref.matcher,valid:{ [weak self] in
                guard let self else { return false }
                return self.flow.valid(ticket,now:self.now) && !self.paused && !self.quitting &&
                    !self.blockedByOld && self.locator.same(b) && host.unchanged(automatic)
            },done:{ [weak self] result in
                guard let self,let pair=self.flow.finish(ticket,now:self.now) else { return }
                self.deliver(pair,result)
                self.update()
            })
        }
    }
    func deliver(_ pair:(Int,PayEvent?),_ result:ShotResult) {
        let (id,flag)=pair
        let automatic=id != VisionFlow.preview
        defer { pendingHost=nil;pendingBox=nil }
        guard !quitting,!paused,!sleeping,!blockedByOld,!session.busy else { abandon();return }
        let outline:CGRect?
        switch result {
        case .found(let frame): outline=frame;info="本机匹配 · \(dims(frame)) 点 · 预留 20 像素"
        case .failed(let why): outline=nil;info=why
        }
        if let host=pendingHost,let box=pendingBox,outline != nil || useFallback {
            choice=host.makePlan(box,outline:outline,automatic:automatic)
            if outline == nil { info += " · 已改用整窗避让" }
        } else {
            choice = .skip("本次未调整。可重新定位或选择「提前避让」。")
        }
        if automatic {
            session.event(.start,now:now,source:id)
            if let flag { session.event(flag,now:now,source:id) }
        } else { session.start(.preview,now:now) }
    }
    @objc func fallback() {
        guard !busy else { return }
        useFallback.toggle()
        UserDefaults.standard.set(useFallback,forKey:"fullWindowFallback")
        update()
    }
}
