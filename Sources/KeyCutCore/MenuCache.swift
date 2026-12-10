import Foundation

/// menus.json: the menu shortcuts read from each app (by bundle id), with the app's version so an update is read
/// again, plus the clashes the user dismissed and when setup was finished. Every field decodes leniently.
public struct MenuCache: Codable, Equatable, Sendable {
    public var apps: [String: AppMenus]
    public var dismissedClashes: [String]
    public var setupDone: Date?

    public init(apps: [String: AppMenus] = [:], dismissedClashes: [String] = [], setupDone: Date? = nil) {
        self.apps = apps
        self.dismissedClashes = dismissedClashes
        self.setupDone = setupDone
    }

    /// menus.json from earlier builds: rows from an app menu's Services submenu and plain-key rows go (the filter drops
    /// them now), and a name that is the bundle id gets a readable one. Running it again changes nothing.
    public func migrated(_ resolveName: (String) -> String) -> MenuCache {
        var out = self
        for (id, var app) in apps {
            app.items.removeAll { $0.path.count == 2 && MenuFilter.servicesTitles.contains($0.path[1]) || MenuFilter.isPlainKey($0.combo) }
            if app.name == id { app.name = resolveName(id) }
            out.apps[id] = app
        }
        return out
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apps = (try? c.decodeIfPresent([String: AppMenus].self, forKey: .apps)) ?? [:]
        dismissedClashes = (try? c.decodeIfPresent([String].self, forKey: .dismissedClashes)) ?? []
        setupDone = try? c.decodeIfPresent(Date.self, forKey: .setupDone)
    }

    /// The cached menu rows as list rows, minus what is listed already: an app's catalogue row or found row on the same
    /// keys, and a General / Edit / Windows & Tabs row with the same keys and the same title ("Copy ⌘C" goes, Slack's
    /// "New Message ⌘N" and "Jump to… ⌘K" stay: General's ⌘N and ⌘K are only "New" and "Varies by app"). Two items of
    /// one app on the same keys: the first is the row (the rest only matter as clashes).
    public func rows(dedupedAgainst catalog: [BuiltinShortcut], found: [ExternalShortcut]) -> [BuiltinShortcut] {
        var standard: [KeyCombo: [String]] = [:], appRows = Set<String>()
        for r in catalog {
            switch r.scope {
            case let .app(id): appRows.insert("\(id)|\(r.combo.keyCode)|\(r.combo.modifiers.rawValue)")
            default:
                if [BuiltinCatalog.general, BuiltinCatalog.edit, BuiltinCatalog.windows].contains(r.category) {
                    standard[r.combo, default: []].append(r.title.lowercased())
                }
            }
        }
        for e in found { if let id = e.scope.bundleID { appRows.insert("\(id)|\(e.combo.keyCode)|\(e.combo.modifiers.rawValue)") } }
        var out: [BuiltinShortcut] = []
        for (id, app) in apps.sorted(by: { $0.key < $1.key }) {
            var seen = Set<KeyCombo>()
            for item in app.items where seen.insert(item.combo).inserted {
                if appRows.contains("\(id)|\(item.combo.keyCode)|\(item.combo.modifiers.rawValue)") { continue }
                if standard[item.combo]?.contains(item.title.lowercased()) == true { continue }
                out.append(BuiltinShortcut(menu: item, app: AppRef(bundleID: id, name: app.name)))
            }
        }
        return out
    }

    /// Read again: never read, a new version, or a partial read — at most 3 tries per version.
    public func needsRead(_ bundleID: String, version: String) -> Bool {
        guard let app = apps[bundleID] else { return true }
        if app.appVersion != version { return true }
        return app.partial && app.tries < 3
    }
}

public struct AppMenus: Codable, Equatable, Sendable {
    public var name: String
    public var appVersion: String
    public var scanned: Date
    public var partial: Bool
    public var tries: Int
    public var items: [MenuItemRow]

    public init(name: String, appVersion: String, scanned: Date, partial: Bool = false, tries: Int = 1, items: [MenuItemRow]) {
        self.name = name
        self.appVersion = appVersion
        self.scanned = scanned
        self.partial = partial
        self.tries = tries
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        appVersion = (try? c.decodeIfPresent(String.self, forKey: .appVersion)) ?? ""
        scanned = (try? c.decodeIfPresent(Date.self, forKey: .scanned)) ?? .distantPast
        partial = (try? c.decodeIfPresent(Bool.self, forKey: .partial)) ?? false
        tries = (try? c.decodeIfPresent(Int.self, forKey: .tries)) ?? 1
        items = (try? c.decodeIfPresent([MenuItemRow].self, forKey: .items)) ?? []
    }
}
