import CoreGraphics
import XCTest
@testable import AntiDoomscrollLogic

final class DoomTabProbeTests: XCTestCase {
    private let estimate = CGPoint(x: 321, y: 20)

    func testFindsNearestCrossInWindowPointsAcrossScalesAndThemes() throws {
        for scale: CGFloat in [1, 2] {
            for dark in [true, false] {
                let target = CGPoint(x: 343, y: 26.5)
                let image = try strip(scale: scale, dark: dark, crosses: [CGPoint(x: 260, y: 26.5), target])
                let point = try XCTUnwrap(DoomTabProbe.closeButton(in: image, scale: scale, estimated: estimate))
                XCTAssertEqual(point.x, target.x, accuracy: 0.5)
                XCTAssertEqual(point.y, target.y, accuracy: 0.5)
            }
        }
    }

    func testIgnoresNewTabPlusAndCrossesOutsideTabStrip() throws {
        let image = try strip(scale: 2, dark: false, crosses: [CGPoint(x: 321, y: 60), CGPoint(x: 120, y: 20)])
        XCTAssertNil(DoomTabProbe.closeButton(in: image, scale: 2, estimated: estimate))
    }

    func testClipsSearchAtWindowEdge() throws {
        let target = CGPoint(x: 478, y: 19)
        let image = try strip(scale: 1, dark: true, crosses: [target])
        let point = try XCTUnwrap(DoomTabProbe.closeButton(in: image, scale: 1, estimated: CGPoint(x: 490, y: 20)))
        XCTAssertEqual(point.x, target.x, accuracy: 0.5)
        XCTAssertEqual(point.y, target.y, accuracy: 0.5)
    }

    private func strip(scale: CGFloat, dark: Bool, crosses: [CGPoint]) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(500 * scale), height: Int(100 * scale),
                                              bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: 0, y: 100)
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(gray: dark ? 0.1 : 0.95, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 500, height: 100))
        context.setStrokeColor(gray: dark ? 0.9 : 0.15, alpha: 1)
        context.setLineWidth(1.5)
        context.setLineCap(.round)
        func line(at p: CGPoint, dx: CGFloat, dy: CGFloat) {
            context.move(to: CGPoint(x: p.x - dx, y: p.y - dy))
            context.addLine(to: CGPoint(x: p.x + dx, y: p.y + dy))
        }
        line(at: estimate, dx: 4, dy: 0)
        line(at: estimate, dx: 0, dy: 4)
        for p in crosses {
            line(at: p, dx: 3.5, dy: 3.5)
            line(at: p, dx: -3.5, dy: 3.5)
        }
        context.strokePath()
        return try XCTUnwrap(context.makeImage())
    }
}
