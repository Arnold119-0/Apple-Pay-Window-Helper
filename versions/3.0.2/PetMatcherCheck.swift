import CoreGraphics
import Foundation

// Compile separately from the app:
// swiftc -O -warnings-as-errors PetMatcher.swift PetMatcherCheck.swift -o /tmp/PetMatcherCheck
@main
private enum PetMatcherCheck {
    struct Canvas {
        let w: Int, h: Int
        var rgba: [UInt32]
        init(_ width: Int, _ height: Int, _ fill: UInt32 = 0) {
            w = width; h = height
            rgba = Array(repeating: fill, count: w*h)
        }
        mutating func rect(_ x: Int,_ y: Int,_ width: Int,_ height: Int,_ color: UInt32) {
            for row in y..<(y+height) {
                for i in (row*w+x)..<(row*w+x+width) { rgba[i] = color }
            }
        }
        mutating func pet(_ x: Int, _ y: Int, _ scale: Int,
                          blink: Bool = false, decoy: Bool = false, spot: Bool = true) {
            func shade(_ a: UInt32,_ b: UInt32) -> UInt32 { decoy ? b : a }
            let coat = shade(0xffef7923,0xff304284)
            let feet = shade(0xff304284,0xffef7923)
            let s = scale
            rect(x+3*s,y+4*s,26*s,20*s,coat)
            rect(x+4*s,y,5*s,6*s,coat)
            rect(x+22*s,y,5*s,6*s,coat)
            rect(x,y+10*s,32*s,8*s,coat)
            rect(x+4*s,y+19*s,9*s,9*s,feet)
            rect(x+19*s,y+19*s,9*s,9*s,feet)
            for k in [8,20] { rect(x+k*s,y+9*s,4*s,blink ? s : 4*s,0xff161616) }
            rect(x+12*s,y+15*s,8*s,3*s,0xffffe6a0)
            if spot { rect(x+33*s,y+3*s,3*s,3*s,0xff55bb33) }
        }
        var image: CGImage {
            let bytes = rgba.withUnsafeBytes { Data($0) }
            return CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:4*w,
                space:CGColorSpace(name:CGColorSpace.sRGB)!,
                bitmapInfo:CGBitmapInfo(rawValue:CGBitmapInfo.byteOrder32Little.rawValue |
                    CGImageAlphaInfo.premultipliedFirst.rawValue),
                provider:CGDataProvider(data:bytes as CFData)!,decode:nil,
                shouldInterpolate:false,intent:.defaultIntent)!
        }
    }
    static func verify(_ found: CGRect?, _ expected: CGRect, line: Int = #line) {
        guard let found, abs(found.minX-expected.minX) <= 2, abs(found.minY-expected.minY) <= 2,
              abs(found.maxX-expected.maxX) <= 2, abs(found.maxY-expected.maxY) <= 2 else {
            fatalError("line \(line): expected \(expected), got \(String(describing:found))")
        }
    }
    static func main() {
        var ref = Canvas(128,108,0xffeee7dc)
        ref.pet(9,12,3)
        let matcher = PetMatcher(reference:ref.image)!
        var live = Canvas(720,580)
        live.rect(50,50,150,40,0xffee7812)
        live.pet(300,280,4,decoy:true)
        precondition(matcher.locate(in:live.image) == nil)
        live.rect(71,186,200,170,0x38000000)
        live.pet(80,193,5,blink:true)
        verify(matcher.locate(in:live.image), CGRect(x:80,y:193,width:180,height:140))
        var transparent = Canvas(94,72)
        transparent.pet(6,10,2)
        verify(PetMatcher(reference:transparent.image)!.locate(in:live.image),
               CGRect(x:80,y:193,width:180,height:140))
        live.pet(480,50,5,blink:true)
        precondition(matcher.locate(in:live.image) == nil)
        var opaque = Canvas(384,256,0xff333333)
        opaque.pet(72,18,5)
        precondition(matcher.locate(in:opaque.image) == nil)
        precondition(matcher.locate(in:Canvas(120,140).image) == nil)
        precondition(PetMatcher(reference:Canvas(100,100,0xff888888).image) == nil)
        precondition(PetMatcher(reference:Canvas(100,100).image) == nil)
        var noMark = Canvas(144,130,0xffcccccc)
        noMark.pet(8,8,4,spot:false)
        var justPet = Canvas(360,240)
        justPet.pet(10,34,3,spot:false)
        verify(PetMatcher(reference:noMark.image)!.locate(in:justPet.image),
               CGRect(x:10,y:34,width:96,height:84))
        var controls = Canvas(210,220,0xff2280a0)
        controls.pet(40,16,4,spot:false)
        controls.rect(34,146,140,69,0xffa8dcee)
        verify(PetMatcher(reference:controls.image)!.locate(in:justPet.image),
               CGRect(x:10,y:34,width:96,height:84))
        var textured = Canvas(160,132,0xff326312)
        for i in stride(from:0,to:160,by:8) { textured.rect(i,0,4,132,0xffccccee) }
        textured.pet(16,10,4,spot:false)
        verify(PetMatcher(reference:textured.image)!.locate(in:justPet.image),
               CGRect(x:10,y:34,width:96,height:84))
        var plain = Canvas(100,100)
        plain.rect(40,5,20,90,0xffe07020)
        plain.rect(5,40,90,20,0xffe07020)
        var shape = Canvas(200,320)
        shape.rect(60,212,90,90,0xffe07020)
        let cross = PetMatcher(reference:plain.image)!
        precondition(cross.locate(in:shape.image) == nil)
        shape.rect(55,11,20,90,0xffe07020)
        shape.rect(20,46,90,20,0xffe07020)
        verify(cross.locate(in:shape.image),CGRect(x:20,y:11,width:90,height:90))
        for side in [1000,2000] {
            var large = Canvas(side,side)
            large.pet(143,392,5,blink:true)
            for i in 0..<10 { large.rect(i*75,42,40,36,0xff4567bb) }
            let input = large.image
            let start = ProcessInfo.processInfo.systemUptime
            for _ in 0..<5 {
                verify(matcher.locate(in:input),CGRect(x:143,y:392,width:180,height:140))
            }
            print("\(side)×\(side): \(Int((ProcessInfo.processInfo.systemUptime-start)*200)) ms mean")
        }
        print("PetMatcher synthetic checks passed")
    }
}
