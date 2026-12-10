import Foundation
import Testing
@testable import KeyCutCore

private let finderApp = AppRef(bundleID: BuiltinCatalog.finderID, name: "Finder")
private let slack = AppRef(bundleID: "com.tinyspeck.slackmacgap", name: "Slack")
private let now = Date(timeIntervalSince1970: 1_800_000_000)
private func combo(_ text: String) -> KeyCombo { KeyCombo(text: text)! }
private let catalogIndex = KnownIndex(catalog: BuiltinCatalog.all, external: [], offered: [])

@Suite("Built-in catalogue")
struct CatalogTests {
    @Test("1. integrity: rows parse, are unique per combo + scope, titled, and app rows name a known app")
    func integrity() {
        #expect(BuiltinCatalog.all.count > 200)
        #expect(BuiltinCatalog.systemDefaults.count == 34)
        let known = Set(BuiltinCatalog.categories.flatMap(\.bundleIDs))
        var seen = Set<String>()
        for row in BuiltinCatalog.all {
            #expect(!row.title.isEmpty)
            #expect(seen.insert(row.id).inserted, "duplicate \(row.id) \(row.title)")
            #expect(BuiltinCatalog.category(row.category) != nil)
            if case let .app(id) = row.scope { #expect(known.contains(id)) }
        }
        // every row text in the literal parsed (a typo would drop the row silently)
        let texts = [BuiltinCatalog.generalRows, BuiltinCatalog.editRows, BuiltinCatalog.windowsRows,
                     BuiltinCatalog.macosFixedRows, BuiltinCatalog.finderRows, BuiltinCatalog.safariRows,
                     BuiltinCatalog.chromeRows, BuiltinCatalog.edgeRows, BuiltinCatalog.terminalRows,
                     BuiltinCatalog.mailRows, BuiltinCatalog.xcodeRows].joined()
        #expect(texts.allSatisfy { KeyCombo(text: $0.combo) != nil })
        #expect(BuiltinCatalog.legacyIgnored.count == 76)
    }

    @Test("row ids are persisted (presets.json): they never change")
    func pinnedIDs() {
        let copy = BuiltinCatalog.all.first { $0.combo == combo("cmd+c") && $0.category == BuiltinCatalog.general }
        #expect(copy?.id == "8-8-any")
        let newFolder = BuiltinCatalog.all.first { $0.combo == combo("shift+cmd+n") && $0.scope == .app(BuiltinCatalog.finderID) }
        #expect(newFolder?.id == "45-12-com.apple.finder")
        let spotlight = BuiltinCatalog.all.first { $0.combo == combo("cmd+space") && $0.category == BuiltinCatalog.general }
        #expect(spotlight?.id == "49-8-global")
    }

    @Test("2. superset: every 0.1.0 key is silent in no app and in an unknown app, even with nothing else known")
    func superset() {
        for c in BuiltinCatalog.legacyIgnored {
            #expect(KnownIndex.empty.isSilent(c, in: nil))
            #expect(catalogIndex.isSilent(c, in: "com.example.unknown"))
        }
    }

    @Test("3. no built-in row ever reaches New, even with a found global owner on a 0.1.0 key")
    func neverQueued() {
        let defaults = ExternalSources.systemHotkeys(plist: [:])  // bundled defaults, all factory
        let known = KnownIndex(catalog: BuiltinCatalog.all, external: defaults, offered: [])
        var r = Registry()
        for row in BuiltinCatalog.all where row.combo.isShortcutCandidate {
            let app: AppRef? = if case let .app(id) = row.scope { AppRef(bundleID: id, name: id) } else { slack }
            #expect(r.observe(row.combo, in: app, at: now, ownHotkey: nil, external: defaults, known: known) == .ignored,
                    "\(row.title) \(row.combo.display)")
        }
        for d in BuiltinCatalog.systemDefaults where d.combo.isShortcutCandidate {
            #expect(r.observe(d.combo, in: slack, at: now, ownHotkey: nil, external: defaults, known: known) == .ignored, "\(d.title)")
        }
        #expect(r.pending.isEmpty)
        // Raycast on ⌘Space: a 0.1.0 key stays silent whoever owns it (D-B)
        let raycast = ExternalShortcut(combo: combo("cmd+space"), scope: .global, title: "Open Raycast", source: .raycast)
        let withOwner = KnownIndex(catalog: BuiltinCatalog.all, external: [raycast], offered: [])
        #expect(r.observe(raycast.combo, in: slack, at: now, ownHotkey: nil, external: [raycast], known: withOwner) == .ignored)
        #expect(r.pending.isEmpty)
    }

    @Test("3b. yours beats built-in: a Service on ⌥⌘V is offered with its name; a disabled macOS key is offered")
    func yoursWins() throws {
        let service = ExternalShortcut(combo: combo("opt+cmd+v"), scope: .global, title: "Make GIF", source: .services, anyApp: true)
        var r = Registry()
        let known = KnownIndex(catalog: BuiltinCatalog.all, external: [service], offered: [])
        #expect(r.observe(service.combo, in: slack, at: now, ownHotkey: nil, known: known) == .queued)
        #expect(r.pending.first?.ownerNote == "Make GIF" && r.pending.first?.app == slack && r.pending.first?.owner == nil)
        var bare = Registry()
        #expect(bare.observe(service.combo, in: slack, at: now, ownHotkey: nil, known: catalogIndex) == .ignored)
        // ⇧⌘4 turned off in the plist: not a macOS shortcut any more, so a screenshot tool's ⇧⌘4 is offered
        let plist: [String: Any] = ["AppleSymbolicHotKeys": ["30": ["enabled": false, "value": ["parameters": [52, 21, 1179648]]]]]
        let system = ExternalSources.systemHotkeys(plist: plist)
        #expect(!system.contains { $0.systemID == 30 })
        var r2 = Registry()
        let k2 = KnownIndex(catalog: BuiltinCatalog.all, external: system, offered: [])
        #expect(r2.observe(combo("shift+cmd+4"), in: slack, at: now, ownHotkey: nil, external: system, known: k2) == .queued)
    }

    @Test("4. an offered combo is queued")
    func offered() {
        var r = Registry()
        let known = KnownIndex(catalog: BuiltinCatalog.all, external: [], offered: [combo("cmd+k")])
        #expect(r.observe(combo("cmd+k"), in: slack, at: now, ownHotkey: nil, known: known) == .queued)
    }

    @Test("5. kept wins over built-in")
    func keptWins() {
        var r = Registry(kept: [KeptShortcut(combo: combo("cmd+k"), scope: .app(slack), note: "Jump")])
        #expect(r.observe(combo("cmd+k"), in: slack, at: now, ownHotkey: nil, known: catalogIndex) == .counted(r.kept[0].id))
        #expect(r.kept[0].useCount == 1)
    }

    @Test("6. app scope: Finder's ⇧⌘N is silent in Finder only")
    func appScope() {
        var r = Registry()
        #expect(r.observe(combo("shift+cmd+n"), in: finderApp, at: now, ownHotkey: nil, known: catalogIndex) == .ignored)
        #expect(r.observe(combo("shift+cmd+n"), in: slack, at: now, ownHotkey: nil, known: catalogIndex) == .queued)
    }

    @Test("reattribute drops presses that turned out to be built in")
    func reattributeDrops() {
        var r = Registry(pending: [PendingShortcut(combo: combo("ctrl+up"), app: slack, firstSeen: now, lastSeen: now)])
        let known = KnownIndex(catalog: [], external: ExternalSources.systemHotkeys(plist: [:]), offered: [])
        r.reattribute(external: [], known: known)
        #expect(r.pending.isEmpty)
    }

    @Test("titles follow the lookup order: app row, found row, macOS, standard command")
    func titles() {
        let defaults = ExternalSources.systemHotkeys(plist: [:])
        let known = KnownIndex(catalog: BuiltinCatalog.all, external: defaults, offered: [])
        #expect(known.title(for: combo("cmd+k"), in: BuiltinCatalog.finderID) == "Connect to Server")
        #expect(known.title(for: combo("cmd+k"), in: slack.bundleID)?.hasPrefix("Varies by app") == true)
        #expect(known.title(for: combo("cmd+space"), in: nil) == "Show Spotlight search")
        #expect(known.standardTitle(for: combo("cmd+c")) == "Copy")
    }
}

@Suite("0.1.0 migration")
struct MigrationTests {
    private let legacyAll = BuiltinCatalog.legacyIgnored.map { IgnoredCombo(combo: $0) }
    private let mine = [IgnoredCombo(combo: KeyCombo(text: "hyper+u")!, app: slack), IgnoredCombo(combo: KeyCombo(text: "ctrl+opt+cmd+d")!)]

    @Test("7. no file: nothing ignored, nothing offered")
    func noFile() {
        let m = KnownMigration.migrate(ignored: [], known: nil)
        #expect(m.ignored.isEmpty && m.known.offered.isEmpty)
    }

    @Test("7. a full 0.1.0 file keeps own ignores and offers nothing")
    func full() {
        let m = KnownMigration.migrate(ignored: legacyAll + mine, known: nil)
        #expect(m.ignored == mine)
        #expect(m.known.offered.isEmpty)
    }

    @Test("7. ⌘K removed in 0.1.0 becomes offered; running again changes nothing")
    func removedKey() {
        let file = legacyAll.filter { $0.combo != combo("cmd+k") } + mine
        let m = KnownMigration.migrate(ignored: file, known: nil)
        #expect(m.known.offered == [combo("cmd+k")])
        #expect(m.ignored == mine)
        let again = KnownMigration.migrate(ignored: m.ignored, known: m.known)
        #expect(again.ignored == m.ignored && again.known == m.known)
    }

    @Test("7. half-done (known.json written, legacy rows still there) loads clean")
    func halfDone() {
        let m = KnownMigration.migrate(ignored: legacyAll + mine, known: KnownState(offered: [combo("cmd+k")]))
        #expect(Set(m.ignored) == Set(mine + [IgnoredCombo(combo: combo("cmd+k"))]), "an offered key the user ignored again stays ignored")
        #expect(m.known.offered == [combo("cmd+k")])
    }

    @Test("7. a new-version file (own ignores only, no known.json) offers nothing")
    func newVersion() {
        let m = KnownMigration.migrate(ignored: mine, known: nil)
        #expect(m.ignored == mine && m.known.offered.isEmpty)
    }

    @Test("7. an own ignore of a 0.1.0 key in one app survives migration and every load")
    func appScopedLegacy() {
        let own = IgnoredCombo(combo: combo("cmd+k"), app: slack)
        let m = KnownMigration.migrate(ignored: legacyAll + [own], known: nil)
        #expect(m.ignored == [own])
        #expect(KnownMigration.migrate(ignored: m.ignored, known: m.known).ignored == [own])
    }

    @Test("7. through the store: known.json written, ignored.json cleaned; an unreadable ignored.json migrates nothing")
    func store() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keycut-mig-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = KeyCutStore(directory: dir)
        try store.ignored.save(legacyAll.filter { $0.combo != combo("cmd+k") } + mine)
        let loaded = store.load()
        #expect(loaded.registry.ignored == mine)
        #expect(loaded.known.offered == [combo("cmd+k")])
        #expect(store.known.load(default: KnownState()).offered == [combo("cmd+k")])
        #expect(store.ignored.load(default: []) == mine)

        let dir2 = FileManager.default.temporaryDirectory.appendingPathComponent("keycut-mig-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir2) }
        let store2 = KeyCutStore(directory: dir2)
        try FileManager.default.createDirectory(at: dir2, withIntermediateDirectories: true)
        try Data("{ broken".utf8).write(to: store2.ignored.url)
        let loaded2 = store2.load()
        #expect(loaded2.registry.ignored.isEmpty && loaded2.known.offered.isEmpty)
    }
}

@Suite("macOS merge by id")
struct SystemMergeTests {
    private let defaults = [
        ExternalSources.SystemDefault(id: 30, combo: KeyCombo(text: "shift+cmd+4"), title: "Area"),
        ExternalSources.SystemDefault(id: 32, combo: KeyCombo(text: "ctrl+up"), title: "Mission Control"),
        ExternalSources.SystemDefault(id: 12, combo: KeyCombo(text: "ctrl+f1"), title: "Keyboard access"),
        ExternalSources.SystemDefault(id: 162, combo: KeyCombo(text: "opt+cmd+f5"), title: "Accessibility", onByDefault: false),
        ExternalSources.SystemDefault(id: 190, combo: KeyCombo(keyCode: 12, modifiers: []), title: "Quick Note", globe: true)
    ]
    private func entry(_ on: Bool, _ code: Int, _ mask: Int) -> [String: Any] {
        ["enabled": on, "value": ["parameters": [65535, code, mask]]]
    }

    @Test("8. same as default → factory; changed → found; disabled → gone; missing → default; unknown id → factory")
    func rows() {
        let plist: [String: Any] = ["AppleSymbolicHotKeys": [
            "32": entry(true, 126, 8650752),  // ⌃↑ with the arrow's fn bit: same as the default
            "30": entry(true, 21, 1441792),  // ⇧⌘4 moved to ⌃⇧⌘4: changed by the user
            "12": entry(false, 122, 8650752),  // turned off
            "118": entry(true, 18, 262144)  // ⌃1, not in the table
        ]]
        let rows = ExternalSources.systemHotkeys(plist: plist, defaults: defaults)
        let byID = Dictionary(uniqueKeysWithValues: rows.compactMap { r in r.systemID.map { ($0, r) } })
        #expect(byID[32]?.factory == true)
        #expect(byID[30]?.factory == false && byID[30]?.combo == KeyCombo(text: "ctrl+shift+cmd+4"))
        #expect(byID[12] == nil)
        #expect(byID[162] == nil, "off by default and not in the plist")
        #expect(byID[118]?.factory == true && byID[118]?.title == "Switch to Desktop 1")
        #expect(byID[190] == nil, "a Globe default is skipped")
    }

    @Test("8. missing defaults table: the bundled copy keeps factory keys known")
    func bundled() {
        let rows = ExternalSources.systemHotkeys(plist: [:])
        #expect(rows.contains { $0.systemID == 30 && $0.factory && $0.combo == KeyCombo(text: "shift+cmd+4") })
        #expect(rows.contains { $0.systemID == 34 && $0.combo == KeyCombo(text: "ctrl+shift+up") })
    }

    @Test("8. defaults table: slow twin, Globe rule, Touch Bar leaf, disabled and hidden leaves")
    func table() {
        let table: [Any] = [["elements": [
            ["sybmolichotkey": 32, "key": 126, "modifier": 262144, "name": "DO_NOT_LOCALIZE: All windows", "slow_sybmolichotkey": 34],
            ["sybmolichotkey": 190, "key": 12, "modifier": 8388608, "name": "DO_NOT_LOCALIZE: QuickNote"],
            ["sybmolichotkey": 240, "key": 123, "modifier": 8650752, "name": "DO_NOT_LOCALIZE: Tile Left Half"],
            ["sybmolichotkey": 300, "key": 1, "modifier": 1048576, "name": "DO_NOT_LOCALIZE: Bar", "identifier": "touchbar.x"],
            ["sybmolichotkey": 59, "key": 96, "modifier": 1048576, "enabled": false, "name": "DO_NOT_LOCALIZE: VoiceOver"],
            ["node_class": "DisplayOnlyNode", "name": "x"]
        ]]]
        let d = ExternalSources.defaultShortcuts(table: table)
        #expect(d.first { $0.id == 32 }?.title == "All windows")
        #expect(d.first { $0.id == 34 }?.combo == KeyCombo(text: "ctrl+shift+up"))
        #expect(d.first { $0.id == 190 }?.globe == true)
        #expect(d.first { $0.id == 240 }?.globe == true, "Globe-⌃-← tiling is a Globe shortcut, not ⌃←")
        #expect(ExternalSources.systemHotkeys(plist: [:], defaults: d).allSatisfy { $0.systemID != 240 })
        #expect(!d.contains { $0.id == 300 })
        #expect(d.first { $0.id == 59 }?.onByDefault == false)
        #expect(d.count == 5)
        #expect(ExternalSources.defaultShortcuts(table: "nonsense").isEmpty)
    }
}

@Suite("Free finder and decode")
struct FinderDecodeTests {
    @Test("11. ⌘C is standard \"Copy\"; Finder's ⇧⌘N is taken for Finder, shadowed for Global")
    func finder() throws {
        func key(_ name: String, _ mods: KeyCombo.Modifiers, _ scope: Scope) throws -> FreeShortcutFinder.Key {
            let grid = FreeShortcutFinder.grid(modifiers: mods, scope: scope, kept: [], external: [], known: catalogIndex)
            return try #require(grid.joined().first { $0.combo.keyCode == KeyNames.codes[name] })
        }
        let c = try key("c", [.command], .global)
        #expect(c.status == .standard && c.standardTitle == "Copy")
        #expect(try key("n", [.shift, .command], .app(finderApp)).status == .taken)
        #expect(try key("n", [.shift, .command], .global).status == .shadowed)
        #expect(try key("n", [.shift, .command], .global).owners.contains { $0.bundleID == BuiltinCatalog.finderID && $0.title == "Finder: New Folder" })
    }

    @Test("14. an unknown source name keeps the other preferences; an unknown pending owner reads as none")
    func tolerant() throws {
        let prefs = #"{"quickListHotkey":{"keyCode":40,"modifiers":15},"disabledSources":["ntfyBar","fromTheFuture"]}"#
        let p = try JSONDecoder().decode(KeyCutPreferences.self, from: Data(prefs.utf8))
        #expect(p.quickListHotkey == KeyCombo(keyCode: 40, modifiers: .hyper))
        #expect(p.disabledSources == [.ntfyBar])
        #expect(p.showStale)
        let pending = #"[{"combo":{"keyCode":8,"modifiers":15},"app":null,"firstSeen":0,"lastSeen":0,"count":2,"owner":"fromTheFuture"}]"#
        let list = try JSONDecoder().decode([PendingShortcut].self, from: Data(pending.utf8))
        #expect(list.first?.owner == nil && list.first?.count == 2)
    }

    @Test("a found hotkey of another app is owned by that app end to end: queue row and badge")
    func hotkeyAppOwner() {
        let chatgpt = AppRef(bundleID: "com.openai.chat", name: "ChatGPT")
        let e = ExternalShortcut(combo: combo("opt+space"), scope: .global, title: "Toggle launcher", source: .hotkeyApps, owner: chatgpt)
        var r = Registry()
        let known = KnownIndex(catalog: [], external: [e], offered: [])
        let ctrlOpt = combo("ctrl+opt+space")
        let e2 = ExternalShortcut(combo: ctrlOpt, scope: .global, title: "Toggle launcher", source: .hotkeyApps, owner: chatgpt)
        #expect(r.observe(ctrlOpt, in: slack, at: now, ownHotkey: nil, external: [e2], known: known) == .queued)
        #expect(r.pending.first?.app == chatgpt && r.pending.first?.owner == .hotkeyApps)
        let kept = KeptShortcut(combo: ctrlOpt, scope: .global, note: "ChatGPT")
        let c = ConflictEngine.conflicts(for: kept, kept: [kept], external: [e2])
        #expect(c.first?.title == "ChatGPT: Toggle launcher (Global)" && c.first?.bundleID == "com.openai.chat")
        _ = e
    }
}
