import Foundation

/// Everything KeyCut knows about keys it did not record: the built-in catalogue (silent) and shortcuts found on this
/// Mac (offered when pressed, with their name). Built off the main thread whenever sources reload; lookups are O(1).
public struct KnownIndex: Sendable {
    private let legacy: Set<KeyCombo>
    private let offered: Set<KeyCombo>
    private let builtinAny: Set<KeyCombo>  // any-app and global catalogue rows, factory macOS rows
    private let builtinApp: [String: Set<KeyCombo>]
    private let foundGlobal: [KeyCombo: ExternalShortcut]
    private let foundAny: [KeyCombo: ExternalShortcut]
    private let foundApp: [String: [KeyCombo: ExternalShortcut]]
    private let titlesAny: [KeyCombo: String]  // any-app catalogue rows (General first)
    private let titlesMacOS: [KeyCombo: String]
    private let titlesApp: [String: [KeyCombo: String]]
    private let rowsByApp: [String: [BuiltinShortcut]]

    public static let empty = KnownIndex(catalog: [], external: [], offered: [])

    /// `catalog`: the rows that apply on this Mac (app rows only for installed apps). `external`: every row read from
    /// this Mac, any-app ones too. `offered`: built-in combos the user wants offered anyway.
    /// `menus`: tier M rows (app menus), after the catalogue: silent in their app only, named after its catalogue rows.
    public init(catalog: [BuiltinShortcut], external: [ExternalShortcut], offered: Set<KeyCombo>, menus: [BuiltinShortcut] = []) {
        let catalog = catalog + menus
        legacy = Set(BuiltinCatalog.legacyIgnored)
        self.offered = offered
        var any = Set<KeyCombo>(), app: [String: Set<KeyCombo>] = [:]
        var tAny: [KeyCombo: String] = [:], tMac: [KeyCombo: String] = [:], tApp: [String: [KeyCombo: String]] = [:]
        var rows: [String: [BuiltinShortcut]] = [:]
        for row in catalog {
            switch row.scope {
            case .global, .anyApp:
                any.insert(row.combo)
                if row.category == BuiltinCatalog.macos {
                    if tMac[row.combo] == nil { tMac[row.combo] = row.title }
                } else if tAny[row.combo] == nil {
                    tAny[row.combo] = row.title
                }
            case let .app(id):
                app[id, default: []].insert(row.combo)
                if tApp[id]?[row.combo] == nil { tApp[id, default: [:]][row.combo] = row.title }
                rows[id, default: []].append(row)
            }
        }
        var fGlobal: [KeyCombo: ExternalShortcut] = [:], fAny: [KeyCombo: ExternalShortcut] = [:]
        var fApp: [String: [KeyCombo: ExternalShortcut]] = [:]
        for e in external where e.source != .keyCut {
            if e.factory {
                any.insert(e.combo)
                if tMac[e.combo] == nil { tMac[e.combo] = e.title }
            } else if e.anyApp {
                if fAny[e.combo] == nil { fAny[e.combo] = e }
            } else if case let .app(a) = e.scope {
                if fApp[a.bundleID]?[e.combo] == nil { fApp[a.bundleID, default: [:]][e.combo] = e }
            } else if fGlobal[e.combo] == nil {
                fGlobal[e.combo] = e
            }
        }
        builtinAny = any
        builtinApp = app
        foundGlobal = fGlobal
        foundAny = fAny
        foundApp = fApp
        titlesAny = tAny
        titlesMacOS = tMac
        titlesApp = tApp
        rowsByApp = rows
    }

    /// Steps 4–6 of intake: never offered in New. A 0.1.0 key is silent whoever owns it; any other built-in key gives
    /// way to a shortcut the user set up on the same keys (D-B). A combo the user turned on is never silent.
    public func isSilent(_ combo: KeyCombo, in bundleID: String?) -> Bool {
        if offered.contains(combo) { return false }
        if legacy.contains(combo) { return true }
        let builtin = builtinAny.contains(combo) || bundleID.map { builtinApp[$0]?.contains(combo) == true } == true
        return builtin && found(for: combo, in: bundleID) == nil
    }

    /// A shortcut the user set up that answers these keys here: the front app's own, a global one, then an any-app one.
    public func found(for combo: KeyCombo, in bundleID: String?) -> ExternalShortcut? {
        bundleID.flatMap { foundApp[$0]?[combo] } ?? foundGlobal[combo] ?? foundAny[combo]
    }

    /// What the keys do here, for naming: the app's catalogue row, a found row, macOS, then a standard command.
    public func title(for combo: KeyCombo, in bundleID: String?) -> String? {
        bundleID.flatMap { titlesApp[$0]?[combo] } ?? found(for: combo, in: bundleID)?.title ?? titlesMacOS[combo] ?? titlesAny[combo]
    }

    /// The standard command on these keys in most apps (General, Edit, Windows & Tabs), for the Free finder.
    public func standardTitle(for combo: KeyCombo) -> String? { titlesAny[combo] }

    /// The catalogue rows of one app.
    public func appRows(for bundleID: String) -> [BuiltinShortcut] { rowsByApp[bundleID] ?? [] }

    /// Every app with catalogue rows in this index.
    public var appIDs: [String] { Array(rowsByApp.keys) }

    public func isOffered(_ combo: KeyCombo) -> Bool { offered.contains(combo) }
}
