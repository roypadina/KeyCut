import KeyCutCore
import XCTest
@testable import KeyCutApp

/// A clash is not an owner: what you chose wins, a guess only shows where you were never asked.
@MainActor
final class OwnerFixTests: XCTestCase {
    private let keys = KeyCombo(keyCode: 8, modifiers: .hyper)  // the fixture's NtfyBar "Copy latest"
    private let ntfy = AppRef(bundleID: ExternalSources.ntfyBarBundleID, name: "NtfyBar")

    private func controller(owner: AppRef? = nil, unset: Bool? = nil) -> (AppController, UUID) {
        var k = KeptShortcut(combo: keys, scope: .global, note: "Clean All Notifications", owner: owner)
        k.ownerUnset = unset
        let c = Fixture.controller(kept: [k])
        c.undoManager.groupsByEvent = false
        return (c, k.id)
    }

    private func badge(_ c: AppController) -> ClashBadge {
        let k = c.registry.kept[0]
        return ClashBadge(c.conflicts(for: k), for: k)
    }

    func test_choiceWins_overGuess() {
        XCTAssertEqual(badge(controller().0), .duplicate, "saved with no app (older files too): a clash, never an owner")
        XCTAssertEqual(badge(controller(unset: true).0), .owner(.ntfyBar), "never asked: a guess")
        XCTAssertEqual(badge(controller(owner: ntfy).0), .none, "you said NtfyBar: nothing to warn about")
        XCTAssertEqual(badge(controller(owner: AppRef(bundleID: "com.example.other", name: "Other")).0), .duplicate)
    }

    func test_clashTextNamesTheClash_guessReadsAsGuess() {
        let (c, _) = controller()
        let k = c.registry.kept[0]
        XCTAssertEqual(DuplicateBadge.text(c.conflicts(for: k), combo: k.combo, scope: k.scope, badge: badge(c)),
                       "NtfyBar also uses these keys")
        let (g, _) = controller(unset: true)
        XCTAssertTrue(DuplicateBadge.text(g.conflicts(for: g.registry.kept[0]), badge: badge(g)).hasPrefix("Guess: NtfyBar"))
    }

    func test_oldFile_readsAsChosen_andGuessFlagRoundTrips() throws {
        let old = Data(#"{"combo":{"keyCode":8,"modifiers":15},"note":"x","scope":{"global":{}}}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(KeptShortcut.self, from: old).ownerUnset)
        var k = try JSONDecoder().decode(KeptShortcut.self, from: old)
        k.ownerUnset = true
        XCTAssertEqual(try JSONDecoder().decode(KeptShortcut.self, from: JSONEncoder().encode(k)).ownerUnset, true)
    }

    func test_notNtfyBar_thenUndoRestoresTheGuess() {
        let (c, _) = controller(unset: true)
        let fix = c.clashFixes(c.registry.kept[0]).first { $0.title == "Not NtfyBar" }
        XCTAssertNotNil(fix)
        fix?.run()
        XCTAssertNil(c.registry.kept[0].ownerUnset)
        XCTAssertEqual(badge(c), .duplicate)
        c.undoManager.undo()
        XCTAssertEqual(badge(c), .owner(.ntfyBar))
    }

    func test_belongsTo_chooseAndUndo() {
        let (c, _) = controller()
        let choices = c.ownerChoices(c.registry.kept[0])
        XCTAssertEqual(choices.first?.title, "No App")
        XCTAssertEqual(choices.first?.checked, true)
        choices.first { $0.title == "NtfyBar" }?.run()
        XCTAssertEqual(c.registry.kept[0].owner, ntfy)
        c.undoManager.undo()
        XCTAssertNil(c.registry.kept[0].owner)
    }

    func test_ignoreClash_persistsAndUndoes() {
        let (c, _) = controller()
        c.clashFixes(c.registry.kept[0]).first { $0.title == "Ignore This Clash" }?.run()
        XCTAssertEqual(badge(c), .none)
        XCTAssertEqual(c.menuCache.dismissedClashes.count, 1)
        XCTAssertEqual(c.clashFixes(c.registry.kept[0]).map(\.title), ["Stop Ignoring This Clash"])
        c.undoManager.undo()
        XCTAssertEqual(badge(c), .duplicate)
    }

    func test_oneClickKeepAndQuickRemember_leaveItUnasked() {
        let c = Fixture.controller()
        c.undoManager.groupsByEvent = false
        let found = c.foundRows.first { $0.combo == keys }!
        c.keep(found)
        XCTAssertEqual(c.registry.kept[0].ownerUnset, true)
        c.addKept(KeyCombo(keyCode: 1, modifiers: .hyper), note: "editor", scope: .global)
        XCTAssertNil(c.registry.kept[1].ownerUnset)
    }

    func test_review_notOwner_sticksThroughReattribution_andUndoes() {
        let c = Fixture.controller(pending: [PendingShortcut(combo: keys, app: ntfy, firstSeen: Date(), lastSeen: Date(),
                                                            owner: .ntfyBar)])
        c.undoManager.groupsByEvent = false
        c.disown(c.registry.pending[0].id)
        c.reloadSources()
        c.registry.reattribute(external: c.external)
        XCTAssertEqual(c.registry.pending.count, 1)
        XCTAssertNil(c.registry.pending[0].app)
        XCTAssertEqual(c.registry.pending[0].attribution.text, "No app")
        c.registry.observe(keys, in: Fixture.safari, at: Date(), ownHotkey: nil, external: c.external)
        XCTAssertEqual(c.registry.pending.count, 1, "the next press counts on the same row")
        XCTAssertEqual(c.registry.pending[0].count, 2)
        let other = PendingShortcut(combo: KeyCombo(keyCode: 0, modifiers: [.command, .option]), app: Fixture.safari,
                                    firstSeen: Date(), lastSeen: Date())
        c.registry.pending.append(other)
        c.undoManager.undo()
        XCTAssertEqual(c.registry.pending.count, 2, "a press queued since then stays")
        let row = c.registry.pending.first { $0.combo == keys }
        XCTAssertEqual(row?.app, ntfy)
        XCTAssertEqual(row?.count, 2, "presses counted since then stay")
        c.undoManager.redo()
        XCTAssertEqual(c.registry.pending.first { $0.combo == keys }?.disowned, true)
        XCTAssertEqual(c.registry.pending.count, 2)
    }

    func test_onThisMac_notNtfyBar_dropsTheReading_andUndoes() {
        let (c, _) = controller(unset: true)
        c.reject(found: c.foundRows.first { $0.combo == keys }!)
        XCTAssertFalse(c.foundRows.contains { $0.combo == keys })
        XCTAssertEqual(badge(c), .none)
        c.undoManager.undo()
        XCTAssertEqual(badge(c), .owner(.ntfyBar))
    }

    func test_commandLine() async {
        let (c, id) = controller(unset: true)
        let e = AgentExecutor(controller: c)
        let ref = String(id.uuidString.prefix(8))
        var r = await e.run(["shortcuts", "list"])
        XCTAssertTrue(r.output.contains("NtfyBar? (guess)"), r.output)
        r = await e.run(["shortcuts", "edit", ref, "--owner", "none"])
        XCTAssertEqual(r.code, 0, r.output)
        XCTAssertNil(c.registry.kept[0].ownerUnset)
        XCTAssertTrue(r.output.contains("[Global, 0 uses, NtfyBar also uses these keys]"), r.output)
        r = await e.run(["shortcuts", "rename", ref, "--name", "Still no app"])
        XCTAssertNil(c.registry.kept[0].owner)
        XCTAssertNil(c.registry.kept[0].ownerUnset, "--owner none sticks")
        r = await e.run(["shortcuts", "ignore-clash", ref])
        XCTAssertEqual(r.code, 0, r.output)
        XCTAssertEqual(badge(c), .none)
        r = await e.run(["clashes", "unignore", c.menuCache.dismissedClashes[0]])
        XCTAssertEqual(badge(c), .duplicate)
        r = await e.run(["shortcuts", "add", "--keys", "hyper+s", "--name", "a", "--global"])
        XCTAssertEqual(c.registry.kept[1].ownerUnset, true)
        r = await e.run(["shortcuts", "add", "--keys", "hyper+d", "--name", "b", "--global", "--owner", "none"])
        XCTAssertNil(c.registry.kept[2].ownerUnset)
    }

    func test_commandLine_reviewNotOwner() async {
        let c = Fixture.controller(pending: [PendingShortcut(combo: keys, app: ntfy, firstSeen: Date(), lastSeen: Date(),
                                                            owner: .ntfyBar)])
        let r = await AgentExecutor(controller: c).run(["review", "not-owner", "hyper+c"])
        XCTAssertEqual(r.code, 0, r.output)
        XCTAssertEqual(c.registry.pending[0].disowned, true)
    }
}
