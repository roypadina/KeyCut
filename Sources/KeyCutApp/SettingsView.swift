import KeyCutCore
import PadinaDesignSystem
import SwiftUI

/// The Settings window: its pages beside a sidebar.
struct SettingsRoot: View {
    let controller: AppController
    @AppStorage(SettingsWindow.lastPageKey) private var page = "General"  // reopen on the last page (SET-3)
    // What the recorders last said (a clash): it stays while another page is looked at.
    @State private var hint: String?
    @State private var windowHint: String?

    var body: some View {
        PDSettings([
            PDSettingsPage("General", symbol: "gearshape") { GeneralSettingsView(controller: controller, hint: $hint, windowHint: $windowHint) },
            PDSettingsPage("Ignored", symbol: "eye.slash") { IgnoredSettingsView(controller: controller) },
            PDSettingsPage("Sources", symbol: "square.stack.3d.up") { SourcesSettingsView(controller: controller) },
            PDSettingsPage("Presets", symbol: "rectangle.stack") { PresetsSettingsView(controller: controller) },
        ], selection: $page)
        .keycutLook()
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var controller: AppController
    @Binding var hint: String?
    @Binding var windowHint: String?

    var body: some View {
        PDPane {
            PDGroup("Quick List", caption: "Click and press the keys, from any app. Esc cancels, Delete removes it. Clicking the menu bar icon works too.") {
                PDLine("Open quick list", problem: Self.problem(hint, refused: controller.hotkeyRefused)) {
                    ShortcutRecorder(controller: controller, combo: $controller.preferences.quickListHotkey, hint: $hint, check: controller.hotkeyHint)  // cli: settings quick-list-hotkey
                }
            }

            PDGroup(caption: "Most Used and Recently Used list every app together. Manual: drag rows into your own order. Manual by App: one group per app; drag the groups and the rows in each.") {
                PDPicker("Sort quick list", selection: $controller.preferences.quickListSort) {  // cli: settings sort
                    ForEach(QuickListSort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .help("How the quick list orders your shortcuts")
                PDToggle("Show usage counts", isOn: $controller.preferences.showUsageCounts)  // cli: settings usage-counts
                    .help("Show how often you used each shortcut, beside its keys")
            }

            PDGroup(caption: "Optional. Opens the Shortcuts window from any app, ready to search. None is set by default.") {
                PDLine("Open Shortcuts window", problem: Self.problem(windowHint, refused: controller.windowHotkeyRefused)) {
                    ShortcutRecorder(controller: controller, combo: $controller.preferences.windowHotkey, hint: $windowHint,  // cli: settings window-hotkey
                                     name: "Shortcuts-window shortcut", check: controller.windowHotkeyHint)
                }
            }

            PDGroup(caption: "One row a day at the bottom of the quick list, from the shortcuts you kept but haven't pressed in a while. All of them are under Not Used Lately in the Shortcuts window.") {
                PDToggle("Show a shortcut I haven't used lately", isOn: $controller.preferences.showStale).help("Show a kept shortcut you haven't pressed in a while")  // cli: settings show-stale
            }

            PDGroup(caption: "KeyCut only looks at key presses with ⌘ or ⌃. ⌥ keys are only compared with the ones you kept. Everything else is dropped unread, and nothing leaves your Mac.") {
                PDToggle("Watch for new shortcuts", isOn: $controller.preferences.watching).help("Notice the ⌘ and ⌃ shortcuts you press")  // cli: settings watching
            }

            PDGroup("Permissions", caption: "Needed to notice the shortcuts you press. Password fields turn on Secure Input, which hides keys from every app; shortcuts pressed there are not seen.") {
                PDLine("Input Monitoring") {
                    if controller.inputMonitoringGranted {
                        PDPill("Allowed", symbol: "checkmark", role: .ready)
                    } else {
                        HStack(spacing: PDSpace.gap) {
                            PDPill("Not allowed", symbol: "exclamationmark.triangle.fill", role: .turn)
                            Button("Open System Settings…") { controller.openInputMonitoringSettings() }.pdButton(small: true, tip: "Open Input Monitoring in System Settings")  // cli: none (opens System Settings)
                        }
                    }
                }
            }

            PDGroup(caption: "Optional. KeyCut reads only each menu command's name and keys, from apps you have open. It never clicks, opens menus, types or changes anything in other apps, and skips document and window names.") {
                MenuReadingRow(controller: controller)  // cli: settings read-menus
            }

            PDGroup("Startup") {
                LaunchAtLoginToggle(row: true)  // cli: settings launch-at-login
            }

            PDGroup("About") {
                PDBlock {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Image(nsImage: NSApp.applicationIconImage)
                                .resizable()
                                .frame(width: 56, height: 56)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("KeyCut").font(PDType.title)
                                Text("Version " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"))
                                    .foregroundStyle(Theme.look.secondaryInk)
                                Button("Check for Updates…") { Updates.check() }.pdButton(small: true, tip: "Check for a newer version of KeyCut")  // cli: none (Sparkle checks now; updates.automatic is the setting)
                            }
                        }
                        HStack(spacing: PDSpace.gap) {
                            Button("About KeyCut…") { AboutWindow.show() }.pdButton(small: true, tip: "Show the version and links")  // cli: none (opens a window)
                            Button("Welcome…") { WelcomeWindow.show() }.pdButton(small: true, tip: "Open the Welcome window again")  // cli: none (opens a window)
                            Button("KeyCut Guide") { GuideWindow.showTour() }.pdButton(small: true, tip: "Show the six-page guide to KeyCut")  // cli: none (opens a window)
                            Button("Support on Ko-fi ☕") { NSWorkspace.shared.open(KeyCutLinks.koFi) }.pdButton(small: true, tip: "Open KeyCut's Ko-fi page in your browser")  // cli: none (opens a web page)
                        }
                    }
                }
            }
        }
        .onAppear { controller.applyWatching() }
        // Flip to Allowed on its own after the user allows it in System Settings (FLW-10).
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if !controller.inputMonitoringGranted || !controller.isWatching { controller.applyWatching() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.applyWatching()
        }
    }

    /// What is wrong with a hot key, on its line: the recorder's words (a clash is shown, not blocked), and macOS's refusal.
    private static func problem(_ hint: String?, refused: Bool) -> String {
        [hint, refused ? "macOS refused this shortcut: another app already owns it. Record a different one." : nil].compactMap { $0 }.joined(separator: "\n")
    }
}

struct IgnoredSettingsView: View {
    @ObservedObject var controller: AppController

    private var mine: [IgnoredCombo] {
        controller.registry.ignored.sorted { ($0.app?.name ?? "", $0.combo.display) < ($1.app?.name ?? "", $1.combo.display) }
    }

    var body: some View {
        PDPane {
            PDGroup("Ignored by You", caption: "Never offered again. Remove one to be offered it again; Edit > Undo puts it back.") {
                if mine.isEmpty {
                    PDNothing("Nothing ignored yet. Use Ignore Forever on a new shortcut.")
                }
                ForEach(mine, content: row)
            }
            BuiltinIgnoredFooter(controller: controller)
        }
    }

    private func row(_ entry: IgnoredCombo) -> some View {
        PDBlock {
            HStack {
                KeyCap(combo: entry.combo)
                Spacer()
                AppIconView(scope: entry.app.map(Scope.app) ?? .global, size: 16)
                Text(entry.app?.name ?? "Everywhere").foregroundStyle(Theme.look.secondaryInk)
                Button("Remove \(entry.combo.spoken) from Ignored", systemImage: "minus.circle") {  // cli: ignored remove
                    controller.removeIgnored(entry)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Remove from Ignored")
            }
        }
    }
}

struct SourcesSettingsView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        PDPane {
            PDGroup {  // App menus (spec 4.4): the same Accessibility row as General
                PDLine("App menus", caption: "Menu shortcuts of the apps you have open", strong: true) {}  // titled like the source rows below (SET-6)
                MenuReadingRow(controller: controller)  // cli: settings read-menus
                PDLine("Status") {
                    Text(controller.menuCache.apps.isEmpty ? "Not read yet"
                         : "\(controller.menuCache.apps.count) app\(controller.menuCache.apps.count == 1 ? "" : "s") read")
                        .foregroundStyle(Theme.look.secondaryInk)
                }
            }
            ForEach(Self.order.filter(shown)) { source in
                PDGroup {
                    PDToggle(source.title, caption: Self.detail(source), isOn: Binding(  // cli: settings source.<name>
                        get: { !controller.preferences.disabledSources.contains(source) },
                        set: { on in
                            if on { controller.preferences.disabledSources.remove(source) }
                            else { controller.preferences.disabledSources.insert(source) }
                        }))
                    .help("Read shortcuts from \(source.title)")
                    PDLine("Status") { Text(status(source)).foregroundStyle(Theme.look.secondaryInk) }
                    if source == .hotkeyApps {
                        PDToggle("Also read sandboxed apps' hotkeys", caption: "macOS asks once to let KeyCut read other apps' data (only their settings file)",  // cli: settings read-sandboxed-apps
                                 isOn: $controller.preferences.readSandboxedApps)
                        .disabled(controller.preferences.disabledSources.contains(.hotkeyApps))
                        .help("Also read sandboxed apps' settings files for hotkeys (macOS asks once)")
                    }
                    // macOS: only the shortcuts you changed; the rest are built in (the Hidden page lists them).
                    ForEach(Array((controller.sources[source]?.shortcuts ?? []).filter { !$0.factory }.enumerated()), id: \.offset) { _, s in
                        PDBlock {
                            HStack {
                                KeyCap(combo: s.combo)
                                Text(s.title).lineLimit(1)
                                Spacer()
                                Text(s.anyApp ? "All apps" : s.owner.map { o in s.scope == .global ? "\(o.name), global" : o.name } ?? s.scope.title)
                                    .foregroundStyle(Theme.look.secondaryInk).lineLimit(1)
                            }
                        }
                    }
                }
            }
            PDGroup(caption: "Read only, on this Mac. Used for duplicate warnings: two global shortcuts on the same keys clash; a global one may shadow an app's own. Also used to name new shortcuts and to list what you set up under On This Mac. App menus need Accessibility.") {
                PDBlock {
                    Button("Scan Again") { controller.scanThisMac() }.pdButton(small: true, tip: "Read the files and open apps' menus again")  // cli: scan run; files now, and open apps' menus when allowed
                }
            }
        }
        .onAppear { controller.reloadSources() }
    }

    static let order: [ShortcutSource] = [.system, .appShortcuts, .services, .siri, .hotkeyApps, .raycast, .rectangle, .ntfyBar,
                                          .maccyPlus, .karabiner, .skhd, .vsCode, .ghostty]

    /// Third-party tools that aren't installed are left out; KeyCut's own rows never list.
    private func shown(_ source: ShortcutSource) -> Bool {
        guard [.raycast, .rectangle, .ntfyBar, .maccyPlus, .karabiner, .skhd, .vsCode, .ghostty].contains(source) else { return true }
        return controller.sources[source] != .notFound
    }

    private func status(_ source: ShortcutSource) -> String {
        if source == .system, case let .found(list)? = controller.sources[source] {
            let changed = list.filter { !$0.factory }.count
            return "\(list.count) known, \(changed) changed by you"
        }
        return switch controller.sources[source] ?? .off {
        case .off: "Off"
        case .notFound: "Not installed"
        case .unreadable: "Could not read"
        case let .found(list): list.isEmpty ? "None found" : list.count == 1 ? "1 shortcut found" : "\(list.count) shortcuts found"
        }
    }

    private static func detail(_ source: ShortcutSource) -> String {
        switch source {
        case .system: "Keyboard shortcuts in System Settings"
        case .ntfyBar: "Topic shortcuts (copy latest, run command)"
        case .maccyPlus: "Clipboard history, actions and rule shortcuts"
        case .appShortcuts: "App Shortcuts you added in System Settings"
        case .services: "Services you gave a shortcut in System Settings"
        case .hotkeyApps: "Global hotkeys apps store in their preference files"
        case .siri: "Siri's keyboard shortcut"
        case .karabiner: "Rules with ⌘ or ⌃ in karabiner.json"
        case .skhd: "Hotkeys in skhdrc"
        case .vsCode: "Your keybindings.json"
        case .ghostty: "keybind lines in Ghostty's config"
        case .raycast: "Raycast's main hotkey"
        case .rectangle: "Rectangle's window shortcuts"
        case .keyCut: ""
        }
    }
}

/// Settings › Ignored: built-in keys are silent without being listed here.
struct BuiltinIgnoredFooter: View {
    @ObservedObject var controller: AppController

    var body: some View {
        PDGroup {
            if !controller.knownState.offered.isEmpty {
                let n = controller.knownState.offered.count
                PDLine("Stops offering the \(n) built-in shortcut\(n == 1 ? "" : "s") you turned on.") {
                    Button("Reset Built-in") { controller.resetOffered() }.pdButton(small: true, tip: "Stop offering the built-in shortcuts you turned on")  // cli: library reset-offered
                }
            }
            PDLine("Standard and macOS shortcuts are built in and never offered.") {
                Button("Open Library…") { ShortcutsWindow.shared.show(page: .hidden) }.pdButton(small: true, tip: "Open the Library: every built-in shortcut")  // cli: none (opens a window)
            }
        }
    }
}

/// Settings › Presets: what each preset shows, which apps it lists, and its two options. The eye toggles elsewhere
/// edit the active preset; this pane edits the one picked here.
struct PresetsSettingsView: View {
    @ObservedObject var controller: AppController
    @State private var renaming: RenameID?

    private var state: PresetState { controller.presetState }
    private var preset: Preset { controller.activePreset }

    var body: some View {
        PDPane {
            PDGroup(caption: "Switch presets from the menu bar icon's menu. Showing and hiding anywhere changes the preset in use.") {
                PDLine("Preset") {
                    HStack(spacing: PDSpace.gap) {
                        Picker("Preset", selection: Binding(get: { preset.id }, set: { controller.selectPreset($0) })) {  // cli: presets switch
                            ForEach(state.all) { p in
                                Text(p.name + (state.isEdited(p.id) ? " (Edited)" : "")).tag(p.id)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .help("Switch to another preset")
                        Button("New") {  // cli: presets create
                            controller.duplicatePreset(preset.id, name: Self.copyName(preset.name, in: state.all))
                        }
                        .pdButton(small: true, tip: "A copy of this preset to change")  // cli: presets create
                        if !preset.isBuiltIn {
                            Button("Rename…") { renaming = RenameID(id: preset.id, name: preset.name) }.pdButton(small: true, tip: "Rename this preset")  // cli: presets rename
                            Button("Delete") { controller.deletePreset(preset.id) }.pdButton(small: true, tip: "Delete this preset")  // cli: presets delete
                        }
                        if state.isEdited(preset.id) {
                            Button("Reset") { controller.resetPreset(preset.id) }  // cli: presets reset
                                .pdButton(small: true, tip: "Back to how \(preset.name) ships")  // cli: presets reset
                        }
                    }
                }
            }

            PDGroup("Show built-in shortcuts") {
                ForEach(categories) { c in
                    let rows = controller.builtinRows.filter { $0.category == c.id }
                    let shown = rows.filter(preset.isShown).count
                    PDBlock {
                        Toggle(isOn: Binding(get: { shown == rows.count && !rows.isEmpty },  // cli: library show
                                             set: { controller.setShown(category: c.id, $0) })) {
                            Text(c.name)
                            Text("\(shown) of \(rows.count) shown").font(PDType.small).foregroundStyle(Theme.look.secondaryInk)
                        }
                        .toggleStyle(MixedCheckbox(mixed: shown > 0 && shown < rows.count))
                        .help("Show \(c.name) in your list")
                    }
                }
                PDLine("Choose single shortcuts in the Library.") {
                    Button("Open Library") { ShortcutsWindow.shared.show(page: .hidden) }.pdButton(small: true, tip: "Open the Library: every built-in shortcut")  // cli: none (opens a window)
                }
            }

            PDGroup("Apps", caption: "The quick list and All Shortcuts hold only these apps. The app you're in, Global and Review always show; search finds everything.") {
                PDPicker("Apps", radio: true, selection: Binding(get: { preset.apps == nil }, set: { all in  // cli: settings preset.apps
                    controller.editPreset("Apps") { $0.apps = all ? nil : Set(appChoices.map(\.bundleID)) }
                })) {
                    Text("All apps").tag(true)
                    Text("Only these…").tag(false)
                }
                .help("Choose which apps' shortcuts this preset shows")
                if let apps = preset.apps {
                    ForEach(appChoices, id: \.bundleID) { app in
                        PDBlock {
                            HStack(spacing: 8) {
                                AppIconView(scope: .app(app), size: 16)
                                Text(app.name).accessibilityHidden(true)  // the switch says it
                                Spacer(minLength: 8)
                                Toggle(app.name, isOn: Binding(get: { apps.contains(app.bundleID) }, set: { on in  // cli: settings preset.apps
                                    controller.editPreset("Apps") { p in
                                        if on { p.apps?.insert(app.bundleID) } else { p.apps?.remove(app.bundleID) }
                                    }
                                }))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .help("Show \(app.name)'s shortcuts")
                            }
                        }
                    }
                }
            }

            PDGroup(caption: "With PC keys on, built-in rows show the Windows key for the same action, and searching \"ctrl c\" finds Copy.") {
                PDToggle("Search finds hidden shortcuts", isOn: Binding(get: { preset.searchHidden },  // cli: settings preset.search-hidden
                                                                        set: { on in controller.editPreset("Search") { $0.searchHidden = on } }))
                .help("Let search find hidden shortcuts too")
                PDToggle("Show PC keys (coming from Windows)", isOn: Binding(get: { preset.pcKeys },  // cli: settings preset.pc-keys
                                                                             set: { on in controller.editPreset("PC Keys") { $0.pcKeys = on } }))
                .help("Show each basic shortcut's PC key")
            }
        }
        .sheet(item: $renaming) { r in
            RenamePresetSheet(name: r.name, cancel: { renaming = nil }) { name in
                controller.renamePreset(r.id, name)
                renaming = nil
            }
        }
    }

    private struct RenameID: Identifiable { let id: String, name: String }

    /// Categories with rows on this Mac (app categories only when one of their apps is installed).
    private var categories: [BuiltinCategory] {
        controller.categories.filter { c in controller.builtinRows.contains { $0.category == c.id } }
    }

    /// Apps that have kept rows or a built-in category.
    private var appChoices: [AppRef] {
        var byID: [String: AppRef] = [:]
        for k in controller.registry.kept { if case let .app(a) = k.scope { byID[a.bundleID] = a } }
        for r in controller.builtinRows {
            if case let .app(id) = r.scope, byID[id] == nil { byID[id] = r.owner ?? AppRef(bundleID: id, name: AppDisplayNames.name(id)) }
        }
        return byID.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func copyName(_ base: String, in all: [Preset]) -> String {
        var name = "\(base) Copy", n = 2
        while all.contains(where: { $0.name == name }) { name = "\(base) Copy \(n)"; n += 1 }
        return name
    }
}

struct RenamePresetSheet: View {
    @State var name: String
    let cancel: () -> Void
    let rename: (String) -> Void
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        PDSheet("Rename Preset", icon: "pencil") {
            TextField("Name", text: $name).labelsHidden().accessibilityLabel("Name").pdField().focused($focused)  // cli: presets rename
        } buttons: {
            Button("Cancel", action: cancel).keyboardShortcut(.cancelAction).pdButton(tip: "Keep the old name (Esc)")  // cli: none (closes the sheet)
            Button("Rename") { rename(trimmed) }  // cli: presets rename
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty)
                .pdButton(.filled, tip: "Save the new name (Return)")  // cli: presets rename
        }
        .frame(width: 320)
        .onAppear { focused = true }
        .keycutLook()
    }
}

/// A checkbox that shows a dash when only some of a category's rows are shown.
private struct MixedCheckbox: ToggleStyle {
    let mixed: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Button { configuration.isOn.toggle() } label: {  // no help: each Toggle with this style sets its own
                Image(systemName: mixed ? "minus.square.fill" : configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(mixed || configuration.isOn ? Theme.look.accent : Theme.look.secondaryInk)
                    .imageScale(.large)
            }
            .buttonStyle(.plain)
            .accessibilityValue(mixed ? "some shown" : configuration.isOn ? "shown" : "hidden")
            VStack(alignment: .leading, spacing: 1) { configuration.label }
            Spacer()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Settings › General (FLW-9): Accessibility for reading app menus, its state, one deep link, and an on/off toggle that
/// keeps the grant. The state is re-read while the row is visible (FLW-10), never by prompting.
struct MenuReadingRow: View {
    @ObservedObject var controller: AppController
    @State private var allowed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PDLine("Accessibility") {
                if allowed {
                    PDPill("Allowed", symbol: "checkmark", role: .ready)
                } else {
                    HStack(spacing: PDSpace.gap) {
                        PDPill(controller.preferences.readMenus ? "Not allowed" : "Off", symbol: "minus", role: .quiet)
                        Button("Allow…") { controller.allowMenuReading() }.pdButton(small: true, tip: "Turn on reading app menus and allow Accessibility")  // cli: settings read-menus
                    }
                }
            }
            PDToggle("Read app menus to list their shortcuts", isOn: $controller.preferences.readMenus)  // cli: settings read-menus
                .disabled(!allowed && !controller.preferences.readMenus)
                .help("Read open apps' menus to list their shortcuts; off keeps the grant")
        }
        .onAppear { allowed = controller.menuReadingAllowed() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            let now = controller.menuReadingAllowed()
            if now != allowed {
                allowed = now
                if now && controller.preferences.readMenus { controller.scanMenus(force: false) }  // starts by itself
            }
        }
    }
}
