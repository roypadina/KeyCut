import AppKit
import KeyCutCore
import ServiceManagement

/// Runs `keycut` commands inside the app, through AppController: the windows update, Undo works, saves stay here.
@MainActor
final class AgentExecutor {
    /// What lives outside AppController (macOS login items, Sparkle, the guide's defaults); tests swap it.
    struct System {
        var launchAtLogin: @MainActor () -> Bool
        var setLaunchAtLogin: @MainActor (Bool) throws -> Void
        var automaticUpdates: @MainActor () -> Bool
        var setAutomaticUpdates: @MainActor (Bool) -> Void
        var tourDue: @MainActor () -> Bool
        var setTourDue: @MainActor (Bool) -> Void

        static var live: System {
            System(launchAtLogin: { SMAppService.mainApp.status == .enabled },
                   setLaunchAtLogin: { try $0 ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() },
                   automaticUpdates: { Updates.controller.updater.automaticallyChecksForUpdates },
                   setAutomaticUpdates: { Updates.controller.updater.automaticallyChecksForUpdates = $0 },
                   tourDue: { GuideLauncher.store.tourDue },
                   setTourDue: { GuideLauncher.store.tourDue = $0 })
        }
    }

    struct Problem: Error {
        let exit: AgentExit
        let message: String
        init(_ exit: AgentExit, _ message: String) {
            self.exit = exit
            self.message = message
        }
    }

    let controller: AppController
    var system: System
    var scanTimeout: Duration = .seconds(120)

    init(controller: AppController, system: System = .live) {
        self.controller = controller
        self.system = system
    }

    /// The socket thread's handler: runs each command on the main actor and waits for its answer.
    nonisolated static func handler(_ executor: AgentExecutor) -> @Sendable (AgentRequest) -> AgentResponse {
        { request in
            let answer = Answer()
            let done = DispatchSemaphore(value: 0)
            Task { @MainActor in
                answer.response = await executor.run(request.args)
                done.signal()
            }
            done.wait()
            return answer.response
        }
    }

    private final class Answer: @unchecked Sendable {
        var response = AgentResponse(.failed, "keycut: no answer")
    }

    func run(_ args: [String]) async -> AgentResponse {
        let json = args.contains("--json")
        do {
            let inv = try AgentCLI.parse(args)
            if let help = inv.help { return AgentResponse(.ok, help) }
            let (text, value) = try await execute(inv)
            return AgentResponse(.ok, inv.json ? Self.json(value) : text)
        } catch let e as AgentCLI.UsageError {
            return Self.failure(.usage, e.description, json: json)
        } catch let e as Problem {
            return Self.failure(e.exit, e.message, json: json)
        } catch {
            return Self.failure(.failed, "\(error)", json: json)
        }
    }

    static func failure(_ exit: AgentExit, _ message: String, json: Bool) -> AgentResponse {
        AgentResponse(exit, json ? Self.json(["error": message, "code": Int(exit.rawValue)]) : "keycut: \(message)")
    }

    static func json(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: commands

    private func execute(_ inv: AgentCLI.Invocation) async throws -> (String, Any) {
        let kept = { self.controller.registry.kept }
        switch inv.command {
        case "shortcuts list":
            var rows = kept()
            if inv.has("global") { rows = rows.filter { $0.scope == .global } }
            if let app = inv.option("app") {
                let id = try resolveApp(app).bundleID
                rows = rows.filter { $0.scope.bundleID == id || $0.owner?.bundleID == id }
            }
            if let text = inv.option("search") { let q = ShortcutQuery(text); rows = rows.filter { q.matches($0) } }
            rows.sort { ($0.listScope.title, $0.note) < ($1.listScope.title, $1.note) }
            return (rows.isEmpty ? "No shortcuts." : rows.map(line).joined(separator: "\n"), rows.map(dict))

        case "shortcuts add":
            let combo = try keys(inv)!
            let scope = try scopeArg(inv)!
            if let twin = kept().first(where: { $0.combo == combo && $0.scope == scope }) {
                throw Problem(.failed, "\(combo.display) is already in your list for \(scope.title): \(twin.note) (\(short(twin)))")
            }
            let chosen = try owner(inv)
            controller.addKept(combo, note: inv.option("name")!, scope: scope, showName: showName(inv) ?? false,
                               owner: chosen ?? nil, asked: chosen != nil)
            let k = kept().last { $0.combo == combo && $0.scope == scope }!
            return ("Added " + line(k), dict(k))

        case "shortcuts rename", "shortcuts edit":
            let k = try shortcut(inv.positionals[0], in: inv.option("in"))
            let combo = try keys(inv) ?? k.combo
            let scope = try scopeArg(inv) ?? k.scope
            let newOwner = try owner(inv)
            if case .some(.some) = newOwner, scope != .global {
                throw AgentCLI.UsageError(description: "--owner is for Global shortcuts; this one works in \(scope.title)")
            }
            controller.updateKept(k.id, combo: combo, note: inv.option("name") ?? k.note, scope: scope, showName: showName(inv),
                                  owner: newOwner)
            let now = kept().first { $0.id == k.id }!
            return ((inv.command == "shortcuts edit" ? "Changed " : "Renamed ") + line(now), dict(now))

        case "shortcuts remove":
            let k = try shortcut(inv.positionals[0], in: inv.option("in"))
            controller.deleteKept(k.id)
            return ("Removed " + line(k), dict(k))

        case "shortcuts ignore-clash":
            let k = try shortcut(inv.positionals[0], in: inv.option("in"))
            let ids = controller.ignorableClashes(k).map { AppController.clashID(k, $0) }
            guard !ids.isEmpty else { throw Problem(.notFound, "nothing else uses \(k.combo.display)") }
            controller.setClashIgnored(k, true)
            return ("Ignored. List it again with: " + ids.map { "keycut clashes unignore \($0)" }.joined(separator: "; "),
                    ["ids": ids, "ignored": true])

        case "review not-owner":
            let p = try waiting(inv.positionals[0], in: inv.option("in"))
            guard p.isOwned else { throw Problem(.failed, "\(p.combo.display) has no owner to remove") }
            controller.disown(p.id)
            guard let now = controller.registry.pending.first(where: { $0.combo == p.combo && $0.disowned == true })
            else { throw Problem(.failed, "not changed") }
            return ("No app: " + line(now), dict(now))

        case "review list":
            let rows = controller.registry.pending.sorted { $0.lastSeen > $1.lastSeen }
            return (rows.isEmpty ? "Nothing waits in Review." : rows.map(line).joined(separator: "\n"), rows.map(dict))

        case "review remember":
            let p = try waiting(inv.positionals[0], in: inv.option("in"))
            let scope = try scopeArg(inv) ?? controller.defaultScope(for: p)
            let chosen = try owner(inv)
            if case .some(.some) = chosen, scope != .global {
                throw AgentCLI.UsageError(description: "--owner is for Global shortcuts; this one works in \(scope.title)")
            }
            controller.remember(p.id, note: inv.option("name")!, scope: scope, showName: showName(inv) ?? false,
                                owner: chosen ?? nil, asked: chosen != nil)
            guard let k = kept().last(where: { $0.combo == p.combo && $0.scope == scope }) else { throw Problem(.failed, "not kept") }
            return ("Kept " + line(k), dict(k))

        case "review dismiss", "review ignore-forever":
            let p = try waiting(inv.positionals[0], in: inv.option("in"))
            if inv.command == "review dismiss" { controller.ignoreOnce(p.id) } else { controller.ignoreForever(p.id) }
            return ((inv.command == "review dismiss" ? "Dismissed " : "Ignored for good: ") + line(p), dict(p))

        case "library list":
            if let id = inv.option("category") {
                guard controller.categories.contains(where: { $0.id == id }) else { throw Problem(.notFound, "no category \(id) (keycut library list)") }
                return libraryRows(controller.builtinRows.filter { $0.category == id })
            }
            if let app = inv.option("app") {
                let id = try resolveApp(app).bundleID
                return libraryRows(controller.builtinRows.filter { $0.scope == .app(id) })
            }
            let preset = controller.activePreset
            let cats = controller.categories.map { c -> [String: Any] in
                let rows = controller.builtinRows.filter { $0.category == c.id }
                return ["id": c.id, "name": c.name, "shown": rows.filter(preset.isShown).count, "total": rows.count]
            }
            let text = cats.map { "\(($0["id"] as! String).padding(toLength: 28, withPad: " ", startingAt: 0)) \($0["name"]!)  \($0["shown"]!)/\($0["total"]!) shown" }
            return (text.joined(separator: "\n"), cats)

        case "library show", "library hide":
            let on = inv.command == "library show"
            if let id = inv.option("row") {
                guard let row = controller.builtinRows.first(where: { $0.id == id }) else { throw Problem(.notFound, "no built-in row \(id) (keycut library list --category <id>)") }
                controller.setShown(row, on)
                return ("\(on ? "Shown" : "Hidden"): \(row.title) \(row.combo.display)", ["row": id, "shown": on])
            }
            if let id = inv.option("category") {
                guard let c = controller.categories.first(where: { $0.id == id }) else { throw Problem(.notFound, "no category \(id) (keycut library list)") }
                controller.setShown(category: id, on)
                return ("\(on ? "Shown" : "Hidden"): \(c.name)", ["category": id, "shown": on])
            }
            let app = try resolveApp(inv.option("app")!)
            if on {
                let rows = controller.builtinRows.filter { $0.scope == .app(app.bundleID) && !controller.activePreset.isShown($0) }
                controller.undoGroup("Show \(app.name)", count: rows.count) { rows.forEach { controller.setShown($0, true) } }
            } else {
                controller.hideApp(app)
            }
            return ("\(on ? "Shown" : "Hidden"): \(app.name)'s built-in and menu shortcuts", ["app": app.bundleID, "shown": on])

        case "library offer":
            let ref = inv.positionals[0], on = AgentCLI.onOff(inv.positionals[1])!
            let combo = try controller.builtinRows.first(where: { $0.id == ref })?.combo ?? AgentCLI.keysOrUsage(ref)
            guard controller.builtinRows.contains(where: { $0.combo == combo }) else {
                throw Problem(.notFound, "no built-in shortcut on \(combo.display) (keycut library list --category <id>)")
            }
            guard combo.isShortcutCandidate else { throw Problem(.failed, "\(combo.display) has no ⌘ or ⌃: KeyCut never offers it") }
            controller.setOffered(combo, on)
            return ((on ? "Offered when pressed: " : "No longer offered: ") + combo.display, ["keys": KeySyntax.text(combo), "offered": on])

        case "library reset-offered":
            let n = controller.knownState.offered.count
            controller.resetOffered()
            return ("Stopped offering \(n) built-in shortcut\(n == 1 ? "" : "s").", ["reset": n])

        case "presets list":
            let s = controller.presetState
            let rows = s.all.map { p -> [String: Any] in
                ["id": p.id, "name": p.name, "active": p.id == controller.activePreset.id, "builtIn": p.isBuiltIn, "edited": s.isEdited(p.id)]
            }
            let text = s.all.map { p in
                "\(p.id == controller.activePreset.id ? "*" : " ") \(p.name)\(s.isEdited(p.id) ? " (edited)" : "")  [\(p.id)]"
            }
            return (text.joined(separator: "\n"), rows)

        case "presets switch":
            let p = try preset(inv.positionals[0])
            controller.selectPreset(p.id)
            return ("Using preset \(p.name)", ["id": p.id, "name": p.name])

        case "presets create":
            let name = inv.positionals[0]
            guard !controller.presetState.all.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                throw Problem(.failed, "a preset named \(name) already exists")
            }
            let from = try inv.option("from").map(preset) ?? controller.activePreset
            controller.duplicatePreset(from.id, name: name)
            let p = try preset(name)
            return ("Created preset \(p.name) from \(from.name)", ["id": p.id, "name": p.name])

        case "presets rename", "presets delete", "presets reset":
            let p = try preset(inv.positionals[0])
            switch inv.command {
            case "presets rename":
                guard !p.isBuiltIn else { throw Problem(.failed, "\(p.name) is built in and keeps its name") }
                controller.renamePreset(p.id, inv.positionals[1])
                return ("Renamed \(p.name) to \(inv.positionals[1])", ["id": p.id, "name": inv.positionals[1]])
            case "presets delete":
                guard !p.isBuiltIn else { throw Problem(.failed, "\(p.name) is built in; reset it instead") }
                controller.deletePreset(p.id)
                return ("Deleted preset \(p.name)", ["id": p.id])
            default:
                guard p.isBuiltIn else { throw Problem(.failed, "only a built-in preset can be reset") }
                controller.resetPreset(p.id)
                return ("Reset preset \(p.name)", ["id": p.id])
            }

        case "ignored list":
            let rows = controller.registry.ignored
            let text = rows.map { "\($0.id)  \($0.combo.display)  \($0.app?.name ?? "everywhere")" }
            return (rows.isEmpty ? "Nothing is ignored." : text.joined(separator: "\n"), rows.map(dict))

        case "ignored remove":
            guard let entry = controller.registry.ignored.first(where: { $0.id == inv.positionals[0] }) else {
                throw Problem(.notFound, "no ignored entry \(inv.positionals[0]) (keycut ignored list)")
            }
            controller.removeIgnored(entry)
            return ("No longer ignored: \(entry.combo.display)", dict(entry))

        case "clashes list":
            if inv.has("ignored") {
                let ids = controller.menuCache.dismissedClashes
                return (ids.isEmpty ? "No ignored clashes." : ids.joined(separator: "\n"), ids)
            }
            return clashes()

        case "clashes ignore":
            let id = inv.positionals[0]
            guard controller.scanClashes.contains(where: { $0.id == id }) else { throw Problem(.notFound, "no clash \(id) (keycut clashes list)") }
            controller.dismissClash(id)
            return ("Ignored clash \(id)", ["id": id, "ignored": true])

        case "clashes unignore":
            let id = inv.positionals[0]
            guard controller.menuCache.dismissedClashes.contains(id) else {
                throw Problem(.notFound, "\(id) is not ignored (keycut clashes list --ignored)")
            }
            controller.restoreClash(id)
            return ("Listing clash \(id) again", ["id": id, "ignored": false])

        case "order list":
            let (rows, sections) = orderLists()
            let rowText = rows.map { r in "  \(rowLabel(r))  \(rowCombo(r).display)  \(rowName(r))  [\(rowPlace(r))]" }
            let appText = sections.map { "  \($0.group.key)  \($0.group.title) (\($0.rows.count))" }
            return ("ROWS (Manual)\n" + rowText.joined(separator: "\n") + "\nAPP GROUPS (Manual by App)\n" + appText.joined(separator: "\n"),
                    ["rows": rows.map { r in ["id": r.id, "keys": KeySyntax.text(rowCombo(r)), "display": rowCombo(r).display,
                                              "name": rowName(r), "where": rowPlace(r)] },
                     "apps": sections.map { ["id": $0.group.key, "name": $0.group.title, "rows": $0.rows.count] }])

        case "order move":
            let rows = orderLists().rows, ids = rows.map(\.id)
            let id = try listedRow(inv.positionals[0], in: rows), after = inv.option("after") != nil
            let target = try listedRow(inv.option("after") ?? inv.option("before")!, in: rows)
            guard id != target else { throw AgentCLI.UsageError(description: "a row can't move next to itself") }
            controller.reorderRows(QuickListSorting.placing(id, next: target, after: after, in: ids))
            return ("Moved \(id) \(after ? "after" : "before") \(target)", ["id": id, after ? "after" : "before": target])

        case "order move-app":
            let keys = orderLists().sections.map(\.group.key)
            let id = try group(inv.positionals[0], in: keys), after = inv.option("after") != nil
            let target = try group(inv.option("after") ?? inv.option("before")!, in: keys)
            guard id != target else { throw AgentCLI.UsageError(description: "a group can't move next to itself") }
            controller.reorderSections(QuickListSorting.placing(id, next: target, after: after, in: keys))
            return ("Moved \(id) \(after ? "after" : "before") \(target)", ["id": id, after ? "after" : "before": target])

        case "order reset":
            controller.quickListOrder = QuickListOrder()
            return ("Manual order reset.", ["reset": true])

        case "scan run":
            controller.scanThisMac()
            let deadline = ContinuousClock.now + scanTimeout
            repeat { try? await Task.sleep(for: .milliseconds(300)) } while (controller.readingFiles || controller.menuProgress != nil)
                && ContinuousClock.now < deadline
            let found = controller.found.count, apps = controller.menuCache.apps.count
            let (_, list) = clashes()
            let n = (list as? [Any])?.count ?? 0
            return ("Scanned: \(found) shortcut\(found == 1 ? "" : "s") found on this Mac, menus of \(apps) app\(apps == 1 ? "" : "s"), \(n) clash\(n == 1 ? "" : "es")."
                        + (controller.readsMenus ? "" : " App menus are not read (keycut settings set read-menus on, then allow Accessibility in KeyCut)."),
                    ["found": found, "menuApps": apps, "clashes": n, "readsMenus": controller.readsMenus])

        case "settings list":
            var out: [String: Any] = [:]
            for s in AgentSettings.all { out[s.key] = try setting(s.key) }
            let text = AgentSettings.all.map { "\($0.key.padding(toLength: 22, withPad: " ", startingAt: 0)) \(out[$0.key] as? String ?? "")" }
            return (text.joined(separator: "\n"), out)

        case "settings get":
            let v = try setting(inv.positionals[0])
            return (v, [inv.positionals[0]: v])

        case "settings set":
            let (key, value) = (inv.positionals[0], inv.positionals[1])
            try set(key, value)
            let now = try setting(key)
            return ("\(key) = \(now)", [key: now])

        default:
            throw AgentCLI.UsageError(description: "unknown command \(inv.command)")
        }
    }

    // MARK: settings

    func setting(_ key: String) throws -> String {
        let p = controller.preferences, preset = controller.activePreset
        func onOff(_ b: Bool) -> String { b ? "on" : "off" }
        switch key {
        case "quick-list-hotkey": return p.quickListHotkey.map(KeySyntax.text) ?? "none"
        case "window-hotkey": return p.windowHotkey.map(KeySyntax.text) ?? "none"
        case "sort": return AgentSettings.sortValues.first { $0.value == p.quickListSort }!.key
        case "usage-counts": return onOff(p.showUsageCounts)
        case "show-stale": return onOff(p.showStale)
        case "watching": return onOff(p.watching)
        case "read-menus": return onOff(p.readMenus)
        case "read-sandboxed-apps": return onOff(p.readSandboxedApps)
        case "launch-at-login": return onOff(system.launchAtLogin())
        case "updates.automatic": return onOff(system.automaticUpdates())
        case "guide.tour-due": return onOff(system.tourDue())
        case "preset.search-hidden": return onOff(preset.searchHidden)
        case "preset.pc-keys": return onOff(preset.pcKeys)
        case "preset.apps": return preset.apps.map { $0.sorted().joined(separator: ",") } ?? "all"
        default:
            if key.hasPrefix("source."), let s = ShortcutSource(rawValue: String(key.dropFirst(7))), s != .keyCut {
                return onOff(!p.disabledSources.contains(s))
            }
            throw Problem(.notFound, "no setting \(key) (keycut settings list)")
        }
    }

    func set(_ key: String, _ value: String) throws {
        guard let setting = AgentSettings.setting(key) else { throw Problem(.notFound, "no setting \(key) (keycut settings list)") }
        func bool() throws -> Bool {
            guard let b = AgentCLI.onOff(value) else { throw AgentCLI.UsageError(description: "\(key) takes \(setting.values)") }
            return b
        }
        func hotkey() throws -> KeyCombo? {
            if value == "none" { return nil }
            let c = try AgentCLI.keysOrUsage(value)
            guard c.isShortcutCandidate, !c.isModifierOnly else {
                throw AgentCLI.UsageError(description: "\(key) needs ⌘ or ⌃ and a key, like hyper+k")
            }
            return c
        }
        switch key {
        case "quick-list-hotkey":
            controller.preferences.quickListHotkey = try hotkey()
            if controller.hotkeyRefused { throw Problem(.failed, "macOS refused \(value): another app owns it") }
        case "window-hotkey":
            controller.preferences.windowHotkey = try hotkey()
            if controller.windowHotkeyRefused { throw Problem(.failed, "macOS refused \(value): another app owns it") }
        case "sort":
            guard let mode = AgentSettings.sortValues[value] else { throw AgentCLI.UsageError(description: "sort takes \(setting.values)") }
            controller.preferences.quickListSort = mode
        case "usage-counts": controller.preferences.showUsageCounts = try bool()
        case "show-stale": controller.preferences.showStale = try bool()
        case "watching": controller.preferences.watching = try bool()
        case "read-menus": controller.preferences.readMenus = try bool()
        case "read-sandboxed-apps": controller.preferences.readSandboxedApps = try bool()
        case "launch-at-login":
            do { try system.setLaunchAtLogin(try bool()) } catch let e as AgentCLI.UsageError { throw e } catch {
                throw Problem(.failed, "macOS refused: \(error.localizedDescription) (KeyCut must be in /Applications)")
            }
        case "updates.automatic": system.setAutomaticUpdates(try bool())
        case "guide.tour-due": system.setTourDue(try bool())
        case "preset.search-hidden": let on = try bool(); controller.editPreset("Search") { $0.searchHidden = on }
        case "preset.pc-keys": let on = try bool(); controller.editPreset("PC Keys") { $0.pcKeys = on }
        case "preset.apps":
            let apps: Set<String>? = value == "all" ? nil
                : Set(try value.split(separator: ",").map { try resolveApp(String($0).trimmingCharacters(in: .whitespaces)).bundleID })
            controller.editPreset("Apps") { $0.apps = apps }
        default:  // source.<name>
            guard let s = ShortcutSource(rawValue: String(key.dropFirst(7))) else { throw Problem(.notFound, "no setting \(key)") }
            if try bool() { controller.preferences.disabledSources.remove(s) } else { controller.preferences.disabledSources.insert(s) }
        }
    }

    // MARK: lookups (exit 4 when nothing or more than one matches)

    private func keys(_ inv: AgentCLI.Invocation) throws -> KeyCombo? {
        try inv.option("keys").map(AgentCLI.keysOrUsage)
    }

    private func showName(_ inv: AgentCLI.Invocation) -> Bool? { inv.option("show-name").flatMap(AgentCLI.onOff) }

    /// --owner: nil when not given, .some(nil) for none, else the app.
    private func owner(_ inv: AgentCLI.Invocation) throws -> AppRef?? {
        guard let text = inv.option("owner") else { return nil }
        return text.lowercased() == "none" ? .some(nil) : .some(try resolveApp(text))
    }

    private func scopeArg(_ inv: AgentCLI.Invocation) throws -> Scope? {
        if inv.has("global") { return .global }
        return try inv.option("app").map { .app(try resolveApp($0)) }
    }

    /// A bundle id or an app name: apps with your shortcuts or waiting ones, running apps, built-in rows' apps, then
    /// /Applications.
    func resolveApp(_ text: String) throws -> AppRef {
        var known = controller.knownApps + controller.registry.kept.compactMap(\.owner)
        for r in controller.builtinRows { if case let .app(id) = r.scope { known.append(r.owner ?? AppRef(bundleID: id, name: AppDisplayNames.name(id))) } }
        if let app = known.first(where: { $0.bundleID.caseInsensitiveCompare(text) == .orderedSame }) { return app }
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: text) != nil {
            return AppRef(bundleID: text, name: AppDisplayNames.name(text))
        }
        let named = Dictionary(known.filter { $0.name.caseInsensitiveCompare(text) == .orderedSame }.map { ($0.bundleID, $0) },
                               uniquingKeysWith: { a, _ in a })
        if named.count > 1 { throw Problem(.notFound, "\(text) is ambiguous: \(named.keys.sorted().joined(separator: ", ")); use the bundle id") }
        if let app = named.values.first { return app }
        for dir in ["/Applications", "/System/Applications", "/Applications/Utilities", NSHomeDirectory() + "/Applications"] {
            if let id = Bundle(path: "\(dir)/\(text).app")?.bundleIdentifier { return AppRef(bundleID: id, name: AppDisplayNames.name(id)) }
        }
        throw Problem(.notFound, "no app \(text) (give its bundle id, like com.apple.Safari)")
    }

    /// `ref`: an id or its first characters, or keys; `place` narrows keys ("global" or an app).
    func shortcut(_ ref: String, in place: String?) throws -> KeptShortcut {
        let kept = controller.registry.kept
        if ref.count >= 4, ref.allSatisfy({ $0.isHexDigit || $0 == "-" }) {
            let hits = kept.filter { $0.id.uuidString.lowercased().hasPrefix(ref.lowercased()) }
            if hits.count == 1 { return hits[0] }
            if hits.count > 1 { throw Problem(.notFound, "\(ref) matches \(hits.count) shortcuts; give more of the id") }
        }
        let combo: KeyCombo
        do { combo = try KeySyntax.parse(ref) } catch { throw Problem(.notFound, "no shortcut \(ref) (keycut shortcuts list)") }
        var hits = kept.filter { $0.combo == combo }
        if let place { let s = try placeScope(place); hits = hits.filter { $0.scope == s || $0.listScope == s } }
        guard hits.count == 1 else {
            throw Problem(.notFound, hits.isEmpty ? "no shortcut on \(combo.display)\(place.map { " in \($0)" } ?? "")"
                          : "\(combo.display) is in your list \(hits.count) times: \(hits.map(short).joined(separator: ", ")); give the id or --in")
        }
        return hits[0]
    }

    func waiting(_ ref: String, in place: String?) throws -> PendingShortcut {
        let pending = controller.registry.pending
        if let p = pending.first(where: { $0.id == ref }) { return p }
        guard let combo = try? KeySyntax.parse(ref) else { throw Problem(.notFound, "nothing waits as \(ref) (keycut review list)") }
        var hits = pending.filter { $0.combo == combo }
        if let place { let id = try resolveApp(place).bundleID; hits = hits.filter { $0.app?.bundleID == id } }
        guard hits.count == 1 else {
            throw Problem(.notFound, hits.isEmpty ? "nothing waits on \(combo.display)"
                          : "\(combo.display) waits in \(hits.count) apps: \(hits.map(\.id).joined(separator: ", ")); give the id or --in")
        }
        return hits[0]
    }

    private func placeScope(_ place: String) throws -> Scope {
        place.lowercased() == "global" ? .global : .app(try resolveApp(place))
    }

    private func preset(_ ref: String) throws -> Preset {
        let all = controller.presetState.all
        if let p = all.first(where: { $0.id == ref }) { return p }
        let hits = all.filter { $0.name.caseInsensitiveCompare(ref) == .orderedSame }
        guard hits.count == 1 else { throw Problem(.notFound, hits.isEmpty ? "no preset \(ref) (keycut presets list)" : "\(ref) names \(hits.count) presets; use the id") }
        return hits[0]
    }

    /// The quick list as Manual and Manual by App list it (no current app, so the order doesn't depend on it).
    private func orderLists() -> (rows: [ListRow], sections: [(group: KeptGroup, rows: [ListRow])]) {
        let groups = KeptGroups.make(kept: controller.registry.kept, builtin: controller.builtinRows, preset: controller.activePreset)
        return (QuickListRows.flat(groups, .manual, order: controller.quickListOrder, usage: controller.rowUsage),
                QuickListRows.byApp(groups, order: controller.quickListOrder, usage: controller.rowUsage))
    }

    /// A row of the quick list: its id, your shortcut's id prefix, or keys when one listed row has them.
    private func listedRow(_ ref: String, in rows: [ListRow]) throws -> String {
        if let r = rows.first(where: { $0.id == ref }) { return r.id }
        if ref.count >= 4, ref.allSatisfy({ $0.isHexDigit || $0 == "-" }) {
            let hits = rows.filter { $0.id.lowercased().hasPrefix(ref.lowercased()) }
            if hits.count == 1 { return hits[0].id }
        }
        guard let combo = try? KeySyntax.parse(ref) else { throw Problem(.notFound, "no row \(ref) in the quick list (keycut order list)") }
        let hits = rows.filter { rowCombo($0) == combo }
        guard hits.count == 1 else {
            throw Problem(.notFound, hits.isEmpty ? "no row on \(combo.display) in the quick list"
                          : "\(combo.display) is on \(hits.count) rows: \(hits.map(rowLabel).joined(separator: ", ")); give the id")
        }
        return hits[0].id
    }

    /// An app group: global, a category id, or an app (name or bundle id).
    private func group(_ ref: String, in keys: [String]) throws -> String {
        let lower = ref.lowercased()
        if keys.contains(ref) { return ref }
        if lower == "global" { return "global" }
        if keys.contains("category:" + lower) { return "category:" + lower }
        let key = "app:" + (try resolveApp(ref).bundleID)
        guard keys.contains(key) else { throw Problem(.notFound, "\(ref) has no group in the quick list (keycut order list)") }
        return key
    }

    private func rowCombo(_ r: ListRow) -> KeyCombo { switch r { case let .kept(k): k.combo; case let .builtin(b): b.combo } }
    private func rowName(_ r: ListRow) -> String { switch r { case let .kept(k): k.note; case let .builtin(b): b.title } }
    private func rowLabel(_ r: ListRow) -> String { if case let .kept(k) = r { short(k) } else { r.id } }
    private func rowPlace(_ r: ListRow) -> String {
        switch r {
        case let .kept(k): k.listScope.title
        case let .builtin(b): if case let .app(id) = b.scope { b.owner?.name ?? AppDisplayNames.name(id) } else { b.categoryName }
        }
    }

    // MARK: output

    private func short(_ k: KeptShortcut) -> String { String(k.id.uuidString.prefix(8)) }

    private func line(_ k: KeptShortcut) -> String {
        let place = k.owner.map { "\($0.name) (global)" } ?? k.scope.title
        let extra = [place, k.showsName ? "shows name" : nil, "\(k.useCount) use\(k.useCount == 1 ? "" : "s")",
                     clashNote(k)].compactMap { $0 }
        return "\(short(k))  \(k.combo.display) (\(KeySyntax.text(k.combo)))  \(k.note.isEmpty ? "Untitled" : k.note)  [\(extra.joined(separator: ", "))]"
    }

    /// "NtfyBar also uses these keys" / "NtfyBar? (guess)"; nil when the row carries no mark.
    private func clashNote(_ k: KeptShortcut) -> String? {
        let found = controller.conflicts(for: k).filter { $0.source != nil }
        let names = Set(found.compactMap(\.owner)).sorted().joined(separator: ", ")
        switch ClashBadge(controller.conflicts(for: k), for: k) {
        case .owner: return "\(names)? (guess)"
        case .duplicate where !names.isEmpty: return "\(names) also uses these keys"
        default: return nil
        }
    }

    private func dict(_ k: KeptShortcut) -> [String: Any] {
        ["id": k.id.uuidString, "keys": KeySyntax.text(k.combo), "display": k.combo.display, "name": k.note,
         "where": k.scope.bundleID ?? "global", "app": k.listScope.title, "owner": k.owner?.bundleID ?? NSNull(),
         "showName": k.showsName, "uses": k.useCount, "clash": clashNote(k) ?? NSNull(),
         "lastUsed": k.lastUsed.map { ISO8601DateFormatter().string(from: $0) } ?? NSNull()]
    }

    private func line(_ p: PendingShortcut) -> String {
        "\(p.id)  \(p.combo.display) (\(KeySyntax.text(p.combo)))  \(p.attribution.text)\(p.count > 1 ? ", \(p.count) times" : "")"
            + (p.ownerNote.map { "  \($0)" } ?? "")
    }

    private func dict(_ p: PendingShortcut) -> [String: Any] {
        ["id": p.id, "keys": KeySyntax.text(p.combo), "display": p.combo.display, "app": p.app?.bundleID ?? NSNull(),
         "where": p.attribution.text, "count": p.count, "name": p.ownerNote ?? NSNull(),
         "lastSeen": ISO8601DateFormatter().string(from: p.lastSeen)]
    }

    private func dict(_ e: IgnoredCombo) -> [String: Any] {
        ["id": e.id, "keys": KeySyntax.text(e.combo), "display": e.combo.display, "app": e.app?.bundleID ?? NSNull()]
    }

    private func libraryRows(_ rows: [BuiltinShortcut]) -> (String, Any) {
        let preset = controller.activePreset
        let list = rows.map { r -> [String: Any] in
            ["id": r.id, "keys": KeySyntax.text(r.combo), "display": r.combo.display, "title": r.title, "category": r.category,
             "shown": preset.isShown(r), "offered": controller.knownState.offered.contains(r.combo)]
        }
        let text = rows.map {
            "\(preset.isShown($0) ? "shown " : "hidden")  \($0.id)  \($0.combo.display)  \($0.title)"
                + (controller.knownState.offered.contains($0.combo) ? "  (offered when pressed)" : "")
        }
        return (rows.isEmpty ? "No rows." : text.joined(separator: "\n"), list)
    }

    private func clashes() -> (String, Any) {
        let list = controller.scanClashes
        let kinds: [ScanClash.Kind: String] = [.bothGlobal: "two global owners", .blocksMenu: "blocks a menu command", .sameApp: "same app"]
        let rows = list.map { c -> [String: Any] in
            ["id": c.id, "kind": kinds[c.kind] ?? "", "keys": KeySyntax.text(c.combo), "display": c.combo.display, "warning": c.isWarning,
             "owners": c.owners.map { ["name": $0.name, "app": $0.bundleID ?? NSNull(), "title": $0.title] as [String: Any] }]
        }
        let text = list.map { c in
            "\(c.isWarning ? "⚠" : "ⓘ") \(c.combo.display)  \(kinds[c.kind] ?? ""): " + c.owners.map { "\($0.name) (\($0.title))" }.joined(separator: " vs ")
        }
        return (list.isEmpty ? "No clashes." : text.joined(separator: "\n"), rows)
    }
}
