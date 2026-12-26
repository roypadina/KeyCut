import AppKit
import KeyCutCore
import SwiftUI
import XCTest
@testable import KeyCutApp

/// Collapsed-layout guard: a window's content may never be smaller than its declared minimum or than what its own
/// content needs (the New Shortcut window shipped at ~75 pt tall). Every window is built by its production factory,
/// never shown.
@MainActor
final class WindowSizingTests: XCTestCase {
    func assertFits(_ w: NSWindow, min: NSSize, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        settle(w)
        let view = w.contentView!
        let content = w.contentLayoutRect.size, fitting = view.fittingSize
        XCTAssertGreaterThanOrEqual(fitting.height, min.height, "\(name): fitting height below minimum", file: file, line: line)
        XCTAssertGreaterThanOrEqual(content.height, min.height, "\(name): window shorter than minimum \(content)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(content.width, min.width, "\(name): window narrower than minimum \(content)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(content.height + 1, fitting.height, "\(name): content clipped", file: file, line: line)
        XCTAssertGreaterThanOrEqual(content.width + 1, fitting.width, "\(name): content clipped", file: file, line: line)
    }

    /// What showing does before the first frame, without putting the window on screen: layout passes that let the
    /// hosting controller size the window.
    func settle(_ w: NSWindow) {
        for _ in 0..<3 {
            w.contentView?.layoutSubtreeIfNeeded()
            w.layoutIfNeeded()
            w.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    /// The same root in a bare hosting view, to tell a sizing-path collapse from a view that has no height.
    func bareFitting(_ view: some View) -> NSSize { NSHostingView(rootView: view).fittingSize }

    static let editorMin = NSSize(width: 480, height: 160)  // the New form's natural height is 165 pt; HEAD collapsed to 52

    func test_editorNew() {
        let c = Fixture.controller(kept: Fixture.kept)
        let view = ShortcutEditorView(controller: c, combo: nil, scope: .global, onDone: {})
        print("editor New: bare hosting view fitting", bareFitting(view))
        assertFits(ToolWindows.make("New Shortcut", view), min: Self.editorMin, "New Shortcut")
    }

    func test_editorNewPrefilled() {
        let c = Fixture.controller(kept: Fixture.kept)
        let view = ShortcutEditorView(controller: c, combo: KeyCombo(keyCode: 38, modifiers: .hyper), scope: .global, onDone: {})
        assertFits(ToolWindows.make("New Shortcut", view), min: Self.editorMin, "New Shortcut (prefilled)")
    }

    func test_editorEdit() {
        let c = Fixture.controller(kept: Fixture.kept)
        let k = Fixture.kept[0]
        let view = ShortcutEditorView(controller: c, combo: k.combo, scope: k.scope, editing: k.id, note: k.note, onDone: {})
        assertFits(ToolWindows.make("Edit Shortcut", view), min: Self.editorMin, "Edit Shortcut")
    }

    /// Production presents the editor as a sheet (Shortcuts window, finder): the sheet takes the view's own size, so
    /// the view must have a real height in each mode. Sheet presentation itself is a hand check.
    func test_editorSheetVariant() {
        let c = Fixture.controller(kept: Fixture.kept)
        let k = Fixture.kept[0]
        let p = PendingShortcut(combo: KeyCombo(keyCode: 32, modifiers: .hyper), app: Fixture.safari, firstSeen: Date(), lastSeen: Date())
        let cases: [(String, ShortcutEditorView)] = [
            ("New", ShortcutEditorView(controller: c, combo: nil, scope: .global, onDone: {})),
            ("Edit", ShortcutEditorView(controller: c, combo: k.combo, scope: k.scope, editing: k.id, note: k.note, onDone: {})),
            ("Remember", ShortcutEditorView(controller: c, combo: p.combo, scope: .app(Fixture.safari), pendingID: p.id, onDone: {}))
        ]
        for (name, view) in cases {
            let size = bareFitting(view)
            XCTAssertEqual(size.width, ShortcutEditorView.width, "\(name) sheet width")
            XCTAssertGreaterThanOrEqual(size.height, Self.editorMin.height + 20, "\(name) sheet height \(size)")  // + title line
        }
    }

    func test_finder() {
        let c = Fixture.controller(kept: Fixture.kept)
        let make = { (v: FreeShortcutView) in ToolWindows.make("Find a Free Shortcut", v, min: NSSize(width: 640, height: 400)) }
        assertFits(make(FreeShortcutView(controller: c)), min: NSSize(width: 640, height: 400), "Finder")
        assertFits(make(FreeShortcutView(controller: c, word: "clipboard", selected: 8)), min: NSSize(width: 640, height: 400), "Finder (taken key)")
    }

    /// Default 820×560, resizable down to 640×400 where nothing overlaps.
    func test_shortcutsWindow() {
        let c = Fixture.controller(kept: Fixture.sixty)
        let w = ShortcutsWindow.make(controller: c, model: ShortcutsModel(page: .all))
        settle(w)
        XCTAssertEqual(w.contentLayoutRect.size.width, ShortcutsWindow.defaultSize.width, accuracy: 1)
        XCTAssertGreaterThanOrEqual(w.contentLayoutRect.size.height, ShortcutsWindow.minSize.height)
        w.setContentSize(NSSize(width: 300, height: 200))  // the view's minimum wins
        settle(w)
        XCTAssertGreaterThanOrEqual(w.contentLayoutRect.size.width, ShortcutsWindow.minSize.width)
        XCTAssertGreaterThanOrEqual(w.contentLayoutRect.size.height, ShortcutsWindow.minSize.height)
    }

    /// The menu bar: standard order, the Shortcuts window's commands, and no bare Delete/Return key equivalents (KBD-6).
    func test_mainMenu() {
        let menu = AppDelegate.mainMenu()
        XCTAssertEqual(menu.items.map(\.title), ["KeyCut", "File", "Edit", "View", "Shortcut", "Window", "Help"])
        let all = menu.items.flatMap { $0.submenu?.items ?? [] }
        XCTAssertEqual(menu.items[4].submenu?.items.filter { !$0.isSeparatorItem }.map(\.title),
                       ["Edit…", "Delete", "Show Name When Used", "Stop Ignoring", "Remember…", "Dismiss", "Ignore Forever", "Open Quick List"])
        let keys = Dictionary(all.filter { !$0.keyEquivalent.isEmpty }.map { ($0.title, $0.keyEquivalent) }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(keys["New Shortcut…"], "n")
        XCTAssertEqual(keys["Find…"], "f")
        XCTAssertEqual(keys["Settings…"], ",")
        XCTAssertEqual(keys["Undo"], "z")
        XCTAssertEqual(keys["Show Sidebar"], "s")
        for item in all where !item.keyEquivalent.isEmpty {
            XCTAssertFalse(["\u{8}", "\u{7f}", "\r", "\u{3}"].contains(item.keyEquivalent) && item.keyEquivalentModifierMask.isEmpty,
                           "\(item.title) has a bare Delete/Return key equivalent")
        }
        // no key equivalent twice
        let pairs = all.filter { !$0.keyEquivalent.isEmpty }.map { "\($0.keyEquivalentModifierMask.rawValue)-\($0.keyEquivalent)" }
        XCTAssertEqual(pairs.count, Set(pairs).count)
    }

    /// The panel is sized once from the list when it opens: never under its minimum, never over its maximum.
    func test_panel() {
        for (kept, pending) in [([KeptShortcut](), [PendingShortcut]()), (Fixture.sixty, []), ([], [
            PendingShortcut(combo: KeyCombo(keyCode: 32, modifiers: .hyper), app: Fixture.safari, firstSeen: Date(), lastSeen: Date())
        ])] {
            let panel = QuickPanel(controller: Fixture.controller(kept: kept, pending: pending))
            panel.prepare(currentApp: nil)
            settle(panel)
            let size = panel.contentLayoutRect.size
            XCTAssertEqual(size.width, PanelLayout.width)
            XCTAssertGreaterThanOrEqual(size.height, PanelLayout.minHeight)
            XCTAssertLessThanOrEqual(size.height, PanelLayout.maxHeight)
        }
    }

    func test_welcome() {
        assertFits(WelcomeWindow.make(Fixture.controller(), onDone: {}), min: NSSize(width: 460, height: 400), "Welcome")
    }

    func test_settings() {
        // The package's window keeps its own size whatever the page asks for, so only the size is checked.
        let w = SettingsWindow.make(Fixture.controller())
        settle(w)
        XCTAssertEqual(w.contentLayoutRect.width, 780)
        XCTAssertGreaterThanOrEqual(w.contentRect(forFrameRect: w.frame).height, 480)
    }

    func test_about() {
        assertFits(AboutWindow.make(), min: NSSize(width: 380, height: 300), "About")
    }
}
