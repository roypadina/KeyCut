import Foundation
import Testing
@testable import KeyCutCore

@Suite("Owner app of a Global shortcut")
struct OwnerTests {
    private let wispr = AppRef(bundleID: "com.example.wispr", name: "Wispr Flow")
    private let hex = AppRef(bundleID: "com.example.hex", name: "Hex")
    private let safari = AppRef(bundleID: "com.example.safari", name: "Safari")

    @Test("older files decode with no owner; an owner round-trips; a malformed owner drops, the entry stays")
    func decode() throws {
        let old = Data(#"[{"combo":{"keyCode":46,"modifiers":2},"note":"Start Notetaker","scope":{"global":{}},"useCount":3}]"#.utf8)
        let decoded = try JSONDecoder().decode([KeptShortcut].self, from: old)
        #expect(decoded.count == 1 && decoded[0].owner == nil && decoded[0].useCount == 3)
        #expect(!String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self).contains("owner"), "nil isn't written")
        let owned = KeptShortcut(combo: KeyCombo(keyCode: 46, modifiers: [.option]), scope: .global, note: "Start Notetaker", owner: wispr)
        #expect(try JSONDecoder().decode(KeptShortcut.self, from: JSONEncoder().encode(owned)) == owned)
        let bad = Data(#"{"combo":{"keyCode":46,"modifiers":2},"note":"x","scope":{"global":{}},"owner":42}"#.utf8)
        let kept = try JSONDecoder().decode(KeptShortcut.self, from: bad)
        #expect(kept.owner == nil && kept.note == "x")
    }

    @Test("lists put it under its owner; filters, search and the popup name follow")
    func listing() {
        let owned = KeptShortcut(combo: KeyCombo(keyCode: 46, modifiers: [.option]), scope: .global, note: "Start Notetaker", owner: wispr)
        let plain = KeptShortcut(combo: KeyCombo(keyCode: 8, modifiers: .hyper), scope: .global, note: "Copy code")
        let appOwn = KeptShortcut(combo: KeyCombo(keyCode: 1, modifiers: [.command]), scope: .app(safari), note: "Save", owner: hex)
        #expect(owned.listScope == .app(wispr) && plain.listScope == .global && appOwn.listScope == .app(safari))
        #expect(AppFilter.app(wispr.bundleID).includes(owned) && !AppFilter.global.includes(owned) && AppFilter.global.includes(plain))
        #expect(ShortcutQuery("wispr").matches(owned) && ShortcutQuery("flow").matches(owned) && !ShortcutQuery("wispr").matches(plain))
        #expect(owned.spokenName == "Wispr Flow: Start Notetaker" && plain.spokenName == "Copy code")
    }

    @Test("registry: an owner sticks to Global entries only; moving to an app drops it")
    func registry() {
        var r = Registry()
        let g = r.add(KeyCombo(keyCode: 46, modifiers: [.option]), note: "Notetaker", scope: .global, at: Date())
        let a = r.add(KeyCombo(keyCode: 1, modifiers: [.command]), note: "Save", scope: .app(safari), at: Date())
        r.setOwner(g.id, hex)
        r.setOwner(a.id, hex)
        #expect(r.kept[0].owner == hex && r.kept[1].owner == nil)
        r.update(g.id, combo: g.combo, note: "Notetaker", scope: .app(safari))
        #expect(r.kept[0].owner == nil)
        // a press still counts it as global, in any app
        var r2 = Registry(kept: [KeptShortcut(combo: g.combo, scope: .global, note: "n", owner: hex)])
        #expect(r2.observe(g.combo, in: safari, at: Date(), ownHotkey: nil) == .counted(r2.kept[0].id))
    }

    @Test("keycut: --owner only with Global")
    func cli() throws {
        #expect(throws: AgentCLI.UsageError.self) {
            try AgentCLI.parse(["shortcuts", "add", "--keys", "opt+m", "--name", "x", "--app", "Safari", "--owner", "Hex"])
        }
        let inv = try AgentCLI.parse(["shortcuts", "add", "--keys", "opt+m", "--name", "x", "--global", "--owner", "Wispr Flow"])
        #expect(inv.option("owner") == "Wispr Flow")
        #expect(AgentCLI.help("shortcuts edit").contains("--owner <app>|none"))
    }
}
