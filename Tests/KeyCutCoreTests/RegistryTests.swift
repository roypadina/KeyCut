import Foundation
import Testing
@testable import KeyCutCore

@Suite("Registry and conflicts")
struct RegistryTests {
    private let now = Date(timeIntervalSince1970: 1_795_000_000)
    private let safari = AppRef(bundleID: "com.apple.Safari", name: "Safari")
    private let notes = AppRef(bundleID: "com.apple.Notes", name: "Notes")
    private let hyperC = KeyCombo(keyCode: 8, modifiers: .hyper)
    private let ctrlOptCmdK = KeyCombo(keyCode: 40, modifiers: [.control, .option, .command])

    // D1: the clash names its source, so the app shows a kept entry that documents NtfyBar's own shortcut as
    // "NtfyBar" (neutral) and keeps ⚠ for two kept entries on the same keys.
    @Test("acceptance: NtfyBar Hyper+C + a kept global Hyper+C = a clash with source NtfyBar")
    func acceptance() throws {
        let ntfy = ExternalSources.ntfyBar(configJSON: Data(#"{"topics":[{"label":"Codes","copyLatestHotkey":"ctrl+opt+shift+cmd+c"}]}"#.utf8))
        let kept = KeptShortcut(combo: try #require(KeyCombo(text: "hyper+c")), scope: .global, note: "Copy code")
        let found = ConflictEngine.conflicts(for: kept, kept: [kept], external: ntfy)
        #expect(found == [Conflict(level: .conflict, title: "NtfyBar: Copy latest (Codes) (Global)", source: .ntfyBar,
                                 bundleID: ExternalSources.ntfyBarBundleID, owner: "NtfyBar", item: "Copy latest (Codes)",
                                 otherScope: .global)])
    }

    @Test("acceptance: two kept global Hyper+C = a clash with no source (another kept entry)")
    func acceptanceKeptTwice() throws {
        let a = KeptShortcut(combo: try #require(KeyCombo(text: "hyper+c")), scope: .global, note: "Copy code")
        let b = KeptShortcut(combo: try #require(KeyCombo(text: "hyper+c")), scope: .global, note: "Other")
        let found = ConflictEngine.conflicts(for: a, kept: [a, b], external: [])
        #expect(found == [Conflict(level: .conflict, title: "KeyCut: Other (Global)", item: "Other", otherScope: .global)])
        #expect(found.first?.source == nil)
    }

    @Test("scope overlap rules")
    func levels() {
        #expect(ConflictEngine.level(.global, .global) == .conflict)
        #expect(ConflictEngine.level(.global, .app(safari)) == .mayBeShadowed)
        #expect(ConflictEngine.level(.app(safari), .app(safari)) == .conflict)
        #expect(ConflictEngine.level(.app(safari), .app(notes)) == nil)
    }

    @Test("no ⌘/⌃, own hotkey and built-in combos are never queued")
    func dropped() {
        var r = Registry()
        let known = KnownIndex(catalog: BuiltinCatalog.all, external: [], offered: [])
        #expect(r.observe(KeyCombo(keyCode: 0, modifiers: [.option]), in: safari, at: now, ownHotkey: nil) == .dropped)
        #expect(r.observe(ctrlOptCmdK, in: safari, at: now, ownHotkey: ctrlOptCmdK) == .dropped)
        #expect(r.observe(KeyCombo(keyCode: 8, modifiers: [.command]), in: safari, at: now, ownHotkey: nil, known: known) == .ignored)
        #expect(r.pending.isEmpty)
    }

    @Test("pending dedupes by combo + app, is capped, and remember/ignore move it")
    func pendingFlow() throws {
        var r = Registry()
        #expect(r.observe(hyperC, in: safari, at: now, ownHotkey: nil) == .queued)
        r.observe(hyperC, in: safari, at: now.addingTimeInterval(5), ownHotkey: nil)
        r.observe(hyperC, in: notes, at: now, ownHotkey: nil)
        #expect(r.pending.count == 2)
        #expect(r.pending.first?.count == 2)

        let remembered = r.remember(r.pending[0].id, note: " Copy code ", scope: .global, at: now)
        let entry = try #require(remembered)
        #expect(entry.note == "Copy code")
        #expect(r.pending.isEmpty, "a global entry covers the same combo pressed in every app")
        #expect(r.observe(hyperC, in: notes, at: now.addingTimeInterval(9), ownHotkey: nil) == .counted(entry.id))
        #expect(r.kept[0].useCount == 1)
        #expect(r.kept[0].lastUsed == now.addingTimeInterval(9))

        r.observe(ctrlOptCmdK, in: safari, at: now, ownHotkey: nil)
        r.ignoreForever(r.pending[0].id)
        #expect(r.observe(ctrlOptCmdK, in: safari, at: now, ownHotkey: nil) == .ignored)
        #expect(r.observe(ctrlOptCmdK, in: notes, at: now, ownHotkey: nil) == .queued, "ignore forever is per app")
        r.ignoreOnce(r.pending[0].id)
        #expect(r.pending.isEmpty)

        for code in 0..<60 { r.observe(KeyCombo(keyCode: UInt16(code), modifiers: [.control, .option]), in: safari,
                                       at: now.addingTimeInterval(Double(code)), ownHotkey: nil) }
        #expect(r.pending.count == Registry.pendingCap)
        #expect(r.pending.contains { $0.combo.keyCode == 0 } == false, "the oldest is dropped")
    }

    @Test("app-scoped kept entry wins over a global one in its app")
    func appWins() {
        let global = KeptShortcut(combo: hyperC, scope: .global, note: "g")
        let app = KeptShortcut(combo: hyperC, scope: .app(safari), note: "s")
        var r = Registry(kept: [global, app])
        #expect(r.observe(hyperC, in: safari, at: now, ownHotkey: nil) == .counted(app.id))
        #expect(r.observe(hyperC, in: notes, at: now, ownHotkey: nil) == .counted(global.id))
        #expect(ConflictEngine.conflicts(for: app, kept: r.kept, external: []).map(\.level) == [.mayBeShadowed])
    }

    @Test("default scope: Global when another source owns the combo globally, else the app")
    func defaultScope() {
        let p = PendingShortcut(combo: hyperC, app: safari, firstSeen: now, lastSeen: now)
        #expect(Registry.defaultScope(for: p, external: []) == .app(safari))
        let ntfy = ExternalShortcut(combo: hyperC, scope: .global, title: "x", source: .ntfyBar)
        #expect(Registry.defaultScope(for: p, external: [ntfy]) == .global)
    }

    // Roy's case: Hyper+S is NtfyBar's copyLatestHotkey, pressed while a terminal is frontmost.
    private let ghostex = AppRef(bundleID: "com.ghostex.app", name: "Ghostex")
    private var hyperS: KeyCombo { KeyCombo(keyCode: 1, modifiers: .hyper) }
    private var ntfyHyperS: [ExternalShortcut] {
        ExternalSources.ntfyBar(configJSON: Data(#"{"topics":[{"label":"Clips","copyLatestHotkey":"ctrl+opt+shift+cmd+s"}]}"#.utf8))
    }

    @Test("a combo another app owns globally is queued under that owner, not the frontmost app")
    func ownerAttribution() throws {
        var r = Registry()
        #expect(r.observe(hyperS, in: ghostex, at: now, ownHotkey: nil, external: ntfyHyperS) == .queued)
        let p = try #require(r.pending.first)
        #expect(p.app == AppRef(bundleID: "com.padina.ntfybar", name: "NtfyBar"))
        #expect(p.isOwned && p.owner == .ntfyBar)
        #expect(p.ownerNote == "Copy latest (Clips)")
        #expect(Registry.defaultScope(for: p, external: ntfyHyperS) == .global)

        // Ignore Forever on the owner's row also silences the next press in the terminal.
        r.ignoreForever(p.id)
        #expect(r.observe(hyperS, in: ghostex, at: now, ownHotkey: nil, external: ntfyHyperS) == .ignored)
    }

    @Test("no source owns the combo: the frontmost app, marked as only pressed there")
    func frontmostFallback() throws {
        var r = Registry()
        r.observe(hyperS, in: ghostex, at: now, ownHotkey: nil, external: [])
        let p = try #require(r.pending.first)
        #expect(p.app == ghostex)
        #expect(!p.isOwned && p.ownerNote == nil)
    }

    @Test("a source loaded after the presses moves them to the owner and merges duplicates")
    func lateReattribution() throws {
        var r = Registry()
        r.observe(hyperS, in: ghostex, at: now, ownHotkey: nil)
        r.observe(hyperS, in: ghostex, at: now.addingTimeInterval(1), ownHotkey: nil)
        r.observe(hyperS, in: safari, at: now.addingTimeInterval(5), ownHotkey: nil)
        r.observe(hyperC, in: safari, at: now, ownHotkey: nil)
        #expect(r.pending.count == 3)

        r.reattribute(external: ntfyHyperS)
        #expect(r.pending.count == 2)
        let p = try #require(r.pending.first { $0.combo == hyperS })
        #expect(p.app?.bundleID == "com.padina.ntfybar" && p.owner == .ntfyBar && p.ownerNote == "Copy latest (Clips)")
        #expect(p.count == 3 && p.firstSeen == now && p.lastSeen == now.addingTimeInterval(5))
        #expect(r.pending.first { $0.combo == hyperC }?.app == safari, "unowned combos stay where they were pressed")

        // Later presses join the merged row.
        r.observe(hyperS, in: ghostex, at: now.addingTimeInterval(9), ownHotkey: nil, external: ntfyHyperS)
        #expect(r.pending.first { $0.combo == hyperS }?.count == 4)
    }

    @Test("remember clears the row even when the chosen scope is another app")
    func rememberOtherApp() {
        var r = Registry()
        r.observe(hyperS, in: ghostex, at: now, ownHotkey: nil)
        r.remember(r.pending[0].id, note: "n", scope: .app(safari), at: now)
        #expect(r.pending.isEmpty)
    }

    @Test("pending saved before owner fields existed still decodes")
    func pendingTolerant() throws {
        let json = #"[{"combo":{"keyCode":1,"modifiers":15},"firstSeen":0,"lastSeen":0,"count":2}]"#
        let p = try JSONDecoder().decode([PendingShortcut].self, from: Data(json.utf8))
        #expect(p.first?.owner == nil && p.first?.count == 2)
    }
}

@Suite("Storage")
struct StorageTests {
    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("keycut-tests-\(UUID().uuidString)")
    }

    @Test("round trip; a first launch starts with nothing ignored (built-in keys are silent without a list)")
    func roundTrip() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = KeyCutStore(directory: dir)
        var r = store.load().registry
        #expect(r.ignored.isEmpty)
        r.kept.append(KeptShortcut(combo: KeyCombo(keyCode: 8, modifiers: .hyper), scope: .global, note: "n",
                                   lastUsed: Date(timeIntervalSince1970: 1_795_000_000)))
        r.ignored = [IgnoredCombo(combo: KeyCombo(keyCode: 32, modifiers: .hyper))]
        try store.kept.save(r.kept)
        try store.ignored.save(r.ignored)
        let again = store.load().registry
        #expect(again.kept == r.kept)
        #expect(again.ignored == r.ignored)
    }

    @Test("a bad file is moved aside, never overwritten, and KeyCut starts empty")
    func badFile() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = KeyCutStore(directory: dir)
        try Data("{ broken".utf8).write(to: store.kept.url)
        #expect(store.kept.load(default: []).isEmpty)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(files.contains { $0.hasPrefix("kept.bad-") }, "the bad file is kept as a backup")
        #expect(!files.contains("kept.json"))
    }

    @Test("old or partial entries decode with defaults")
    func tolerant() throws {
        let json = #"[{"combo":{"keyCode":8,"modifiers":15}}]"#
        let kept = try JSONDecoder().decode([KeptShortcut].self, from: Data(json.utf8))
        #expect(kept.first?.scope == .global)
        #expect(kept.first?.useCount == 0)
        #expect(try JSONDecoder().decode(KeyCutPreferences.self, from: Data("{}".utf8)) == KeyCutPreferences())
        #expect(kept.first?.showNameWhenUsed == nil && kept.first?.showsName == false)
    }

    @Test("show-name option: toggled per entry, saved only when on, survives a round trip")
    func showName() throws {
        var r = Registry(kept: [KeptShortcut(combo: KeyCombo(keyCode: 8, modifiers: .hyper), scope: .global, note: "Copy code")])
        let id = r.kept[0].id
        r.setShowName(id, true)
        let data = try JSONEncoder().encode(r.kept)
        #expect(String(decoding: data, as: UTF8.self).contains("showNameWhenUsed"))
        #expect(try JSONDecoder().decode([KeptShortcut].self, from: data).first?.showsName == true)
        r.setShowName(id, false)
        #expect(r.kept[0].showNameWhenUsed == nil)
        #expect(!String(decoding: try JSONEncoder().encode(r.kept), as: UTF8.self).contains("showNameWhenUsed"))
    }
}
