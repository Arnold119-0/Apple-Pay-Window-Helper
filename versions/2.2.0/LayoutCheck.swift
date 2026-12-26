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
        }

        // Half-point coordinates exercise Retina screens. Use a fixed seed for repeatability.
        var seed: UInt64 = 0x5af4_2027
        func sample(_ low: Int, _ high: Int) -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let offset = (seed >> 16) % UInt64(2 * (high - low) + 1)
            return CGFloat(low) + CGFloat(offset) / 2
        }
        let trials = 10000
        var fits = 0
        for i in 0..<trials {
            let v = rect(sample(-3000, 2000), sample(-1800, 1200), sample(600, 2560), sample(420, 1600))
            let o = rect(v.minX + sample(-120, 350), v.minY + sample(-120, 220),
                         sample(480, 2300), sample(360, 1500))
            let d = rect(o.minX + sample(-300, Int(o.width) + 100),
                         o.minY + sample(-300, Int(o.height) + 100), sample(60, 800), sample(60, 850))
            let result = Layout.fit(original: o, dot: d, visible: v)
            let context = "Trial \(i) Safari \(o), Dot \(d), display \(v)"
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
        print("Layout checks passed: \(cases) fixed, \(trials) random (\(fits) fitted).")
    }
}
