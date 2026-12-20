import Foundation
import XCTest
@testable import AntiDoomscrollLogic

final class DoomUsageTests: XCTestCase {
    func testChangingTabsKeepsAppAndOverlappingSiteTime() {
        var usage = DoomUsage()
        let app = UUID(), site = UUID(), path = UUID()
        let start = Date()
        XCTAssertEqual(usage.observe(pid: 1, matches: [app, site], at: start), [app: 0, site: 0])
        XCTAssertEqual(usage.observe(pid: 1, matches: [app, site, path], at: start.addingTimeInterval(2)),
                       [app: 2, site: 2, path: 0])
        XCTAssertEqual(usage.observe(pid: 1, matches: [app], at: start.addingTimeInterval(4)), [app: 2])
        XCTAssertEqual(usage.observe(pid: 1, matches: [app, site], at: start.addingTimeInterval(6)),
                       [app: 2, site: 0])
    }

    func testAppReachesLimitEvenIfWebsiteObservationChangesEveryTick() {
        var usage = DoomUsage()
        let app = UUID(), site = UUID(), start = Date()
        var total: TimeInterval = 0
        for i in 0...30 {
            let deltas = usage.observe(pid: 1, matches: i.isMultiple(of: 2) ? [app] : [app, site],
                                       at: start.addingTimeInterval(Double(i * 2)))
            total += deltas[app] ?? 0
        }
        XCTAssertEqual(total, 60)
    }

    func testForegroundChangesAndSleepNeverChargeTimeAway() {
        var usage = DoomUsage()
        let rule = UUID(), start = Date()
        _ = usage.observe(pid: 1, matches: [rule], at: start)
        XCTAssertEqual(usage.observe(pid: 2, matches: [rule], at: start.addingTimeInterval(2)), [rule: 0])
        XCTAssertEqual(usage.observe(pid: 2, matches: [rule], at: start.addingTimeInterval(3602)), [rule: 5])
        _ = usage.observe(pid: 2, matches: [], at: start.addingTimeInterval(3604))
        XCTAssertEqual(usage.observe(pid: 2, matches: [rule], at: start.addingTimeInterval(3606)), [rule: 0])
    }
}
