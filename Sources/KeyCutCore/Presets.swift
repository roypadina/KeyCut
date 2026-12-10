import Foundation

/// A named visibility profile: which built-in rows list with the user's shortcuts, plus three options. Visibility is
/// display only: no engine (intake, duplicates, Free finder) reads it.
public struct Preset: Codable, Identifiable, Hashable, Sendable {
    public var id: String  // "default", "new-to-mac", "only-mine", or a UUID string
    public var name: String
    public var shownCategories: Set<String>
    public var shownItems: Set<String>  // row ids shown although their category is hidden
    public var hiddenItems: Set<String>  // row ids hidden although their category is shown
    public var apps: Set<String>?  // bundle ids the lists hold; nil = every app (D-H)
    public var searchHidden: Bool  // search also finds hidden built-in rows
    public var pcKeys: Bool  // show the PC key next to the Mac one

    public init(id: String, name: String, shownCategories: Set<String> = [], shownItems: Set<String> = [],
                hiddenItems: Set<String> = [], apps: Set<String>? = nil, searchHidden: Bool = true, pcKeys: Bool = false) {
        self.id = id
        self.name = name
        self.shownCategories = shownCategories
        self.shownItems = shownItems
        self.hiddenItems = hiddenItems
        self.apps = apps
        self.searchHidden = searchHidden
        self.pcKeys = pcKeys
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Preset"
        shownCategories = try c.decodeIfPresent(Set<String>.self, forKey: .shownCategories) ?? []
        shownItems = try c.decodeIfPresent(Set<String>.self, forKey: .shownItems) ?? []
        hiddenItems = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenItems) ?? []
        apps = try c.decodeIfPresent(Set<String>.self, forKey: .apps)
        searchHidden = try c.decodeIfPresent(Bool.self, forKey: .searchHidden) ?? true
        pcKeys = try c.decodeIfPresent(Bool.self, forKey: .pcKeys) ?? false
    }

    // MARK: built-in presets

    public static let defaultID = "default", newToMacID = "new-to-mac", onlyMineID = "only-mine"

    public static let builtIn: [Preset] = [
        Preset(id: defaultID, name: "Default"),
        Preset(id: newToMacID, name: "New to Mac",
               shownCategories: [BuiltinCatalog.general, BuiltinCatalog.windows, BuiltinCatalog.macos, "finder", "browser"],
               pcKeys: true),
        Preset(id: onlyMineID, name: "Only Mine", searchHidden: false)
    ]

    public var isBuiltIn: Bool { Self.builtIn.contains { $0.id == id } }

    // MARK: visibility

    /// shown = (category shown and the row not hidden on its own) or the row shown on its own.
    public func isShown(_ row: BuiltinShortcut) -> Bool {
        (shownCategories.contains(row.category) && !hiddenItems.contains(row.id)) || shownItems.contains(row.id)
    }

    public mutating func setShown(_ row: BuiltinShortcut, _ on: Bool) {
        shownItems.remove(row.id)
        hiddenItems.remove(row.id)
        let byCategory = shownCategories.contains(row.category)
        if on && !byCategory { shownItems.insert(row.id) }
        if !on && byCategory { hiddenItems.insert(row.id) }
    }

    /// Showing or hiding a category clears its rows' exceptions. `rows`: the category's rows.
    public mutating func setShown(category: String, _ on: Bool, rows: [BuiltinShortcut]) {
        if on { shownCategories.insert(category) } else { shownCategories.remove(category) }
        for r in rows where r.category == category {
            shownItems.remove(r.id)
            hiddenItems.remove(r.id)
        }
    }

    /// Show All / Hide All of the catalogue: every category of `categories`, no catalogue exceptions left. App menu picks
    /// (categories "menu:…", rows "m-…") are the user's own choices and stay.
    public mutating func setAllShown(_ on: Bool, categories: [String]) {
        let menuCategories = shownCategories.filter { $0.hasPrefix(BuiltinCatalog.menuCategoryPrefix) }
        shownCategories = (on ? Set(categories) : []).union(menuCategories)
        shownItems = shownItems.filter { $0.hasPrefix("m-") }
        hiddenItems = hiddenItems.filter { $0.hasPrefix("m-") }
    }

    /// The preset lists rows of this app (the front app and Global always list; search and New ignore the limit).
    public func lists(app bundleID: String) -> Bool { apps?.contains(bundleID) ?? true }
}

/// presets.json: the active preset, user-made presets and edited copies of built-in ones (same id). A built-in
/// preset with no stored copy comes from code; Reset removes the stored copy.
public struct PresetState: Codable, Equatable, Sendable {
    public var active: String
    public var presets: [Preset]

    public init(active: String = Preset.defaultID, presets: [Preset] = []) {
        self.active = active
        self.presets = presets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        active = try c.decodeIfPresent(String.self, forKey: .active) ?? Preset.defaultID
        presets = try c.decodeIfPresent([Preset].self, forKey: .presets) ?? []
    }

    /// Built-in presets (stored copy if edited) in their order, then the user's own A–Z.
    public var all: [Preset] {
        let stored = Dictionary(presets.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return Preset.builtIn.map { stored[$0.id] ?? $0 }
            + presets.filter { !$0.isBuiltIn }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The active preset; an unknown id falls back to Default.
    public var activePreset: Preset { all.first { $0.id == active } ?? all[0] }

    public func isEdited(_ id: String) -> Bool { Preset.builtIn.contains { $0.id == id } && presets.contains { $0.id == id } }

    /// Stores a change; a built-in preset edited back to its code form stops being stored.
    public mutating func update(_ preset: Preset) {
        presets.removeAll { $0.id == preset.id }
        if Preset.builtIn.first(where: { $0.id == preset.id }) != preset { presets.append(preset) }
    }

    public mutating func reset(_ id: String) {
        guard Preset.builtIn.contains(where: { $0.id == id }) else { return }
        presets.removeAll { $0.id == id }
    }

    /// Built-in presets can't be deleted.
    public mutating func delete(_ id: String) {
        guard !Preset.builtIn.contains(where: { $0.id == id }) else { return }
        presets.removeAll { $0.id == id }
        if active == id { active = Preset.defaultID }
    }

    /// A copy of `id` under a new id and name ("Coding"), made active.
    @discardableResult
    public mutating func duplicate(_ id: String, name: String, newID: String = UUID().uuidString) -> Preset? {
        guard var copy = all.first(where: { $0.id == id }) else { return nil }
        copy.id = newID
        copy.name = name
        presets.append(copy)
        active = newID
        return copy
    }
}
