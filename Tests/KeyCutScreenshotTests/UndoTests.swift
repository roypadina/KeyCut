import AppKit
import KeyCutCore
import XCTest
@testable import KeyCutApp

@MainActor
final class UndoTests: XCTestCase {
    private let ghostex = AppRef(bundleID: "com.example.ghostex", name: "Ghostex")
    private let hyperU = KeyCombo(keyCode: 32, modifiers: .hyper)

    private func controller(kept: [KeptShortcut] = [], pending: [PendingShortcut] = []) -> AppController {
        let c = Fixture.controller(kept: kept, pending: pending)
        c.undoManager.groupsByEvent = false  // no run loop between steps here: one group per action, as in the app
        return c
    }

    private func pending(count: Int = 1) -> PendingShortcut {
        PendingShortcut(combo: hyperU, app: ghostex, firstSeen: Date(timeIntervalSince1970: 100),
                        lastSeen: Date(timeIntervalSince1970: 200), count: count)
    }

    func test_ignore_requeue_undo_mergesCounts() {
        let c = controller(pending: [pending(count: 2)])
        c.ignoreOnce(pending().id)
        XCTAssertTrue(c.registry.pending.isEmpty)
        XCTAssertEqual(c.undoManager.undoActionName, "Ignore Shortcut")
        c.registry.observe(hyperU, in: ghostex, at: Date(timeIntervalSince1970: 300), ownHotkey: nil)  // pressed again
        c.undoManager.undo()
        XCTAssertEqual(c.registry.pending.count, 1)
        XCTAssertEqual(c.registry.pending[0].count, 3)
        XCTAssertEqual(c.registry.pending[0].firstSeen, Date(timeIntervalSince1970: 100))
        XCTAssertEqual(c.registry.pending[0].lastSeen, Date(timeIntervalSince1970: 300))
    }

    func test_ignoreForever_undo_removesExactlyItsEntry() {
        let c = controller(pending: [pending()])
        let defaults = c.registry.ignored.count
        c.ignoreForever(pending().id)
        XCTAssertEqual(c.registry.ignored.count, defaults + 1)
        c.undoManager.undo()
        XCTAssertEqual(c.registry.ignored.count, defaults)
        XCTAssertEqual(c.registry.pending.count, 1)
        c.undoManager.redo()
        XCTAssertEqual(c.registry.ignored.count, defaults + 1)
        XCTAssertTrue(c.registry.pending.isEmpty)
    }

    func test_delete_undoTwice_oneKeptRow() {
        let k = KeptShortcut(combo: hyperU, scope: .global, note: "Palette")
        let c = controller(kept: [k])
        c.deleteKept(k.id)
        XCTAssertTrue(c.registry.kept.isEmpty)
        c.undoManager.undo()
        c.undoManager.undo()
        XCTAssertEqual(c.registry.kept.map(\.id), [k.id])
        c.undoManager.redo()
        XCTAssertTrue(c.registry.kept.isEmpty)
        c.undoManager.undo()
        XCTAssertEqual(c.registry.kept.map(\.id), [k.id])
    }

    func test_remember_undo_removesKeptAndRestoresPending() {
        let c = controller(pending: [pending()])
        c.remember(pending().id, note: "Palette", scope: .app(ghostex))
        XCTAssertEqual(c.registry.kept.count, 1)
        XCTAssertTrue(c.registry.pending.isEmpty)
        c.undoManager.undo()
        XCTAssertTrue(c.registry.kept.isEmpty)
        XCTAssertEqual(c.registry.pending.map(\.id), [pending().id])
        c.undoManager.redo()
        XCTAssertEqual(c.registry.kept.count, 1)
        XCTAssertTrue(c.registry.pending.isEmpty)
    }

    /// A kept press with the option on shows the name; off, KeyCut's own hotkey, or KeyCut's UI key: nothing.
    func test_showName_trigger() {
        let on = KeptShortcut(combo: hyperU, scope: .global, note: "Palette", showNameWhenUsed: true)
        let off = KeptShortcut(combo: KeyCombo(keyCode: 31, modifiers: .hyper), scope: .global, note: "Other")
        let c = controller(kept: [on, off])
        c.isOwnUIKey = { false }
        var shown: [String] = []
        c.onShowName = { shown.append($0.note) }
        c.intake(hyperU, in: ghostex)
        c.intake(off.combo, in: ghostex)
        c.intake(KeyCombo(keyCode: 40, modifiers: .hyper), in: ghostex)  // the fixture's quick-list hotkey
        XCTAssertEqual(shown, ["Palette"])
        XCTAssertEqual(c.registry.kept[0].useCount, 1)
        c.isOwnUIKey = { true }  // the quick panel is key
        c.intake(hyperU, in: ghostex)
        XCTAssertEqual(shown, ["Palette"])
    }

    /// The Shortcuts-window hotkey: never offered in New, and each KeyCut hotkey sees the other as a clash.
    func test_windowHotkey() throws {
        let c = controller()
        c.isOwnUIKey = { false }
        let quick = KeyCombo(keyCode: 40, modifiers: .hyper)  // the fixture's quick-list hotkey
        let window = KeyCombo(keyCode: 13, modifiers: .hyper)
        c.preferences.windowHotkey = window
        c.intake(window, in: ghostex)
        XCTAssertTrue(c.registry.pending.isEmpty)
        XCTAssertNotNil(c.windowHotkeyHint(quick), "the quick-list hotkey clashes with a window hotkey on the same keys")
        XCTAssertNotNil(c.hotkeyHint(window))
        XCTAssertNil(c.windowHotkeyHint(window), "the hotkey being recorded is not its own clash")
        let prefs = try JSONDecoder().decode(KeyCutPreferences.self, from: JSONEncoder().encode(c.preferences))
        XCTAssertEqual(prefs.windowHotkey, window)
        let item = StatusController.showing(window, on: NSMenuItem(title: "Open Shortcuts Window", action: nil, keyEquivalent: ""))
        XCTAssertEqual(item.keyEquivalent, "w")
        XCTAssertEqual(item.keyEquivalentModifierMask, [.control, .option, .shift, .command])
    }

    func test_showName_toggle_undo() {
        let k = KeptShortcut(combo: hyperU, scope: .global, note: "Palette")
        let c = controller(kept: [k])
        c.setShowName(k.id, true)
        XCTAssertTrue(c.registry.kept[0].showsName)
        c.undoManager.undo()
        XCTAssertFalse(c.registry.kept[0].showsName)
        c.updateKept(k.id, combo: k.combo, note: k.note, scope: k.scope, showName: true)
        c.undoManager.undo()
        XCTAssertFalse(c.registry.kept[0].showsName)
    }

    /// Shortcuts window › Ignored: Stop Ignoring several is one Undo step that ignores them all again.
    func test_stopIgnoring_undo() {
        let c = controller()
        let mine = [IgnoredCombo(combo: hyperU, app: ghostex), IgnoredCombo(combo: KeyCombo(keyCode: 2, modifiers: .hyper))]
        c.registry.ignored += mine
        let before = c.registry.ignored.count
        ShortcutsWindow.stopIgnoring(mine, c)
        XCTAssertEqual(c.registry.ignored.count, before - 2)
        XCTAssertEqual(IgnoredPage.mine(c.registry.ignored), [])
        c.undoManager.undo()
        XCTAssertEqual(c.registry.ignored.count, before)
        XCTAssertNotNil(c.restored)
        XCTAssertEqual(SidebarPage(raw: SidebarPage.ignored.raw), .ignored)
    }

    func test_edit_undo_restoresOldValues() {
        let k = KeptShortcut(combo: hyperU, scope: .global, note: "Palette", useCount: 4)
        let c = controller(kept: [k])
        c.updateKept(k.id, combo: KeyCombo(keyCode: 31, modifiers: .hyper), note: "Open", scope: .app(ghostex))
        c.undoManager.undo()
        XCTAssertEqual(c.registry.kept, [k])
        c.undoManager.redo()
        XCTAssertEqual(c.registry.kept.first?.note, "Open")
    }

    /// On This Mac › Add All: shows the app's menu category and keeps its found rows, as one undo step; Remove All hides
    /// the category and leaves kept rows alone.
    func test_addAll_removeAll_undo() {
        let c = controller()
        let menu = BuiltinShortcut(menu: MenuItemRow(combo: KeyCombo(keyCode: 40, modifiers: .command), title: "Jump", path: ["Go"]), app: ghostex)
        let hotkey = BuiltinShortcut(found: ExternalShortcut(combo: hyperU, scope: .global, title: "Open Ghostex",
                                                             source: .hotkeyApps, owner: ghostex))
        FoundPage.setAll([menu, hotkey], name: "Ghostex", true, c)
        XCTAssertEqual(c.undoManager.undoActionName, "Show 2 Shortcuts")
        XCTAssertTrue(c.activePreset.isShown(menu))
        XCTAssertEqual(c.registry.kept.map(\.combo), [hyperU])
        c.undoManager.undo()
        XCTAssertFalse(c.activePreset.isShown(menu))
        XCTAssertTrue(c.registry.kept.isEmpty)
        c.undoManager.redo()
        FoundPage.setAll([menu, hotkey], name: "Ghostex", false, c)
        XCTAssertEqual(c.undoManager.undoActionName, "Hide Ghostex")
        XCTAssertFalse(c.activePreset.isShown(menu))
        XCTAssertEqual(c.registry.kept.map(\.combo), [hyperU])
        c.undoManager.undo()
        XCTAssertTrue(c.activePreset.isShown(menu))
    }

    /// Sidebar › Hide <App>: its built-in rows go in one undo step, your own shortcut for it stays, and a shared category
    /// (Browser) only loses that app's rows.
    func test_hideApp_oneUndoStep_keepsYoursAndOtherApps() {
        let mail = AppRef(bundleID: BuiltinCatalog.mailID, name: "Mail"), safari = AppRef(bundleID: BuiltinCatalog.safariID, name: "Safari")
        let mine = KeptShortcut(combo: hyperU, scope: .app(mail), note: "My mail macro")
        let c = controller(kept: [mine])
        c.setShown(category: "mail", true)
        c.setShown(category: "browser", true)
        XCTAssertFalse(c.shownRows(of: mail.bundleID).isEmpty)
        c.hideApp(mail)
        XCTAssertEqual(c.undoManager.undoActionName, "Hide Mail")
        XCTAssertTrue(c.shownRows(of: mail.bundleID).isEmpty)
        XCTAssertEqual(c.registry.kept, [mine])
        c.undoManager.undo()
        XCTAssertFalse(c.shownRows(of: mail.bundleID).isEmpty)

        let chromeShown = c.shownRows(of: BuiltinCatalog.chromeID).count
        c.hideApp(safari)
        XCTAssertTrue(c.shownRows(of: safari.bundleID).isEmpty)
        XCTAssertEqual(c.shownRows(of: BuiltinCatalog.chromeID).count, chromeShown)
        XCTAssertGreaterThan(chromeShown, 0)
    }
}
