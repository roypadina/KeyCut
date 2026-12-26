import KeyCutCore
import XCTest
@testable import KeyCutApp

@MainActor
final class PanelModelTests: XCTestCase {
    private let ghostex = AppRef(bundleID: "com.example.ghostex", name: "Ghostex")
    private let slack = AppRef(bundleID: "com.tinyspeck.slackmacgap", name: "Slack")
    private func combo(_ key: UInt16, _ mods: KeyCombo.Modifiers = .hyper) -> KeyCombo { KeyCombo(keyCode: key, modifiers: mods) }

    // MARK: height

    func test_height_review_isOneRow() {
        let base = PanelLayout.height(review: false, groups: 4, rows: 10, banner: false)
        XCTAssertEqual(PanelLayout.height(review: true, groups: 4, rows: 10, banner: false), base + PanelLayout.sectionHeader)
    }

    func test_height_small_list_uses_minimum() {
        XCTAssertEqual(PanelLayout.height(review: false, groups: 2, rows: 3, banner: false), PanelLayout.minHeight)
    }

    func test_height_large_list_uses_maximum() {
        XCTAssertEqual(PanelLayout.height(review: true, groups: 15, rows: 60, banner: false), PanelLayout.maxHeight)
    }

    func test_height_staleRow_addsOneSection() {
        let base = PanelLayout.height(review: false, groups: 4, rows: 6, banner: false)
        XCTAssertEqual(PanelLayout.height(review: false, groups: 4, rows: 6, banner: false, stale: true), base + PanelLayout.sectionHeader + PanelLayout.row + 24)
        XCTAssertEqual(PanelLayout.height(review: false, groups: 4, rows: 6, banner: true, stale: true),
                       PanelLayout.height(review: false, groups: 4, rows: 6, banner: true), "no stale row with the banner")
    }

    func test_reviewRows() {
        XCTAssertEqual(PanelLayout.reviewRows(total: 5, expanded: false, searching: false), 0)  // collapsed: the header only
        XCTAssertEqual(PanelLayout.reviewRows(total: 5, expanded: true, searching: false), 3)  // the 3 newest
        XCTAssertEqual(PanelLayout.reviewRows(total: 2, expanded: true, searching: false), 2)
        XCTAssertEqual(PanelLayout.reviewRows(total: 5, expanded: false, searching: true), 5)  // search shows every match
    }

    // MARK: grouping

    private var kept: [KeptShortcut] {
        [
            KeptShortcut(combo: combo(8), scope: .global, note: "b global"),
            KeptShortcut(combo: combo(9), scope: .global, note: "a global"),
            KeptShortcut(combo: combo(1), scope: .app(slack), note: "slack one"),
            KeptShortcut(combo: combo(2), scope: .app(ghostex), note: "z ghostex"),
            KeptShortcut(combo: combo(3), scope: .app(ghostex), note: "a ghostex")
        ]
    }

    func test_groups_currentAppFirst_thenGlobal_thenAZ() {
        let g = KeptGroups.make(kept: kept, currentApp: slack.bundleID)
        XCTAssertEqual(g.map(\.scope.title), ["Slack", "Global", "Ghostex"])
        XCTAssertTrue(g[0].isCurrentApp)
        XCTAssertEqual(g[1].items.map(\.note), ["a global", "b global"])
        XCTAssertEqual(g[2].items.map(\.note), ["a ghostex", "z ghostex"])
    }

    func test_groups_currentAppWithoutKept_isNotAdded() {
        let g = KeptGroups.make(kept: kept, currentApp: "com.apple.Safari")
        XCTAssertEqual(g.map(\.scope.title), ["Global", "Ghostex", "Slack"])
        XCTAssertFalse(g.contains(where: \.isCurrentApp))
    }

    func test_groups_currentAppNoGlobal() {
        let g = KeptGroups.make(kept: kept.filter { $0.scope != .global }, currentApp: ghostex.bundleID)
        XCTAssertEqual(g.map(\.scope.title), ["Ghostex", "Slack"])
    }

    func test_groups_filterAndQuery() {
        XCTAssertEqual(KeptGroups.make(kept: kept, filter: .global).map(\.scope.title), ["Global"])
        XCTAssertEqual(KeptGroups.make(kept: kept, query: ShortcutQuery("slack")).flatMap(\.items).map(\.note), ["slack one"])
    }

    func test_apps_counts() {
        XCTAssertEqual(KeptGroups.apps(kept).map { "\($0.app.name) \($0.count)" }, ["Ghostex 2", "Slack 1"])
    }

    // MARK: attribution

    func test_attribution_fourCases() {
        let now = Date()
        let pressed = PendingShortcut(combo: combo(32), app: ghostex, firstSeen: now, lastSeen: now)
        let ntfy = PendingShortcut(combo: combo(8), app: ShortcutSource.ntfyBar.app, firstSeen: now, lastSeen: now,
                                   owner: .ntfyBar, ownerNote: "Copy latest")
        let mac = PendingShortcut(combo: combo(21, [.shift, .command]), app: nil, firstSeen: now, lastSeen: now, owner: .system)
        let unknown = PendingShortcut(combo: combo(32), app: nil, firstSeen: now, lastSeen: now)
        XCTAssertEqual(pressed.attribution, .pressedIn(ghostex))
        XCTAssertEqual(pressed.attribution.text, "in Ghostex")
        XCTAssertEqual(ntfy.attribution.text, "NtfyBar's shortcut?")
        XCTAssertEqual(mac.attribution, .macOS)
        XCTAssertEqual(mac.attribution.text, "macOS shortcut")
        XCTAssertEqual(unknown.attribution, .unknown)
        XCTAssertEqual(unknown.attribution.text, "in an unnamed app")
    }

    // MARK: clash badge (D1)

    func test_badge_oneOwner_showsOwner_keptTwiceOrTwoOwners_warn() {
        let ntfy = Conflict(level: .conflict, title: "NtfyBar: x (Global)", source: .ntfyBar)
        let ntfy2 = Conflict(level: .conflict, title: "NtfyBar: y (Global)", source: .ntfyBar)
        let maccy = Conflict(level: .conflict, title: "MaccyPlus: z (Global)", source: .maccyPlus)
        let keptTwice = Conflict(level: .conflict, title: "KeyCut: other (Global)")
        let shadow = Conflict(level: .mayBeShadowed, title: "Slack: q (Slack)", source: .ntfyBar)
        XCTAssertEqual(ClashBadge([]), .none)
        XCTAssertEqual(ClashBadge([ntfy]), .owner(.ntfyBar))
        XCTAssertEqual(ClashBadge([ntfy, ntfy2]), .owner(.ntfyBar))
        XCTAssertEqual(ClashBadge([ntfy, shadow]), .owner(.ntfyBar))
        XCTAssertEqual(ClashBadge([ntfy, maccy]), .duplicate)
        XCTAssertEqual(ClashBadge([keptTwice]), .duplicate)
        XCTAssertEqual(ClashBadge([ntfy, keptTwice]), .duplicate)
        XCTAssertEqual(ClashBadge([shadow]), .shadowed)
    }

    /// The brief's acceptance case end to end through the app: NtfyBar Hyper+C + kept Hyper+C → owner, not ⚠.
    func test_badge_acceptance() {
        let mine = KeptShortcut(combo: combo(8), scope: .global, note: "Copy the login code")
        let c = Fixture.controller(kept: [mine])
        XCTAssertEqual(ClashBadge(c.conflicts(for: mine)), .owner(.ntfyBar))
        let twice = KeptShortcut(combo: combo(8), scope: .global, note: "Again")
        c.registry.kept.append(twice)
        XCTAssertEqual(ClashBadge(c.conflicts(for: mine)), .duplicate)
    }

    // MARK: keyboard

    func test_nav_moveAndJump() {
        let p = RowID.pending("p"), a = RowID.kept(UUID()), b = RowID.kept(UUID()), c = RowID.kept(UUID())
        let sections = [[p], [a, b], [], [c]]
        XCTAssertEqual(PanelNav.move(nil, by: 1, in: sections), p)
        XCTAssertEqual(PanelNav.move(nil, by: -1, in: sections), c)
        XCTAssertEqual(PanelNav.move(p, by: 1, in: sections), a)
        XCTAssertEqual(PanelNav.move(c, by: 1, in: sections), c)
        XCTAssertEqual(PanelNav.jump(p, forward: true, in: sections), a)
        XCTAssertEqual(PanelNav.jump(a, forward: true, in: sections), c)
        XCTAssertEqual(PanelNav.jump(b, forward: false, in: sections), a)
        XCTAssertEqual(PanelNav.jump(a, forward: false, in: sections), p)
        XCTAssertEqual(PanelNav.jump(nil, forward: true, in: sections), p)
        XCTAssertNil(PanelNav.move(nil, by: 1, in: []))
    }

    func test_nextAfterDelete() {
        let a = RowID.kept(UUID()), b = RowID.kept(UUID()), c = RowID.kept(UUID())
        XCTAssertEqual(ShortcutsView.next(after: [b], in: [a, b, c]), [c])
        XCTAssertEqual(ShortcutsView.next(after: [c], in: [a, b, c]), [b])
        XCTAssertEqual(ShortcutsView.next(after: [a, b, c], in: [a, b, c]), [])
    }

    func test_undoReportsRestoredRow() {
        let k = KeptShortcut(combo: combo(8), scope: .global, note: "x")
        let c = Fixture.controller(kept: [k])
        c.undoManager.groupsByEvent = false
        c.deleteKept(k.id)
        c.undoManager.undo()
        XCTAssertEqual(c.restored, .kept(k.id))
    }

    // MARK: memorable

    func test_memorable_clipboard_hyper_withCTaken() {
        let ntfy = ExternalShortcut(combo: combo(8), scope: .global, title: "Copy latest", source: .ntfyBar)
        let grid = FreeShortcutFinder.grid(modifiers: .hyper, scope: .global, kept: [], external: [ntfy])
        let keys = FreeShortcutFinder.memorable(word: "clipboard", in: grid).prefix(5).map(\.keyLabel)
        XCTAssertEqual(keys, ["L", "I", "P", "B", "O"])
        XCTAssertTrue(FreeShortcutFinder.memorable(word: "", in: grid).isEmpty)
    }
}
