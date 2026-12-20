import Foundation

/// Charge each rule only across two consecutive observations of the same foreground app.
/// Switching tabs can change which URL rules match without interrupting an app limit.
struct DoomUsage {
    private var previousPID: Int32?
    private var previousRules = Set<UUID>()
    private var previousTime: Date?

    mutating func observe(pid: Int32, matches: Set<UUID>, at now: Date) -> [UUID: TimeInterval] {
        defer {
            previousPID = pid
            previousRules = matches
            previousTime = now
        }
        // Cap sleep/wake gaps and ignore backwards wall-clock changes.
        let elapsed = min(5, max(0, now.timeIntervalSince(previousTime ?? now)))
        return Dictionary(uniqueKeysWithValues: matches.map { id in
            (id, pid == previousPID && previousRules.contains(id) ? elapsed : 0)
        })
    }
}
