import Foundation

/// App settings (UserDefaults → KeyCutPreferences). The shortcut data lives in JSON files (KeyCutStore).
public struct KeyCutPreferences: Codable, Equatable, Sendable {
    public var quickListHotkey: KeyCombo?  // no default: recorded in Welcome or Settings
    public var windowHotkey: KeyCombo?  // opens the Shortcuts window with search focused; no default either
    public var watching = true
    public var disabledSources: Set<ShortcutSource> = []
    public var showStale = true  // Settings › General: one shortcut I haven't used lately in the quick list
    public var readMenus = false  // read open apps' menus (needs Accessibility); off until the user allows it
    public var readSandboxedApps = false  // also scan sandboxed apps' preference files (macOS asks once); off by default
    public var quickListSort = QuickListSort.mostUsed  // Settings › General and the ⋯ menu: Sort Quick List
    public var showUsageCounts = true  // the quick list's use count beside each row's keys

    public init() {}

    // Tolerant decode: a missing key must not reset the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        quickListHotkey = try c.decodeIfPresent(KeyCombo.self, forKey: .quickListHotkey)
        windowHotkey = try c.decodeIfPresent(KeyCombo.self, forKey: .windowHotkey)
        watching = try c.decodeIfPresent(Bool.self, forKey: .watching) ?? true
        // As names, so a source this version doesn't know can't reset every other preference.
        let names: [String]? = (try? c.decodeIfPresent([String].self, forKey: .disabledSources)) ?? nil
        disabledSources = Set((names ?? []).compactMap(ShortcutSource.init(rawValue:)))
        showStale = try c.decodeIfPresent(Bool.self, forKey: .showStale) ?? true
        readMenus = try c.decodeIfPresent(Bool.self, forKey: .readMenus) ?? false
        readSandboxedApps = try c.decodeIfPresent(Bool.self, forKey: .readSandboxedApps) ?? false
        // As a name: a mode this version doesn't know falls back to the default, never resets the rest.
        let sort: String? = (try? c.decodeIfPresent(String.self, forKey: .quickListSort)) ?? nil
        quickListSort = sort.flatMap(QuickListSort.init(rawValue:)) ?? .mostUsed
        showUsageCounts = try c.decodeIfPresent(Bool.self, forKey: .showUsageCounts) ?? true
    }

    public static func load(from defaults: UserDefaults = .standard) -> KeyCutPreferences {
        defaults.data(forKey: "KeyCutPreferences").flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
    }

    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: "KeyCutPreferences")
    }
}

public enum SettingsLayoutMetrics {
    public static let windowWidth: Double = 560
}
