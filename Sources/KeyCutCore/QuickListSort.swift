import Foundation

/// How the quick list orders its rows (Settings › General, the ⋯ menu). All but Manual by App are one list across apps.
public enum QuickListSort: String, Codable, CaseIterable, Sendable {
    case mostUsed, recentlyUsed, manual, manualByApp

    public var title: String {
        switch self {
        case .mostUsed: "Most Used"
        case .recentlyUsed: "Recently Used"
        case .manual: "Manual"
        case .manualByApp: "Manual by App"
        }
    }

    public var isManual: Bool { self == .manual || self == .manualByApp }
}

/// Uses of a listed built-in or menu row (usage.json, by row id). Kept shortcuts keep theirs in kept.json.
public struct RowUsage: Codable, Equatable, Sendable {
    public var count: Int
    public var lastUsed: Date?

    public init(count: Int = 0, lastUsed: Date? = nil) {
        self.count = count
        self.lastUsed = lastUsed
    }
}

/// The quick list's own order (order.json): row ids for Manual and for the rows inside each app in Manual by App;
/// section ids for the apps in Manual by App.
public struct QuickListOrder: Codable, Equatable, Sendable {
    public var rows: [String] = []
    public var apps: [String] = []

    public init(rows: [String] = [], apps: [String] = []) {
        self.rows = rows
        self.apps = apps
    }
}

public enum QuickListSorting {
    public struct Key: Sendable {
        public var id: String
        public var name: String
        public var count: Int
        public var lastUsed: Date?

        public init(id: String, name: String, count: Int = 0, lastUsed: Date? = nil) {
            self.id = id
            self.name = name
            self.count = count
            self.lastUsed = lastUsed
        }
    }

    /// Most Used: count, then last used, then name. Recently Used: last used, never-used last by name. Manual (both):
    /// the saved order; rows it doesn't have yet keep their given order after it. Ties keep the given order.
    public static func sorted<T>(_ rows: [T], _ mode: QuickListSort, order: [String] = [], key: (T) -> Key) -> [T] {
        let keys = rows.map(key)
        let position = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        func byName(_ a: Int, _ b: Int) -> Bool? {
            switch keys[a].name.localizedStandardCompare(keys[b].name) {
            case .orderedAscending: true
            case .orderedDescending: false
            case .orderedSame: nil
            }
        }
        func byDate(_ a: Int, _ b: Int) -> Bool? {
            switch (keys[a].lastUsed, keys[b].lastUsed) {
            case let (x?, y?) where x != y: x > y
            case (_?, nil): true
            case (nil, _?): false
            default: nil
            }
        }
        let indices = rows.indices.sorted { a, b in
            let first: Bool?
            switch mode {
            case .mostUsed:
                first = keys[a].count != keys[b].count ? keys[a].count > keys[b].count : byDate(a, b) ?? byName(a, b)
            case .recentlyUsed:
                first = byDate(a, b) ?? byName(a, b)
            case .manual, .manualByApp:
                let pa = position[keys[a].id] ?? Int.max, pb = position[keys[b].id] ?? Int.max
                first = pa != pb ? pa < pb : nil
            }
            return first ?? (a < b)
        }
        return indices.map { rows[$0] }
    }

    /// `ids` with `id` moved into `target`'s place (after it when moving down, before it when moving up).
    public static func moving(_ id: String, to target: String, in ids: [String]) -> [String] {
        guard let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target), from != to else { return ids }
        var out = ids
        out.remove(at: from)
        out.insert(id, at: to)
        return out
    }

    /// `ids` with `id` moved right before or right after `target`.
    public static func placing(_ id: String, next target: String, after: Bool, in ids: [String]) -> [String] {
        guard id != target, ids.contains(id), ids.contains(target) else { return ids }
        var out = ids.filter { $0 != id }
        let t = out.firstIndex(of: target)!
        out.insert(id, at: after ? t + 1 : t)
        return out
    }

    /// The saved order after the listed rows were rearranged to `visible`: they take the slots they held, every other
    /// row keeps its place (an app filter shows only part of the list). Listed rows the order didn't have join at the
    /// end; ids not in `existing` are dropped.
    public static func reorder(_ visible: [String], in order: [String], existing: Set<String>) -> [String] {
        var base = order.filter(existing.contains)
        let saved = Set(base)
        base += visible.filter { !saved.contains($0) }
        let moving = Set(visible)
        var next = visible.makeIterator()
        return base.map { moving.contains($0) ? next.next() ?? $0 : $0 }
    }
}
