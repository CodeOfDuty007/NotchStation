import CoreGraphics

enum DoomTabProbe {
    /// Both positions are in points from the top left of the captured window.
    static func closeButton(in image: CGImage, scale: CGFloat, estimated: CGPoint,
                            horizontalRange: CGFloat = 90) -> CGPoint? {
        guard scale.isFinite, scale >= 1, estimated.x.isFinite, estimated.y.isFinite else { return nil }

        // Only search the tab row. Leave enough margin to sample the background around each X.
        let search = CGRect(origin: estimated, size: .zero).insetBy(dx: -horizontalRange, dy: -14)
        let crop = search.insetBy(dx: -7, dy: -7)
            .applying(CGAffineTransform(scaleX: scale, y: scale)).integral
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !crop.isEmpty, let strip = image.cropping(to: crop) else { return nil }

        // Normalize the small crop to grayscale at two pixels per point on every display.
        let width = Int((crop.width * 2 / scale).rounded())
        let height = Int((crop.height * 2 / scale).rounded())
        let margin = 14
        guard width > margin * 2, height > margin * 2,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.draw(strip, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        defer { withExtendedLifetime(context) {} }

        func sample(_ x: Int, _ y: Int) -> Int {
            let i = x + y * width
            return (Int(pixels[i]) + Int(pixels[i - 1]) + Int(pixels[i - width]) + Int(pixels[i - width - 1])) / 4
        }

        // An X has four contrasting diagonal strokes on a flat background, with clear
        // horizontal and vertical gaps. This rejects text, the new-tab + and flat fills.
        func strength(_ x: Int, _ y: Int) -> Int {
            let background = sample(x - 10, y)
            let center = sample(x, y) - background
            guard abs(center) > 45 else { return 0 }
            var noise = 0
            for d in [5, 8, 10, 13] {
                noise = max(noise, abs(sample(x + d, y) - background), abs(sample(x - d, y) - background),
                            abs(sample(x, y + d) - background), abs(sample(x, y - d) - background))
            }
            guard noise < 30 else { return 0 }
            var weakest = 255
            for dx in [-1, 1] {
                for dy in [-1, 1] {
                    let arm = (sample(x + 3 * dx, y + 3 * dy) + sample(x + 5 * dx, y + 5 * dy)
                               + sample(x + 6 * dx, y + 6 * dy)) / 3
                    weakest = min(weakest, (arm - background) * center.signum())
                }
            }
            return weakest - noise
        }

        var best: CGPoint?
        var bestCost = CGFloat.infinity
        for y in margin..<(height - margin) {
            for x in margin..<(width - margin) {
                let contrast = strength(x, y)
                guard contrast > 30 else { continue }
                let point = CGPoint(x: crop.minX / scale + CGFloat(x) / 2, y: crop.minY / scale + CGFloat(y) / 2)
                guard search.contains(point) else { continue }
                // Select the nearest X, favoring its highest-contrast center over its edges.
                let cost = hypot(point.x - estimated.x, point.y - estimated.y) - CGFloat(contrast) / 16
                if cost < bestCost { bestCost = cost; best = point }
            }
        }
        return best
    }
}
