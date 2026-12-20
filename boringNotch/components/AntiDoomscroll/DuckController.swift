//
//  DuckController.swift
//  boringNotch
//

import AppKit
import SwiftUI

/// Where and how the duck should perform one close-the-target trip. Coordinates are Cocoa
/// (origin bottom-left of the primary display), already converted from Quartz coordinates.
struct DuckTrip {
    /// The on-screen point the beak should reach (the tab's X, or an app's red close dot).
    var target: CGPoint
    var facingLeft: Bool
    var screenFrame: CGRect
    /// Runs at the moment of the peck. Returns whether something was really closed.
    var action: @MainActor () async -> Bool
}

extension DuckGeometry {
    /// The screen containing the rect's centre (falls back to the best overlap, then the main screen).
    static func screen(for cocoaRect: CGRect, screens: [NSScreen] = NSScreen.screens) -> NSScreen? {
        let c = CGPoint(x: cocoaRect.midX, y: cocoaRect.midY)
        if let hit = screens.first(where: { $0.frame.contains(c) }) { return hit }
        return screens.max { $0.frame.intersection(cocoaRect).area < $1.frame.intersection(cocoaRect).area } ?? NSScreen.main
    }
}

private extension CGRect { var area: CGFloat { isNull ? 0 : width * height } }

/// Owns the single click-through duck window and drives the choreography:
/// float down from the notch/top edge -> walk to the target -> extend beak -> lunge (close)
/// -> walk slowly back along the screen -> climb up and park at home on the notch.
/// Once docked at home it fades out and stays hidden until the next trip.
@MainActor
final class DuckController {
    static let shared = DuckController()

    private let model = DuckModel()
    private var panel: NSPanel?
    private var aborted = false
    private(set) var isRunning = false
    /// Set while walking home when a new target appears: every animation step then ends at once.
    private var uturn = false

    private let s = DuckGeometry.scale
    private var spriteSize: CGSize { CGSize(width: DuckSpriteView.canvas.width * s, height: DuckSpriteView.canvas.height * s) }
    private init() {}

    func abort() {
        aborted = true
        panel?.orderOut(nil)   // the duck vanishes the moment the switch goes off
    }

    /// One outing: visit `first`, then keep asking `next` for further targets (more tabs to
    /// close) and visit each in turn; only when none are left does the duck head home and dock.
    func run(_ first: DuckTrip, hasQueuedTrip: @escaping @MainActor () -> Bool,
             next: @escaping @MainActor () async -> DuckTrip? = { nil }) async {
        guard !isRunning else { return }
        isRunning = true
        aborted = false
        defer {
            self.panel?.orderOut(nil)
            isRunning = false
        }

        let panel = ensurePanel()
        model.beak = 0; model.leanDegrees = 0; model.bob = 0; model.opacity = 1; model.scale = 1; model.footPhase = 0

        var stop = first
        var last: (x: CGFloat, y: CGFloat, screen: CGRect)?
        outer: while true {
        uturn = false
        model.opacity = 1; model.scale = 1
        while true {
            let screen = stop.screenFrame
            let dir: CGFloat = stop.facingLeft ? -1 : 1
            let point = DuckGeometry.visibleTarget(stop.target, on: screen)
            let stand = DuckGeometry.stand(at: point, facingLeft: stop.facingLeft)
            let standX = stand.x, originY = stand.y

            if let l = last, l.screen == screen {
                // Next tab on the same display: walk over to it.
                let dist = hypot(standX - l.x, originY - l.y)
                model.facingLeft = standX < l.x
                await tween(max(0.5, Double(dist) / 110)) { t in
                    let e = t * t * (3 - 2 * t)
                    self.place(panel, x: l.x + (standX - l.x) * e, y: l.y + (originY - l.y) * e)
                    self.model.footPhase = Int(Double(dist) * e / 6) % 2
                }
                model.footPhase = 0
                model.facingLeft = stop.facingLeft
            } else {
                // First stop (or a tab on another display): drop in from the top edge, then walk up to it.
                model.facingLeft = stop.facingLeft
                let approach = min(max(standX - dir * 90, screen.minX), screen.maxX - spriteSize.width)
                // Order on the target display before dropping in. A panel ordered above
                // the screen can end up in the adjacent display's Space.
                panel.alphaValue = 0
                place(panel, x: approach, y: screen.maxY - spriteSize.height)
                panel.orderFrontRegardless()
                await tween(1.2) { t in
                    let e = CGFloat(1 - pow(1 - t, 3))
                    panel.alphaValue = min(1, t * 5)
                    self.place(panel, x: approach, y: screen.maxY + 4 + (originY - screen.maxY - 4) * e)
                    self.model.bob = CGFloat(sin(t * .pi * 4) * 2 * (1 - t))
                }
                model.bob = 0
                let walk = abs(standX - approach)
                await tween(max(0.3, Double(walk) / 80)) { t in
                    let e = 1 - pow(1 - t, 2)
                    self.place(panel, x: approach + (standX - approach) * e, y: originY)
                    self.model.footPhase = Int(Double(walk) * e / 6) % 2
                }
                model.footPhase = 0
            }
            last = (standX, originY, screen)
            guard !aborted else { return }

            // Lean in and extend the beak, then peck: a quick lunge while the close is dispatched.
            await tween(0.3) { t in
                self.model.beak = CGFloat(t)
                self.model.leanDegrees = 6 * t
            }
            if !aborted {
                await tween(0.1) { t in self.place(panel, x: standX + dir * DuckGeometry.lunge * CGFloat(t), y: originY) }
                guard !aborted else { return }
                _ = await stop.action()
                await tween(0.18) { t in
                    self.place(panel, x: standX + dir * DuckGeometry.lunge * CGFloat(1 - t), y: originY)
                    self.model.beak = CGFloat(1 - t)
                    self.model.leanDegrees = 6 * (1 - t)
                }
            }
            guard !aborted else { return }
            model.beak = 0; model.leanDegrees = 0
            guard let following = await next(), !aborted else { break }
            stop = following
        }
        guard !aborted, !hasQueuedTrip(), let end = last else { return }

        // Back home - only once nothing is left to close. While walking, keep asking for newly
        // opened matching tabs: if any appear, U-turn on the spot instead of docking first.
        var pending: DuckTrip?
        let poller = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(800))
                if Task.isCancelled || self.aborted { break }
                if hasQueuedTrip() { self.uturn = true; break }
                if let n = await next() { pending = n; self.uturn = true; break }
            }
        }
        let docked = await goHome(panel, from: end)
        poller.cancel()
        await poller.value
        guard !aborted else { return }
        if let again = pending {
            stop = again
            if docked {
                last = nil   // hidden at the notch: drop in from the top edge again
            } else {
                let frame = panel.frame
                let screenFrame = DuckGeometry.screen(for: frame)?.frame ?? end.screen
                last = (frame.origin.x, frame.origin.y, screenFrame)
            }
            continue outer
        }
        return
        }
    }

    // MARK: Pieces

    /// The Mac's own (notched / built-in) display: the duck's home, whatever screen it worked on.
    static func homeScreenFrame() -> CGRect? {
        let screens = NSScreen.screens
        let builtIn = screens.first { s in
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
            return CGDisplayIsBuiltin(id) != 0
        }
        return (builtIn ?? screens.first { $0.safeAreaInsets.top > 0 } ?? screens.first)?.frame
    }

    /// Home: centred on the notch, tucked against the top edge of the screen.
    private func homeOrigin(on screen: CGRect) -> CGPoint {
        CGPoint(x: screen.midX - spriteSize.width / 2, y: screen.maxY - spriteSize.height)
    }

    /// Walks the duck home and docks it. Returns false if it was interrupted (U-turn or abort).
    private func goHome(_ panel: NSPanel, from end: (x: CGFloat, y: CGFloat, screen: CGRect)) async -> Bool {
        // On the built-in screen: walk to the notch. On an external screen: walk slowly off the
        // edge toward the built-in display, come in from the matching edge there, carry on.
        let homeFrame = Self.homeScreenFrame() ?? end.screen
        if homeFrame == end.screen {
            return await walkHome(panel, screen: end.screen, from: end.x, y: end.y)
        }
        let exitDir: CGFloat = homeFrame.midX < end.screen.midX ? -1 : 1
        let exitX = exitDir < 0 ? end.screen.minX - spriteSize.width : end.screen.maxX
        model.facingLeft = exitDir < 0
        let dist = abs(exitX - end.x)
        await tween(max(0.5, Double(dist) / 55)) { t in
            self.place(panel, x: end.x + (exitX - end.x) * t, y: end.y)
            self.model.footPhase = Int(Double(dist) * t / 5) % 2
        }
        guard !aborted, !uturn else { return false }
        let entryX = exitDir < 0 ? homeFrame.maxX : homeFrame.minX - spriteSize.width
        let entryY = homeFrame.maxY - spriteSize.height - 70
        place(panel, x: entryX, y: entryY)
        return await walkHome(panel, screen: homeFrame, from: entryX, y: entryY)
    }

    /// Slow walk back along the screen, a gentle climb up to the notch, then fade away.
    private func walkHome(_ panel: NSPanel, screen: CGRect, from x: CGFloat, y: CGFloat) async -> Bool {
        model.beak = 0; model.leanDegrees = 0
        let home = homeOrigin(on: screen)
        model.facingLeft = home.x < x
        let dist = abs(home.x - x)
        await tween(max(0.5, Double(dist) / 55)) { t in
            self.place(panel, x: x + (home.x - x) * t, y: y)
            self.model.footPhase = Int(Double(dist) * t / 5) % 2
            self.model.bob = -abs(CGFloat(sin(t * .pi * max(2, Double(dist) / 30)))) * 2
        }
        model.bob = 0; model.footPhase = 0
        guard !aborted, !uturn else { return false }
        await tween(1.0) { t in
            let e = t * t * (3 - 2 * t)
            self.place(panel, x: home.x, y: y + (home.y - y) * e)
        }
        guard !aborted, !uturn else { return false }
        // Docked: tuck the duck away completely (a parked duck's feet would dangle below the notch).
        await tween(0.35) { t in
            self.model.opacity = 1 - t
            self.model.scale = 1 - 0.5 * CGFloat(t)
        }
        guard !aborted, !uturn else { return false }
        panel.orderOut(nil)
        model.opacity = 1; model.scale = 1; model.facingLeft = false
        return true
    }

    private func place(_ panel: NSPanel, x: CGFloat, y: CGFloat) {
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    /// Runs `step(t)` for t in 0...1 over `duration` seconds at ~60 fps; ends early if aborted or U-turning.
    private func tween(_ duration: Double, _ step: @MainActor (Double) -> Void) async {
        let start = CACurrentMediaTime()
        while !aborted && !uturn {
            let t = min(1, (CACurrentMediaTime() - start) / duration)
            step(t)
            if t >= 1 { return }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let p = DuckPanel(contentRect: NSRect(origin: .zero, size: spriteSize),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.animationBehavior = .none
        p.canHide = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true          // click-through: never blocks the user's browser
        p.level = .screenSaver
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllApplications, .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let root = DuckSpriteView(model: model)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: spriteSize.width, height: spriteSize.height, alignment: .topLeading)
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: spriteSize)
        p.contentView = host
        panel = p
        return p
    }
}

/// Borderless panels may be placed partly/fully off-screen (the duck starts above the top edge).
private final class DuckPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
