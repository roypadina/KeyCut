import KeyCutCore
import XCTest
@testable import KeyCutApp

/// `keycut` commands run against a fixture controller (no socket, no disk, no login items or Sparkle).
@MainActor
final class AgentExecutorTests: XCTestCase {
    private let safari = AppRef(bundleID: "com.apple.Safari", name: "Safari")
    private let notes = AppRef(bundleID: "com.apple.Notes", name: "Notes")
    private var login = false, updates = false, tour = false

    private func executor(kept: [KeptShortcut] = [], pending: [PendingShortcut] = []) -> AgentExecutor {
        let c = Fixture.controller(kept: kept, pending: pending)
        c.undoManager.groupsByEvent = false
        let e = AgentExecutor(controller: c)
        e.system = AgentExecutor.System(launchAtLogin: { self.login }, setLaunchAtLogin: { self.login = $0 },
                                        automaticUpdates: { self.updates }, setAutomaticUpdates: { self.updates = $0 },
                                        tourDue: { self.tour }, setTourDue: { self.tour = $0 })
        e.scanTimeout = .seconds(2)
        return e
    }

    private func run(_ e: AgentExecutor, _ line: String...) async -> AgentResponse { await e.run(line) }

    private func object(_ r: AgentResponse) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(r.output.utf8)) as? [String: Any], r.output)
    }

    // MARK: shortcuts

    func test_addTheWisprShortcut() async throws {
        let e = executor()
        let r = await run(e, "shortcuts", "add", "--keys", "opt+m", "--name", "Wispr Flow: Start Notetaker", "--global", "--show-name", "on", "--json")
        XCTAssertEqual(r.code, 0, r.output)
        let k = try XCTUnwrap(e.controller.registry.kept.first)
        XCTAssertEqual(k.combo, KeyCombo(keyCode: 46, modifiers: [.option]))
        XCTAssertEqual(k.scope, .global)
        XCTAssertEqual(k.note, "Wispr Flow: Start Notetaker")
        XCTAssertTrue(k.showsName)
        let json = try object(r)
        XCTAssertEqual(json["keys"] as? String, "opt+m")
        XCTAssertEqual(json["where"] as? String, "global")
        XCTAssertEqual(json["id"] as? String, k.id.uuidString)
        // the same keys in the same place again: refused, nothing added
        let again = await run(e, "shortcuts", "add", "--keys", "⌥M", "--name", "Twice", "--global")
        XCTAssertEqual(again.code, 1)
        XCTAssertEqual(e.controller.registry.kept.count, 1)
        // modifier-only keys work too
        let hold = await run(e, "shortcuts", "add", "--keys", "cmd+shift", "--name", "Push to Talk", "--global")
        XCTAssertEqual(hold.code, 0, hold.output)
        XCTAssertEqual(e.controller.registry.kept.last?.combo, KeyCombo(keyCode: KeyCombo.noKey, modifiers: [.command, .shift]))
        XCTAssertTrue(e.controller.undoManager.canUndo, "an agent's change is one Undo away in the app")
    }

    func test_renameEditRemove_byKeysOrId() async throws {
        let a = KeptShortcut(combo: KeyCombo(text: "cmd+shift+s")!, scope: .app(safari), note: "Save page")
        let b = KeptShortcut(combo: KeyCombo(text: "cmd+shift+s")!, scope: .app(notes), note: "Share note")
        let e = executor(kept: [a, b])
        let ambiguous = await run(e, "shortcuts", "rename", "cmd+shift+s", "--name", "x")
        XCTAssertEqual(ambiguous.code, 4)
        XCTAssertTrue(ambiguous.output.contains("2 times"), ambiguous.output)
        let renamed = await run(e, "shortcuts", "rename", "cmd+shift+s", "--in", "Safari", "--name", "Save as PDF")
        XCTAssertEqual(renamed.code, 0, renamed.output)
        XCTAssertEqual(e.controller.registry.kept.first { $0.id == a.id }?.note, "Save as PDF")
        let edited = await run(e, "shortcuts", "edit", String(b.id.uuidString.prefix(8)), "--keys", "ctrl+opt+n", "--global", "--show-name", "on")
        XCTAssertEqual(edited.code, 0, edited.output)
        let now = try XCTUnwrap(e.controller.registry.kept.first { $0.id == b.id })
        XCTAssertEqual(now.combo, KeyCombo(text: "ctrl+opt+n"))
        XCTAssertEqual(now.scope, .global)
        XCTAssertTrue(now.showsName)
        XCTAssertEqual(now.note, "Share note", "edit keeps what it isn't given")
        let removed = await run(e, "shortcuts", "remove", "ctrl+opt+n")
        XCTAssertEqual(removed.code, 0, removed.output)
        XCTAssertEqual(e.controller.registry.kept.map(\.id), [a.id])
        let missing = await run(e, "shortcuts", "remove", "hyper+q")
        XCTAssertEqual(missing.code, 4)
        let list = await run(e, "shortcuts", "list", "--app", "com.apple.Safari", "--json")
        XCTAssertEqual((try JSONSerialization.jsonObject(with: Data(list.output.utf8)) as? [Any])?.count, 1)
    }

    func test_ownerAndSearchByApp() async throws {
        let e = executor()
        let c = e.controller
        let added = await run(e, "shortcuts", "add", "--keys", "opt+m", "--name", "Start Notetaker", "--global", "--owner", "com.apple.Notes", "--json")
        XCTAssertEqual(added.code, 0, added.output)
        XCTAssertEqual(try object(added)["owner"] as? String, "com.apple.Notes")
        let k = try XCTUnwrap(c.registry.kept.first)
        XCTAssertEqual(k.owner?.bundleID, "com.apple.Notes")
        XCTAssertEqual(k.scope, .global)
        _ = await run(e, "shortcuts", "add", "--keys", "hyper+c", "--name", "Copy code", "--global")
        // --app matches the owner; --search matches the owner's name
        let byApp = await run(e, "shortcuts", "list", "--app", "com.apple.Notes", "--json")
        XCTAssertEqual((try JSONSerialization.jsonObject(with: Data(byApp.output.utf8)) as? [Any])?.count, 1, byApp.output)
        let search = await run(e, "shortcuts", "list", "--search", "notes", "--json")
        XCTAssertEqual((try JSONSerialization.jsonObject(with: Data(search.output.utf8)) as? [Any])?.count, 1, search.output)
        // the quick list: the filter menu's apps include the owner; filtering by it lists the row; Global doesn't
        XCTAssertEqual(KeptGroups.apps(c.registry.kept).map(\.app.bundleID), ["com.apple.Notes"])
        XCTAssertEqual(KeptGroups.make(kept: c.registry.kept, filter: .app("com.apple.Notes")).flatMap(\.items).map(\.id), [k.id])
        XCTAssertEqual(KeptGroups.make(kept: c.registry.kept, filter: .global).flatMap(\.items).map(\.note), ["Copy code"])
        XCTAssertEqual(KeptGroups.make(kept: c.registry.kept, query: ShortcutQuery("notes")).flatMap(\.items).map(\.id), [k.id])
        // --owner none clears it; an owner on an app's own shortcut is refused
        let cleared = await run(e, "shortcuts", "edit", "opt+m", "--owner", "none")
        XCTAssertEqual(cleared.code, 0, cleared.output)
        XCTAssertNil(c.registry.kept.first { $0.id == k.id }?.owner)
        let refused = await run(e, "shortcuts", "edit", "opt+m", "--app", "com.apple.Notes", "--owner", "com.apple.Safari")
        XCTAssertEqual(refused.code, 2, refused.output)
        // Undo puts the owner back
        let set = await run(e, "shortcuts", "edit", "opt+m", "--owner", "com.apple.Safari")
        XCTAssertEqual(set.code, 0, set.output)
        c.undoManager.undo()
        XCTAssertNil(c.registry.kept.first { $0.id == k.id }?.owner)
    }

    // MARK: review, ignored

    func test_review() async throws {
        let now = Date()
        let p1 = PendingShortcut(combo: KeyCombo(text: "hyper+u")!, app: safari, firstSeen: now, lastSeen: now)
        let p2 = PendingShortcut(combo: KeyCombo(text: "ctrl+cmd+n")!, app: notes, firstSeen: now, lastSeen: now)
        let p3 = PendingShortcut(combo: KeyCombo(text: "ctrl+cmd+j")!, app: notes, firstSeen: now, lastSeen: now)
        let e = executor(pending: [p1, p2, p3])
        let remembered = await run(e, "review", "remember", "hyper+u", "--name", "Open Ghostex", "--global")
        XCTAssertEqual(remembered.code, 0, remembered.output)
        XCTAssertEqual(e.controller.registry.kept.first?.note, "Open Ghostex")
        XCTAssertEqual(e.controller.registry.kept.first?.scope, .global)
        let dismissed = await run(e, "review", "dismiss", p2.id)
        XCTAssertEqual(dismissed.code, 0, dismissed.output)
        let ignored = await run(e, "review", "ignore-forever", "ctrl+cmd+j")
        XCTAssertEqual(ignored.code, 0, ignored.output)
        XCTAssertTrue(e.controller.registry.pending.isEmpty)
        XCTAssertEqual(e.controller.registry.ignored.count, 1)
        let back = await run(e, "ignored", "remove", e.controller.registry.ignored[0].id)
        XCTAssertEqual(back.code, 0, back.output)
        XCTAssertTrue(e.controller.registry.ignored.isEmpty)
    }

    // MARK: library, presets

    func test_libraryAndPresets() async throws {
        let e = executor()
        let c = e.controller
        let general = c.builtinRows.filter { $0.category == BuiltinCatalog.general }
        XCTAssertFalse(general.contains(where: c.activePreset.isShown))
        let shown = await run(e, "library", "show", "--category", "general")
        XCTAssertEqual(shown.code, 0, shown.output)
        XCTAssertTrue(general.allSatisfy(c.activePreset.isShown))
        let copy = try XCTUnwrap(general.first { $0.title == "Copy" })
        _ = await run(e, "library", "hide", "--row", copy.id)
        XCTAssertFalse(c.activePreset.isShown(copy))
        let cats = await run(e, "library", "list", "--json")
        XCTAssertTrue(cats.output.contains("\"id\" : \"general\""), cats.output)
        let nope = await run(e, "library", "show", "--category", "nope")
        XCTAssertEqual(nope.code, 4)

        let created = await run(e, "presets", "create", "Work", "--from", "Default")
        XCTAssertEqual(created.code, 0, created.output)
        let switched = await run(e, "presets", "switch", "work")
        XCTAssertEqual(switched.code, 0, switched.output)
        XCTAssertEqual(c.activePreset.name, "Work")
        let renamed = await run(e, "presets", "rename", "Work", "Work Mac")
        XCTAssertEqual(renamed.code, 0, renamed.output)
        XCTAssertEqual(c.activePreset.name, "Work Mac")
        let builtIn = await run(e, "presets", "rename", "Default", "Mine")
        XCTAssertEqual(builtIn.code, 1, "built-in names stay")
        let listed = await run(e, "presets", "list")
        XCTAssertTrue(listed.output.contains("* Work Mac"), listed.output)
        let deleted = await run(e, "presets", "delete", "Work Mac")
        XCTAssertEqual(deleted.code, 0, deleted.output)
        XCTAssertFalse(c.presetState.all.contains { $0.name == "Work Mac" })
    }

    // MARK: settings

    func test_everySettingAnswers_andSets() async throws {
        let e = executor()
        let list = try object(await run(e, "settings", "list", "--json"))
        XCTAssertEqual(Set(list.keys), Set(AgentSettings.all.map(\.key)))
        let sets: [(String, String)] = [
            ("sort", "manual-by-app"), ("usage-counts", "off"), ("show-stale", "off"), ("watching", "off"), ("read-menus", "on"), ("read-sandboxed-apps", "on"),
            ("launch-at-login", "on"), ("updates.automatic", "on"), ("guide.tour-due", "on"), ("preset.search-hidden", "off"),
            ("preset.pc-keys", "on"), ("preset.apps", "com.apple.Notes,com.apple.Safari"), ("source.raycast", "off"),
            ("quick-list-hotkey", "ctrl+opt+cmd+k"), ("window-hotkey", "none")
        ]
        for (key, value) in sets {
            let r = await run(e, "settings", "set", key, value)
            XCTAssertEqual(r.code, 0, "\(key): \(r.output)")
            let got = await run(e, "settings", "get", key)
            XCTAssertEqual(got.output, value, key)
        }
        XCTAssertEqual(e.controller.preferences.quickListSort, .manualByApp)
        XCTAssertTrue(e.controller.preferences.disabledSources.contains(.raycast))
        XCTAssertTrue(login && updates && tour)
        for (args, code) in [(["settings", "set", "sort", "sideways"], Int32(2)), (["settings", "set", "quick-list-hotkey", "opt+k"], 2),
                             (["settings", "get", "colour"], 4), (["settings", "set", "watching", "maybe"], 2)] {
            let r = await e.run(args)
            XCTAssertEqual(r.code, code, "\(args): \(r.output)")
        }
    }

    func test_offerResetClashesOrder() async throws {
        let mine = KeptShortcut(combo: KeyCombo(text: "opt+m")!, scope: .global, note: "Wispr Flow: Start Notetaker")
        let other = KeptShortcut(combo: KeyCombo(text: "hyper+c")!, scope: .global, note: "Copy code")
        let notesRow = KeptShortcut(combo: KeyCombo(text: "ctrl+cmd+j")!, scope: .app(notes), note: "Jump")
        let e = executor(kept: [mine, other, notesRow])
        let c = e.controller

        // Offer When Pressed / Reset Built-in
        let offer = await run(e, "library", "offer", "cmd+shift+t", "on")
        XCTAssertEqual(offer.code, 0, offer.output)
        XCTAssertTrue(c.knownState.offered.contains(KeyCombo(text: "cmd+shift+t")!))
        let rows = await run(e, "library", "list", "--category", "general", "--json")
        XCTAssertTrue(rows.output.contains("\"offered\" : true"), rows.output)
        let notBuiltIn = await run(e, "library", "offer", "hyper+q", "on")
        XCTAssertEqual(notBuiltIn.code, 4, notBuiltIn.output)
        let reset = await run(e, "library", "reset-offered")
        XCTAssertEqual(reset.code, 0, reset.output)
        XCTAssertTrue(c.knownState.offered.isEmpty)

        // clashes: two kept globals on one key make one; ignore, list --ignored, unignore
        c.registry.kept.append(KeptShortcut(combo: other.combo, scope: .global, note: "Copy code again"))
        let id = try XCTUnwrap(c.scanClashes.first?.id)
        let ignored = await run(e, "clashes", "ignore", id)
        XCTAssertEqual(ignored.code, 0, ignored.output)
        XCTAssertFalse(c.scanClashes.contains { $0.id == id })
        let listed = await run(e, "clashes", "list", "--ignored")
        XCTAssertEqual(listed.output, id)
        let back = await run(e, "clashes", "unignore", id)
        XCTAssertEqual(back.code, 0, back.output)
        XCTAssertTrue(c.scanClashes.contains { $0.id == id })
        let missing = await run(e, "clashes", "unignore", id)
        XCTAssertEqual(missing.code, 4)

        // order: move a row by keys and by id, move a group, reset
        let move = await run(e, "order", "move", "opt+m", "--before", String(other.id.uuidString.prefix(8)))
        XCTAssertEqual(move.code, 0, move.output)
        let order = try object(await run(e, "order", "list", "--json"))
        let ids = try XCTUnwrap(order["rows"] as? [[String: Any]]).compactMap { $0["id"] as? String }
        XCTAssertLessThan(try XCTUnwrap(ids.firstIndex(of: mine.id.uuidString)), try XCTUnwrap(ids.firstIndex(of: other.id.uuidString)))
        let after = await run(e, "order", "move", mine.id.uuidString, "--after", "ctrl+cmd+j")
        XCTAssertEqual(after.code, 0, after.output)
        XCTAssertEqual(Array(c.quickListOrder.rows.suffix(2)), [notesRow.id.uuidString, mine.id.uuidString])
        let app = await run(e, "order", "move-app", "Notes", "--before", "global")
        XCTAssertEqual(app.code, 0, app.output)
        XCTAssertEqual(c.quickListOrder.apps.prefix(2), ["app:com.apple.Notes", "global"])
        let unknown = await run(e, "order", "move", "hyper+q", "--before", "opt+m")
        XCTAssertEqual(unknown.code, 4)
        let both = await run(e, "order", "move", "opt+m", "--before", "x", "--after", "y")
        XCTAssertEqual(both.code, 2)
        _ = await run(e, "order", "reset")
        XCTAssertEqual(c.quickListOrder, QuickListOrder())
    }

    func test_helpUsageScanClashes() async throws {
        let e = executor()
        let help = await run(e, "help")
        XCTAssertEqual(help.code, 0)
        XCTAssertTrue(help.output.contains("keycut shortcuts add"))
        let usage = await run(e, "shortcuts", "add", "--json")
        XCTAssertEqual(usage.code, 2)
        XCTAssertNotNil(try object(usage)["error"])
        let clashes = await run(e, "clashes", "list")
        XCTAssertEqual(clashes.code, 0, clashes.output)
        let scan = await run(e, "scan", "run", "--json")
        XCTAssertEqual(scan.code, 0, scan.output)
        XCTAssertNotNil(try object(scan)["found"])
    }

    /// The app's socket handler end to end: a client thread sends, the command runs on the main actor, the answer returns.
    func test_socketToTheApp() async throws {
        let e = executor()
        let path = NSTemporaryDirectory() + "kc-\(UUID().uuidString.prefix(8)).sock"
        let server = try AgentSocket.Server(path: path, handler: AgentExecutor.handler(e))
        defer { server.stop() }
        let args = ["shortcuts", "add", "--keys", "opt+m", "--name", "Wispr Flow: Start Notetaker", "--global", "--show-name", "on"]
        let response = try await Task.detached { try AgentSocket.send(AgentRequest(args: args), to: path) }.value
        XCTAssertEqual(response.code, 0, response.output)
        XCTAssertEqual(e.controller.registry.kept.first?.note, "Wispr Flow: Start Notetaker")
    }

    // MARK: lint: every Settings control has a CLI key, and the docs name every command and setting

    func test_settingsControlsHaveCLIKeys() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/KeyCutApp/SettingsView.swift"), encoding: .utf8)
        // Buttons too: a button that only opens something says `// cli: none (why)`
        let controls = ["Toggle(", "Picker(", "ShortcutRecorder(", "TextField(", "LaunchAtLoginToggle(", "MenuReadingRow(", "Stepper(", "Slider(",
                        "Button("]
        var problems: [String] = []
        for (i, line) in source.components(separatedBy: "\n").enumerated() where controls.contains(where: line.contains) {
            guard let marker = line.range(of: "// cli: ").map({
                String(line[$0.upperBound...].prefix { $0 != ";" }).trimmingCharacters(in: .whitespaces)
            }) else {
                problems.append("SettingsView.swift:\(i + 1) has no // cli: marker")
                continue
            }
            if marker.hasPrefix("none (") {
                if !line.contains("Button(") { problems.append("SettingsView.swift:\(i + 1): a setting can't be none") }
            } else if marker.hasPrefix("settings ") {
                let key = String(marker.dropFirst(9))
                let known = key.hasSuffix("<name>") ? AgentSettings.all.contains { $0.key.hasPrefix(key.replacingOccurrences(of: "<name>", with: "")) }
                    : AgentSettings.setting(key) != nil
                if !known { problems.append("SettingsView.swift:\(i + 1): no setting \(key)") }
            } else if AgentCLI.command(marker) == nil {
                problems.append("SettingsView.swift:\(i + 1): no command \(marker)")
            }
        }
        XCTAssertEqual(problems, [])
        // every source the Sources tab can show has its key
        for s in SourcesSettingsView.order { XCTAssertNotNil(AgentSettings.setting("source.\(s.rawValue)"), s.rawValue) }

        let docs = try String(contentsOf: root.appendingPathComponent("docs/agents.md"), encoding: .utf8)
        for c in AgentCLI.commands { XCTAssertTrue(docs.contains("keycut \(c.name)"), "docs/agents.md lacks \(c.name)") }
        for s in AgentSettings.all where !s.key.hasPrefix("source.") { XCTAssertTrue(docs.contains(s.key), "docs/agents.md lacks \(s.key)") }
    }
}
