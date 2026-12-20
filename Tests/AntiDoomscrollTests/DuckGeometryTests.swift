import CoreGraphics
import XCTest
@testable import AntiDoomscrollLogic

final class DuckGeometryTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)

    private func cocoa(_ rect: CGRect) -> CGRect {
        DuckGeometry.flipVertical(rect, primaryHeight: screen.height)
    }

    func testChromeWithSeparateTabStripAndToolbar() {
        let page = cocoa(CGRect(x: 0, y: 161, width: 1710, height: 951))
        let toolbar = cocoa(CGRect(x: 0, y: 80, width: 1710, height: 81))
        let strip = cocoa(CGRect(x: 0, y: 39, width: 1710, height: 41))
        let layout = DuckGeometry.browserFrame(window: page, siblings: [toolbar, strip, page],
                                               screen: screen, safeTop: 38, fullScreenSpace: false)
        XCTAssertTrue(layout.fullScreen)
        let offset = DuckGeometry.tabOffset(width: layout.rect.width, isSafari: false, index: 4, count: 4)
        XCTAssertEqual(offset.x, 1057)
        XCTAssertEqual(screen.height - layout.rect.maxY + offset.y, 59)
        XCTAssertEqual(layout.rect.maxY - page.maxY, 122)
    }

    func testFullscreenSpaceWithoutAccessibleToolbarRespectsSplitAndNotch() {
        let page = cocoa(CGRect(x: 472, y: 161, width: 1238, height: 951))
        let layout = DuckGeometry.browserFrame(window: page, siblings: [], screen: screen,
                                               safeTop: 38, fullScreenSpace: true)
        XCTAssertTrue(layout.fullScreen)
        XCTAssertEqual(layout.rect, CGRect(x: 472, y: 0, width: 1238, height: 1074))
    }

    func testWindowedChromeKeepsItsOwnTop() {
        for window in [CGRect(x: 0, y: 39, width: 1710, height: 952),
                       CGRect(x: 0, y: 161, width: 1710, height: 951),
                       CGRect(x: 100, y: 315, width: 1080, height: 650)] {
            let layout = DuckGeometry.browserFrame(window: cocoa(window), siblings: [],
                                                   screen: screen, safeTop: 38, fullScreenSpace: false)
            XCTAssertFalse(layout.fullScreen)
            XCTAssertEqual(layout.rect, cocoa(window))
        }
    }

    func testExternalDisplayLeftAndAbovePrimary() {
        let external = cocoa(CGRect(x: -1920, y: -89, width: 1920, height: 1080))
        let page = cocoa(CGRect(x: -1920, y: 33, width: 1920, height: 958))
        let strip = cocoa(CGRect(x: -1920, y: -89, width: 1920, height: 41))
        let layout = DuckGeometry.browserFrame(window: page, siblings: [strip], screen: external,
                                               safeTop: 0, fullScreenSpace: false)
        XCTAssertTrue(layout.fullScreen)
        XCTAssertEqual(layout.rect, external)
        XCTAssertEqual(layout.rect.maxY - 20, 1181)
    }

    func testTipReachesTargetAtPeakInBothDirections() {
        for left in [true, false] {
            let point = CGPoint(x: left ? 20 : 343, y: screen.maxY - (left ? 14 : 20))
            let stand = DuckGeometry.stand(at: point, facingLeft: left)
            let tipX = stand.x + (left ? -7 : 7) + (left ? 10 : 118) * DuckGeometry.scale
            XCTAssertEqual(tipX, point.x, accuracy: 0.01)
            XCTAssertEqual(stand.y + 50.5 * DuckGeometry.scale, point.y, accuracy: 0.01)
        }
    }

    func testOnlyOffscreenTargetsAreClamped() {
        let point = CGPoint(x: 12, y: 1100)
        XCTAssertEqual(DuckGeometry.visibleTarget(point, on: screen), point)
        XCTAssertEqual(DuckGeometry.visibleTarget(CGPoint(x: -222, y: 1290), on: screen),
                       CGPoint(x: 20, y: 1092))
    }
}
