import Foundation
import CoreGraphics

enum Layout {
    /// All three frames use global accessibility coordinates, with Y increasing downwards.
    static func fit(original: CGRect, dot: CGRect, visible: CGRect) -> CGRect? {
        func isValid(_ rect: CGRect) -> Bool {
            !rect.isNull && !rect.isInfinite &&
                rect.size.width > 0 && rect.size.height > 0 &&
                rect.minX.isFinite && rect.minY.isFinite &&
                rect.maxX.isFinite && rect.maxY.isFinite &&
                rect.minX < rect.maxX && rect.minY < rect.maxY
        }

        guard isValid(original), isValid(dot), isValid(visible),
              original.width >= 530, original.height >= 420,
              !original.intersection(dot).isEmpty,
              !original.intersection(visible).isEmpty else { return nil }

        // Preserve an already narrow or short dimension in full.
        let minWidth = min(original.width, 630)
        let minHeight = min(original.height, 480)
        var best: CGRect?
        var bestArea: CGFloat = 0
        var bestMovement: CGFloat = .infinity

        func consider(left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat) {
            let width = min(original.width, right - left)
            let height = min(original.height, bottom - top)
            guard width >= minWidth, height >= minHeight else { return }

            // The nearest feasible origin minimizes movement for this size.
            let x = max(left, min(original.minX, right - width))
            let y = max(top, min(original.minY, bottom - height))
            let area = width * height
            let movement = hypot(x - original.minX, y - original.minY)
            if area > bestArea || (area == bestArea && movement < bestMovement) {
                best = CGRect(x: x, y: y, width: width, height: height)
                bestArea = area
                bestMovement = movement
            }
        }

        // Every rectangle clear of Dot lies entirely on at least one of these four sides.
        let gap: CGFloat = 14
        let left = visible.minX, right = visible.maxX
        let top = visible.minY, bottom = visible.maxY
        consider(left: left, top: top, right: min(right, dot.minX - gap), bottom: bottom)
        consider(left: max(left, dot.maxX + gap), top: top, right: right, bottom: bottom)
        consider(left: left, top: top, right: right, bottom: min(bottom, dot.minY - gap))
        consider(left: left, top: max(top, dot.maxY + gap), right: right, bottom: bottom)
        return best
    }
}
