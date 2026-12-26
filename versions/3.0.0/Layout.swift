import Foundation
import CoreGraphics

enum Layout {
    /// All three frames use global accessibility coordinates, with Y increasing downwards.
    static func fit(original: CGRect, dot: CGRect, visible: CGRect) -> CGRect? {
        arrange(original: original, dot: dot, visible: visible, visualGap: nil)
    }

    /// Dot is the detected visible outline. AX may snap a frame to whole points.
    static func visual(original: CGRect, dot: CGRect, visible: CGRect, scale: CGFloat) -> CGRect? {
        guard let gap = visualGap(scale) else { return nil }
        return arrange(original: original, dot: dot, visible: visible, visualGap: gap)
    }

    /// For Dot in the upper half, lower only Safari's top edge. Keep even
    /// fractional side and bottom coordinates exactly where the user left them.
    static func preferred(original: CGRect, dot: CGRect, visible: CGRect, scale: CGFloat) -> CGRect? {
        guard isValid(original), isValid(dot), isValid(visible) else { return nil }
        let onScreen = dot.intersection(visible)
        guard !onScreen.isEmpty else { return nil }
        if onScreen.midY >= visible.midY {
            return visual(original: original, dot: dot, visible: visible, scale: scale)
        }

        guard let gap = visualGap(scale), original.width >= 530, original.height >= 420,
              needsClearance(original, dot, gap) else { return nil }
        let top = (dot.maxY + gap).rounded(.up)
        let height = original.maxY - top
        guard top > original.minY, height >= min(original.height, 480),
              height < original.height else { return nil }
        let result = CGRect(x: original.minX, y: top, width: original.width, height: height)
        return visible.contains(result) ? result : nil
    }

    private static func visualGap(_ scale: CGFloat) -> CGFloat? {
        guard scale.isFinite, scale > 0 else { return nil }
        let gap = (20 / scale).rounded(.up)
        return gap.isFinite ? gap : nil
    }

    private static func needsClearance(_ original: CGRect, _ dot: CGRect, _ gap: CGFloat) -> Bool {
        original.maxX > dot.minX - gap && original.minX < dot.maxX + gap &&
        original.maxY > dot.minY - gap && original.minY < dot.maxY + gap
    }

    private static func isValid(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite &&
            rect.size.width > 0 && rect.size.height > 0 &&
            rect.minX.isFinite && rect.minY.isFinite &&
            rect.maxX.isFinite && rect.maxY.isFinite &&
            rect.minX < rect.maxX && rect.minY < rect.maxY
    }

    private static func arrange(original: CGRect, dot: CGRect, visible: CGRect,
                                visualGap: CGFloat?) -> CGRect? {
        guard isValid(original), isValid(dot), isValid(visible),
              original.width >= 530, original.height >= 420,
              !original.intersection(visible).isEmpty else { return nil }

        // Check existing clearance before rounding. Exact clearance requires no edit.
        if let gap = visualGap {
            guard !dot.intersection(visible).isEmpty, needsClearance(original, dot, gap) else { return nil }
        } else if original.intersection(dot).isEmpty {
            return nil
        }

        // Preserve an already narrow or short dimension in full.
        let minWidth = min(original.width, 630)
        let minHeight = min(original.height, 480)
        let integral = visualGap != nil
        let maxWidth = integral ? original.width.rounded(.down) : original.width
        let maxHeight = integral ? original.height.rounded(.down) : original.height
        let originX = integral ? original.minX.rounded() : original.minX
        let originY = integral ? original.minY.rounded() : original.minY
        var best: CGRect?
        var bestArea: CGFloat = 0
        var bestMovement: CGFloat = .infinity

        func consider(left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat) {
            // Round the safe region inward, including on displays with negative origins.
            let x0 = integral ? left.rounded(.up) : left
            let y0 = integral ? top.rounded(.up) : top
            let x1 = integral ? right.rounded(.down) : right
            let y1 = integral ? bottom.rounded(.down) : bottom
            let width = min(maxWidth, x1 - x0)
            let height = min(maxHeight, y1 - y0)
            guard width >= minWidth, height >= minHeight else { return }

            // The nearest feasible origin minimizes movement for this size.
            let x = max(x0, min(originX, x1 - width))
            let y = max(y0, min(originY, y1 - height))
            let area = width * height
            let movement = hypot(x - original.minX, y - original.minY)
            if area > bestArea || (area == bestArea && movement < bestMovement) {
                best = CGRect(x: x, y: y, width: width, height: height)
                bestArea = area
                bestMovement = movement
            }
        }

        // Every rectangle clear of Dot lies entirely on at least one of these four sides.
        let gap = visualGap ?? 14
        let left = visible.minX, right = visible.maxX
        let top = visible.minY, bottom = visible.maxY
        consider(left: left, top: top, right: min(right, dot.minX - gap), bottom: bottom)
        consider(left: max(left, dot.maxX + gap), top: top, right: right, bottom: bottom)
        consider(left: left, top: top, right: right, bottom: min(bottom, dot.minY - gap))
        consider(left: left, top: max(top, dot.maxY + gap), right: right, bottom: bottom)
        return best
    }
}
