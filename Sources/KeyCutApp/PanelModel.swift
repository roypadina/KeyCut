import Foundation
import KeyCutCore

/// Pure helpers behind the quick panel and the Shortcuts window (tested in PanelModelTests).

// MARK: - Panel height (N6)

enum PanelLayout {
    /// Wide enough for a New row's three buttons beside its keys, and for descriptions next to the keycap column.
    static let width: CGFloat = 540
    static let minHeight: Double = 340
    static let maxHeight: Double = 560
    static let header: Double = 48, footer: Double = 40, sectionHeader: Double = 34, row: Double = 28
    static let banner: Double = 100, emptyBlock: Double = 290
    /// A shown category lists this many built-in rows in the quick list before "Show N More".
    static let builtinCap = 8

    /// A group's built-in rows in the quick list: the first `builtinCap` until "Show N More" (or while searching).
    static func visibleBuiltin(_ rows: [BuiltinShortcut], expanded: Bool) -> [BuiltinShortcut] {
        expanded ? rows : Array(rows.prefix(builtinCap))
    }
    /// Computed once when the panel opens and fixed while typing, so results never make it jump. Review takes one row:
    /// it opens collapsed, and its rows scroll with the list when expanded.
    static func height(review: Bool, groups: Int, rows: Int, banner: Bool, stale: Bool = false) -> Double {
        var h = header + footer + (banner ? Self.banner : 0) + (stale && !banner ? sectionHeader + row + 24 : 0)
        if review { h += sectionHeader }
        h += rows == 0 ? emptyBlock : Double(groups) * sectionHeader + Double(rows) * row
        return min(max(h, minHeight), maxHeight)
    }

    /// Review expanded lists the newest few; the rest are in the Shortcuts window.
    static let reviewCap = 3

    /// Waiting rows the quick list shows: none while Review is collapsed, the 3 newest when expanded, every match while
    /// searching (a search result never hides behind the collapsed row).
    static func reviewRows(total: Int, expanded: Bool, searching: Bool) -> Int {
        searching ? total : expanded ? min(total, reviewCap) : 0
    }
}

// MARK: - Grouping (current app first) — the one list builder for the panel and the window

enum GroupID: Hashable {
    case scope(Scope)
    case category(String)
}

/// One group of the list: an app (or Global) with the user's rows and that app's shown built-in rows, or a built-in
/// category (General, Edit, Windows & Tabs, macOS).
struct KeptGroup: Identifiable, Equatable {
    let scope: Scope  // .global for a category group
    var category: String?
    var isCurrentApp = false
    let items: [KeptShortcut]
    var builtin: [BuiltinShortcut] = []
    var id: GroupID { category.map(GroupID.category) ?? .scope(scope) }
    var title: String {
        category == KeptGroups.pcCategory ? "On a PC" : category.flatMap { BuiltinCatalog.category($0)?.name } ?? scope.title
    }
    var count: Int { items.count + builtin.count }
}

enum KeptGroups {
    static let categoryGroups = [BuiltinCatalog.general, BuiltinCatalog.edit, BuiltinCatalog.windows, BuiltinCatalog.macos]
    /// The group PC-key matches lead with (preset option "Show PC keys").
    static let pcCategory = "pc"

    /// "ctrl c", "Ctrl+C", "ctrl + shift + t" → the same tokens as a row's PC key.
    static func pcTokens(_ text: String) -> [String] {
        let aliases = ["control": "ctrl", "⌃": "ctrl", "windows": "win", "plus": "+", "escape": "esc"]
        return text.lowercased().split(whereSeparator: { $0 == " " || $0 == "+" }).map { aliases[String($0)] ?? String($0) }
            .filter { !$0.isEmpty }.sorted()
    }

    /// The app you were in → Global → other apps A–Z (each: yours A–Z by description, then its shown built-in rows)
    /// → General → Edit → Windows & Tabs → macOS. `builtin`: the rows that apply on this Mac, in display order.
    /// One key, one row: a kept entry replaces its built-in twin; a General row hides the macOS row on the same keys.
    /// The preset's app limit applies to the default view only (never to the front app, Global or search).
    static func make(kept: [KeptShortcut], filter: AppFilter = .all, query: ShortcutQuery = .all,
                     currentApp: String? = nil, builtin: [BuiltinShortcut] = [], preset: Preset? = nil,
                     search: String = "") -> [KeptGroup] {
        let limited = query == .all ? preset?.apps : nil
        let listsApp = { (id: String) in id == currentApp || limited?.contains(id) ?? true }
        let items = kept.filter { k in
            filter.includes(k) && query.matches(k) && (k.scope.bundleID.map(listsApp) ?? true)
        }
        let byScope = Dictionary(grouping: items, by: \.listScope)  // a Global entry with an owner lists under its app
        let sortRows = { (rows: [KeptShortcut]) in
            rows.sorted { $0.note.localizedStandardCompare($1.note) == .orderedAscending }
        }
        let shown = shownBuiltin(builtin, kept: kept, preset: preset, query: query)
        var appRows: [String: [BuiltinShortcut]] = [:]
        for r in shown { if case let .app(id) = r.scope, listsApp(id) { appRows[id, default: []].append(r) } }

        // app groups: kept rows' apps plus apps with shown built-in rows
        var apps: [String: Scope] = [:]
        for scope in byScope.keys where scope != .global { if let id = scope.bundleID { apps[id] = scope } }
        for id in appRows.keys where apps[id] == nil {
            apps[id] = .app(appRows[id]?.first?.owner ?? AppRef(bundleID: id, name: AppDisplayNames.name(id)))
        }
        func appGroup(_ id: String, current: Bool) -> KeptGroup? {
            guard let scope = apps[id], filter.includes(scope) else { return nil }
            return KeptGroup(scope: scope, isCurrentApp: current, items: sortRows(byScope[scope] ?? []), builtin: appRows[id] ?? [])
        }
        var groups: [KeptGroup] = []
        // With PC keys on, a search typed the Windows way ("ctrl c") lists the shown rows with that PC key first.
        if preset?.pcKeys == true, query != .all {
            let typed = pcTokens(search)
            let pc = builtin.filter { r in preset?.isShown(r) == true && r.pc.map(pcTokens) == typed && !hasKeptTwin(r, kept) }
            if !pc.isEmpty { groups.append(KeptGroup(scope: .global, category: pcCategory, items: [], builtin: pc)) }
        }
        if let currentApp, let g = appGroup(currentApp, current: true) { groups.append(g) }
        if let global = byScope[.global] { groups.append(KeptGroup(scope: .global, items: sortRows(global))) }
        groups += apps.filter { $0.key != currentApp }
            .sorted { $0.value.title.localizedStandardCompare($1.value.title) == .orderedAscending }
            .compactMap { appGroup($0.key, current: false) }
        if filter == .all || filter == .global {
            for category in categoryGroups {
                let rows = shown.filter { $0.category == category && !isApp($0) }
                if !rows.isEmpty { groups.append(KeptGroup(scope: .global, category: category, items: [], builtin: rows)) }
            }
        }
        // one key, one row: a row in the PC group doesn't list again further down
        if let pc = groups.first(where: { $0.category == pcCategory }) {
            let ids = Set(pc.builtin.map(\.id))
            groups = [pc] + groups.dropFirst().map { g in
                var g = g
                g.builtin.removeAll { ids.contains($0.id) }
                return g
            }
        }
        return groups.filter { $0.count > 0 }
    }

    private static func isApp(_ r: BuiltinShortcut) -> Bool { if case .app = r.scope { true } else { false } }

    /// Built-in rows the preset shows, matching the query, minus kept twins and macOS rows a shown General row covers.
    static func shownBuiltin(_ builtin: [BuiltinShortcut], kept: [KeptShortcut], preset: Preset?, query: ShortcutQuery) -> [BuiltinShortcut] {
        guard let preset else { return [] }
        let shown = builtin.filter(preset.isShown)
        let generalCombos = Set(shown.filter { $0.category == BuiltinCatalog.general }.map(\.combo))
        return shown.filter { r in
            if r.category == BuiltinCatalog.macos && generalCombos.contains(r.combo) { return false }
            if hasKeptTwin(r, kept) { return false }
            return matches(query, r)
        }
    }

    /// Rule 1 of "one key, one row": a kept entry on the same keys that is Global, or for the row's app.
    static func hasKeptTwin(_ r: BuiltinShortcut, _ kept: [KeptShortcut]) -> Bool {
        kept.contains { k in
            guard k.combo == r.combo else { return false }
            if k.scope == .global { return true }
            if case let .app(id) = r.scope { return k.scope.bundleID == id }
            return false
        }
    }

    static func matches(_ query: ShortcutQuery, _ r: BuiltinShortcut) -> Bool {
        let app: String = if case let .app(id) = r.scope { r.owner?.name ?? AppDisplayNames.name(id) } else { "" }
        return query.matches(combo: r.combo, texts: [r.title, r.categoryName, app,
                                                     r.owner?.name ?? ""])
    }

    /// Search's "Built-in" section: hidden rows that match, up to `limit`, in this order: the app you were in, On This
    /// Mac, macOS, Edit, Windows & Tabs, other apps. General never (hidden General rows stay out of search; shown ones
    /// are in the results already). Nothing when the preset says search finds only your shortcuts.
    /// A key search ("=⇧⌘K" or the key filter bar) lists everything on those keys: General too, whatever the preset, no limit.
    static func hiddenMatches(_ query: ShortcutQuery, builtin: [BuiltinShortcut], found: [BuiltinShortcut],
                              kept: [KeptShortcut], preset: Preset, currentApp: String?, limit: Int = 5)
        -> (rows: [BuiltinShortcut], more: Int) {
        let byKeys = query.isKeySearch
        guard query != .all, preset.searchHidden || byKeys else { return ([], 0) }
        let limit = byKeys ? Int.max : limit
        let hidden = builtin.filter { !preset.isShown($0) && (byKeys || !$0.basic) && matches(query, $0) && !hasKeptTwin($0, kept) }
        func rank(_ r: BuiltinShortcut) -> Int {
            if case let .app(id) = r.scope { return id == currentApp ? 0 : 5 }
            switch r.category {
            case BuiltinCatalog.macos: return 2
            case BuiltinCatalog.edit: return 3
            default: return 4
            }
        }
        let foundHits = found.filter { matches(query, $0) && !hasKeptTwin($0, kept) }
        let ordered = hidden.filter { rank($0) == 0 } + foundHits
            + hidden.filter { rank($0) > 0 }.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        return (Array(ordered.prefix(limit)), max(0, ordered.count - limit))
    }

    /// Apps with kept shortcuts (their own, or Global ones they own), A–Z, with their counts (filter menu, sidebar).
    static func apps(_ kept: [KeptShortcut]) -> [(app: AppRef, count: Int)] {
        Dictionary(grouping: kept.compactMap { k -> AppRef? in if case let .app(a) = k.listScope { a } else { nil } }, by: \.bundleID)
            .compactMap { _, refs in refs.first.map { ($0, refs.count) } }
            .sorted { $0.app.name.localizedStandardCompare($1.app.name) == .orderedAscending }
    }
}

extension BuiltinShortcut {
    /// A shortcut found on this Mac shown as a read-only row (search, On This Mac): same look, its owner's icon.
    init(found e: ExternalShortcut) {
        let scope: BuiltinScope = e.anyApp ? .anyApp : e.scope.bundleID.map(BuiltinScope.app) ?? .global
        self.init(combo: e.combo, title: e.title, scope: scope, category: "found", owner: e.owner,
                  id: "found-\(e.source.rawValue)-\(e.combo.keyCode)-\(e.combo.modifiers.rawValue)-\(e.scope.bundleID ?? (e.anyApp ? "any" : "global"))")
    }

    /// "Finder", "Edit", "Slack menu": the row's group on the Hidden page and in search hits.
    var categoryName: String {
        BuiltinCatalog.category(category)?.name ?? (isMenu ? "\(owner?.name ?? "App") menu" : category == "found" ? "On This Mac" : "Built-in")
    }

    /// Where Keep… puts it: global and any-app rows → Global, app rows → that app.
    var keepScope: Scope {
        if case let .app(id) = scope { return .app(owner ?? AppRef(bundleID: id, name: AppDisplayNames.name(id))) }
        return .global
    }
}

// MARK: - Sorted quick list

/// A quick-list row in a sorted list: one of yours, or a shown built-in or menu row.
enum ListRow: Identifiable, Equatable {
    case kept(KeptShortcut)
    case builtin(BuiltinShortcut)

    /// The id the saved order and usage.json use: the kept entry's UUID, the built-in row's own id.
    var id: String {
        switch self {
        case let .kept(k): k.id.uuidString
        case let .builtin(b): b.id
        }
    }

    var rowID: RowID {
        switch self {
        case let .kept(k): .kept(k.id)
        case let .builtin(b): .builtin(b.id)
        }
    }

    func key(_ usage: [String: RowUsage]) -> QuickListSorting.Key {
        switch self {
        case let .kept(k): QuickListSorting.Key(id: id, name: k.note, count: k.useCount, lastUsed: k.lastUsed)
        case let .builtin(b): QuickListSorting.Key(id: id, name: b.title, count: usage[b.id]?.count ?? 0, lastUsed: usage[b.id]?.lastUsed)
        }
    }
}

extension KeptGroup {
    /// "global", "app:<bundle id>", "category:<id>": the section's id in the saved app order.
    var key: String { category.map { "category:" + $0 } ?? scope.bundleID.map { "app:" + $0 } ?? "global" }
    var rows: [ListRow] { items.map(ListRow.kept) + builtin.map(ListRow.builtin) }
}

enum QuickListRows {
    /// The groups as they list with no current app: the app you were in goes back to its A–Z place, so rows and
    /// sections without a saved place don't move each time the panel opens over another app.
    static func stable(_ groups: [KeptGroup]) -> [KeptGroup] {
        guard let i = groups.firstIndex(where: \.isCurrentApp) else { return groups }
        var out = groups
        let current = out.remove(at: i)
        let at = out.firstIndex { g in
            g.category == nil ? g.scope != .global && g.title.localizedStandardCompare(current.title) == .orderedDescending
                : g.category != KeptGroups.pcCategory
        } ?? out.endIndex
        out.insert(current, at: at)
        return out
    }

    /// Most Used, Recently Used, Manual: every row of `groups` in one list, apps mixed.
    static func flat(_ groups: [KeptGroup], _ mode: QuickListSort, order: QuickListOrder, usage: [String: RowUsage]) -> [ListRow] {
        QuickListSorting.sorted(stable(groups).flatMap(\.rows), mode, order: order.rows) { $0.key(usage) }
    }

    /// Manual by App: the groups in the saved app order, each one's rows in the saved row order.
    static func byApp(_ groups: [KeptGroup], order: QuickListOrder, usage: [String: RowUsage]) -> [(group: KeptGroup, rows: [ListRow])] {
        QuickListSorting.sorted(stable(groups), .manual, order: order.apps) { QuickListSorting.Key(id: $0.key, name: $0.title) }
            .map { g in (g, QuickListSorting.sorted(g.rows, .manual, order: order.rows) { $0.key(usage) }) }
    }

    /// A Manual by App section's rows now: every one of yours, built-in rows up to the cap until "Show N More".
    static func visible(_ rows: [ListRow], expanded: Bool) -> [ListRow] {
        let builtin = rows.compactMap { if case let .builtin(b) = $0 { b } else { nil } }
        let shown = Set(PanelLayout.visibleBuiltin(builtin, expanded: expanded).map(\.id))
        return rows.filter { if case let .builtin(b) = $0 { shown.contains(b.id) } else { true } }
    }
}

// MARK: - Attribution of a waiting press

enum Attribution: Equatable {
    case pressedIn(AppRef)
    case ownedBy(AppRef, ShortcutSource)
    case macOS
    case unknown
    case noApp  // you said it isn't the guessed app's

    /// Row text: "in Ghostex", "NtfyBar's shortcut", "macOS shortcut", "in an unnamed app".
    var text: String {
        switch self {
        case let .pressedIn(app): "in \(app.name)"
        case let .ownedBy(app, _): "\(app.name)'s shortcut?"  // read from its settings: a guess
        case .macOS: "macOS shortcut"
        case .unknown: "in an unnamed app"
        case .noApp: "No app"
        }
    }

    var icon: IconSubject {
        switch self {
        case let .pressedIn(app), let .ownedBy(app, _): .app(app.bundleID)
        case .macOS: .macOS
        case .unknown, .noApp: .unknown
        }
    }
}

extension PendingShortcut {
    /// For owned items `app` is the owner (the pressed-in app is gone), so the copy names the owner only.
    var attribution: Attribution {
        if disowned == true { return .noApp }
        return switch (owner, app) {
        case (.system?, _): .macOS
        case let (owner?, app?): .ownedBy(app, owner)
        case (nil, let app?): .pressedIn(app)
        default: .unknown
        }
    }
}

// MARK: - Keyboard navigation (N7)

/// A row the panel's highlight can sit on.
enum RowID: Hashable {
    case pending(String)
    case kept(UUID)
    case ignored(String)  // IgnoredCombo.id (Shortcuts window › Ignored)
    case builtin(String)  // BuiltinShortcut.id (shown built-in, search hits, On This Mac, Hidden)
}

enum PanelNav {
    /// ↑/↓ through every row in order; stops at the ends. Nothing highlighted: ↓ takes the first row, ↑ the last.
    static func move(_ current: RowID?, by step: Int, in sections: [[RowID]]) -> RowID? {
        let rows = sections.flatMap { $0 }
        guard !rows.isEmpty else { return nil }
        guard let current, let i = rows.firstIndex(of: current) else { return step > 0 ? rows.first : rows.last }
        return rows[min(max(i + step, 0), rows.count - 1)]
    }

    /// ⌘↓ / ⌘↑: the first row of the next / previous section (Spotlight's convention).
    static func jump(_ current: RowID?, forward: Bool, in sections: [[RowID]]) -> RowID? {
        let nonEmpty = sections.filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else { return nil }
        guard let current, let s = nonEmpty.firstIndex(where: { $0.contains(current) }) else {
            return forward ? nonEmpty.first?.first : nonEmpty.last?.first
        }
        let target = forward ? min(s + 1, nonEmpty.count - 1) : (nonEmpty[s].first == current ? max(s - 1, 0) : s)
        return nonEmpty[target].first
    }
}

// MARK: - Memorable free keys (N5)

extension FreeShortcutFinder {
    /// The letters and digits of `word`, in order, that are free under the grid's modifiers: "clipboard" with C taken
    /// gives L, I, P, B, O, A, R, D.
    static func memorable(word: String, in grid: [[Key]]) -> [KeyCombo] {
        let free = grid.joined().filter { $0.status == .free }
        var seen = Set<UInt16>(), out: [KeyCombo] = []
        for ch in word.uppercased() {
            guard let key = free.first(where: { $0.combo.keyLabel == String(ch) }), seen.insert(key.id).inserted else { continue }
            out.append(key.combo)
        }
        return out
    }
}
