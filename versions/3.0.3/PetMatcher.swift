import CoreGraphics
import Foundation

/// All coordinates, including results, are top-left pixel coordinates.
/// Use a tight, upright crop of one pet. The live image must preserve alpha.
struct PetMatcher {
    private static let n = 32
    private let template: [UInt32]
    private let masked: Bool
    private let aspect: Double
    private let plain: Bool

    private struct Raster {
        let w: Int, h: Int
        var pixels: [UInt32]
        init?(_ image: CGImage, limit: Int) {
            let width = image.width, height = image.height
            guard width >= 16, height >= 16, width <= 16384, height <= 16384,
                  width * height <= 40_000_000, !image.isMask else { return nil }
            let scale = min(1, sqrt(Double(limit) / Double(width * height)))
            let x = Int((Double(width) * scale).rounded()), y = Int((Double(height) * scale).rounded())
            guard x >= 16, y >= 16 else { return nil }
            w = x; h = y
            var data = [UInt32](repeating: 0, count: x*y)
            let ok = data.withUnsafeMutableBytes { raw -> Bool in
                guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
                      let ctx = CGContext(data: raw.baseAddress, width: x, height: y,
                                          bitsPerComponent: 8, bytesPerRow: 4*x, space: cs,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue |
                                          CGBitmapInfo.byteOrder32Little.rawValue) else { return false }
                ctx.interpolationQuality = .low
                ctx.setBlendMode(.copy)
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: x, height: y))
                return true
            }
            guard ok else { return nil }
            pixels = data
        }

        // Infer a flat background from the perimeter only. Remove just pixels
        // connected to the edge so matching colors inside the face survive.
        mutating func removeBackground() -> Bool {
            let edge = Array(0..<w) + Array((h-1)*w..<h*w) +
                (1..<(h-1)).flatMap { [$0*w, $0*w+w-1] }
            let transparent = edge.filter { pixels[$0] >> 24 < 80 }.count
            if transparent * 5 >= edge.count { return true }
            let samples = stride(from: 0, to: edge.count, by: max(1,edge.count/32))
                .map { pixels[edge[$0]] }
            var count = 0, key: UInt32 = 0
            for c in samples {
                let votes = samples.filter { PetMatcher.delta(c,$0) < 65 }.count
                if votes > count { count = votes; key = c }
            }
            guard count * 5 >= samples.count * 3 else { return false }
            var queue = [Int]()
            func push(_ i: Int) {
                if pixels[i] != 0 && PetMatcher.delta(pixels[i],key) < 90 {
                    pixels[i] = 0
                    queue.append(i)
                }
            }
            for i in edge { push(i) }
            var j = 0
            while j < queue.count {
                let i = queue[j]; j += 1
                if i%w > 0 { push(i-1) }
                if i%w+1 < w { push(i+1) }
                if i >= w { push(i-w) }
                if i+w < w*h { push(i+w) }
            }
            return true
        }

        func thumbnail(_ box: CGRect) -> [UInt32] {
            let n = PetMatcher.n
            var result = [UInt32](repeating: 0, count: n*n)
            for y in 0..<n {
                let row = (Int(box.minY) + (2*y+1)*Int(box.height)/(2*n))*w
                for x in 0..<n {
                    let p = pixels[row + Int(box.minX) + (2*x+1)*Int(box.width)/(2*n)]
                    if p >> 24 >= 136 { result[y*n+x] = p }
                }
            }
            return result
        }

        func components() -> [CGRect] {
            // An opaque window has no reliable segmentation signal. Reject it
            // before allocating the flood-fill queue for the whole window.
            let minimumClear = (pixels.count + 24)/25
            var clear = 0
            for pixel in pixels where pixel >> 24 < 64 {
                clear += 1
                if clear >= minimumClear { break }
            }
            guard clear >= minimumClear else { return [] }
            var seen = [Bool](repeating: false, count: pixels.count)
            var queue = [Int]()
            var boxes = [CGRect]()
            for start in pixels.indices {
                if seen[start] || pixels[start] >> 24 < 136 { continue }
                queue.removeAll(keepingCapacity: true)
                queue.append(start)
                seen[start] = true
                var loX = w, loY = h, hiX = 0, hiY = 0, j = 0, solid = 0
                while j < queue.count {
                    let i = queue[j]; j += 1
                    let x = i%w, y = i/w
                    loX = min(loX,x); hiX = max(hiX,x)
                    loY = min(loY,y); hiY = max(hiY,y)
                    if pixels[i] >> 24 >= 205 { solid += 1 }
                    for row in max(0,y-1)...min(h-1,y+1) {
                        for k in (row*w+max(0,x-1))...(row*w+min(w-1,x+1)) {
                            if !seen[k] && pixels[k] >> 24 >= 136 {
                                seen[k] = true; queue.append(k)
                            }
                        }
                    }
                }
                if solid >= 6 && solid*3 >= queue.count {
                    boxes.append(CGRect(x:loX,y:loY,width:hiX-loX+1,height:hiY-loY+1))
                    if boxes.count > 2048 { return [] }
                }
            }
            return boxes.sorted { $0.width*$0.height > $1.width*$1.height }
        }
    }

    @inline(__always)
    private static func delta(_ a: UInt32, _ b: UInt32) -> Int {
        abs(Int(a & 255)-Int(b & 255)) + abs(Int((a>>8) & 255)-Int((b>>8) & 255)) +
        abs(Int((a>>16) & 255)-Int((b>>16) & 255))
    }

    init?(reference: CGImage) {
        guard var r = Raster(reference, limit: 360_000) else { return nil }
        let known = r.removeBackground()
        // A reference made while hovering can contain a separate, centered
        // control strip below the pet. Drop only a clearly detached strip.
        if known {
            let parts=r.components().filter { $0.width>=12 && $0.height>=12 }
            if parts.count==2 {
                let ordered=parts.sorted { $0.minY < $1.minY }
                let pet=ordered[0], bar=ordered[1]
                if pet.width>=28, pet.height>=28, bar.minY>pet.maxY+2,
                   bar.minY-pet.maxY < 0.38*pet.height,
                   bar.width >= 1.85*bar.height, bar.height <= pet.height*0.65,
                   bar.width >= 0.4*pet.width, bar.width <= 1.4*pet.width,
                   abs(bar.midX-pet.midX)<0.15*pet.width {
                    for i in Int(bar.minY)*r.w..<r.pixels.count { r.pixels[i]=0 }
                }
            }
        }
        var l = r.w, t = r.h, b = 0, right = 0, count = 0
        for i in r.pixels.indices where r.pixels[i] >> 24 >= 136 {
            let x = i%r.w, y = i/r.w
            l = min(l,x); right = max(right,x); t = min(t,y); b = max(b,y); count += 1
        }
        guard right-l >= 11, b-t >= 11, count >= r.pixels.count/12 else { return nil }
        let area = CGRect(x:l,y:t,width:right-l+1,height:b-t+1)
        let thumb = r.thumbnail(area)
        let fg = thumb.filter { $0 != 0 }
        guard fg.count >= 128 else { return nil }
        let sample = fg[fg.count/2]
        let flat = fg.filter { Self.delta($0,sample) >= 100 }.count*16 < fg.count
        guard !flat || (known && fg.count < 930) else { return nil }
        template = thumb
        masked = known
        aspect = area.width/area.height
        plain = flat
    }

    // Compare spatially aligned color and silhouette. The unsegmented crop
    // may have background around the subject, so fit several inset scales.
    private func score(_ live: [UInt32]) -> Double {
        let n = Self.n
        if !masked {
            // Do not let an unrelated solid control match a flat patch of a
            // cluttered reference. There is no silhouette to verify in it.
            let visible = live.filter { $0 != 0 }
            guard visible.count >= 100 else { return 0 }
            let center = visible[visible.count/2]
            guard visible.filter({ Self.delta($0,center) >= 90 }).count * 20 >= visible.count else { return 0 }
        }
        var best = 0.0
        let scales = masked ? [32,30,34] : [32,29,26,23,20]
        let foreground = template.filter { $0 != 0 }.count
        for side in scales {
            for dy in [-2,0,2] {
                for dx in [-2,0,2] {
                    var common = 0, total = 0, sum = 0
                    for y in 0..<n {
                        let v = (n-side)/2 + (2*y+1)*side/(2*n) + dy
                        for x in 0..<n {
                            let c = live[y*n+x]
                            if c == 0 { continue }
                            total += 1
                            let u = (n-side)/2 + (2*x+1)*side/(2*n) + dx
                            if u < 0 || u >= n || v < 0 || v >= n { continue }
                            let a = template[v*n+u]
                            if a == 0 { continue }
                            common += 1
                            sum += max(0,180-Self.delta(a,c))
                        }
                    }
                    guard common >= 100, common*5 >= total*3 else { continue }
                    let color = Double(sum)/Double(common*180)
                    let dice = min(1,Double(2*common)/Double(total+foreground*n*n/(side*side)))
                    if masked && dice < (plain ? 0.93 : 0.68) { continue }
                    let value = masked ? 0.72*color + 0.28*dice : color*Double(common)/Double(total)
                    best = max(best,value)
                }
            }
        }
        return best
    }

    func locate(in image: CGImage) -> CGRect? {
        guard image.alphaInfo != .none, image.alphaInfo != .noneSkipFirst,
              image.alphaInfo != .noneSkipLast, let r = Raster(image,limit:1_600_000) else { return nil }
        let boxes = r.components()
        var candidates = [CGRect]()
        func add(_ box: CGRect) {
            let ratio = box.width / box.height / aspect
            guard box.width >= 14, box.height >= 14, ratio >= 0.61, ratio <= 1.64,
                  !candidates.contains(box) else { return }
            candidates.append(box)
        }
        for base in boxes where min(base.width,base.height) >= 10 {
            add(base)
            var group = base
            let gap = max(4,max(base.width,base.height)*0.20)
            let reach = base.insetBy(dx:-gap,dy:-gap)
            for part in boxes where part != base && reach.intersects(part) &&
                    part.width*part.height <= base.width*base.height {
                if base.contains(part) { continue }
                group = group.union(part)
            }
            add(group)
            if candidates.count > 72 { return nil }
        }
        let threshold: Double = masked ? (plain ? 0.91 : 0.74) : 0.81
        let margin = 0.045
        var hits = [(CGRect,Double)]()
        for box in candidates {
            let value = score(r.thumbnail(box))
            if value >= threshold - margin { hits.append((box,value)) }
        }
        guard let best = hits.max(by: { $0.1 < $1.1 }), best.1 >= threshold else { return nil }
        for (box,value) in hits where best.1-value < margin {
            let common = box.intersection(best.0)
            if common.isNull || common.width*common.height < 0.55*min(box.width*box.height,best.0.width*best.0.height) {
                return nil
            }
        }
        let sx = Double(image.width)/Double(r.w), sy = Double(image.height)/Double(r.h)
        return CGRect(x:best.0.minX*sx,y:best.0.minY*sy,
                      width:best.0.width*sx,height:best.0.height*sy).integral
    }
}
