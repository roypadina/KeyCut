import KeyCutCore
import XCTest
@testable import KeyCutApp

/// Visibility, search and presets in the app's one list builder (tests 13, 16, 17, 18, 20, 21 of the catalogue spec).
@MainActor
final class VisibilityTests: XCTestCase {
    private let slack = AppRef(bundleID: "com.tinyspeck.slackmacgap", name: "Slack")
    private func combo(_ t: String) -> KeyCombo { KeyCombo(text: t)! }

    /// A controller whose macOS source is the bundled defaults merged with `plist` (made-up data, no disk).
    private func controller(kept: [KeptShortcut] = [], plist: [String: Any] = [:]) -> AppController {
        let c = Fixture.controller(kept: kept)
        let rows = ExternalSources.systemHotkeys(plist: plist)  // parsed here: a plist dictionary isn't Sendable
        let reader: @Sendable (Set<ShortcutSource>) -> [ShortcutSource: SourceStatus] = { _ in [.system: .found(rows)] }
        let fresh = AppController(store: nil, preferences: c.preferences, sourceReader: reader, startsServices: false)
        fresh.isInstalled = { _ in true }
        fresh.registry = Registry(kept: kept)
        fresh.reloadSources()
        fresh.undoManager.groupsByEvent = false
        return fresh
    }

    private func titles(_ groups: [KeptGroup]) -> [String] { groups.flatMap { g in g.items.map(\.note) + g.builtin.map(\.title) } }

    // MARK: 13 search

    func test_13_search() {
        let c = controller()
        let preset = c.activePreset
        // General hidden: "copy" never finds a General row, neither listed nor in the Built-in section
        let q = ShortcutQuery("copy")
        XCTAssertTrue(KeptGroups.make(kept: [], query: q, builtin: c.builtinRows, preset: preset).isEmpty)
        let hits = KeptGroups.hiddenMatches(q, builtin: c.builtinRows, found: [], kept: [], preset: preset, currentApp: nil)
        XCTAssertFalse(hits.rows.contains { $0.category == BuiltinCatalog.general })
        // General shown: Copy is in the results
        c.setShown(category: BuiltinCatalog.general, true)
        XCTAssertTrue(titles(KeptGroups.make(kept: [], query: q, builtin: c.builtinRows, preset: c.activePreset)).contains("Copy"))
        // "screenshot" finds ⇧⌘4 only while id 30 is on
        let shot = ShortcutQuery("selected area")
        XCTAssertTrue(KeptGroups.hiddenMatches(shot, builtin: c.builtinRows, found: [], kept: [], preset: preset, currentApp: nil)
            .rows.contains { $0.combo == combo("shift+cmd+4") })
        let off = controller(plist: ["AppleSymbolicHotKeys": ["30": ["enabled": false]]])
        XCTAssertFalse(KeptGroups.hiddenMatches(shot, builtin: off.builtinRows, found: [], kept: [], preset: preset, currentApp: nil)
            .rows.contains { $0.combo == combo("shift+cmd+4") })
        // at most 5, the front app first; nothing under a preset that doesn't search hidden
        let many = KeptGroups.hiddenMatches(ShortcutQuery("show"), builtin: c.builtinRows, found: [], kept: [], preset: preset,
                                            currentApp: BuiltinCatalog.finderID)
        XCTAssertEqual(many.rows.count, 5)
        XCTAssertGreaterThan(many.more, 0)
        XCTAssertEqual(many.rows.first?.scope, .app(BuiltinCatalog.finderID))
        let onlyMine = Preset.builtIn.first { $0.id == Preset.onlyMineID }!
        XCTAssertTrue(KeptGroups.hiddenMatches(shot, builtin: c.builtinRows, found: [], kept: [], preset: onlyMine, currentApp: nil).rows.isEmpty)
    }

    // MARK: 16 hidden is not ignored

    func test_16_hiddenIsNotIgnored() throws {
        let kept = [KeptShortcut(combo: combo("hyper+c"), scope: .global, note: "Code"),
                    KeptShortcut(combo: combo("cmd+k"), scope: .app(slack), note: "Jump")]
        let c = controller(kept: kept)
        func answers() -> [String] {
            var r = c.registry
            let intake = [combo("cmd+c"), combo("ctrl+up"), combo("hyper+j")].map {
                "\(r.observe($0, in: slack, at: Date(), ownHotkey: nil, external: c.external, known: c.known))"
            }
            let conflicts = c.registry.kept.map { "\(c.conflicts(for: $0))" }
            let grid = FreeShortcutFinder.grid(modifiers: [.command], scope: .global, kept: c.registry.kept,
                                               external: c.external, known: c.known).joined().map { "\($0.status)" }
            return intake + conflicts + grid
        }
        let base = answers()
        for preset in Preset.builtIn {
            c.selectPreset(preset.id)
            XCTAssertEqual(answers(), base, preset.name)
        }
        c.duplicatePreset(Preset.newToMacID, name: "Coding")
        c.editPreset("Limit") { $0.apps = [BuiltinCatalog.xcodeID] }
        c.setAllShown(true)
        XCTAssertEqual(answers(), base, "a user preset with an app limit and everything shown")
        XCTAssertEqual(c.registry.pending, [], "nothing was queued by the checks")
    }

    // MARK: 17 one key, one row

    func test_17_dedupe() {
        let c = controller(kept: [KeptShortcut(combo: combo("cmd+c"), scope: .global, note: "My copy")])
        c.setAllShown(true)
        let groups = KeptGroups.make(kept: c.registry.kept, builtin: c.builtinRows, preset: c.activePreset)
        let all = groups.flatMap(\.builtin)
        XCTAssertFalse(all.contains { $0.combo == combo("cmd+c") && $0.category == BuiltinCatalog.general }, "kept ⌘C replaces it")
        XCTAssertEqual(all.filter { $0.combo == combo("cmd+space") && ($0.category == BuiltinCatalog.general || $0.category == BuiltinCatalog.macos) }.count, 1)
        XCTAssertTrue(all.contains { $0.combo == combo("cmd+k") && $0.scope == .app(BuiltinCatalog.finderID) })
        XCTAssertTrue(all.contains { $0.combo == combo("cmd+k") && $0.category == BuiltinCatalog.general })
    }

    // MARK: 18 caps and order

    func test_18_capsAndOrder() {
        let c = controller(kept: [KeptShortcut(combo: combo("hyper+c"), scope: .global, note: "Code")])
        c.setShown(category: BuiltinCatalog.general, true)
        let groups = KeptGroups.make(kept: c.registry.kept, builtin: c.builtinRows, preset: c.activePreset)
        XCTAssertEqual(groups.first?.scope, .global)
        XCTAssertNil(groups.first?.category, "the user's groups come first")
        let general = groups.first { $0.category == BuiltinCatalog.general }!
        XCTAssertGreaterThan(general.builtin.count, 8)
        XCTAssertEqual(PanelLayout.visibleBuiltin(general.builtin, expanded: false).map(\.title),
                       ["Copy", "Paste", "Cut", "Undo", "Redo", "Select All", "Save", "Open"])
        XCTAssertEqual(PanelLayout.visibleBuiltin(general.builtin, expanded: true).count, general.builtin.count)
    }

    // MARK: 20 app limit

    func test_20_appLimit() {
        let notes = AppRef(bundleID: "com.apple.Notes", name: "Notes")
        let kept = [KeptShortcut(combo: combo("hyper+x"), scope: .app(AppRef(bundleID: BuiltinCatalog.xcodeID, name: "Xcode")), note: "Build all"),
                    KeptShortcut(combo: combo("hyper+n"), scope: .app(notes), note: "Pin"),
                    KeptShortcut(combo: combo("hyper+s"), scope: .app(slack), note: "Jump"),
                    KeptShortcut(combo: combo("hyper+g"), scope: .global, note: "Code")]
        let c = controller(kept: kept)
        c.duplicatePreset(Preset.defaultID, name: "Coding")
        c.editPreset("Apps") { $0.apps = [BuiltinCatalog.xcodeID] }
        let p = c.activePreset
        let listed = KeptGroups.make(kept: kept, currentApp: notes.bundleID, builtin: c.builtinRows, preset: p).map(\.title)
        XCTAssertEqual(listed, ["Notes", "Global", "Xcode"], "Xcode, Global and the front app")
        let search = KeptGroups.make(kept: kept, query: ShortcutQuery("hyper"), builtin: c.builtinRows, preset: p).map(\.title)
        XCTAssertTrue(search.contains("Slack"), "search ignores the limit")
        var r = c.registry
        XCTAssertEqual(r.observe(combo("hyper+j"), in: slack, at: Date(), ownHotkey: nil, known: c.known), .queued, "New ignores it too")
    }

    // MARK: 21 PC keys

    func test_21_pcKeys() {
        let kept = [KeptShortcut(combo: combo("ctrl+c"), scope: .app(slack), note: "Cancel the call")]
        let c = controller(kept: kept)
        c.selectPreset(Preset.newToMacID)
        let rows = KeptGroups.make(kept: kept, query: ShortcutQuery("ctrl c"), builtin: c.builtinRows, preset: c.activePreset,
                                   search: "ctrl c").flatMap { g in g.builtin.map(\.title) + g.items.map(\.note) }
        XCTAssertEqual(rows.first, "Copy")
        XCTAssertTrue(rows.contains("Cancel the call"))
        c.selectPreset(Preset.defaultID)
        let plain = KeptGroups.make(kept: kept, query: ShortcutQuery("ctrl c"), builtin: c.builtinRows, preset: c.activePreset,
                                    search: "ctrl c").flatMap { g in g.builtin.map(\.title) + g.items.map(\.note) }
        XCTAssertEqual(plain, ["Cancel the call"])
    }

    // MARK: the Preset submenu (built, never popped up)

    func test_presetMenu() {
        let c = controller()
        c.selectPreset(Preset.newToMacID)
        let menu = PresetMenu.menu(c)
        XCTAssertEqual(menu.items.map(\.title), ["Default", "New to Mac", "Only Mine", "", "Edit Presets…"])
        XCTAssertEqual(menu.items.filter { $0.state == .on }.map(\.title), ["New to Mac"])
        c.setShown(category: BuiltinCatalog.edit, true)
        XCTAssertEqual(PresetMenu.menu(c).items[1].title, "New to Mac (Edited)")
    }

    // MARK: §2.12 first eight

    /// The quick list shows a category's first eight rows before "Show N More": they follow §2.12.
    func test_firstEight() {
        let c = controller()
        func first(_ category: String, app: String? = nil) -> [String] {
            Array(c.builtinRows.filter { r in
                r.category == category && (app.map { r.scope == .app($0) } ?? true)
            }.prefix(8).map(\.title))
        }
        XCTAssertEqual(first("finder"), ["New Folder", "Get Info", "Duplicate", "Move to Trash", "Quick Look", "Go to Folder",
                                         "Open the enclosing folder", "Open the selected item"],
                       "§2.12 minus \"Show or hide hidden files\" (no official page lists ⇧⌘.)")
        XCTAssertEqual(first("browser", app: BuiltinCatalog.chromeID),
                       ["New Incognito window", "Bookmark this tab", "History", "Downloads", "Reload ignoring the cache",
                        "Developer Tools", "Show or hide the bookmarks bar", "Clear browsing data"])
        XCTAssertEqual(first("browser", app: BuiltinCatalog.edgeID),
                       ["New InPrivate window", "Save this tab as a favorite", "History", "Downloads", "Reload ignoring the cache",
                        "Developer tools", "Show or hide the favorites bar", "Clear browsing data"])
        XCTAssertEqual(first(BuiltinCatalog.macos),
                       ["Save picture of screen as a file", "Save picture of selected area as a file", "Screenshot and recording options",
                        "Show Spotlight search", "Mission Control", "Show Desktop", "Force Quit", "Lock Screen"])
        XCTAssertEqual(first(BuiltinCatalog.general), ["Copy", "Paste", "Cut", "Undo", "Redo", "Select All", "Save", "Open"])
    }

    // MARK: Key search ("=" query)

    /// Pressed keys list everything on exactly those keys: kept, built-in (General too, even under Only Mine), found.
    func test_searchByKeys() {
        let kept = [KeptShortcut(combo: combo("cmd+k"), scope: .app(slack), note: "Jump"),
                    KeptShortcut(combo: combo("shift+cmd+k"), scope: .global, note: "Not this one")]
        let c = controller(kept: kept)
        let q = ShortcutQuery(ShortcutQuery.text(for: combo("cmd+k")))
        XCTAssertEqual(KeptGroups.make(kept: kept, query: q, builtin: c.builtinRows, preset: c.activePreset).flatMap(\.items).map(\.note),
                       ["Jump"])
        let service = BuiltinShortcut(found: ExternalShortcut(combo: combo("cmd+k"), scope: .global, title: "Kick off",
                                                              source: .services, anyApp: true))
        for presetID in [Preset.defaultID, Preset.onlyMineID] {
            c.selectPreset(presetID)
            let hits = KeptGroups.hiddenMatches(q, builtin: c.builtinRows, found: [service], kept: kept, preset: c.activePreset,
                                                currentApp: nil)
            XCTAssertTrue(hits.rows.contains { $0.category == BuiltinCatalog.general && $0.combo == combo("cmd+k") }, presetID)
            XCTAssertTrue(hits.rows.contains { $0.scope == .app(BuiltinCatalog.finderID) && $0.title == "Connect to Server" })
            XCTAssertTrue(hits.rows.contains { $0.title == "Kick off" })
            XCTAssertTrue(hits.rows.allSatisfy { $0.combo == combo("cmd+k") })
            XCTAssertEqual(hits.more, 0)
        }
    }

    /// The key filter bar on ⌘K lists the same rows as "=⌘K"; ⌘ alone lists every ⌘ row and nothing with more modifiers.
    func test_keyFilterBar_sameRowsAsKeySearch() {
        let kept = [KeptShortcut(combo: combo("cmd+k"), scope: .app(slack), note: "Jump"),
                    KeptShortcut(combo: combo("shift+cmd+k"), scope: .global, note: "Not this one")]
        let c = controller(kept: kept)
        let typed = ShortcutQuery(ShortcutQuery.text(for: combo("cmd+k")))
        let bar = ShortcutQuery("", keys: KeyFilter(modifiers: .command, keyCode: combo("cmd+k").keyCode))
        func rows(_ q: ShortcutQuery) -> [String] {
            KeptGroups.make(kept: kept, query: q, builtin: c.builtinRows, preset: c.activePreset).flatMap(\.items).map(\.note)
                + KeptGroups.hiddenMatches(q, builtin: c.builtinRows, found: [], kept: kept, preset: c.activePreset, currentApp: nil).rows.map(\.id)
        }
        XCTAssertEqual(rows(bar), rows(typed))
        let cmdOnly = KeptGroups.hiddenMatches(ShortcutQuery("", keys: KeyFilter(modifiers: .command)), builtin: c.builtinRows, found: [],
                                               kept: kept, preset: c.activePreset, currentApp: nil)
        XCTAssertGreaterThan(cmdOnly.rows.count, 20)
        XCTAssertTrue(cmdOnly.rows.allSatisfy { $0.combo.modifiers == .command })
        XCTAssertEqual(cmdOnly.more, 0)
    }

    // MARK: app menus (tier M) in the app

    /// A read menu: its rows list under the app once shown, a waiting press of a menu key leaves New (S-1), the menu
    /// category joins the Hidden page, a menu row never badges a kept row.
    func test_menuRows() {
        let chat = AppRef(bundleID: "com.example.chat", name: "Chat")
        let jump = KeyCombo(text: "ctrl+cmd+j")!
        let kept = [KeptShortcut(combo: jump, scope: .global, note: "Mine on ⌃⌘J")]
        let c = controller(kept: kept)
        c.registry.pending = [PendingShortcut(combo: jump, app: chat, firstSeen: Date(), lastSeen: Date())]
        c.setMenuCache(MenuCache(apps: [chat.bundleID: AppMenus(name: "Chat", appVersion: "1 (1)", scanned: Date(),
                                                                items: [MenuItemRow(combo: jump, title: "Jump to…", path: ["Go"]),
                                                                        MenuItemRow(combo: KeyCombo(text: "ctrl+cmd+t")!, title: "Threads", path: ["View"])])]))
        XCTAssertTrue(c.registry.pending.isEmpty, "the press turned out to be Chat's menu command")
        XCTAssertTrue(c.builtinRows.contains { $0.isMenu && $0.title == "Jump to…" })
        XCTAssertTrue(c.categories.contains { $0.id == "menu:com.example.chat" && $0.name == "Chat" })
        XCTAssertEqual(c.conflicts(for: c.registry.kept[0]), [], "tier M never badges a kept row")
        c.setShown(category: "menu:com.example.chat", true)
        let groups = KeptGroups.make(kept: c.registry.kept, builtin: c.builtinRows, preset: c.activePreset)
        XCTAssertEqual(groups.first { $0.scope.bundleID == chat.bundleID }?.builtin.map(\.title), ["Threads"],
                       "Jump to… has a kept Global twin, so only Threads lists")
        XCTAssertEqual(c.builtinInfo(jump, scope: .app(chat)), ["Chat: Jump to… (menu)"])
    }

    // MARK: undo of visibility

    func test_visibilityUndo() {
        let c = controller()
        c.setShown(category: BuiltinCatalog.finderCategory, true)
        XCTAssertTrue(c.activePreset.shownCategories.contains("finder"))
        c.undoManager.undo()
        XCTAssertFalse(c.activePreset.shownCategories.contains("finder"))
    }
}
