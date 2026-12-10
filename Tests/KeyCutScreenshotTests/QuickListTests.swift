import KeyCutCore
import XCTest
@testable import KeyCutApp

/// Sort Quick List: usage of listed built-in rows, the one list across apps, Manual by App, and reordering.
@MainActor
final class QuickListTests: XCTestCase {
    private let safari = AppRef(bundleID: "com.apple.Safari", name: "Safari")
    private let notes = AppRef(bundleID: "com.apple.Notes", name: "Notes")
    private func combo(_ t: String) -> KeyCombo { KeyCombo(text: t)! }

    private func controller(kept: [KeptShortcut] = []) -> AppController {
        let c = Fixture.controller(kept: kept)
        c.isOwnUIKey = { false }
        return c
    }

    // MARK: counting

    func test_countsOnlyListedRows() {
        let c = controller()
        c.intake(combo("cmd+c"), in: safari)
        XCTAssertTrue(c.rowUsage.isEmpty, "General is hidden by default: nothing listed, nothing stored")
        c.setShown(category: BuiltinCatalog.general, true)
        c.intake(combo("cmd+c"), in: safari)
        c.intake(combo("cmd+c"), in: notes)
        let copy = c.builtinRows.first { $0.category == BuiltinCatalog.general && $0.title == "Copy" }!
        XCTAssertEqual(Array(c.rowUsage.keys), [copy.id], "an any-app row counts in every app")
        XCTAssertEqual(c.rowUsage[copy.id]?.count, 2)
        XCTAssertNotNil(c.rowUsage[copy.id]?.lastUsed)
        c.intake(combo("hyper+u"), in: safari)  // listed nowhere: waits in Review, stores no usage
        XCTAssertEqual(c.rowUsage.count, 1)
        c.setShown(copy, false)
        c.intake(combo("cmd+c"), in: safari)
        XCTAssertEqual(c.rowUsage[copy.id]?.count, 2, "a hidden row is not listed, so not counted")
    }

    func test_keptTwinCountsOnlyInKept() {
        let k = KeptShortcut(combo: combo("cmd+c"), scope: .global, note: "My copy")
        let c = controller(kept: [k])
        c.setShown(category: BuiltinCatalog.general, true)
        c.intake(k.combo, in: safari)
        XCTAssertEqual(c.registry.kept[0].useCount, 1)
        XCTAssertTrue(c.rowUsage.isEmpty)
    }

    func test_appRowFirst_neverAnotherAppsRow() throws {
        let c = controller()
        let listedEverywhere = Set(KeptGroups.categoryGroups)
        let pair = c.builtinRows.lazy.compactMap { r -> (BuiltinShortcut, BuiltinShortcut, String)? in
            guard case let .app(id) = r.scope,
                  let any = c.builtinRows.first(where: { $0.scope == .anyApp && $0.combo == r.combo && listedEverywhere.contains($0.category) })
            else { return nil }
            return (r, any, id)
        }.first
        let (appRow, anyRow, id) = try XCTUnwrap(pair, "the catalogue has an app row on an any-app row's keys")
        c.setShown(appRow, true)
        c.setShown(anyRow, true)
        c.intake(appRow.combo, in: AppRef(bundleID: id, name: "App"))
        XCTAssertEqual(c.rowUsage[appRow.id]?.count, 1)
        XCTAssertNil(c.rowUsage[anyRow.id])
        c.intake(appRow.combo, in: AppRef(bundleID: "com.example.other", name: "Other"))
        XCTAssertEqual(c.rowUsage[appRow.id]?.count, 1, "never another app's row")
        XCTAssertEqual(c.rowUsage[anyRow.id]?.count, 1)
    }

    func test_usageAndOrderSurviveARelaunch() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keycut-quicklist-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func launch() -> AppController {
            let c = AppController(store: KeyCutStore(directory: dir), preferences: KeyCutPreferences(),
                                  sourceReader: Fixture.fakeSources, startsServices: false)
            c.isInstalled = { _ in true }
            c.reloadSources()
            c.isOwnUIKey = { false }
            return c
        }
        let first = launch()
        first.setShown(category: BuiltinCatalog.general, true)
        let general = first.builtinRows.filter { $0.category == BuiltinCatalog.general }
        let copy = try XCTUnwrap(general.first { $0.title == "Copy" }), paste = try XCTUnwrap(general.first { $0.title == "Paste" })
        first.intake(copy.combo, in: safari)
        first.saveUsage()
        XCTAssertTrue(first.moveRow(paste.id, to: copy.id, among: [copy.id, paste.id]))

        let second = launch()
        XCTAssertEqual(second.rowUsage[copy.id]?.count, 1)
        XCTAssertEqual(second.quickListOrder.rows, [paste.id, copy.id])
        // usage.json holds a row id, a count and the last use, nothing else
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("usage.json"))) as? [String: [String: Any]])
        XCTAssertEqual(Array(json.keys), [copy.id])
        XCTAssertEqual(Set(json[copy.id]?.keys ?? [:].keys), ["count", "lastUsed"])
    }

    // MARK: usage shown on rows

    func test_rowUses_onlyForCountedRows() throws {
        let c = controller()
        let copy = try XCTUnwrap(c.builtinRows.first { $0.category == BuiltinCatalog.general && $0.title == "Copy" })
        XCTAssertNil(c.uses(of: copy), "hidden: never counted, so no count shows")
        c.setShown(copy, true)
        XCTAssertEqual(c.uses(of: copy), RowUsage(), "listed, not used yet")
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        c.rowUsage[copy.id] = RowUsage(count: 113, lastUsed: when)
        XCTAssertEqual(c.uses(of: copy)?.count, 113)
        // a kept twin's own counters win; a found row is never counted
        c.registry.kept = [KeptShortcut(combo: copy.combo, scope: .global, note: "Mine", useCount: 7, lastUsed: when)]
        XCTAssertEqual(c.uses(of: copy), RowUsage(count: 7, lastUsed: when))
        let found = BuiltinShortcut(combo: combo("hyper+z"), title: "Elsewhere", scope: .global, category: "found", id: "found-x")
        XCTAssertNil(c.uses(of: found))
    }

    func test_usageText() {
        XCTAssertEqual(UsageColumns.help(0, nil), "Not used yet")
        XCTAssertEqual(UsageColumns.help(1, nil), "Used 1 time")
        XCTAssertTrue(UsageColumns.help(113, Date()).hasPrefix("Used 113 times · last "), UsageColumns.help(113, Date()))
        XCTAssertTrue(UsageColumns.spoken(113, Date()).hasPrefix("used 113 times, last "))
        XCTAssertTrue(KeyCutPreferences().showUsageCounts, "on by default")
    }

    func test_windowNameSortReverses() {
        let groups = KeptGroups.make(kept: kept)  // Global, Notes, Safari (A–Z inside)
        let name = ShortcutsView.Sort.name.rawValue
        XCTAssertEqual(ShortcutsView.ordered(groups, sort: name, reversed: false).map(\.key), groups.map(\.key))
        let back = ShortcutsView.ordered(groups, sort: name, reversed: true)
        XCTAssertEqual(back.map(\.key), ["app:com.apple.Safari", "app:com.apple.Notes", "global"])
        XCTAssertEqual(back[0].items.map(\.note), ["Safari often", "Safari never"])
        XCTAssertEqual(ShortcutsView.ordered(groups, sort: ShortcutsView.Sort.used.rawValue, reversed: true).map(\.key), groups.map(\.key),
                       "flat sorts reverse their own list")
        XCTAssertTrue(ShortcutsView.Sort.name.ascendsFirst)
        XCTAssertFalse(ShortcutsView.Sort.used.ascendsFirst)
    }

    // MARK: lists

    private lazy var kept: [KeptShortcut] = [  // stored: each entry keeps one id
        KeptShortcut(combo: combo("hyper+a"), scope: .app(safari), note: "Safari often", useCount: 5),
        KeptShortcut(combo: combo("hyper+b"), scope: .app(notes), note: "Notes most", useCount: 9),
        KeptShortcut(combo: combo("hyper+c"), scope: .global, note: "Global once", useCount: 1),
        KeptShortcut(combo: combo("hyper+d"), scope: .app(safari), note: "Safari never")
    ]

    func test_flat_mixesAppsByUse() {
        let c = controller(kept: kept)
        c.setShown(category: BuiltinCatalog.general, true)
        let copy = c.builtinRows.first { $0.category == BuiltinCatalog.general && $0.title == "Copy" }!
        c.rowUsage[copy.id] = RowUsage(count: 7, lastUsed: Date())
        let groups = KeptGroups.make(kept: c.registry.kept, currentApp: safari.bundleID, builtin: c.builtinRows, preset: c.activePreset)
        let names = QuickListRows.flat(groups, .mostUsed, order: c.quickListOrder, usage: c.rowUsage).prefix(4).map {
            if case let .kept(k) = $0 { k.note } else if case let .builtin(b) = $0 { b.title } else { "" }
        }
        XCTAssertEqual(names, ["Notes most", "Copy", "Safari often", "Global once"])
    }

    func test_stable_currentAppBackInItsPlace() {
        let groups = KeptGroups.make(kept: kept, currentApp: notes.bundleID)
        XCTAssertEqual(groups.map(\.key), ["app:com.apple.Notes", "global", "app:com.apple.Safari"])
        XCTAssertEqual(QuickListRows.stable(groups).map(\.key), ["global", "app:com.apple.Notes", "app:com.apple.Safari"])
    }

    func test_byApp_savedSectionOrderThenRowOrder() {
        let c = controller(kept: kept)
        c.quickListOrder = QuickListOrder(rows: [kept[0].id.uuidString], apps: ["app:com.apple.Safari"])
        let sections = QuickListRows.byApp(KeptGroups.make(kept: c.registry.kept), order: c.quickListOrder, usage: [:])
        XCTAssertEqual(sections.map(\.group.key), ["app:com.apple.Safari", "global", "app:com.apple.Notes"])
        // A–Z would put "Safari never" first; the saved row leads
        XCTAssertEqual(sections[0].rows.map(\.id), [kept[0].id.uuidString, kept[3].id.uuidString])
    }

    func test_moveRow_underAFilter_leavesTheRestAlone() {
        let c = controller(kept: kept)
        let id = kept.map(\.id.uuidString)
        c.quickListOrder.rows = [id[1], id[0], id[2], id[3]]
        // the app filter shows Safari's two; the second goes above the first
        XCTAssertTrue(c.moveRow(id[3], to: id[0], among: [id[0], id[3]]))
        XCTAssertEqual(c.quickListOrder.rows, [id[1], id[3], id[2], id[0]])
        XCTAssertFalse(c.moveRow("text from another app", to: id[0], among: [id[0], id[3]]))
        XCTAssertFalse(c.moveRow(id[1], to: id[0], among: [id[0], id[3]]), "a row of another section")
        XCTAssertEqual(c.quickListOrder.rows, [id[1], id[3], id[2], id[0]])
        c.deleteKept(kept[2].id)
        XCTAssertTrue(c.moveRow(id[0], to: id[1], among: [id[1], id[3], id[0]]))
        XCTAssertFalse(c.quickListOrder.rows.contains(id[2]), "a deleted row's id goes at the next move")
    }

    func test_moveSection() {
        let c = controller(kept: kept)
        let keys = ["global", "app:com.apple.Notes", "app:com.apple.Safari"]
        XCTAssertTrue(c.moveSection("app:com.apple.Safari", to: "global", among: keys))
        XCTAssertEqual(c.quickListOrder.apps, ["app:com.apple.Safari", "global", "app:com.apple.Notes"])
        XCTAssertFalse(c.moveSection(kept[0].id.uuidString, to: "global", among: keys), "a row dropped on a header")
    }
}
