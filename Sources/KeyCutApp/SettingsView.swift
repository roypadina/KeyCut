import KeyCutCore
import SwiftUI

struct GeneralSettingsView: View {
    @ObservedObject var controller: AppController
    @State private var hint: String?
    @State private var windowHint: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Open quick list") {
                    ShortcutRecorder(controller: controller, combo: $controller.preferences.quickListHotkey, hint: $hint, check: controller.hotkeyHint)  // cli: settings quick-list-hotkey
                }
            } header: {
                Text("Quick List")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(hint ?? "Click and press the keys, from any app. Esc cancels, Delete removes it. Clicking the menu bar icon works too.")
                        .foregroundStyle(hint == nil ? Color.secondary : Color.primary)
                    if controller.hotkeyRefused {
                        Label {
                            Text("macOS refused this shortcut: another app already owns it. Record a different one.")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                }
            }

            Section {
                Picker("Sort quick list", selection: $controller.preferences.quickListSort) {  // cli: settings sort
                    ForEach(QuickListSort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .help("How the quick list orders your shortcuts")
                Toggle("Show usage counts", isOn: $controller.preferences.showUsageCounts)  // cli: settings usage-counts
                    .help("Show how often you used each shortcut, beside its keys")
            } footer: {
                Text("Most Used and Recently Used list every app together. Manual: drag rows into your own order. Manual by App: one group per app; drag the groups and the rows in each.")
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Open Shortcuts window") {
                    ShortcutRecorder(controller: controller, combo: $controller.preferences.windowHotkey, hint: $windowHint,  // cli: settings window-hotkey
                                     name: "Shortcuts-window shortcut", check: controller.windowHotkeyHint)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(windowHint ?? "Optional. Opens the Shortcuts window from any app, ready to search. None is set by default.")
                        .foregroundStyle(windowHint == nil ? Color.secondary : Color.primary)
                    if controller.windowHotkeyRefused {
                        Label {
                            Text("macOS refused this shortcut: another app already owns it. Record a different one.")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                        }
                    }
                }
            }

            Section {
                Toggle("Show a shortcut I haven't used lately", isOn: $controller.preferences.showStale).help("Show a kept shortcut you haven't pressed in a while")  // cli: settings show-stale
            } footer: {
                Text("One row a day at the bottom of the quick list, from the shortcuts you kept but haven't pressed in a while. All of them are under Not Used Lately in the Shortcuts window.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Watch for new shortcuts", isOn: $controller.preferences.watching).help("Notice the ⌘ and ⌃ shortcuts you press")  // cli: settings watching
            } footer: {
                Text("KeyCut only looks at key presses with ⌘ or ⌃. ⌥ keys are only compared with the ones you kept. Everything else is dropped unread, and nothing leaves your Mac.")
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Input Monitoring") {
                    if controller.inputMonitoringGranted {
                        Label {
                            Text("Allowed")
                        } icon: {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    } else {
                        HStack {
                            Label {
                                Text("Not allowed")
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            }
                            Button("Open System Settings…") { controller.openInputMonitoringSettings() }.help("Open Input Monitoring in System Settings")  // cli: none (opens System Settings)
                        }
                    }
                }
            } header: {
                Text("Permissions")
            } footer: {
                Text("Needed to notice the shortcuts you press. Password fields turn on Secure Input, which hides keys from every app; shortcuts pressed there are not seen.")
                    .foregroundStyle(.secondary)
            }

            Section {
                MenuReadingRow(controller: controller)  // cli: settings read-menus
            } footer: {
                Text("Optional. KeyCut reads only each menu command's name and keys, from apps you have open. It never clicks, opens menus, types or changes anything in other apps, and skips document and window names.")
                    .foregroundStyle(.secondary)
            }

            Section("Startup") {
                LaunchAtLoginToggle()  // cli: settings launch-at-login
            }

            Section("About") {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 56, height: 56)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text("KeyCut").font(.headline)
                        Text("Version " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"))
                            .foregroundStyle(.secondary)
                        Button("Check for Updates…") { Updates.check() }.help("Check for a newer version of KeyCut")  // cli: none (Sparkle checks now; updates.automatic is the setting)
                    }
                }
                HStack {
                    Button("About KeyCut…") { AboutWindow.show() }.help("Show the version and links")  // cli: none (opens a window)
                    Button("Welcome…") { WelcomeWindow.show() }.help("Open the Welcome window again")  // cli: none (opens a window)
                    Button("KeyCut Guide") { GuideWindow.showTour() }.help("Show the six-page guide to KeyCut")  // cli: none (opens a window)
                    Button("Support on Ko-fi ☕") { NSWorkspace.shared.open(KeyCutLinks.koFi) }  // cli: none (opens a web page)
                        .buttonStyle(.bordered)
                    .help("Open KeyCut's Ko-fi page in your browser")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { controller.applyWatching() }
        // Flip to Allowed on its own after the user allows it in System Settings (FLW-10).
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if !controller.inputMonitoringGranted || !controller.isWatching { controller.applyWatching() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.applyWatching()
        }
    }
}

struct IgnoredSettingsView: View {
    @ObservedObject var controller: AppController

    private var mine: [IgnoredCombo] {
        controller.registry.ignored.sorted { ($0.app?.name ?? "", $0.combo.display) < ($1.app?.name ?? "", $1.combo.display) }
    }

    var body: some View {
        Form {
            Section {
                if mine.isEmpty {
                    Text("Nothing ignored yet. Use Ignore Forever on a new shortcut.").foregroundStyle(.secondary)
                }
                ForEach(mine, content: row)
            } header: {
                Text("Ignored by You")
            } footer: {
                Text("Never offered again. Remove one to be offered it again; Edit > Undo puts it back.")
                    .foregroundStyle(.secondary)
            }
            BuiltinIgnoredFooter(controller: controller)
        }
        .formStyle(.grouped)
    }

    private func row(_ entry: IgnoredCombo) -> some View {
        HStack {
            KeyCap(combo: entry.combo)
            Spacer()
            AppIconView(scope: entry.app.map(Scope.app) ?? .global, size: 16)
            Text(entry.app?.name ?? "Everywhere").foregroundStyle(.secondary)
            Button("Remove \(entry.combo.spoken) from Ignored", systemImage: "minus.circle") {  // cli: ignored remove
                controller.removeIgnored(entry)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Remove from Ignored")
        }
    }
}

struct SourcesSettingsView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Form {
            Section {  // App menus (spec 4.4): the same Accessibility row as General
                VStack(alignment: .leading, spacing: 2) {  // titled like the source rows below (SET-6)
                    Text("App menus")
                    Text("Menu shortcuts of the apps you have open").font(.caption).foregroundStyle(.secondary)
                }
                MenuReadingRow(controller: controller)  // cli: settings read-menus
                LabeledContent("Status", value: controller.menuCache.apps.isEmpty ? "Not read yet"
                               : "\(controller.menuCache.apps.count) app\(controller.menuCache.apps.count == 1 ? "" : "s") read")
            }
            ForEach(Self.order.filter(shown)) { source in
                Section {
                    Toggle(isOn: Binding(  // cli: settings source.<name>
                        get: { !controller.preferences.disabledSources.contains(source) },
                        set: { on in
                            if on { controller.preferences.disabledSources.remove(source) }
                            else { controller.preferences.disabledSources.insert(source) }
                        })) {
                        Text(source.title)
                        Text(Self.detail(source)).font(.caption).foregroundStyle(.secondary)
                    }
                    .help("Read shortcuts from \(source.title)")
                    LabeledContent("Status", value: status(source))
                    if source == .hotkeyApps {
                        Toggle(isOn: $controller.preferences.readSandboxedApps) {  // cli: settings read-sandboxed-apps
                            Text("Also read sandboxed apps' hotkeys")
                            Text("macOS asks once to let KeyCut read other apps' data (only their settings file)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .disabled(controller.preferences.disabledSources.contains(.hotkeyApps))
                        .help("Also read sandboxed apps' settings files for hotkeys (macOS asks once)")
                    }
                    // macOS: only the shortcuts you changed; the rest are built in (the Hidden page lists them).
                    ForEach(Array((controller.sources[source]?.shortcuts ?? []).filter { !$0.factory }.enumerated()), id: \.offset) { _, s in
                        HStack {
                            KeyCap(combo: s.combo)
                            Text(s.title).lineLimit(1)
                            Spacer()
                            Text(s.anyApp ? "All apps" : s.owner.map { o in s.scope == .global ? "\(o.name), global" : o.name } ?? s.scope.title)
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            Section {
                Button("Scan Again") { controller.scanThisMac() }.help("Read the files and open apps' menus again")  // cli: scan run; files now, and open apps' menus when allowed
            } footer: {
                Text("Read only, on this Mac. Used for duplicate warnings: two global shortcuts on the same keys clash; a global one may shadow an app's own. Also used to name new shortcuts and to list what you set up under On This Mac. App menus need Accessibility.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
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

/// Settings › Ignored and the window's Ignored page: built-in keys are silent without being listed here.
struct BuiltinIgnoredFooter: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Section {
            if !controller.knownState.offered.isEmpty {
                LabeledContent {
                    Button("Reset Built-in") { controller.resetOffered() }.help("Stop offering the built-in shortcuts you turned on")  // cli: library reset-offered
                } label: {
                    let n = controller.knownState.offered.count
                    Text("Stops offering the \(n) built-in shortcut\(n == 1 ? "" : "s") you turned on.")
                }
            }
            LabeledContent("Standard and macOS shortcuts are built in and never offered.") {
                Button("Open Library…") { ShortcutsWindow.shared.show(page: .hidden) }.help("Open the Library: every built-in shortcut")  // cli: none (opens a window)
            }
        }
    }
}

/// Settings › Presets: what each preset shows, which apps it lists, and its two options. The eye toggles elsewhere
/// edit the active preset; this pane edits the one picked here.
struct PresetsSettingsView: View {
    @ObservedObject var controller: AppController
    @State private var renaming: String?
    @State private var newName = ""

    private var state: PresetState { controller.presetState }
    private var preset: Preset { controller.activePreset }

    var body: some View {
        Form {
            Section {
                LabeledContent("Preset") {
                    HStack {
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
                        .help("A copy of this preset to change")
                        if !preset.isBuiltIn {
                            Button("Rename…") { newName = preset.name; renaming = preset.id }.help("Rename this preset")  // cli: presets rename
                            Button("Delete") { controller.deletePreset(preset.id) }.help("Delete this preset")  // cli: presets delete
                        }
                        if state.isEdited(preset.id) {
                            Button("Reset") { controller.resetPreset(preset.id) }  // cli: presets reset
                                .help("Back to how \(preset.name) ships")
                        }
                    }
                }
            } footer: {
                Text("Switch presets from the menu bar icon's menu. Showing and hiding anywhere changes the preset in use.")
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(categories) { c in
                    let rows = controller.builtinRows.filter { $0.category == c.id }
                    let shown = rows.filter(preset.isShown).count
                    Toggle(isOn: Binding(get: { shown == rows.count && !rows.isEmpty },  // cli: library show
                                         set: { controller.setShown(category: c.id, $0) })) {
                        Text(c.name)
                        Text("\(shown) of \(rows.count) shown").font(.caption).foregroundStyle(.secondary)
                    }
                    .toggleStyle(MixedCheckbox(mixed: shown > 0 && shown < rows.count))
                    .help("Show \(c.name) in your list")
                }
                LabeledContent("Choose single shortcuts in the Library.") {
                    Button("Open Library") { ShortcutsWindow.shared.show(page: .hidden) }.help("Open the Library: every built-in shortcut")  // cli: none (opens a window)
                }
            } header: {
                Text("Show built-in shortcuts")
            }

            Section {
                Picker("Apps", selection: Binding(get: { preset.apps == nil }, set: { all in  // cli: settings preset.apps
                    controller.editPreset("Apps") { $0.apps = all ? nil : Set(appChoices.map(\.bundleID)) }
                })) {
                    Text("All apps").tag(true)
                    Text("Only these…").tag(false)
                }
                .pickerStyle(.radioGroup)
                .help("Choose which apps' shortcuts this preset shows")
                if let apps = preset.apps {
                    ForEach(appChoices, id: \.bundleID) { app in
                        Toggle(isOn: Binding(get: { apps.contains(app.bundleID) }, set: { on in  // cli: settings preset.apps
                            controller.editPreset("Apps") { p in
                                if on { p.apps?.insert(app.bundleID) } else { p.apps?.remove(app.bundleID) }
                            }
                        })) {
                            Label { Text(app.name) } icon: { AppIconView(scope: .app(app), size: 16) }
                        }
                        .help("Show \(app.name)'s shortcuts")
                    }
                }
            } header: {
                Text("Apps")
            } footer: {
                Text("The quick list and All Shortcuts hold only these apps. The app you're in, Global and Review always show; search finds everything.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Search finds hidden shortcuts", isOn: Binding(get: { preset.searchHidden },  // cli: settings preset.search-hidden
                                                                      set: { on in controller.editPreset("Search") { $0.searchHidden = on } }))
                .help("Let search find hidden shortcuts too")
                Toggle("Show PC keys (coming from Windows)", isOn: Binding(get: { preset.pcKeys },  // cli: settings preset.pc-keys
                                                                         set: { on in controller.editPreset("PC Keys") { $0.pcKeys = on } }))
                .help("Show each basic shortcut's PC key")
            } footer: {
                Text("With PC keys on, built-in rows show the Windows key for the same action, and searching \"ctrl c\" finds Copy.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(item: Binding(get: { renaming.map(RenameID.init) }, set: { renaming = $0?.id })) { r in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Preset").font(.headline)
                TextField("Name", text: $newName).frame(width: 260)  // cli: presets rename
                HStack {
                    Spacer()
                    Button("Cancel") { renaming = nil }.keyboardShortcut(.cancelAction).help("Keep the old name (Esc)")  // cli: none (closes the sheet)
                    Button("Rename") {  // cli: presets rename
                        controller.renamePreset(r.id, newName.trimmingCharacters(in: .whitespaces))
                        renaming = nil
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .help("Save the new name (Return)")
                }
            }
            .padding(20)
        }
    }

    private struct RenameID: Identifiable { let id: String }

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

/// A checkbox that shows a dash when only some of a category's rows are shown.
private struct MixedCheckbox: ToggleStyle {
    let mixed: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Button { configuration.isOn.toggle() } label: {  // no help: each Toggle with this style sets its own
                Image(systemName: mixed ? "minus.square.fill" : configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(mixed || configuration.isOn ? Color.accentColor : .secondary)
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
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Accessibility") {
                if allowed {
                    Label { Text("Allowed") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                } else {
                    HStack {
                        Label { Text(controller.preferences.readMenus ? "Not allowed" : "Off") } icon: {
                            Image(systemName: "minus.circle").foregroundStyle(.secondary)
                        }
                        Button("Allow…") { controller.allowMenuReading() }.help("Turn on reading app menus and allow Accessibility")  // cli: settings read-menus
                    }
                }
            }
            Toggle("Read app menus to list their shortcuts", isOn: $controller.preferences.readMenus)  // cli: settings read-menus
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
