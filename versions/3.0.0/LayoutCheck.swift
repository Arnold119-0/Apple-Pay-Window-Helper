import Foundation
import CoreGraphics

@main
enum LayoutCheck {
    private static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    static func main() {
        let screen = rect(0, 25, 1440, 850)
        var cases = 0
        func check(_ original: CGRect, _ dot: CGRect, _ visible: CGRect, _ expected: CGRect?,
                   line: UInt = #line) {
            let result = Layout.fit(original: original, dot: dot, visible: visible)
            precondition(result == expected,
                         "Line \(line): expected \(String(describing: expected)), got \(String(describing: result))")
            cases += 1
        }
        func checkVisual(_ original: CGRect, _ dot: CGRect, _ visible: CGRect, _ scale: CGFloat,
                         _ expected: CGRect?, line: UInt = #line) {
            let result = Layout.visual(original: original, dot: dot, visible: visible, scale: scale)
            precondition(result == expected,
                         "Line \(line): expected \(String(describing: expected)), got \(String(describing: result))")
            cases += 1
        }
        func checkPreferred(_ original: CGRect, _ dot: CGRect, _ visible: CGRect, _ scale: CGFloat,
                            _ expected: CGRect?, line: UInt = #line) {
            let result = Layout.preferred(original: original, dot: dot, visible: visible, scale: scale)
            precondition(result == expected,
                         "Line \(line): expected \(String(describing: expected)), got \(String(describing: result))")
            cases += 1
        }

        check(screen, rect(1220, 125, 200, 480), screen, rect(0, 25, 1206, 850))
        check(screen, rect(5, 125, 200, 480), screen, rect(219, 25, 1221, 850))
        check(screen, rect(550, 40, 300, 170), screen, rect(0, 224, 1440, 651))
        check(screen, rect(550, 688, 300, 180), screen, rect(0, 25, 1440, 649))

        let secondary = rect(-1920, -1050, 1920, 1025)
        check(secondary, rect(-240, -575, 240, 300), secondary, rect(-1920, -1050, 1666, 1025))
        check(secondary, rect(-1925, -800, 200, 600), secondary, rect(-1711, -1050, 1711, 1025))
        check(rect(-20, -40, 1000, 800), rect(820, 10, 280, 830), screen, rect(0, 25, 806, 800))

        // Maximize area, then break ties by movement. A shift alone can be enough.
        let wide = rect(0, 0, 1600, 1000)
        check(wide, rect(1270, 740, 200, 150), wide, rect(0, 0, 1256, 1000))
        check(wide, rect(1150, 875, 200, 80), wide, rect(0, 0, 1600, 861))
        let centered = rect(900, 0, 200, 1000)
        let dual = rect(0, 0, 2000, 1000)
        check(rect(650, 100, 800, 800), centered, dual, rect(1114, 100, 800, 800))
        check(rect(550, 100, 800, 800), centered, dual, rect(86, 100, 800, 800))
        check(rect(500, 25, 600, 450), centered, screen, rect(286, 25, 600, 450))
        check(rect(500, 25, 530, 420), centered, screen, rect(356, 25, 530, 420))
        check(rect(500, 25, 529, 420), centered, screen, nil)
        check(rect(500, 25, 530, 419), centered, screen, nil)
        check(rect(0, 25, 600, 450), rect(590, 0, 850, 900), screen, nil)
        check(screen, rect(644, 0, 800, 900), screen, rect(0, 25, 630, 850))
        check(screen, rect(643, 0, 801, 900), screen, nil)
        check(screen, rect(0, 519, 1440, 400), screen, rect(0, 25, 1440, 480))
        check(screen, rect(0, 518, 1440, 400), screen, nil)

        // Touching, a sub-padding gap, or an unrelated screen must leave Safari alone.
        check(screen, rect(1440, 40, 100, 100), screen, nil)
        check(screen, rect(1441, 40, 100, 100), screen, nil)
        check(screen, centered, secondary, nil)
        check(screen, screen, screen, nil)
        for invalid in [CGRect.zero, .null, .infinite, rect(950, 50, -200, 300),
                        rect(.nan, 50, 300, 400), rect(900, 50, 400, .infinity)] {
            check(invalid, centered, screen, nil)
            check(screen, invalid, screen, nil)
            check(screen, centered, invalid, nil)
            checkVisual(invalid, centered, screen, 2, nil)
            checkVisual(screen, invalid, screen, 2, nil)
            checkVisual(screen, centered, invalid, 2, nil)
            checkPreferred(invalid, centered, screen, 2, nil)
            checkPreferred(screen, invalid, screen, 2, nil)
            checkPreferred(screen, centered, invalid, 2, nil)
        }

        // 20 physical pixels, rounding the gap up and the usable area inward.
        let right = rect(1220.5, 125, 200, 480)
        checkVisual(screen, right, screen, 1, rect(0, 25, 1200, 850))
        checkVisual(screen, right, screen, 1.5, rect(0, 25, 1206, 850))
        checkVisual(screen, right, screen, 2, rect(0, 25, 1210, 850))
        checkVisual(screen, right, screen, 3, rect(0, 25, 1213, 850))
        checkVisual(screen, rect(5.5, 125, 200, 480), screen, 2, rect(216, 25, 1224, 850))
        checkVisual(screen, rect(550, 40.5, 300, 170), screen, 2, rect(0, 221, 1440, 654))
        checkVisual(screen, rect(550, 688.5, 300, 180), screen, 2, rect(0, 25, 1440, 653))
        checkVisual(secondary, rect(-240.5, -575, 240, 300), secondary, 2, rect(-1920, -1050, 1669, 1025))
        checkVisual(secondary, rect(-1925.5, -800, 200, 600), secondary, 2, rect(-1715, -1050, 1715, 1025))
        checkVisual(secondary, rect(-1050, -1027.5, 390, 180), secondary, 2, rect(-1920, -837, 1920, 812))
        checkVisual(secondary, rect(-1050, -254.5, 390, 180), secondary, 2, rect(-1920, -1050, 1920, 785))

        // Check the gap before rounding. A one-pixel deficit still needs correction.
        checkVisual(rect(0, 25, 1210.5, 850), right, screen, 2, nil)
        checkVisual(rect(0, 25, 1210, 850), right, screen, 2, nil)
        checkVisual(rect(0, 25, 1211, 850), right, screen, 2, rect(0, 25, 1210, 850))
        checkVisual(rect(0, 25, 1200.5, 850), right, screen, 1, nil)
        checkVisual(rect(0, 25, 1210, 850), right, screen, 1, rect(0, 25, 1200, 850))
        checkVisual(screen, rect(1440, 40, 100, 100), screen, 2, nil)
        checkVisual(screen, centered, secondary, 2, nil)
        checkVisual(screen, screen, screen, 2, nil)
        checkVisual(rect(650, 100, 800, 800), centered, dual, 2, rect(1110, 100, 800, 800))
        checkVisual(rect(550, 100, 800, 800), centered, dual, 2, rect(90, 100, 800, 800))
        checkVisual(rect(500, 25, 530, 420), centered, screen, 2, rect(360, 25, 530, 420))
        checkVisual(screen, rect(640, 0, 800, 900), screen, 2, rect(0, 25, 630, 850))
        checkVisual(screen, rect(639.5, 0, 800, 900), screen, 2, nil)
        checkVisual(screen, rect(0, 515, 1440, 400), screen, 2, rect(0, 25, 1440, 480))
        checkVisual(screen, rect(0, 514.5, 1440, 400), screen, 2, nil)
        for scale in [CGFloat.zero, -1, .infinity, .nan, .leastNonzeroMagnitude] {
            checkVisual(screen, right, screen, scale, nil)
            checkPreferred(screen, rect(0, 35, 100, 180), screen, scale, nil)
        }

        // Both upper corners use the entire original width, even when a narrow
        // horizontal cut would have left more area available.
        let topLeft = rect(0, 35, 100, 180)
        checkPreferred(screen, topLeft, screen, 2, rect(0, 225, 1440, 650))
        checkPreferred(screen, rect(1380, 35.5, 150, 180), screen, 1.5, rect(0, 230, 1440, 645))
        checkPreferred(screen, rect(1250, -20, 100, 180), screen, 1, rect(0, 180, 1440, 695))
        checkPreferred(secondary, rect(-1925, -1027.5, 100, 180), secondary, 2, rect(-1920, -837, 1920, 812))
        checkPreferred(rect(120.5, 80.5, 1000.5, 730), rect(100, 110.5, 100, 100),
                       screen, 2, rect(120.5, 221, 1000.5, 589.5))
        // No side cut or horizontal shift is allowed when 480 points won't fit.
        checkPreferred(screen, rect(1370, 35, 70, 350), screen, 2, rect(0, 395, 1440, 480))
        checkPreferred(screen, rect(1370, 35, 70, 350.5), screen, 2, nil)
        checkPreferred(rect(0, 25, 820, 460), topLeft, screen, 2, nil)
        checkPreferred(rect(-1, 25, 820, 850), topLeft, screen, 2, nil)
        checkPreferred(rect(0, 25, 820, 851), topLeft, screen, 2, nil)
        checkPreferred(rect(0, 25, 529, 850), topLeft, screen, 2, nil)

        // Exact clearance on any side is enough. Don't enlarge a window that
        // already clears Dot, or invert one that was entirely above it.
        let inset = rect(250, 25, 1000, 850)
        checkPreferred(inset, topLeft, screen, 2, nil)
        checkPreferred(inset, rect(0, 35, 240, 180), screen, 2, nil)
        checkPreferred(inset, rect(1260, 35, 100, 180), screen, 2, nil)
        checkPreferred(inset, rect(1259.5, 35, 100, 180), screen, 2, rect(250, 225, 1000, 650))
        checkPreferred(rect(0, 225, 1000, 650), topLeft, screen, 2, nil)
        checkPreferred(rect(0, 224.5, 1000, 650.5), topLeft, screen, 2, rect(0, 225, 1000, 650))
        checkPreferred(rect(0, 25, 1000, 560), rect(0, 590, 150, 180), rect(0, 25, 1440, 2000), 2, nil)
        checkPreferred(screen, rect(1440, 35, 100, 180), screen, 2, nil)

        // Classify using the visible part's center. A tie and the lower half
        // retain the existing visual placement policy.
        checkPreferred(screen, rect(1370, -120, 100, 1020), screen, 2, rect(0, 25, 1360, 850))
        checkPreferred(screen, rect(1370, 400, 70, 100), screen, 2, rect(0, 25, 1360, 850))
        checkPreferred(screen, rect(1370, 399.5, 70, 100), screen, 2, nil)
        checkPreferred(screen, rect(550, 688.5, 300, 180), screen, 2, rect(0, 25, 1440, 653))

        // Half-point coordinates exercise Retina screens. Use a fixed seed for repeatability.
        var seed: UInt64 = 0x5af4_2027
        func sample(_ low: Int, _ high: Int) -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let offset = (seed >> 16) % UInt64(2 * (high - low) + 1)
            return CGFloat(low) + CGFloat(offset) / 2
        }
        let trials = 10000
        var fits = 0
        var visualFits = 0
        var topFits = 0
        let scales: [CGFloat] = [1, 1.25, 1.5, 2, 3]
        for i in 0..<trials {
            let v = rect(sample(-3000, 2000), sample(-1800, 1200), sample(600, 2560), sample(420, 1600))
            let o = rect(v.minX + sample(-120, 350), v.minY + sample(-120, 220),
                         sample(480, 2300), sample(360, 1500))
            let d = rect(o.minX + sample(-300, Int(o.width) + 100),
                         o.minY + sample(-300, Int(o.height) + 100), sample(60, 800), sample(60, 850))
            let result = Layout.fit(original: o, dot: d, visible: v)
            let context = "Trial \(i) Safari \(o), Dot \(d), display \(v)"
            if checkVisualTrial(o, d, v, scales[i % scales.count], context) { visualFits += 1 }
            if checkPreferredTrial(o, d, v, scales[i % scales.count], context) { topFits += 1 }
            if o.width < 530 || o.height < 420 || o.intersection(d).isEmpty {
                precondition(result == nil, context)
                continue
            }
            // The widest clear horizontal strip and tallest vertical strip bound the area.
            let w = min(o.width, v.width), h = min(o.height, v.height)
            let cw = min(w, max(d.minX - v.minX, v.maxX - d.maxX) - 14)
            let ch = min(h, max(d.minY - v.minY, v.maxY - d.maxY) - 14)
            let minW = min(o.width, 630), minH = min(o.height, 480)
            let optimum = max(cw >= minW && h >= minH ? cw * h : 0,
                              ch >= minH && w >= minW ? ch * w : 0)
            guard let r = result else {
                precondition(optimum == 0, context)
                continue
            }
            precondition(v.contains(r) && r.width <= o.width && r.height <= o.height, context)
            precondition(r.width >= minW && r.height >= minH, context)
            precondition(r.intersection(d.insetBy(dx: -14, dy: -14)).isEmpty, context)
            precondition(r.width * r.height == optimum, context)
            precondition(Layout.fit(original: r, dot: d, visible: v) == nil, context)
            fits += 1
        }
        precondition(fits > 1000 && fits < trials)
        precondition(visualFits > 1000 && visualFits < trials)
        precondition(topFits > 0)
        print("Layout checks passed: \(cases) fixed, \(trials) random per mode (\(fits) legacy, \(visualFits) visual, \(topFits) top-edge fits).")
    }

    private static func checkPreferredTrial(_ o: CGRect, _ d: CGRect, _ v: CGRect,
                                            _ scale: CGFloat, _ context: String) -> Bool {
        let result = Layout.preferred(original: o, dot: d, visible: v, scale: scale)
        let clipped = v.intersection(d)
        if !clipped.isEmpty && clipped.midY >= v.midY {
            precondition(result == Layout.visual(original: o, dot: d, visible: v, scale: scale), context)
            return false
        }
        let gap = ceil(20 / scale)
        let blocked = d.insetBy(dx: -gap, dy: -gap)
        let available = o.maxY - ceil(blocked.maxY)
        let possible = !clipped.isEmpty && !o.intersection(blocked).isEmpty && o.width >= 530 &&
            o.minX >= v.minX && o.maxX <= v.maxX && o.maxY <= v.maxY && available >= min(o.height, 480)
        precondition((result != nil) == possible, context)
        guard let r = result else { return false }
        precondition(v.contains(r) && r.minX == o.minX && r.width == o.width && r.maxY == o.maxY, context)
        precondition(r.height == available && r.height < o.height && (r.minY - d.maxY) * scale >= 20, context)
        precondition(Layout.preferred(original: r, dot: d, visible: v, scale: scale) == nil, context)
        return true
    }

    private static func checkVisualTrial(_ o: CGRect, _ d: CGRect, _ v: CGRect,
                                         _ scale: CGFloat, _ context: String) -> Bool {
        let result = Layout.visual(original: o, dot: d, visible: v, scale: scale)
        let gap = ceil(20 / scale)
        let blocked = d.insetBy(dx: -gap, dy: -gap)
        if o.width < 530 || o.height < 420 || o.intersection(blocked).isEmpty ||
            v.intersection(d).isEmpty || v.intersection(o).isEmpty {
            precondition(result == nil, context)
            return false
        }
        let w = min(floor(o.width), floor(v.maxX) - ceil(v.minX))
        let h = min(floor(o.height), floor(v.maxY) - ceil(v.minY))
        let cw = min(w, max(floor(blocked.minX) - ceil(v.minX), floor(v.maxX) - ceil(blocked.maxX)))
        let ch = min(h, max(floor(blocked.minY) - ceil(v.minY), floor(v.maxY) - ceil(blocked.maxY)))
        let minW = min(o.width, 630), minH = min(o.height, 480)
        let optimum = max(cw >= minW && h >= minH ? cw * h : 0,
                          ch >= minH && w >= minW ? ch * w : 0)
        guard let r = result else {
            precondition(optimum == 0, context)
            return false
        }
        precondition(r == r.integral && v.contains(r), context)
        precondition(r.width <= o.width && r.height <= o.height, context)
        precondition(r.width >= minW && r.height >= minH, context)
        let clearance = max(d.minX - r.maxX, r.minX - d.maxX, d.minY - r.maxY, r.minY - d.maxY)
        precondition(clearance * scale >= 20 && r.width * r.height == optimum, context)
        precondition(Layout.visual(original: r, dot: d, visible: v, scale: scale) == nil, context)
        return true
    }
}
