import Foundation

/// The app a shortcut was pressed in (frontmost at the time).
public struct AppRef: Codable, Hashable, Sendable {
    public var bundleID: String
    public var name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// Where a shortcut works: everywhere, or in one app.
public enum Scope: Codable, Hashable, Sendable {
    case global
    case app(AppRef)

    public var title: String {
        switch self {
        case .global: "Global"
        case let .app(app): app.name
        }
    }

    public var bundleID: String? {
        if case let .app(app) = self { return app.bundleID }
        return nil
    }
}

/// A shortcut Roy chose to keep.
public struct KeptShortcut: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var combo: KeyCombo
    public var scope: Scope
    public var note: String  // what it does, in Roy's words
    public var useCount: Int
    public var lastUsed: Date?
    public var created: Date
    /// Show a small popup with the description when the shortcut is pressed. nil (older files) = off.
    public var showNameWhenUsed: Bool?
    /// The app that provides this global hotkey (Wispr Flow's ⌥M), set by you: no scanner knows every app. Lists and
    /// the name popup show it in place of "Global"; matching and conflicts still treat the shortcut as global.
    public var owner: AppRef?
    /// true: you were never asked for `owner` (command line without --owner, one-click Keep or Remember), so a clash
    /// with one app may show as a guess. nil: your choice stands, "no app" included. Older files have no key: all of
    /// theirs were saved by you, so they read as chosen.
    public var ownerUnset: Bool?

    public init(id: UUID = UUID(), combo: KeyCombo, scope: Scope, note: String, useCount: Int = 0,
                lastUsed: Date? = nil, created: Date = Date(), showNameWhenUsed: Bool? = nil, owner: AppRef? = nil) {
        self.id = id
        self.combo = combo
        self.scope = scope
        self.note = note
        self.useCount = useCount
        self.lastUsed = lastUsed
        self.created = created
        self.showNameWhenUsed = showNameWhenUsed
        self.owner = owner
    }

    public var showsName: Bool { showNameWhenUsed == true }

    /// Where lists, filters and the sidebar put it: a Global entry with an owner goes under its owner's app.
    public var listScope: Scope { scope == .global ? owner.map(Scope.app) ?? .global : scope }

    /// What the name popup says: "Wispr Flow: Start Notetaker" when it has an owner.
    public var spokenName: String { owner.map { "\($0.name): \(note)" } ?? note }

    // Tolerant decode: counters and dates added later must not wipe the list.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        combo = try c.decode(KeyCombo.self, forKey: .combo)
        scope = try c.decodeIfPresent(Scope.self, forKey: .scope) ?? .global
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        useCount = try c.decodeIfPresent(Int.self, forKey: .useCount) ?? 0
        lastUsed = try c.decodeIfPresent(Date.self, forKey: .lastUsed)
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        showNameWhenUsed = try c.decodeIfPresent(Bool.self, forKey: .showNameWhenUsed)
        owner = try? c.decodeIfPresent(AppRef.self, forKey: .owner)  // a malformed owner drops, the entry stays
        ownerUnset = try? c.decodeIfPresent(Bool.self, forKey: .ownerUnset)
    }
}

/// A ⌘/⌃ combo KeyCut saw that is neither kept nor ignored, waiting for Remember / Ignore.
public struct PendingShortcut: Codable, Identifiable, Hashable, Sendable {
    public var combo: KeyCombo
    public var app: AppRef?  // nil when the frontmost process had no bundle id
    public var firstSeen: Date
    public var lastSeen: Date
    public var count: Int
    /// Set when another source owns the combo globally: then `app` is that owner (nil for macOS), not the app it
    /// was pressed in. nil = `app` is only where it was pressed.
    public var owner: ShortcutSource?
    public var ownerNote: String?  // the owner's description, suggested when remembering
    /// You said the guessed app doesn't own it ("Not NtfyBar"): it keeps no app and is never re-attributed.
    public var disowned: Bool?

    public init(combo: KeyCombo, app: AppRef?, firstSeen: Date, lastSeen: Date, count: Int = 1,
                owner: ShortcutSource? = nil, ownerNote: String? = nil) {
        self.combo = combo
        self.app = app
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
        self.count = count
        self.owner = owner
        self.ownerNote = ownerNote
    }

    // Tolerant decode: an owner this version doesn't know (written by a newer KeyCut) reads as no owner.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        combo = try c.decode(KeyCombo.self, forKey: .combo)
        app = try c.decodeIfPresent(AppRef.self, forKey: .app)
        firstSeen = try c.decodeIfPresent(Date.self, forKey: .firstSeen) ?? Date()
        lastSeen = try c.decodeIfPresent(Date.self, forKey: .lastSeen) ?? firstSeen
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 1
        let ownerName: String? = (try? c.decodeIfPresent(String.self, forKey: .owner)) ?? nil
        owner = ownerName.flatMap(ShortcutSource.init(rawValue:))
        ownerNote = try c.decodeIfPresent(String.self, forKey: .ownerNote)
        disowned = try? c.decodeIfPresent(Bool.self, forKey: .disowned)
    }

    /// True when `app` owns the shortcut (scope Global); false when `app` is only where it was pressed.
    public var isOwned: Bool { owner != nil }

    public var id: String { "\(combo.keyCode)-\(combo.modifiers.rawValue)-\(app?.bundleID ?? "")" }
}

/// A combo never offered again: everywhere (`app == nil`) or only in one app.
public struct IgnoredCombo: Codable, Identifiable, Hashable, Sendable {
    public var combo: KeyCombo
    public var app: AppRef?

    public init(combo: KeyCombo, app: AppRef? = nil) {
        self.combo = combo
        self.app = app
    }

    public var id: String { "\(combo.keyCode)-\(combo.modifiers.rawValue)-\(app?.bundleID ?? "")" }

    public func matches(_ combo: KeyCombo, in app: AppRef?) -> Bool {
        self.combo == combo && (self.app == nil || self.app?.bundleID == app?.bundleID)
    }
}

/// Where a shortcut KeyCut did not record comes from.
public enum ShortcutSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case keyCut, system, ntfyBar, maccyPlus, appShortcuts, services, hotkeyApps, raycast, rectangle
    case siri, karabiner, skhd, vsCode, ghostty

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .keyCut: "KeyCut"
        case .system: "macOS"
        case .ntfyBar: "NtfyBar"
        case .maccyPlus: "MaccyPlus"
        case .appShortcuts: "App Shortcuts"
        case .services: "Services"
        case .hotkeyApps: "Other Apps"
        case .raycast: "Raycast"
        case .rectangle: "Rectangle"
        case .siri: "Siri"
        case .karabiner: "Karabiner-Elements"
        case .skhd: "skhd"
        case .vsCode: "VS Code / Cursor"
        case .ghostty: "Ghostty"
        }
    }

    /// The app that owns this source's shortcuts; nil for macOS, KeyCut and the sources whose owner is per row
    /// (App Shortcuts, Services, other apps' hotkeys: `ExternalShortcut.owner`).
    public var app: AppRef? {
        switch self {
        case .ntfyBar: AppRef(bundleID: ExternalSources.ntfyBarBundleID, name: "NtfyBar")
        case .maccyPlus: AppRef(bundleID: ExternalSources.maccyPlusBundleID, name: "MaccyPlus")
        case .raycast: AppRef(bundleID: ExternalSources.raycastBundleID, name: "Raycast")
        case .rectangle: AppRef(bundleID: ExternalSources.rectangleBundleID, name: "Rectangle")
        case .keyCut, .system, .appShortcuts, .services, .hotkeyApps, .siri, .karabiner, .skhd, .vsCode, .ghostty: nil
        }
    }
}

/// A shortcut owned by macOS or another app, read only: duplicate warnings, names for New, On This Mac.
public struct ExternalShortcut: Hashable, Sendable {
    public var combo: KeyCombo
    public var scope: Scope
    public var title: String
    public var source: ShortcutSource
    /// The app that answers the keys (icon and name in the UI); nil for macOS. Defaults to the source's app.
    public var owner: AppRef?
    /// A macOS shortcut still at its factory keys: built in (silent, hidden) rather than found.
    public var factory: Bool
    /// Works in every app (App Shortcuts for all applications, Services): `scope` is unused then.
    public var anyApp: Bool
    /// The symbolic-hotkey id of a macOS row.
    public var systemID: Int?
    /// Read from a value shape that usually means a global hotkey, not a format that says so: its clashes are "may
    /// clash" (ⓘ), never ⚠.
    public var probable: Bool

    public init(combo: KeyCombo, scope: Scope, title: String, source: ShortcutSource, owner: AppRef? = nil,
                factory: Bool = false, anyApp: Bool = false, systemID: Int? = nil, probable: Bool = false) {
        self.combo = combo
        self.scope = scope
        self.title = title
        self.source = source
        self.owner = owner ?? source.app
        self.factory = factory
        self.anyApp = anyApp
        self.systemID = systemID
        self.probable = probable
    }

    /// The owner's name: the app, or the source ("macOS", "Services").
    public var ownerName: String { owner?.name ?? source.title }

    /// Who it belongs to, as a stable key: the app's bundle id, else the source ("system").
    public var ownerKey: String { owner?.bundleID ?? source.rawValue }

    /// Ids in the ignored-clashes list: "this reading is wrong" (hides it everywhere) …
    public var rejectedID: String { "not-\(combo.keyCode)-\(combo.modifiers.rawValue)-\(ownerKey)" }
}

/// What KeyCut knows beyond the four lists: built-in combos the user wants offered, and found rows already seen.
public struct KnownState: Codable, Equatable, Sendable {
    public var offered: [KeyCombo]
    public var seen: [String]

    public init(offered: [KeyCombo] = [], seen: [String] = []) {
        self.offered = offered
        self.seen = seen
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        offered = try c.decodeIfPresent([KeyCombo].self, forKey: .offered) ?? []
        seen = try c.decodeIfPresent([String].self, forKey: .seen) ?? []
    }
}
