import Foundation
import Testing
@testable import KeyCutCore

@Suite("Search, filter and free-shortcut finder")
struct SearchTests {
    private let safari = AppRef(bundleID: "com.apple.Safari", name: "Safari")
    private let hyperC = KeyCombo(keyCode: 8, modifiers: .hyper)
    private let cmdShiftK = KeyCombo(keyCode: 40, modifiers: [.shift, .command])

    @Test("every spelling of a shortcut parses to the same identity")
    func spellings() {
        let hyperCQuery = ShortcutQuery.combo(modifiers: .hyper, keyCode: 8)
        for q in ["hyper+c", "Hyper C", "⌃⌥⇧⌘C", "ctrl+opt+shift+cmd+c", "  HYPER + c "] {
            #expect(ShortcutQuery(q) == hyperCQuery, "\(q)")
        }
        for q in ["cmd+shift+k", "⌘⇧K", "shift cmd k", "⇧⌘k"] {
            #expect(ShortcutQuery(q) == .combo(modifiers: [.shift, .command], keyCode: 40), "\(q)")
        }
        #expect(ShortcutQuery("ctrl opt k") == .combo(modifiers: [.control, .option], keyCode: 40))
        #expect(ShortcutQuery("cmd ←") == .combo(modifiers: [.command], keyCode: 123))
        #expect(ShortcutQuery("hyper") == .combo(modifiers: .hyper, keyCode: nil))
        #expect(ShortcutQuery("c") == .text("c"), "a lone key is a word")
        #expect(ShortcutQuery("Safari") == .text("Safari"))
        #expect(ShortcutQuery("copy code") == .text("copy code"))
        #expect(ShortcutQuery("   ") == .all)
    }

    @Test("shortcut queries match identity; words match app and description")
    func matching() {
        let a = KeptShortcut(combo: hyperC, scope: .global, note: "Copy login code")
        let b = KeptShortcut(combo: cmdShiftK, scope: .app(safari), note: "Show sidebar")
        let both = [a, b]
        #expect(both.filter(ShortcutQuery("⌃⌥⇧⌘C").matches) == [a])
        #expect(both.filter(ShortcutQuery("cmd k").matches) == [b], "fewer modifiers still find ⇧⌘K")
        #expect(both.filter(ShortcutQuery("safari").matches) == [b])
        #expect(both.filter(ShortcutQuery("login").matches) == [a])
        #expect(both.filter(ShortcutQuery("hyper").matches) == [a])
        #expect(both.filter { AppFilter.global.includes($0.scope) } == [a])
        #expect(both.filter { AppFilter.app("com.apple.Safari").includes($0.scope) } == [b])
        #expect(both.filter { AppFilter.all.includes($0.scope) } == both)
    }

    @Test("finder: Hyper+C taken by NtfyBar, Hyper+N by MaccyPlus, standard, shadowed and free keys")
    func finder() throws {
        let external = ExternalSources.ntfyBar(configJSON: Data(#"{"topics":[{"label":"Codes","copyLatestHotkey":"ctrl+opt+shift+cmd+c"}]}"#.utf8))
            + ExternalSources.maccyPlus(defaults: ["actionRulesV3": [#"{"name":"Notes","actions":[{"shortcut":"ctrl+opt+shift+cmd+n"}]}"#]])
        let kept = [KeptShortcut(combo: KeyCombo(keyCode: 1, modifiers: .hyper), scope: .app(safari), note: "Sidebar")]
        func key(_ name: String, _ mods: KeyCombo.Modifiers, _ scope: Scope) throws -> FreeShortcutFinder.Key {
            let grid = FreeShortcutFinder.grid(modifiers: mods, scope: scope, kept: kept, external: external,
                                               known: KnownIndex(catalog: BuiltinCatalog.all, external: [], offered: []))
            return try #require(grid.joined().first { $0.combo.keyCode == KeyNames.codes[name] })
        }
        let c = try key("c", .hyper, .global)
        #expect(c.status == .taken)
        #expect(c.owners.first?.title == "NtfyBar: Copy latest (Codes) (Global)")
        #expect(try key("n", .hyper, .global).status == .taken)
        #expect(try key("n", .hyper, .global).owners.first?.title.hasPrefix("MaccyPlus") == true)
        #expect(try key("c", .hyper, .app(safari)).status == .shadowed, "a global hotkey may shadow an app's own")
        #expect(try key("s", .hyper, .global).status == .shadowed, "a global entry may shadow Safari's Hyper+S")
        #expect(try key("s", .hyper, .app(safari)).status == .taken)
        #expect(try key("c", [.command], .global).status == .standard)
        #expect(try key("j", .hyper, .global).status == .free)
        #expect(FreeShortcutFinder.grid(modifiers: .hyper, scope: .global, kept: [], external: []).joined().count == 59)
    }

    @Test("editing keeps id, use count and last use; a new identity gets its conflicts recomputed")
    func editEntry() {
        let used = Date(timeIntervalSince1970: 1_795_000_000)
        let ntfy = [ExternalShortcut(combo: hyperC, scope: .global, title: "Copy latest", source: .ntfyBar)]
        let entry = KeptShortcut(combo: KeyCombo(keyCode: 38, modifiers: .hyper), scope: .global, note: "old",
                                 useCount: 9, lastUsed: used)
        var r = Registry(kept: [entry])
        #expect(ConflictEngine.conflicts(for: r.kept[0], kept: r.kept, external: ntfy).isEmpty)
        r.update(entry.id, combo: hyperC, note: " new ", scope: .global)
        #expect(r.kept[0].id == entry.id)
        #expect(r.kept[0].useCount == 9 && r.kept[0].lastUsed == used)
        #expect(r.kept[0].note == "new")
        #expect(ConflictEngine.conflicts(for: r.kept[0], kept: r.kept, external: ntfy).map(\.level) == [.conflict])
        r.update(entry.id, combo: hyperC, note: "new", scope: .app(safari))
        #expect(ConflictEngine.conflicts(for: r.kept[0], kept: r.kept, external: ntfy).map(\.level) == [.mayBeShadowed])
    }

    @Test("adding by hand keeps the entry and clears pending presses it covers")
    func add() {
        var r = Registry()
        r.observe(hyperC, in: safari, at: Date(), ownHotkey: nil)
        let entry = r.add(hyperC, note: " Code ", scope: .global, at: Date())
        #expect(r.kept == [entry])
        #expect(entry.note == "Code")
        #expect(r.pending.isEmpty)
    }

    @Test("Key filter: exact modifier set, key optional, AND with the typed text; an empty bar filters nothing")
    func keyFilter() {
        let k = { KeyCombo(text: $0)! }
        let mods = KeyFilter(modifiers: [.shift, .command])
        #expect(mods.matches(k("shift+cmd+k")) && mods.matches(k("shift+cmd+p")))
        #expect(!mods.matches(k("cmd+k")) && !mods.matches(k("opt+shift+cmd+k")))  // exactly ⇧⌘, never a superset
        let withKey = KeyFilter(modifiers: [.shift, .command], keyCode: 40)
        #expect(withKey.matches(k("shift+cmd+k")) && !withKey.matches(k("shift+cmd+p")))
        let keyOnly = KeyFilter(keyCode: 40)
        #expect(keyOnly.matches(k("cmd+k")) && keyOnly.matches(k("hyper+k")) && !keyOnly.matches(k("cmd+j")))
        let hyper = KeyFilter(modifiers: .hyper)
        #expect(hyper.matches(k("hyper+c")) && !hyper.matches(k("ctrl+opt+cmd+c")))

        // AND with text: ⇧⌘ rows whose description says "tab"
        let q = ShortcutQuery("tab", keys: mods)
        #expect(q.matches(combo: k("shift+cmd+t"), texts: ["Reopen closed tab"]))
        #expect(!q.matches(combo: k("cmd+t"), texts: ["New tab"]))
        #expect(!q.matches(combo: k("shift+cmd+k"), texts: ["Delete line"]))
        #expect(q.isKeySearch && !ShortcutQuery("tab").isKeySearch && ShortcutQuery("=⌘K").isKeySearch)

        // an open bar with nothing picked is the plain query; modifiers + key is the same as "=" keys
        #expect(ShortcutQuery("", keys: KeyFilter()) == .all && ShortcutQuery("tab", keys: KeyFilter()) == .text("tab"))
        for (combo, texts) in [(k("shift+cmd+k"), ["a"]), (k("cmd+k"), ["b"]), (k("hyper+k"), ["c"]), (k("shift+cmd+j"), ["d"])] {
            #expect(ShortcutQuery("", keys: withKey).matches(combo: combo, texts: texts)
                    == ShortcutQuery(ShortcutQuery.text(for: k("shift+cmd+k"))).matches(combo: combo, texts: texts))
        }
        #expect(mods.display == "⇧⌘" && withKey.display == "⇧⌘K" && KeyFilter(modifiers: .hyper, keyCode: 8).display == "Hyper C")
        #expect(keyOnly.display == "K" && KeyFilter().display.isEmpty && !KeyFilter().isActive)
    }

    @Test("Exact keys: \"=\" + the display text matches exactly those keys, never a superset")
    func exactKeys() throws {
        let shiftCmdK = KeyCombo(keyCode: 40, modifiers: [.shift, .command])
        for combo in [shiftCmdK, KeyCombo(keyCode: 8, modifiers: .hyper), KeyCombo(keyCode: 49, modifiers: [.command]),
                      KeyCombo(keyCode: 123, modifiers: [.control, .option]), KeyCombo(keyCode: 96, modifiers: [])] {
            #expect(ShortcutQuery(ShortcutQuery.text(for: combo)) == .exact(combo), "\(combo.display)")
        }
        let q = ShortcutQuery("=⇧⌘K")
        #expect(q.matches(combo: shiftCmdK, texts: []))
        #expect(!q.matches(combo: KeyCombo(keyCode: 40, modifiers: [.option, .shift, .command]), texts: []))
        #expect(ShortcutQuery("⇧⌘K").matches(combo: KeyCombo(keyCode: 40, modifiers: [.option, .shift, .command]), texts: []),
                "typed keys still match supersets")
        #expect(ShortcutQuery("=nonsense") == .text("=nonsense"))
    }
}
