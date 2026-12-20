import CoreGraphics

enum DuckGeometry {
    /// Quartz is measured down from the primary screen. Cocoa is measured up from its base.
    static func flipVertical(_ r: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    /// In native full screen Chrome can expose three separate windows for the tab strip,
    /// toolbar and page. Both scripting and the window server then report the page's frame.
    /// Keep the horizontal span of the page (including Split View), but use the strip's top.
    static func browserFrame(window: CGRect, siblings: [CGRect], screen: CGRect,
                             safeTop: CGFloat, fullScreenSpace: Bool) -> (rect: CGRect, fullScreen: Bool) {
        let top = screen.maxY - safeTop
        let gap = top - window.maxY
        let bottomAligned = abs(window.minY - screen.minY) <= 2
        let fillsScreen = abs(window.minX - screen.minX) <= 2 && abs(window.width - screen.width) <= 2
        guard bottomAligned, gap >= -safeTop - 2, gap <= 220 else { return (window, false) }

        let strip = siblings.first {
            abs($0.minX - window.minX) <= 2 && abs($0.width - window.width) <= 2 &&
            abs($0.maxY - top) <= 2 && (30...60).contains($0.height) && $0.minY >= window.maxY - 2
        }
        guard fullScreenSpace || strip != nil || (fillsScreen && gap <= 2) else { return (window, false) }
        let stripTop = strip?.maxY ?? top
        return (CGRect(x: window.minX, y: window.minY, width: window.width,
                       height: stripTop - window.minY), true)
    }

    /// Estimate in points from the window's upper left, also used when the strip is hidden.
    static func tabOffset(width: CGFloat, isSafari: Bool, index: Int, count: Int) -> CGPoint {
        let n = CGFloat(max(count, 1)), i = CGFloat(min(max(index, 1), max(count, 1)))
        if isSafari {
            return CGPoint(x: min((i - 1) * width / n + 16, width - 40), y: 66)
        }
        // Chrome leaves room for traffic lights, tab search and the new-tab button.
        let left: CGFloat = 122, right: CGFloat = 90
        let pitch = min(238, max(1, (width - left - right) / n))
        return CGPoint(x: max(16, min(left + i * pitch - 17, width - 40)), y: 20)
    }

    static func appTarget(windowCocoa r: CGRect) -> CGPoint {
        CGPoint(x: r.minX + 20, y: r.maxY - 14)
    }

    /// Keep a fallback reachable if the window is partially offscreen or its display was removed.
    static func visibleTarget(_ point: CGPoint, on screen: CGRect) -> CGPoint {
        guard !screen.contains(point) else { return point }
        return CGPoint(x: min(max(point.x, screen.minX + 20), screen.maxX - 20),
                       y: min(max(point.y, screen.minY + 24), screen.maxY - 20))
    }

    static let canvas = CGSize(width: 128, height: 96)
    static let scale: CGFloat = 0.42
    static let extendedTip = CGPoint(x: 118, y: 45.5)
    static let lunge: CGFloat = 7

    /// The sprite rotates around the extended tip before mirroring. Line it up at the
    /// end of the lunge, allowing transparent canvas above the screen at the top edge.
    static func stand(at target: CGPoint, facingLeft: Bool) -> CGPoint {
        let tipX = facingLeft ? canvas.width - extendedTip.x : extendedTip.x
        return CGPoint(x: target.x - tipX * scale + (facingLeft ? lunge : -lunge),
                       y: target.y - (canvas.height - extendedTip.y) * scale)
    }
}
