import Foundation

/// Persists first-seen timestamps for aria2 task GIDs so downloads can be sorted by Date Added
/// across polls and app restarts (since aria2 RPC does not expose a native creation timestamp).
public final class TaskTimestampTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var timestamps: [String: TimeInterval]
    private let maxEntries: Int
    private let persistenceKey: String?
    private let defaults: UserDefaults?

    public init(
        persistenceKey: String? = "aria2flow.taskFirstSeenAt",
        defaults: UserDefaults? = .standard,
        maxEntries: Int = 1000
    ) {
        self.persistenceKey = persistenceKey
        self.defaults = defaults
        self.maxEntries = max(50, maxEntries)
        if let persistenceKey,
           let defaults,
           let saved = defaults.dictionary(forKey: persistenceKey) as? [String: TimeInterval] {
            self.timestamps = saved
        } else {
            self.timestamps = [:]
        }
    }

    /// Records timestamps for any unseen GIDs in `gids` using staggered micro-increments
    /// so batch-added tasks preserve their relative order deterministically.
    public func recordSeen(gids: [String], now: Date = Date()) {
        lock.lock()
        var changed = false
        let base = now.timeIntervalSince1970
        for (idx, gid) in gids.enumerated() where timestamps[gid] == nil {
            // Preserve order in snapshot (earlier index = slightly newer if active list is newest-first)
            timestamps[gid] = base - Double(idx) * 0.0001
            changed = true
        }

        if timestamps.count > maxEntries {
            let activeSet = Set(gids)
            let removable = timestamps
                .filter { !activeSet.contains($0.key) }
                .sorted { $0.value < $1.value }
            let toDrop = timestamps.count - maxEntries
            for item in removable.prefix(max(0, toDrop)) {
                timestamps.removeValue(forKey: item.key)
                changed = true
            }
        }

        let snapshot = changed ? timestamps : nil
        lock.unlock()

        if let snapshot, let persistenceKey, let defaults {
            defaults.set(snapshot, forKey: persistenceKey)
        }
    }

    public func timestamp(for gid: String) -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return timestamps[gid] ?? 0
    }
}
