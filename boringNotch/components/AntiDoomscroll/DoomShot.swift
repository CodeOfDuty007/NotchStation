//
//  DoomShot.swift
//  boringNotch
//

import AppKit
import CoreGraphics
import ScreenCaptureKit

/// Before/after screenshots of the window the duck is about to act on, plus a plain-text log of
/// every attempt, kept in Application Support/DoomLog. Screenshots need the Screen Recording
/// permission; without it they are skipped (the log still records why).
enum DoomShot {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("DoomLog", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func log(_ line: String) {
        let url = directory.appendingPathComponent("log.txt")
        let text = "\(ISO8601DateFormatter().string(from: Date())) \(line)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(Data(text.utf8)); try? handle.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Asks for Screen Recording up front (when the switch is turned on), so the system prompt
    /// never steals focus from the browser in the middle of a trip.
    static func requestAccessIfNeeded() {
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
    }

    /// A captured window plus its pixels-per-point scale.
    struct Snapshot: @unchecked Sendable {
        let image: CGImage
        let scale: CGFloat
    }

    /// Captures just this browser window (not the whole screen). Never blocks for long: window
    /// capture can hang or fail (e.g. full-screen windows on another Space), and the close must not
    /// wait on it, so it gives up after `timeout` seconds.
    static func snapshot(pid: pid_t, windowID: CGWindowID?, quartzBounds: CGRect, timeout: Double = 1.5) async -> Snapshot? {
        guard CGPreflightScreenCaptureAccess() else { return nil }
        return await withTimeout(timeout) { await rawSnapshot(pid: pid, windowID: windowID, quartzBounds: quartzBounds) }
    }

    /// Chrome can host the strip in a separate window in full screen. Sample just the
    /// top of the browser on that display, including its auxiliary windows. Capturing
    /// the page alone can scale the entire composite into the smaller page dimensions.
    static func tabStrip(pid: pid_t, quartzFrame: CGRect, displayID: CGDirectDisplayID) async -> Snapshot? {
        guard CGPreflightScreenCaptureAccess() else { return nil }
        return await withTimeout(0.75) {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                guard let display = content.displays.first(where: { $0.displayID == displayID }),
                      let app = content.applications.first(where: { $0.processID == pid }) else { return nil }
                let filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
                let config = SCStreamConfiguration()
                let strip = CGRect(x: quartzFrame.minX, y: quartzFrame.minY, width: quartzFrame.width, height: 44)
                let bounds = CGDisplayBounds(displayID)
                guard bounds.contains(strip) else { return nil }
                config.sourceRect = strip.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
                let scale = CGFloat(filter.pointPixelScale)
                config.width = Int(strip.width * scale)
                config.height = Int(strip.height * scale)
                config.showsCursor = false
                config.ignoreShadowsDisplay = true
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                return Snapshot(image: image, scale: scale)
            } catch {
                return nil
            }
        }
    }

    /// Snapshot saved as a PNG (before/after evidence).
    @discardableResult
    static func capture(pid: pid_t, windowID: CGWindowID?, quartzBounds: CGRect, label: String) async -> URL? {
        guard CGPreflightScreenCaptureAccess() else {
            log("screenshot \(label) skipped: Screen Recording permission not granted")
            return nil
        }
        guard let snap = await snapshot(pid: pid, windowID: windowID, quartzBounds: quartzBounds) else {
            log("screenshot \(label) skipped: capture failed or timed out")
            return nil
        }
        let url = directory.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-\(label).png")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, snap.image, nil)
        return CGImageDestinationFinalize(dest) ? url : nil
    }

    private static func rawSnapshot(pid: pid_t, windowID: CGWindowID?, quartzBounds: CGRect) async -> Snapshot? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            // Never substitute another browser window if the original disappeared.
            guard let window = content.windows.first(where: { candidate in
                guard candidate.owningApplication?.processID == pid, candidate.windowLayer == 0 else { return false }
                if let windowID { return candidate.windowID == windowID }
                return candidate.frame == quartzBounds
            }) else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let scale = CGFloat(filter.pointPixelScale)
            let config = SCStreamConfiguration()
            config.ignoreShadowsSingleWindow = true
            config.width = Int(filter.contentRect.width * scale)
            config.height = Int(filter.contentRect.height * scale)
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return Snapshot(image: image, scale: scale)
        } catch {
            log("screenshot failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Runs `op`, returning nil if it hasn't finished after `seconds` (the op is abandoned, not awaited).
    private static func withTimeout<T: Sendable>(_ seconds: Double, _ op: @escaping @Sendable () async -> T?) async -> T? {
        await withCheckedContinuation { (cont: CheckedContinuation<T?, Never>) in
            let once = Once<T?>(cont)
            Task { once.resume(await op()) }
            Task { try? await Task.sleep(for: .seconds(seconds)); once.resume(nil) }
        }
    }

    private final class Once<V>: @unchecked Sendable {
        private let lock = NSLock()
        private var cont: CheckedContinuation<V, Never>?
        init(_ c: CheckedContinuation<V, Never>) { cont = c }
        func resume(_ value: V) {
            lock.lock(); let c = cont; cont = nil; lock.unlock()
            c?.resume(returning: value)
        }
    }
}
