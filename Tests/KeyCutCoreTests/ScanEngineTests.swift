import Foundation
import Testing
@testable import KeyCutCore

/// Tier M (app menus) in the engines, and scan clashes. Made-up apps and menus.
@Suite("Scan engines")
struct ScanEngineTests {
    private func k(_ t: String) -> KeyCombo { KeyCombo(text: t)! }
    private let slack = AppRef(bundleID: "com.example.chat", name: "Chat")
    private let pages = AppRef(bundleID: "com.example.writer", name: "Writer")
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func menus(_ apps: [(AppRef, [(String, String, [String])])]) -> MenuCache {
        MenuCache(apps: Dictionary(uniqueKeysWithValues: apps.map { app, items in
            (app.bundleID, AppMenus(name: app.name, appVersion: "1 (1)", scanned: now,
                                    items: items.map { MenuItemRow(combo: k($0.0), title: $0.1, path: $0.2) }))
        }))
    }

    @Test("menu rows: deduped against catalogue, General, Edit titles, found rows; one row per key per app; ids")
    func dedup() {
        let cache = menus([(slack, [("cmd+k", "Jump to…", ["Go"]), ("cmd+c", "Copy", ["Edit"]), ("opt+cmd+v", "Paste Style", ["Edit"]),
                                    ("ctrl+cmd+space", "Insert Emoji", ["Edit"]), ("shift+cmd+a", "All Unreads", ["Go"]),
                                    ("shift+cmd+a", "Also on ⇧⌘A", ["View"]), ("cmd+n", "New Message", ["File"]),
                                    ("opt+cmd+j", "My App Shortcut", ["Help"])])])
        let found = [ExternalShortcut(combo: k("opt+cmd+j"), scope: .app(slack), title: "My App Shortcut", source: .appShortcuts, owner: slack)]
        let rows = cache.rows(dedupedAgainst: BuiltinCatalog.all, found: found)
        #expect(rows.map(\.title) == ["Jump to…", "Insert Emoji", "All Unreads", "New Message"],
                "Copy and Paste Style repeat the standard rows; ⌥⌘J is the user's App Shortcut; ⇧⌘A's second item isn't a row")
        #expect(rows.first?.id == "m-40-8-com.example.chat" && rows.first?.category == "menu:com.example.chat")
        #expect(rows.first?.menuPath == "Go" && rows.first?.owner == slack && rows.first?.isMenu == true)
    }

    @Test("tier M in KnownIndex: silent in its app only; a found row there wins; offered wins; catalogue titles first")
    func known() {
        let rows = menus([(slack, [("cmd+k", "Jump to…", ["Go"]), ("shift+cmd+n", "New Channel", ["File"])])])
            .rows(dedupedAgainst: [], found: [])
        let idx = KnownIndex(catalog: BuiltinCatalog.all, external: [], offered: [], menus: rows)
        #expect(idx.isSilent(k("shift+cmd+n"), in: slack.bundleID))
        #expect(!idx.isSilent(k("shift+cmd+n"), in: pages.bundleID) || BuiltinCatalog.all.contains { $0.combo == k("shift+cmd+n") && $0.scope == .anyApp })
        #expect(idx.title(for: k("shift+cmd+n"), in: slack.bundleID) == "New Channel")
        let mine = ExternalShortcut(combo: k("shift+cmd+n"), scope: .app(slack), title: "Mine", source: .appShortcuts, owner: slack)
        #expect(!KnownIndex(catalog: [], external: [mine], offered: [], menus: rows).isSilent(k("shift+cmd+n"), in: slack.bundleID))
        #expect(!KnownIndex(catalog: [], external: [], offered: [k("shift+cmd+n")], menus: rows).isSilent(k("shift+cmd+n"), in: slack.bundleID))
        // Finder's own catalogue row names ⇧⌘N before a menu row would
        let finder = AppRef(bundleID: BuiltinCatalog.finderID, name: "Finder")
        let fm = menus([(finder, [("shift+cmd+n", "New Folder (menu)", ["File"])])]).rows(dedupedAgainst: [], found: [])
        #expect(KnownIndex(catalog: BuiltinCatalog.all, external: [], offered: [], menus: fm).title(for: k("shift+cmd+n"), in: finder.bundleID) == "New Folder")
        // the Free finder marks a menu key taken for that app, shadowed for Global
        let grid = FreeShortcutFinder.grid(modifiers: [.command], scope: .app(slack), kept: [], external: [], known: idx)
        #expect(grid.joined().first { $0.combo == k("cmd+k") }?.status == .taken)
    }

    @Test("clashes: two global owners, a probable side, a blocked menu, one app twice; none for the same keys in two apps")
    func clashes() {
        let raycast = ExternalShortcut(combo: k("opt+space"), scope: .global, title: "Open Raycast", source: .raycast)
        let chat = ExternalShortcut(combo: k("opt+space"), scope: .global, title: "Toggle launcher", source: .hotkeyApps,
                                    owner: AppRef(bundleID: "com.example.gpt", name: "GPT"))
        let guess = ExternalShortcut(combo: k("hyper+b"), scope: .global, title: "Bar", source: .hotkeyApps,
                                     owner: AppRef(bundleID: "com.example.bar", name: "Bar"), probable: true)
        let other = ExternalShortcut(combo: k("hyper+b"), scope: .global, title: "Copy latest", source: .ntfyBar)
        let blocker = ExternalShortcut(combo: k("opt+cmd+c"), scope: .global, title: "Clip", source: .ntfyBar)
        let factory = ExternalShortcut(combo: k("cmd+m"), scope: .global, title: "Minimize", source: .system, factory: true, systemID: 233)
        let cache = menus([(slack, [("cmd+n", "New Message", ["File"]), ("cmd+m", "Minimize", ["Window"]),
                                    ("shift+cmd+k", "Clean", ["Product"]), ("shift+cmd+k", "Show Library", ["View"])]),
                           (pages, [("cmd+n", "New Document", ["File"]), ("cmd+m", "Minimize", ["Window"]),
                                    ("opt+cmd+c", "Copy Style", ["Format"])])])
        let found = ScanClashes.find(kept: [], external: [raycast, chat, guess, other, blocker, factory], menus: cache.apps)
        #expect(found.map(\.kind) == [.bothGlobal, .bothGlobal, .blocksMenu, .sameApp])
        let space = found.first { $0.combo == k("opt+space") }!
        #expect(space.isWarning && space.owners.map(\.name) == ["GPT", "Raycast"])
        #expect(found.first { $0.combo == k("hyper+b") }?.isWarning == false, "a guessed side is ⓘ")
        #expect(found.first { $0.kind == .blocksMenu }?.owners.map(\.name) == ["NtfyBar", "Writer"])
        #expect(found.first { $0.kind == .sameApp }?.owners.map(\.title) == ["Clean", "Show Library"])
        #expect(!found.contains { $0.combo == k("cmd+n") }, "the same keys in two apps is not a clash")
        #expect(!found.contains { $0.combo == k("cmd+m") }, "macOS's factory keys don't flag every app's Minimize")
        #expect(found.first { $0.kind == .blocksMenu }?.id == "blocks-8-10-com.example.writer-com.padina.ntfybar")  // keys, app, blocker
        let dismissed = ScanClashes.find(kept: [], external: [raycast, chat], menus: [:], dismissed: ["global-49-2"])
        #expect(dismissed.isEmpty)
    }

    @Test("clashes with kept entries: one kept entry documenting one owner is fine; two kept Global entries clash")
    func keptClashes() {
        let ntfy = ExternalShortcut(combo: k("hyper+c"), scope: .global, title: "Copy latest", source: .ntfyBar)
        let a = KeptShortcut(combo: k("hyper+c"), scope: .global, note: "Code")
        #expect(ScanClashes.find(kept: [a], external: [ntfy], menus: [:]).isEmpty)
        let b = KeptShortcut(combo: k("hyper+c"), scope: .global, note: "Other")
        #expect(ScanClashes.find(kept: [a, b], external: [], menus: [:]).map(\.kind) == [.bothGlobal])
    }

    @Test("a global hotkey on a Service's keys: one clash, not one per app; real menu clashes stay")
    func serviceClash() {
        let skhd = ExternalShortcut(combo: k("opt+cmd+v"), scope: .global, title: "Runs vpn", source: .skhd)
        let service = ExternalShortcut(combo: k("opt+cmd+v"), scope: .global, title: "Connect VPN", source: .services, anyApp: true)
        let cache = menus([(slack, [("opt+cmd+v", "Move Item Here", ["Edit"])]), (pages, [("cmd+k", "Link", ["Insert"])])])
        let found = ScanClashes.find(kept: [], external: [skhd, service], menus: cache.apps)
        #expect(found.filter { $0.owners.contains { $0.title == "Connect VPN" } }.count == 1)
        #expect(found.contains { $0.kind == .blocksMenu && $0.owners.last?.title == "Move Item Here" })
        #expect(found.count == 2)
    }

    @Test("blocks: one clash per owner, keys and app, each with its own id; an Ignore saved before ids named the owner still holds")
    func blocksOncePerOwner() {
        let release = ExternalShortcut(combo: k("shift+cmd+v"), scope: .global, title: "Paste plain", source: .hotkeyApps,
                                       owner: AppRef(bundleID: "com.example.tool", name: "Tool"), probable: true)
        let dev = ExternalShortcut(combo: k("shift+cmd+v"), scope: .global, title: "Paste plain", source: .hotkeyApps,
                                   owner: AppRef(bundleID: "com.example.tool.dev", name: "Tool (Developer)"), probable: true)
        let cache = menus([(slack, [("shift+cmd+v", "Paste and Match Style", ["Edit"])])])
        let blocks = ScanClashes.find(kept: [], external: [release, release, dev], menus: cache.apps).filter { $0.kind == .blocksMenu }
        #expect(blocks.count == 2)  // the same owner listed twice counts once
        #expect(Set(blocks.map(\.id)).count == 2)
        #expect(Set(blocks.map { $0.owners[0].name }) == ["Tool", "Tool (Developer)"])
        let combo = k("shift+cmd+v"), legacy = "blocks-\(combo.keyCode)-\(combo.modifiers.rawValue)-\(slack.bundleID)"
        #expect(ScanClashes.find(kept: [], external: [release, dev], menus: cache.apps, dismissed: [legacy])
            .filter { $0.kind == .blocksMenu }.isEmpty)
    }

    @Test("presets: menu categories start hidden; Show All / Hide All keep menu picks")
    func presets() {
        let row = menus([(slack, [("cmd+k", "Jump to…", ["Go"])])]).rows(dedupedAgainst: [], found: [])[0]
        #expect(Preset.builtIn.allSatisfy { !$0.isShown(row) })
        var p = Preset(id: "x", name: "X")
        p.setShown(category: row.category, true, rows: [row])
        p.setShown(BuiltinShortcut(menu: MenuItemRow(combo: k("cmd+j"), title: "J", path: []), app: pages), true)
        p.setAllShown(false, categories: BuiltinCatalog.categories.map(\.id))
        #expect(p.isShown(row) && p.shownItems == ["m-38-8-com.example.writer"])
        p.setAllShown(true, categories: BuiltinCatalog.categories.map(\.id))
        #expect(p.isShown(row) && p.shownCategories.contains(BuiltinCatalog.general))
    }
}
