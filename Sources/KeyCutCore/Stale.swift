import Foundation

/// Rediscovery: kept shortcuts not used lately. Measured from the latest recorded use of any kept shortcut, not from
/// today, so a month with KeyCut quit or paused doesn't make everything look forgotten.
public enum Stale {
    public static let unusedFor: TimeInterval = 30 * 86_400  // after the latest recorded use
    public static let neverUsedFor: TimeInterval = 14 * 86_400  // added this long ago and never used

    /// Never-used first (oldest added first), then oldest use first. Shortcuts the tap never sees (a key alone, ⇧ + a
    /// key) never count: they have no use data. Kept ⌥ keys and modifier-only gestures are seen.
    public static func stale(_ kept: [KeptShortcut], now: Date) -> [KeptShortcut] {
        let candidates = kept.filter { $0.combo.isShortcutCandidate || $0.combo.isOptionKey || $0.combo.isModifierOnly }
        let latest = candidates.compactMap(\.lastUsed).max()
        let never = candidates.filter { $0.lastUsed == nil && now.timeIntervalSince($0.created) > neverUsedFor }
            .sorted { $0.created < $1.created }
        let old = candidates.filter { k in
            guard let used = k.lastUsed, let latest else { return false }
            return latest.timeIntervalSince(used) > unusedFor
        }
        .sorted { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        return never + old
    }

    /// The quick list's one row a day: the same all day (day number modulo the count), from the app you were in when
    /// it has stale ones.
    public static func pick(_ stale: [KeptShortcut], day: Int, currentApp: String?) -> KeptShortcut? {
        let here = stale.filter { currentApp != nil && $0.listScope.bundleID == currentApp }
        let pool = here.isEmpty ? stale : here
        guard !pool.isEmpty else { return nil }
        return pool[((day % pool.count) + pool.count) % pool.count]
    }

    /// Whole days since the reference date in the current calendar (changes at local midnight).
    public static func dayNumber(_ date: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: Date(timeIntervalSinceReferenceDate: 0), to: calendar.startOfDay(for: date)).day ?? 0
    }
}
