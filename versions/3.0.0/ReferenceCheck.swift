import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Standalone import checks. All inputs are drawn in memory and written to a private temporary folder.
@main
private enum ReferenceCheck {
    private static func image(_ width: Int, _ height: Int, pets: [CGRect],
                              background: Bool = false, decoy: Bool = false) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        context.clear(canvas)
        context.setShouldAntialias(false)
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        if background {
            context.setFillColor(red: 0.93, green: 0.91, blue: 0.85, alpha: 1)
            context.fill(canvas)
        }
        for box in pets {
            context.saveGState()
            context.translateBy(x: box.minX, y: box.minY)
            context.scaleBy(x: box.width / 32, y: box.height / 28)
            let orange = CGColor(red: 0.94, green: 0.47, blue: 0.14, alpha: 1)
            let blue = CGColor(red: 0.19, green: 0.26, blue: 0.52, alpha: 1)
            context.setFillColor(decoy ? blue : orange)
            context.fill(CGRect(x: 3, y: 4, width: 26, height: 20))
            context.fill(CGRect(x: 0, y: 10, width: 32, height: 8))
            for x in [4, 22] { context.fill(CGRect(x: x, y: 0, width: 5, height: 6)) }
            context.setFillColor(decoy ? orange : blue)
            for x in [4, 19] { context.fill(CGRect(x: x, y: 19, width: 9, height: 9)) }
            context.setFillColor(gray: 0.08, alpha: 1)
            for x in [8, 20] { context.fill(CGRect(x: x, y: 9, width: 4, height: 4)) }
            context.setFillColor(red: 1, green: 0.90, blue: 0.63, alpha: 1)
            context.fill(CGRect(x: 12, y: 15, width: 8, height: 3))
            context.restoreGState()
        }
        return context.makeImage()!
    }

    private static func png(_ image: CGImage) -> Data {
        let bytes = NSMutableData()
        let dest = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        precondition(CGImageDestinationFinalize(dest))
        return bytes as Data
    }

    final class SampleWindow:BrowserWindow {
        var frame:CGRect
        init(_ f:CGRect) { frame=f }
        var stagedWrites:Bool { true }
        func read()->WindowState { .ready(frame) }
        func currentPaymentHost()->Bool { true }
        func stillOverlaps(_ original:CGRect,dot:CGRect)->Bool { !original.intersection(dot).isEmpty }
        func setSize(_ size:CGSize)->Bool { frame.size=size; return true }
        func setOrigin(_ point:CGPoint)->Bool { frame.origin=point; return true }
    }
    static func main() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("ReferenceCheck-\(UUID())", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        var inputs = Set<String>()
        func read(_ name: String, _ bytes: Data) throws -> PetReference? {
            let file = dir.appendingPathComponent(name)
            try bytes.write(to: file, options: .withoutOverwriting)
            try fm.setAttributes([.posixPermissions: 0o400], ofItemAtPath: file.path)
            inputs.insert(name)
            let before = try file.resourceValues(forKeys: [.contentModificationDateKey])
            let reference = PetReference(file: file)
            let after = try file.resourceValues(forKeys: [.contentModificationDateKey])
            let unchanged = try Data(contentsOf: file) == bytes
            let files = try fm.contentsOfDirectory(atPath: dir.path)
            precondition(unchanged && before.contentModificationDate == after.contentModificationDate,
                         "Input was modified: \(name)")
            precondition(Set(files) == inputs, "Unexpected output in input folder: \(name)")
            return reference
        }

        let target = CGRect(x: 217, y: 63, width: 160, height: 140)
        let live = image(500, 300, pets: [target])
        let decoy = image(500, 300, pets: [target], decoy: true)
        let ambiguous = image(500, 300, pets: [target, target.offsetBy(dx: -200, dy: 31)])
        let opaque = image(500, 300, pets: [target], background: true)
        func accept(_ name: String, _ bytes: Data, _ width: Int, _ height: Int) throws {
            guard let ref = try read(name, bytes) else { fatalError("Rejected \(name)") }
            precondition(ref.thumbnail.width == width && ref.thumbnail.height == height, name)
            precondition(max(width, height) <= 384, name)
            for matcher in [ref.matcher, PetMatcher(reference: ref.thumbnail)!] {
                precondition(matcher.locate(in: live) == target, "Wrong bounds for \(name)")
                precondition(matcher.locate(in: decoy) == nil, "Wrong color accepted for \(name)")
                precondition(matcher.locate(in: ambiguous) == nil, "Ambiguous match for \(name)")
                precondition(matcher.locate(in: opaque) == nil, "Opaque panel accepted for \(name)")
            }
        }
        func reject(_ name: String, _ bytes: Data) throws {
            let result = try read(name, bytes)
            precondition(result == nil, "Accepted \(name)")
        }

        let transparent = png(image(144, 128, pets: [CGRect(x: 8, y: 8, width: 128, height: 112)]))
        try accept("transparent.png", transparent, 144, 128)
        let crop = image(108, 96, pets: [CGRect(x: 6, y: 6, width: 96, height: 84)], background: true)
        try accept("tight-crop.png", png(crop), 108, 96)
        let ref=PetReference(file:dir.appendingPathComponent("tight-crop.png"))!
        for close in [PayEvent.cancel,.success,.stop] {
            let f=VisionFlow()
            let ticket=f.start(42,now:0)!
            precondition(f.markIssued(ticket))
            let match=ref.matcher.locate(in:live)!
            let outline=OverlayGeometry.global(pixels:match,width:500,height:300,
                window:CGRect(x:-200,y:10,width:500,height:300))!
            precondition(outline == CGRect(x:17,y:73,width:160,height:140))
            let start=CGRect(x:0,y:33,width:1512,height:879)
            let end=Layout.preferred(original:start,dot:outline,visible:start,scale:2)!
            precondition(end == CGRect(x:0,y:223,width:1512,height:689))
            let w=SampleWindow(start)
            let s=Session { _ in .use(Plan(window:w,original:start,desired:end,dot:outline.insetBy(dx:-10,dy:-10))) }
            precondition(f.finish(ticket,now:0.15)?.0 == 42)
            s.event(.start,now:0.15,source:42)
            s.tick(0.4);s.tick(0.7)
            precondition(w.frame == end && w.frame.maxY == start.maxY)
            precondition(f.forward(close,source:42))
            s.event(close,now:1,source:42)
            if close == .cancel { w.frame.origin = start.origin }
            for i in 1...40 { s.tick(1+Double(i)/10) }
            precondition(w.frame==start && !s.busy && s.restore.contains("已确认恢复"))
        }
        print("Integration: reference → match → 20px top clearance → Safari simulation → cancel/success/stop OK.")
        let edge = image(384, 336, pets: [CGRect(x: 32, y: 28, width: 320, height: 280)])
        try accept("boundary.png", png(edge), 384, 336)
        let wide = image(1152, 1008, pets: [CGRect(x: 64, y: 56, width: 1024, height: 896)])
        try accept("large-wide.png", png(wide), 384, 336)
        let tall = image(576, 768, pets: [CGRect(x: 32, y: 160, width: 512, height: 448)], background: true)
        try accept("large-tall.png", png(tall), 288, 384)

        try reject("empty.png", Data())
        try reject("broken.png", Data("invalid PNG content".utf8))
        try reject("truncated.png", transparent.prefix(16))
        try reject("small.png", png(image(23, 23, pets: [CGRect(x: 1, y: 1, width: 21, height: 20)])))
        try reject("blank.png", png(image(128, 128, pets: [])))
        try reject("flat.png", png(image(128, 128, pets: [], background: true)))
        try reject("too-wide.png", png(image(401, 100, pets: [CGRect(x: 80, y: 8, width: 240, height: 84)])))
        let huge = image(4097, 1025, pets: [CGRect(x: 700, y: 50, width: 2700, height: 925)])
        try reject("too-many-pixels.png", png(huge))
        var padded = transparent
        padded.count = 24_000_001
        try reject("too-many-bytes.png", padded)
        print("Reference checks passed: \(inputs.count) read-only synthetic imports, thumbnail sizes and matcher results.")
    }
}
