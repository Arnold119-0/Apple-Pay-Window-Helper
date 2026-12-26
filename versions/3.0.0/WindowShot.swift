import AppKit
import ScreenCaptureKit
import ImageIO
import UniformTypeIdentifiers

/// Image input is user initiated. Store a downsampled, re-encoded thumbnail,
/// never the file URL, metadata or any image captured during a transaction.
struct PetReference {
    let thumbnail: CGImage
    let matcher: PetMatcher
    private static let directory = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("WindowHelper-Vision",isDirectory:true)
    private static var path:URL { directory.appendingPathComponent("reference.png") }
    init?(file:URL) {
        guard file.isFileURL, let size = try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize,
              size > 0, size <= 24_000_000,
              let src = CGImageSourceCreateWithURL(file as CFURL,nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [String:Any],
              let w = props[kCGImagePropertyPixelWidth as String] as? Int,
              let h = props[kCGImagePropertyPixelHeight as String] as? Int,
              (24...4096).contains(w), (24...4096).contains(h),
              max(w,h) <= 4 * min(w,h) else { return nil }
        let opts:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true, kCGImageSourceThumbnailMaxPixelSize:384]
        guard let img=CGImageSourceCreateThumbnailAtIndex(src,0,opts as CFDictionary),
              let match = PetMatcher(reference:img) else { return nil }
        thumbnail=img
        matcher=match
    }
    static func existing() -> PetReference? { PetReference(file:path) }
    func save() throws {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest,thumbnail,nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at:Self.directory,withIntermediateDirectories:true,
            attributes:[.posixPermissions:0o700])
        try (data as Data).write(to:Self.path,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:Self.path.path)
    }
    static func forget() throws {
        if FileManager.default.fileExists(atPath:path.path) { try FileManager.default.removeItem(at:path) }
    }
}

enum ShotResult {
    case found(CGRect)
    case failed(String)
}

enum WindowShot {
    // Preserve the transparent area of the *one* selected panel. Ignore
    // cropping at screen edges so its local coordinates stay well-defined.
    static func take(_ box:FloatBox, matcher:PetMatcher,
                     valid:@escaping ()->Bool,
                     done:@escaping (ShotResult)->Void) {
        guard CGPreflightScreenCaptureAccess() else { done(.failed("未获录屏授权"));return }
        guard valid() else { done(.failed("窗口正在变化"));return }
        SCShareableContent.getExcludingDesktopWindows(true,onScreenWindowsOnly:true) { content,_ in
            DispatchQueue.main.async {
                guard valid() else { return }
                guard let w = content?.windows.first(where:{
                    $0.windowID == box.number && $0.owningApplication?.processID == box.owner &&
                    $0.owningApplication?.bundleIdentifier == "com.openai.codex" &&
                    $0.windowLayer > 0 && $0.isOnScreen && nearly($0.frame,box.frame,tolerance:1)
                }) else { done(.failed("悬浮窗已变化或无法截取")); return }
                let filter = SCContentFilter(desktopIndependentWindow:w)
                let cfg = SCStreamConfiguration()
                cfg.ignoreShadowsSingleWindow=true
                cfg.ignoreGlobalClipSingleWindow=true
                cfg.includeChildWindows=false
                cfg.shouldBeOpaque=false
                cfg.showsCursor=false
                cfg.capturesAudio=false
                cfg.captureMicrophone=false
                cfg.backgroundColor = CGColor.clear
                let factor = min(1,1900/max(box.frame.width,box.frame.height))
                cfg.width = Int((box.frame.width*factor).rounded())
                cfg.height = Int((box.frame.height*factor).rounded())
                guard cfg.width > 20, cfg.height > 20, valid(), CGPreflightScreenCaptureAccess() else {
                    done(.failed("无法读取该悬浮窗")); return
                }
                SCScreenshotManager.captureImage(contentFilter:filter,configuration:cfg) { image,_ in
                    guard let image else {
                        DispatchQueue.main.async { done(.failed("悬浮窗截取失败")) }
                        return
                    }
                    DispatchQueue.global(qos:.userInitiated).async {
                        let bounds = autoreleasepool { () -> CGRect? in
                            guard let pixels=matcher.locate(in:image) else { return nil }
                            return OverlayGeometry.global(pixels:pixels,width:image.width,height:image.height,window:box.frame)
                        }
                        DispatchQueue.main.async {
                            if let bounds { done(.found(bounds)) }
                            else { done(.failed("未可靠匹配宠物轮廓")) }
                        }
                    }
                }
            }
        }
    }
}
