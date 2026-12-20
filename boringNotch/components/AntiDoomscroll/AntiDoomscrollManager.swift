//
//  AntiDoomscrollManager.swift
//  boringNotch
//

import AppKit
import Combine
import CoreGraphics
import Defaults
import MacroVisionKit
import SwiftUI

/// Always-running guard behind the Anti-Doomscroll tab. It lives for the whole app session (not
/// the tab's view) so time keeps being counted while the notch is closed.
///
/// Counting: a rule accrues time only while it is the active tab of the front window of the
/// frontmost browser (or the frontmost app, for app rules). Time persists when the tab closes and
/// renews 12 hours after the first use. When a rule's allowance is spent, a duck is sent to close
/// the offending tab (or quit the app). The master switch is the only off switch: when it is off
/// nothing is read and nothing is closed.
@MainActor
final class AntiDoomscrollManager: ObservableObject {
    static let shared = AntiDoomscrollManager()

    private enum Target {
        case tab(DoomTab)
        case app(pid: pid_t, bundleID: String)

        var key: String {
            switch self {
            case .tab(let tab): return tab.key
            case .app(_, let bundleID): return "app:\(bundleID)"
            }
        }

        // One sweep covers every browser. Retry delays, however, belong to individual tabs.
        var queueKey: String {
            if case .tab = self { return "tabs" }
            return key
        }
    }

    /// Browsers the user has denied Automation access to (shown as a warning in the tab).
    @Published private(set) var deniedBrowsers: Set<String> = []

    private let pollInterval: TimeInterval = 2
    private var timer: Timer?
    private var ticking = false
    private var usage = DoomUsage()
    private var queue: [Target] = []
    private var activeKey: String?
    private var cooldown: [String: Date] = [:]
    private var cancellables = Set<AnyCancellable>()

    private init() {}

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        Defaults.publisher(.antiDoomEnabled).sink { [weak self] change in
            if change.newValue { DoomShot.requestAccessIfNeeded(); return }
            Task { @MainActor in self?.shutDown() }
        }.store(in: &cancellables)
    }

    /// Slider turned off: forget in-flight work and send the duck home.
    private func shutDown() {
        queue.removeAll()
        usage = DoomUsage()
        DuckController.shared.abort()
    }

    // MARK: Tick

    private func tick() async {
        guard Defaults[.antiDoomEnabled] else { usage = DoomUsage(); return }
        guard !ticking else { return }
        ticking = true
        defer { ticking = false }

        let now = Date()
        cooldown = cooldown.filter { $0.value > now }
        renewExpiredWindows(now)

        let rules = Defaults[.antiDoomRules]
        // Any tick that can't observe a qualifying foreground breaks the chain of observations,
        // so time away from the target is never charged when it returns.
        guard !rules.isEmpty, CGDisplayIsAsleep(CGMainDisplayID()) == 0,
              let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier, bundleID != Bundle.main.bundleIdentifier else {
            usage = DoomUsage()
            return
        }

        var frontTab: DoomTab?
        if let browser = DoomBrowser.with(bundleID: bundleID), rules.contains(where: { $0.kind == .url }) {
            switch await BrowserBridge.frontTab(browser) {
            case .success(let tab): frontTab = tab; deniedBrowsers.remove(bundleID)
            case .failure(.denied): deniedBrowsers.insert(bundleID)
            case .failure(.failed): break
            }
        }
        // The slider may have been switched off, or the user may have switched apps, while the
        // script ran; in either case this observation no longer describes the foreground.
        guard Defaults[.antiDoomEnabled],
              NSWorkspace.shared.frontmostApplication?.processIdentifier == front.processIdentifier else {
            usage = DoomUsage()
            return
        }

        let matched = Set(Defaults[.antiDoomRules].compactMap { rule -> UUID? in
            if rule.matches(bundleID: bundleID) { return rule.id }
            if let tab = frontTab, rule.matches(url: tab.url) { return rule.id }
            return nil
        })
        let deltas = usage.observe(pid: front.processIdentifier, matches: matched, at: now)
        if !matched.isEmpty { accrue(deltas, now: now) }

        for rule in Defaults[.antiDoomRules] where rule.isExhausted && matched.contains(rule.id) {
            if rule.kind == .url, let tab = frontTab {
                enqueue(.tab(tab))
            } else if rule.kind == .app {
                enqueue(.app(pid: front.processIdentifier, bundleID: bundleID))
            }
        }
    }

    // MARK: Accounting

    /// Removing a rule remembers its usage; re-adding the same target within the 12h window
    /// picks it back up, so delete + re-add is not a reset.
    static func rememberUsage(_ rule: DoomRule) {
        guard let start = rule.windowStart, rule.usedSeconds > 0 else { return }
        Defaults[.antiDoomLedger][rule.ledgerKey] = DoomLedgerEntry(usedSeconds: rule.usedSeconds, windowStart: start)
    }

    static func restoringUsage(_ rule: DoomRule) -> DoomRule {
        var rule = rule
        let entry = Defaults[.antiDoomLedger][rule.ledgerKey]
        Defaults[.antiDoomLedger].removeValue(forKey: rule.ledgerKey)
        if let entry, Date() < entry.windowStart.addingTimeInterval(DoomRule.renewalInterval) {
            rule.usedSeconds = entry.usedSeconds
            rule.windowStart = entry.windowStart
        }
        return rule
    }

    private func renewExpiredWindows(_ now: Date) {
        var rules = Defaults[.antiDoomRules]
        var changed = false
        for i in rules.indices {
            if let reset = rules[i].resetDate, now >= reset {
                rules[i].usedSeconds = 0
                rules[i].windowStart = nil
                changed = true
            }
        }
        if changed { Defaults[.antiDoomRules] = rules }
    }

    private func accrue(_ deltas: [UUID: TimeInterval], now: Date) {
        var rules = Defaults[.antiDoomRules]
        for i in rules.indices {
            guard let dt = deltas[rules[i].id] else { continue }
            if rules[i].windowStart == nil { rules[i].windowStart = now }
            rules[i].usedSeconds = min(rules[i].usedSeconds + dt, Double(rules[i].limitSeconds) + 1)
        }
        Defaults[.antiDoomRules] = rules
    }

    // MARK: Enforcement

    private func enqueue(_ target: Target) {
        guard Defaults[.antiDoomEnabled], cooldown[target.key] == nil, activeKey != target.queueKey,
              !queue.contains(where: { $0.queueKey == target.queueKey }) else { return }
        queue.append(target)
        guard activeKey == nil else { return }
        activeKey = target.queueKey
        Task { @MainActor in
            while Defaults[.antiDoomEnabled], !queue.isEmpty {
                let target = queue.removeFirst()
                activeKey = target.queueKey
                await perform(target)
            }
            queue.removeAll()
            activeKey = nil
        }
    }

    /// A trip may only act while a spent rule still covers its target; deleting the rule (or
    /// the slider going off) mid-trip cancels the close/quit.
    private static func stillEnforceable(_ target: Target) -> Bool {
        guard Defaults[.antiDoomEnabled] else { return false }
        let rules = Defaults[.antiDoomRules]
        switch target {
        case .tab(let tab): return rules.contains { $0.kind == .url && $0.isExhausted && $0.matches(url: tab.url) }
        case .app(_, let bundleID): return rules.contains { $0.kind == .app && $0.isExhausted && $0.matches(bundleID: bundleID) }
        }
    }

    private func noteOutcome(_ key: String, closed: Bool, failed: Bool) {
        cooldown[key] = Date().addingTimeInterval(closed ? 2 : (failed ? 180 : 3))
    }

    /// Mutable bookkeeping for one multi-tab outing (a class so the duck's closures can share it).
    private final class Sweep {
        var plan: [DoomTab] = []
        var next = 0
        var counts: [String: Int] = [:]   // live tab count per window as tabs are closed
        var failedKeys = Set<String>()
    }

    /// After the first peck, enumerate the remaining covered tabs. Closing from right
    /// to left keeps the positions in each window valid as tabs disappear.
    private func planSweep(exclude: Set<String>) async -> [DoomTab] {
        let spent = Defaults[.antiDoomRules].filter { $0.kind == .url && $0.isExhausted }
        var found: [DoomTab] = []
        for browser in DoomBrowser.supported where browser.isRunning {
            switch await BrowserBridge.allTabs(browser) {
            case .success(let tabs):
                deniedBrowsers.remove(browser.bundleID)
                found += tabs.filter { tab in
                    !exclude.contains(tab.key) && cooldown[tab.key] == nil && spent.contains { $0.matches(url: tab.url) }
                }
            case .failure(.denied): deniedBrowsers.insert(browser.bundleID)
            case .failure(.failed): break
            }
        }
        return found.sorted {
            ($0.browser.bundleID, $0.windowID, -$0.index) < ($1.browser.bundleID, $1.windowID, -$1.index)
        }
    }

    private func perform(_ target: Target) async {
        guard Self.stillEnforceable(target), cooldown[target.key] == nil else { return }

        switch target {
        case .tab(let trigger):
            // Don't wait for every running browser's entire tab list before showing the duck.
            let sweep = Sweep()
            sweep.plan = [trigger]

            /// Builds the duck's next stop from the plan, skipping tabs whose rule is no longer spent.
            /// The window is re-read for every stop (tabs reflow as others close), its true frame is
            /// taken from the window server, and the target tab's cross is measured from a screenshot.
            func nextStop() async -> DuckTrip? {
                while sweep.next < sweep.plan.count {
                    let tab = sweep.plan[sweep.next]
                    sweep.next += 1
                    let winKey = "\(tab.browser.bundleID):\(tab.windowID)"
                    let target = Target.tab(tab)
                    guard Self.stillEnforceable(target), cooldown[tab.key] == nil else { continue }
                    guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: tab.browser.bundleID)
                        .first?.processIdentifier else { continue }

                    let live = await BrowserBridge.windowState(tab)
                    let count = live?.count ?? sweep.counts[winKey] ?? tab.count
                    let windows = Self.windows(of: pid)
                    let scriptedBounds = live?.bounds ?? tab.bounds
                    let window = Self.matchWindow(in: windows, like: scriptedBounds, title: live?.title ?? "")
                    let bounds = window?.rect ?? scriptedBounds
                    guard Self.stillEnforceable(target),
                          let layout = await Self.layout(bounds: bounds, windows: windows, bundleID: tab.browser.bundleID)
                    else { continue }

                    let estimate = DuckGeometry.tabOffset(width: layout.rect.width, isSafari: tab.browser.isSafari,
                                                          index: tab.index, count: count)
                    let measured = tab.browser.isSafari ? nil : await Self.measureClose(
                        pid: pid, windowID: window?.id, bounds: bounds, layout: layout,
                        estimate: estimate, active: live?.activeIndex == tab.index, count: count
                    )
                    guard Self.stillEnforceable(target) else { continue }
                    let offset = measured ?? estimate
                    let point = CGPoint(x: layout.rect.minX + offset.x, y: layout.rect.maxY - offset.y)
                    DoomShot.log("trip \(tab.browser.name) win=\(tab.windowID) tab=\(tab.index)/\(count) scriptBounds=\(tab.bounds) trueBounds=\(bounds) fullScreen=\(layout.fullScreen) measured=\(measured != nil) target=\(point)")
                    let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? layout.screen
                    return DuckTrip(target: point, facingLeft: point.x < screen.frame.minX + 58, screenFrame: screen.frame) {
                        guard Self.stillEnforceable(target) else { return false }
                        // Each tab is shot on its own: its window just before the close, and again after.
                        let before = await DoomShot.capture(pid: pid, windowID: window?.id, quartzBounds: bounds, label: "before")
                        guard Self.stillEnforceable(target) else { return false }
                        let result = await BrowserBridge.close(tab)
                        try? await Task.sleep(for: .milliseconds(450))
                        let after = Defaults[.antiDoomEnabled]
                            ? await DoomShot.capture(pid: pid, windowID: window?.id, quartzBounds: bounds, label: "after")
                            : nil
                        DoomShot.log("close \(tab.browser.name) win=\(tab.windowID) tab=\(tab.index)/\(count) url=\(tab.url) -> \(result.detail) before=\(before?.lastPathComponent ?? "-") after=\(after?.lastPathComponent ?? "-")")
                        // "gate:" = never dispatched (interrupted); "gone:" = target changed (stale).
                        let failed = !result.closed && !result.detail.hasPrefix("gate:") && !result.detail.hasPrefix("gone:")
                        // Safari can move another identical URL into the exact same position.
                        if !result.closed || tab.tabID != 0 {
                            self.noteOutcome(tab.key, closed: result.closed, failed: failed)
                        }
                        if !result.closed { sweep.failedKeys.insert(tab.key) }
                        if result.closed { sweep.counts[winKey] = count - 1 }
                        return result.closed
                    }
                }
                return nil
            }

            /// The next planned tab; once the plan is used up, rescan so tabs opened while the duck
            /// was working (or walking home) are picked up immediately.
            func nextOrRescan() async -> DuckTrip? {
                if let stop = await nextStop() { return stop }
                guard Defaults[.antiDoomEnabled] else { return nil }
                let fresh = await planSweep(exclude: sweep.failedKeys)
                guard !fresh.isEmpty, Defaults[.antiDoomEnabled] else { return nil }
                sweep.plan = fresh; sweep.next = 0; sweep.counts = [:]
                return await nextStop()
            }

            guard Defaults[.antiDoomEnabled], let first = await nextStop() else { return }
            await DuckController.shared.run(first, hasQueuedTrip: { !self.queue.isEmpty }, next: { await nextOrRescan() })

        case .app(let pid, let bundleID):
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            // Re-read the front window after any previous trip has finished.
            let windows = Self.windows(of: pid)
            let bounds = windows.first { $0.rect.width > 100 && $0.rect.height > 180 }?.rect
                ?? windows.first { $0.rect.width > 100 && $0.rect.height > 100 }?.rect
                ?? CGRect(origin: .zero, size: NSScreen.screens.first?.frame.size ?? .zero)
            guard let layout = await Self.layout(bounds: bounds, windows: windows, bundleID: bundleID) else { return }
            let point = DuckGeometry.appTarget(windowCocoa: layout.rect)
            let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? layout.screen
            let trip = DuckTrip(target: point, facingLeft: true, screenFrame: screen.frame) {
                guard Self.stillEnforceable(target), let app = NSRunningApplication(processIdentifier: pid),
                      app.bundleIdentifier == bundleID,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
                let quit = await Self.quit(app, stillEnforceable: { Self.stillEnforceable(target) })
                self.noteOutcome(target.key, closed: quit, failed: !quit)
                return quit
            }
            guard Self.stillEnforceable(target) else { return }
            await DuckController.shared.run(trip, hasQueuedTrip: { !self.queue.isEmpty })
        }
    }

    private typealias Window = (id: CGWindowID, rect: CGRect, name: String)

    private typealias Layout = (rect: CGRect, screen: NSScreen, fullScreen: Bool)

    private static func measureClose(pid: pid_t, windowID: CGWindowID?, bounds: CGRect, layout: Layout,
                                     estimate: CGPoint, active: Bool, count: Int) async -> CGPoint? {
        let snap: DoomShot.Snapshot?
        if layout.fullScreen {
            guard let id = layout.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let height = NSScreen.screens.first?.frame.height else { return nil }
            let quartz = DuckGeometry.flipVertical(layout.rect, primaryHeight: height)
            snap = await DoomShot.tabStrip(pid: pid, quartzFrame: quartz, displayID: id)
        } else {
            snap = await DoomShot.snapshot(pid: pid, windowID: windowID, quartzBounds: bounds, timeout: 0.75)
        }
        guard let snap else { return nil }
        // In crowded strips Chrome hides the inactive Xs and widens the active tab.
        let crowded = layout.rect.width / CGFloat(max(count, 1)) < 120 && active
        return DoomTabProbe.closeButton(in: snap.image, scale: snap.scale, estimated: estimate,
                                        horizontalRange: crowded ? 160 : 90)
    }

    private static func layout(bounds: CGRect, windows: [Window], bundleID: String) async -> Layout? {
        let spaces = await FullScreenMonitor.shared.detectFullscreenApps()
        guard let height = NSScreen.screens.first?.frame.height else { return nil }
        let window = DuckGeometry.flipVertical(bounds, primaryHeight: height)
        guard let screen = DuckGeometry.screen(for: window) else { return nil }
        let fullScreen = spaces.contains { $0.screenUUID == screen.displayUUID && $0.runningApps.contains(bundleID) }
        let siblings = windows.map { DuckGeometry.flipVertical($0.rect, primaryHeight: height) }
        let layout = DuckGeometry.browserFrame(window: window, siblings: siblings, screen: screen.frame,
                                               safeTop: screen.safeAreaInsets.top, fullScreenSpace: fullScreen)
        return (layout.rect, screen, layout.fullScreen)
    }

    /// Normal windows of this process, front to back, including separate Chrome toolbar windows.
    private static func windows(of pid: pid_t) -> [Window] {
        guard pid != 0, let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return info.compactMap { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid, (w[kCGWindowLayer as String] as? Int) == 0,
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: d) else { return nil }
            return (id, rect, (w[kCGWindowName as String] as? String) ?? "")
        }
    }

    /// Match the page window by its stable edges. The top may differ when Chrome splits
    /// off its toolbar. The matching window ID keeps capture tied to this exact window.
    private static func matchWindow(in windows: [Window], like b: CGRect, title: String) -> Window? {
        let candidates = windows.filter { window in
            let r = window.rect
            return abs(r.minX - b.minX) <= 3 && abs(r.maxY - b.maxY) <= 3 && abs(r.width - b.width) <= 3
        }
        // Stacked windows can share left/bottom/width. The window's title identifies it: narrow the
        // matches to those whose window-server name matches the scripted title, then (only if that
        // still leaves several) take the one whose top and height are closest to the reported ones.
        var pool = candidates
        if !title.isEmpty {
            let named = candidates.filter { !$0.name.isEmpty && ($0.name == title || $0.name.hasPrefix(title) || title.hasPrefix($0.name)) }
            if !named.isEmpty { pool = named }
        }
        return pool.min { abs($0.rect.minY - b.minY) < abs($1.rect.minY - b.minY) }
    }

    /// Asks the app to quit politely (never force-quits, so unsaved work gets its save prompt).
    /// If it is still running afterwards, hides it instead.
    private static func quit(_ app: NSRunningApplication, stillEnforceable: @MainActor () -> Bool) async -> Bool {
        _ = app.terminate()
        try? await Task.sleep(for: .seconds(2))
        if app.isTerminated { return true }
        // The rule may have been deleted (or the slider switched off) during the wait.
        guard stillEnforceable() else { return false }
        app.hide()
        return false
    }
}
