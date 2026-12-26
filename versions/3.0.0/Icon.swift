import AppKit
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let d = base * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:d,pixelsHigh:d,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let tr = AffineTransform(scale:CGFloat(d)/1024.0)
        (tr as NSAffineTransform).concat()
        let tile = NSBezierPath(roundedRect:NSRect(x:90,y:90,width:844,height:844), xRadius:202,yRadius:202)
        NSGradient(starting: NSColor(srgbRed:0.06,green:0.15,blue:0.27,alpha:1), ending: NSColor(srgbRed:0.12,green:0.39,blue:0.45,alpha:1))!.draw(in:tile,angle:75)
        NSColor(srgbRed:0.78,green:1,blue:0.9,alpha:1).setFill()
        let pad = NSBezierPath()
        pad.move(to:NSPoint(x:512,y:570))
        pad.curve(to:NSPoint(x:300,y:327),controlPoint1:NSPoint(x:400,y:570),controlPoint2:NSPoint(x:300,y:407))
        pad.curve(to:NSPoint(x:512,y:262),controlPoint1:NSPoint(x:300,y:200),controlPoint2:NSPoint(x:422,y:262))
        pad.curve(to:NSPoint(x:724,y:327),controlPoint1:NSPoint(x:602,y:262),controlPoint2:NSPoint(x:724,y:200))
        pad.curve(to:NSPoint(x:512,y:570),controlPoint1:NSPoint(x:724,y:407),controlPoint2:NSPoint(x:624,y:570))
        pad.close();pad.fill()
        for (x,y) in [(288,563),(431,693),(593,693),(736,563)] {
            NSBezierPath(ovalIn:NSRect(x:x-64,y:y-81,width:128,height:162)).fill()
        }
        NSColor(srgbRed:0.08,green:0.25,blue:0.34,alpha:1).setFill()
        for x in [445,535] { NSBezierPath(roundedRect:NSRect(x:x,y:332,width:44,height:134),xRadius:18,yRadius:18).fill() }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(base)x\(base)" + (scale == 1 ? "" : "@2x") + ".png"
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(name))
    }
}

func be(_ n: Int) -> Data {
    var length = UInt32(n).bigEndian
    return withUnsafeBytes(of: &length) { Data($0) }
}
let map = [("icp4","16x16"),("ic11","16x16@2x"),("icp5","32x32"),("ic12","32x32@2x"),
           ("ic07","128x128"),("ic13","128x128@2x"),("ic08","256x256"),("ic14","256x256@2x"),
           ("ic09","512x512"),("ic10","512x512@2x")]
let folder = URL(fileURLWithPath:CommandLine.arguments[1])
var payload = Data()
for (tag, file) in map {
    let png = try Data(contentsOf: folder.appendingPathComponent("icon_" + file + ".png"))
    payload.append(Data(tag.utf8)); payload.append(be(8 + png.count)); payload.append(png)
}
let icon = Data("icns".utf8) + be(8 + payload.count) + payload
try icon.write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
