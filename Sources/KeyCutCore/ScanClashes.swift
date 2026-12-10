import Foundation

/// "Duplicates" found by a scan: the existing conflict rules applied to everything found. The same keys in two
/// different apps is not a clash.
public struct ScanClash: Hashable, Sendable, Identifiable {
    public enum Kind: Int, Sendable, Comparable {
        case bothGlobal, blocksMenu, sameApp
        public static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Owner: Hashable, Sendable {
        public var name: String  // "Raycast", "Pages"
        public var bundleID: String?
        public var title: String  // what the keys do there
    }

    public var kind: Kind
    public var combo: KeyCombo
    public var owners: [Owner]
    /// A side was guessed from a value's shape: "may clash" (ⓘ), never ⚠.
    public var probable: Bool
    /// Stable across scans: kind, keys, and where (the app for menu clashes).
    public var id: String

    /// ⚠ only for two global owners where neither is a guess; ⓘ otherwise.
    public var isWarning: Bool { kind == .bothGlobal && !probable }
}

public enum ScanClashes {
    /// `external`: global owners (macOS, other apps' hotkeys, KeyCut's own); any-app rows are ignored. `menus`: each
    /// app's menu items (all of them, duplicates included). `dismissed`: clash ids the user chose to ignore.
    ///
    /// - bothGlobal: two different external owners on one key, or two kept Global entries (a kept entry that documents
    ///   one external owner's shortcut is not a clash, as for duplicate badges).
    /// - blocksMenu: another app's global hotkey on keys an app uses in its menus. macOS's factory shortcuts are left
    ///   out: apps follow them on purpose (Minimize ⌘M, Help ⇧⌘/), they would flag every app.
    /// - sameApp: two different menu commands of one app on one key.
    public static func find(kept: [KeptShortcut], external: [ExternalShortcut], menus: [String: AppMenus],
                            dismissed: Set<String> = []) -> [ScanClash] {
        var out: [ScanClash] = []
        let globals = external.filter { $0.scope == .global && !$0.anyApp }
        let keptGlobal = kept.filter { $0.scope == .global && !$0.combo.isModifierOnly }  // gestures, not keys: no clash
        func key(_ c: KeyCombo) -> String { "\(c.keyCode)-\(c.modifiers.rawValue)" }
        func ownerKey(_ e: ExternalShortcut) -> String { e.owner?.bundleID ?? e.source.rawValue }

        // two global owners
        let combos = Set(globals.map(\.combo)).union(keptGlobal.map(\.combo))
        for combo in combos {
            let ext = globals.filter { $0.combo == combo }
            let mine = keptGlobal.filter { $0.combo == combo }
            let distinct = Dictionary(grouping: ext, by: ownerKey)
            guard distinct.count >= 2 || mine.count >= 2 else { continue }
            let owners = distinct.values.compactMap(\.first).map { ScanClash.Owner(name: $0.ownerName, bundleID: $0.owner?.bundleID, title: $0.title) }
                .sorted { $0.name < $1.name }
                + (mine.count >= 2 ? mine.map { ScanClash.Owner(name: "Your list", bundleID: nil, title: $0.note) } : [])
            out.append(ScanClash(kind: .bothGlobal, combo: combo, owners: owners, probable: ext.contains(where: \.probable),
                                 id: "global-\(key(combo))"))
        }

        // a global hotkey that blocks a menu command
        let blockers = globals.filter { !$0.factory }
        // ... or a Service: one clash for the Service, not one per app whose Services menu lists it
        // Ids name the blocker (two apps can block the same command); an Ignore saved under the older id without it still
        // hides that command's rows. One clash per blocker, however often it is listed.
        func blockersOf(_ combo: KeyCombo, legacyID: String, except app: String?) -> [ExternalShortcut] {
            guard !dismissed.contains(legacyID) else { return [] }
            var seen = Set<String>()
            return blockers.filter { g in
                g.combo == combo && (app == nil || g.owner?.bundleID != app) && seen.insert(ownerKey(g)).inserted
            }
        }
        for service in external where service.source == .services {
            let legacy = "blocks-\(key(service.combo))-services"
            for g in blockersOf(service.combo, legacyID: legacy, except: nil) {
                out.append(ScanClash(kind: .blocksMenu, combo: service.combo,
                                     owners: [ScanClash.Owner(name: g.ownerName, bundleID: g.owner?.bundleID, title: g.title),
                                              ScanClash.Owner(name: "Services", bundleID: nil, title: service.title)],
                                     probable: g.probable, id: legacy + "-" + ownerKey(g)))
            }
        }
        for (id, app) in menus {
            var byCombo: [KeyCombo: [MenuItemRow]] = [:]
            for item in app.items { byCombo[item.combo, default: []].append(item) }
            for (combo, items) in byCombo {
                let legacy = "blocks-\(key(combo))-\(id)"
                for g in blockersOf(combo, legacyID: legacy, except: id) {
                    out.append(ScanClash(kind: .blocksMenu, combo: combo,
                                         owners: [ScanClash.Owner(name: g.ownerName, bundleID: g.owner?.bundleID, title: g.title),
                                                  ScanClash.Owner(name: app.name, bundleID: id, title: items[0].title)],
                                         probable: g.probable, id: legacy + "-" + ownerKey(g)))
                }
                let titles = items.map(\.title).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                if titles.count >= 2 {
                    out.append(ScanClash(kind: .sameApp, combo: combo,
                                         owners: titles.map { ScanClash.Owner(name: app.name, bundleID: id, title: $0) },
                                         probable: false, id: "app-\(key(combo))-\(id)"))
                }
            }
        }
        return out.filter { !dismissed.contains($0.id) }
            .sorted { ($0.kind.rawValue, $0.combo.display, $0.id) < ($1.kind.rawValue, $1.combo.display, $1.id) }
    }
}
