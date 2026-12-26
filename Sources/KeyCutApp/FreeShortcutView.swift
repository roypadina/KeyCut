import AppKit
import KeyCutCore
import PadinaDesignSystem
import SwiftUI

/// The "Find a Free Shortcut" utility window (New / Edit / Remember are sheets on the Shortcuts window or here).
@MainActor
enum ToolWindows {
    private static var windows: [String: NSWindow] = [:]

    /// Builds the window without showing it (tests size it offscreen through this same path).
    /// Fixed-job windows (no resize, WIN-12) that follow their content's height: the status line may wrap (IMP-8).
    static func make(_ title: String, _ view: some View, min: NSSize = NSSize(width: 480, height: 160)) -> NSWindow {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize]
        let w = NSWindow(contentViewController: host)
        w.title = title
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.contentMinSize = min  // WIN-7: never shorter than this, whatever the hosting view reports first
        w.setContentSize(NSSize(width: max(min.width, host.view.fittingSize.width), height: max(min.height, host.view.fittingSize.height)))
        w.center()
        return w
    }

    static func show(_ title: String, _ view: some View, min: NSSize = NSSize(width: 480, height: 160)) {
        windows[title]?.close()
        let w = make(title, view, min: min)
        windows[title] = w
        AccessoryWindows.shared.show(w)
    }

    static func close(_ title: String) { windows[title]?.close() }

    /// `modifiers`: start on these (a clash's "Find a Free Shortcut…"); Hyper otherwise.
    static func showFinder(_ controller: AppController, modifiers: KeyCombo.Modifiers = .hyper) {
        show("Find a Free Shortcut", FreeShortcutView(controller: controller, modifiers: modifiers), min: NSSize(width: 640, height: 400))
    }


}

/// "Find a Free Shortcut": free keys are quiet (plain keycaps); only what blocks you is marked, with its owner's icon.
/// "What's it for?" puts memorable free keys first (N5).
struct FreeShortcutView: View {
    @ObservedObject var controller: AppController
    @State var modifiers: KeyCombo.Modifiers = .hyper
    @State var scope: Scope = .global
    @State var word = ""
    @State var selected: UInt16?
    @State private var custom = false
    @State private var sheet: EditorRequest?
    @FocusState private var gridFocused: Bool

    static let width: CGFloat = 640
    private static let presets: [KeyCombo.Modifiers] = [.hyper, [.control, .option, .command], [.option, .command],
                                                        [.control, .command], [.shift, .command]]
    private static let toggles: [(KeyCombo.Modifiers, String, String)] = [
        (.control, "⌃", "Control"), (.option, "⌥", "Option"), (.shift, "⇧", "Shift"), (.command, "⌘", "Command")
    ]

    private var grid: [[FreeShortcutFinder.Key]] {
        FreeShortcutFinder.grid(modifiers: modifiers, scope: scope, kept: controller.registry.kept, external: controller.external,
                                  known: controller.known)
    }

    private var noCommandOrControl: Bool { modifiers.isDisjoint(with: [.command, .control]) }

    var body: some View {
        let grid = grid, memorable = FreeShortcutFinder.memorable(word: word, in: grid)
        VStack(alignment: .leading, spacing: 14) {
            controls
            if noCommandOrControl {
                Text("Add ⌘ or ⌃: without them a combo types a character.").foregroundStyle(Theme.look.secondaryInk)
            }
            keyboard(grid, memorable: Set(memorable.prefix(5).map(\.keyCode)))
            counts(grid)
            Rectangle().fill(Theme.look.stroke).frame(height: 1)
            memorableRow(memorable)
            detail(grid.joined().first { $0.id == selected })
        }
        .padding(20)
        .frame(width: Self.width)
        .foregroundStyle(Theme.look.ink)
        .background(Theme.look.window)
        .keycutLook()
        .onAppear { controller.reloadSources() }
        .sheet(item: $sheet) { r in  // Use… and Edit… stay on this window (MOD-3)
            ShortcutEditorView(controller: controller, combo: r.combo, scope: r.scope, editing: r.editing, note: r.note,
                               showName: r.showName, owner: r.owner, onDone: { sheet = nil })
        }
    }

    // MARK: controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Modifiers", selection: Binding(
                get: { custom ? Self.presets.count : Self.presets.firstIndex(of: modifiers) ?? Self.presets.count },
                set: { i in
                    custom = i == Self.presets.count
                    if !custom { modifiers = Self.presets[i] }
                })) {
                ForEach(Self.presets.indices, id: \.self) { i in
                    Text(KeyCombo(keyCode: 0, modifiers: Self.presets[i]).modifierLabels.joined()).tag(i)
                }
                Text("Custom").tag(Self.presets.count)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("Choose the modifier keys to search with")
            if custom {
                HStack(spacing: 6) {
                    ForEach(Self.toggles, id: \.1) { mod, symbol, name in
                        Toggle(symbol, isOn: Binding(
                            get: { modifiers.contains(mod) },
                            set: { if $0 { modifiers.insert(mod) } else { modifiers.remove(mod) } }))
                            .toggleStyle(.button)
                            .accessibilityLabel(name)
                        .help("Include \(symbol) in the keys")
                    }
                }
                .padding(.leading, 72)
            }
            HStack(spacing: 16) {
                Picker("Works in", selection: $scope) {
                    Label { Text("Global") } icon: { menuIcon(.global) }.tag(Scope.global)
                    Divider()
                    ForEach(controller.knownApps, id: \.bundleID) { app in
                        Label { Text(app.name) } icon: { menuIcon(.app(app.bundleID)) }.tag(Scope.app(app))
                    }
                }
                .frame(width: 230)  // a pop-up's fixed size is its widest app name
                .help("Choose where the keys must be free: every app or one app")
                Spacer(minLength: 0)
                Text("What's it for?")
                TextField("What's it for?", text: $word, prompt: Theme.look.example("clipboard"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                    .help("Letters of this word that are free come first")
            }
        }
    }

    private func menuIcon(_ subject: IconSubject) -> Image {
        AppIcons.menuImage(subject).map { Image(nsImage: $0) } ?? Image(systemName: "app.dashed")  // decorative: a menu item's icon
    }

    // MARK: keyboard

    private func keyboard(_ grid: [[FreeShortcutFinder.Key]], memorable: Set<UInt16>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(grid.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 6) {
                    ForEach(row) { key in
                        KeyCell(key: key, selected: selected == key.id, memorable: memorable.contains(key.id),
                                dimmed: noCommandOrControl) { selected = key.id }
                    }
                }
                .padding(.leading, CGFloat([0, 0, 18, 26, 40][index]))  // keyboard stagger
            }
        }
        .focusable()
        .focused($gridFocused)
        .focusEffectDisabled()
        .onMoveCommand { move($0, in: grid) }
        .onKeyPress(.return) {
            guard let key = grid.joined().first(where: { $0.id == selected }), usable(key) else { return .ignored }
            use(key.combo)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keyboard")
    }

    /// Arrow keys move the selection across the grid (rows keep the nearest column).
    private func move(_ direction: MoveCommandDirection, in grid: [[FreeShortcutFinder.Key]]) {
        guard let r = grid.firstIndex(where: { $0.contains { $0.id == selected } }),
              let c = grid[r].firstIndex(where: { $0.id == selected }) else { selected = grid.first?.first?.id; return }
        switch direction {
        case .left: selected = grid[r][max(c - 1, 0)].id
        case .right: selected = grid[r][min(c + 1, grid[r].count - 1)].id
        case .up: let nr = max(r - 1, 0); selected = grid[nr][min(c, grid[nr].count - 1)].id
        case .down: let nr = min(r + 1, grid.count - 1); selected = grid[nr][min(c, grid[nr].count - 1)].id
        @unknown default: break
        }
    }

    /// "56 free · 3 taken" in words (CLR-4); the legend lists only the marked states that appear.
    private func counts(_ grid: [[FreeShortcutFinder.Key]]) -> some View {
        let keys = grid.joined()
        let n = { (s: FreeShortcutFinder.Status) in keys.filter { $0.status == s }.count }
        let parts = ["\(n(.free)) free"] + [(FreeShortcutFinder.Status.taken, "taken"), (.shadowed, "may be shadowed"), (.standard, "standard")]
            .filter { n($0.0) > 0 }.map { "\(n($0.0)) \($0.1)" }
        return HStack(spacing: 14) {
            Text(parts.joined(separator: " · ")).monospacedDigit()
            Spacer()
            ForEach([FreeShortcutFinder.Status.taken, .shadowed, .standard].filter { n($0) > 0 }, id: \.self) { status in
                Label { Text(status.title) } icon: { Image(systemName: status.symbol).foregroundStyle(status.color) }
            }
        }
        .font(.callout)
        .foregroundStyle(Theme.look.secondaryInk)
    }

    // MARK: memorable + detail

    @ViewBuilder private func memorableRow(_ memorable: [KeyCombo]) -> some View {
        HStack(spacing: 8) {
            if word.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("Type what it's for to see memorable free keys.").foregroundStyle(Theme.look.secondaryInk)
            } else if memorable.isEmpty || noCommandOrControl {
                Text("No letter of “\(word)” is free with these modifiers.").foregroundStyle(Theme.look.secondaryInk)
            } else {
                Text("Memorable and free:")
                ForEach(memorable.prefix(5), id: \.self) { combo in
                    Button { selected = combo.keyCode } label: { KeyCap(combo: combo) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Select \(combo.spoken)")
                }
            }
        }
        .frame(minHeight: 24)
    }

    @ViewBuilder private func detail(_ key: FreeShortcutFinder.Key?) -> some View {
        if let key, !noCommandOrControl {
            HStack(alignment: .top, spacing: 12) {
                KeyCap(combo: key.combo, size: .large)
                VStack(alignment: .leading, spacing: 4) {
                    Label { Text(statusText(key)) } icon: { Image(systemName: key.status.symbol).foregroundStyle(key.status.color) }
                        .font(.headline)
                    ForEach(key.owners, id: \.self) { owner in
                        HStack(spacing: 4) {
                            OwnerIcon(conflict: owner, size: 12)
                            Text(owner.title).foregroundStyle(Theme.look.secondaryInk)
                        }
                    }
                }
                Spacer()
                if let mine = ownEntry(key) {
                    Button("Edit…") { sheet = .edit(mine) }.pdButton(tip: "Edit your shortcut on these keys")
                }
                Button("Use \(key.combo.display)…") { use(key.combo) }
                    .keyboardShortcut(.defaultAction)
                    .pdButton(.filled, tip: "Make a new shortcut on \(key.combo.display) (Return)")
                    .disabled(!usable(key))
            }
            .frame(minHeight: 44, alignment: .top)
        } else {
            Text("Select a key to see who uses it. Free keys can be kept as a new shortcut.")
                .foregroundStyle(Theme.look.secondaryInk)
                .frame(minHeight: 44, alignment: .topLeading)
        }
    }

    private func statusText(_ key: FreeShortcutFinder.Key) -> String {
        switch key.status {
        case .free: scope == .global ? "Free everywhere" : "Free in \(scope.title)"
        case .taken: "Taken"
        case .shadowed: "May be shadowed"
        case .standard: key.standardTitle.map { "Standard: \($0) (most apps)" } ?? "Standard: a combo most apps already use"
        }
    }

    private func usable(_ key: FreeShortcutFinder.Key) -> Bool { key.status != .taken && key.status != .standard }

    /// The KeyCut entry that takes this key, if one does: it can be edited from here.
    private func ownEntry(_ key: FreeShortcutFinder.Key) -> KeptShortcut? {
        guard key.owners.contains(where: { $0.source == nil && $0.bundleID == nil }) else { return nil }
        return controller.registry.kept.first { $0.combo == key.combo && ConflictEngine.level(scope, $0.scope) != nil }
    }

    private func use(_ combo: KeyCombo) {
        sheet = EditorRequest(combo: combo, scope: scope, note: word.trimmingCharacters(in: .whitespaces))
    }
}

private struct KeyCell: View {
    let key: FreeShortcutFinder.Key
    let selected: Bool
    let memorable: Bool
    let dimmed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(key.combo.keyLabel)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .foregroundStyle(key.status == .standard || dimmed ? Theme.look.secondaryInk : Theme.look.ink)  // ink for contrast (CLR-5)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
                .overlay(border)
                .overlay(alignment: .topTrailing) { mark.padding(2) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(key.combo.display): \(helpText)")
        .accessibilityLabel("\(key.combo.spoken), \(helpText)")
    }

    private var fill: Color {
        key.status == .taken ? Theme.look.tone(.fix).pill : Theme.look.soft
    }

    @ViewBuilder private var border: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        if selected {
            shape.strokeBorder(Theme.look.accent, lineWidth: 2.5)
        } else if memorable {
            shape.strokeBorder(Theme.look.accent, lineWidth: 1.5)
        } else {
            switch key.status {
            case .taken: shape.strokeBorder(Theme.bad.opacity(0.6))
            case .shadowed: shape.strokeBorder(Theme.warn.opacity(0.6))
            case .standard: shape.strokeBorder(Theme.look.stroke, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            case .free: shape.strokeBorder(Theme.look.stroke)
            }
        }
    }

    /// Corner mark, ≥ 10 pt: the owner's icon for a taken key, a half circle for may-be-shadowed, a dash for standard.
    @ViewBuilder private var mark: some View {
        switch key.status {
        case .taken:
            if let owner = key.owners.first(where: { $0.level == .conflict }) { OwnerIcon(conflict: owner, size: 12) }
        case .shadowed: Image(systemName: "circle.lefthalf.filled").font(.system(size: 10)).foregroundStyle(Theme.warn)
            .accessibilityHidden(true)  // the cell's tooltip and label say it
        case .standard: Image(systemName: "minus").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.look.secondaryInk)
            .accessibilityHidden(true)
        case .free: EmptyView()
        }
    }

    private var helpText: String {
        switch key.status {
        case .free: memorable ? "free, a memorable letter" : "free"
        case .taken: "taken by " + key.owners.map(\.title).joined(separator: "; ")
        case .shadowed: "may be shadowed by " + key.owners.map(\.title).joined(separator: "; ")
        case .standard: key.standardTitle.map { "standard: \($0)" } ?? "a standard shortcut most apps use"
        }
    }
}

extension FreeShortcutFinder.Status {
    var title: String {
        switch self {
        case .free: "Free"
        case .shadowed: "May be shadowed"
        case .standard: "Standard"
        case .taken: "Taken"
        }
    }

    var symbol: String {
        switch self {
        case .free: "checkmark.circle"
        case .shadowed: "circle.lefthalf.filled"
        case .standard: "minus"
        case .taken: "xmark.circle"
        }
    }

    /// Paired with a symbol and a word everywhere, never colour alone.
    var color: Color {
        switch self {
        case .free: Theme.good
        case .shadowed: Theme.warn
        case .standard: Theme.look.secondaryInk
        case .taken: Theme.bad
        }
    }
}

/// "New Shortcut…", the finder's "Use…", "Edit…" and "Remember…" with options: record (or take the prefilled) combo,
/// describe it, pick where it works. Editing keeps the entry's use count and last use. A columns form, not a grouped
/// one: a grouped form has no intrinsic height and collapsed the window to ~75 pt.
struct ShortcutEditorView: View {
    @ObservedObject var controller: AppController
    @State var combo: KeyCombo?
    @State var scope: Scope
    var editing: UUID?
    @State var note = ""
    var pendingID: String?  // Remember mode: keeping this waiting press removes it from New
    @State var showName = false
    @State var owner: AppRef?  // Global only: the app that provides this hotkey ("Belongs to")
    var onDone: () -> Void
    @State private var hint: String?
    @State private var pickedApps: [AppRef] = []
    @FocusState private var noteFocused: Bool

    static let width: CGFloat = 480
    private static let otherOwner = AppRef(bundleID: "\u{0}other", name: "Other App…")
    private static let otherApp = Scope.app(otherOwner)

    static func title(editing: UUID?, pendingID: String?) -> String {
        editing != nil ? "Edit Shortcut" : pendingID != nil ? "Remember Shortcut" : "New Shortcut"
    }

    var body: some View {
        PDSheet(Self.title(editing: editing, pendingID: pendingID), icon: "keyboard") {
            VStack(alignment: .leading, spacing: 14) {
            Form {
                LabeledContent("Shortcut:") {
                    VStack(alignment: .leading, spacing: 4) {
                        ShortcutRecorder(controller: controller, combo: $combo, hint: $hint, name: "Shortcut")
                        if let hint { Text(hint).font(.callout).foregroundStyle(Theme.look.secondaryInk).fixedSize(horizontal: false, vertical: true) }
                    }
                }
                TextField("What it does:", text: $note, prompt: Theme.look.example("Copy the login code"))
                    .focused($noteFocused)
                    .frame(width: 280)
                Picker("Works in:", selection: Binding(get: { scope }, set: { pick($0) })) {
                    Label { Text("Global — every app") } icon: { menuIcon(.global) }.tag(Scope.global)
                    Divider()
                    ForEach(apps, id: \.bundleID) { app in
                        Label { Text(app.name) } icon: { menuIcon(.app(app.bundleID)) }.tag(Scope.app(app))
                    }
                    Divider()
                    Text("Other App…").tag(Self.otherApp)
                }
                .frame(width: 280)  // a pop-up's fixed size is its widest app name
                .help("Choose where it works: Global or one app")
                if scope == .global {
                    Picker("Belongs to:", selection: Binding(get: { owner }, set: { pickOwner($0) })) {
                        Text("No app").tag(AppRef?.none)
                        Divider()
                        ForEach(apps, id: \.bundleID) { app in
                            Label { Text(app.name) } icon: { menuIcon(.app(app.bundleID)) }.tag(Optional(app))
                        }
                        Divider()
                        Text("Other App…").tag(Optional(Self.otherOwner))
                    }
                    .frame(width: 280)
                    .help("Optional: the app that provides this global shortcut, so it lists under that app")
                    .accessibilityLabel("Belongs to app")
                }
                Toggle("Show its name when I press it", isOn: $showName)
                    .help("A small popup with the description appears for a moment each time you press it")
                if let combo {
                    // Re-run on every change: the edited entry itself never counts as its own duplicate.
                    LabeledContent {
                        ConflictStatusLine(conflicts: ConflictEngine.conflicts(
                            combo: combo, scope: scope, kept: controller.registry.kept, external: controller.external,
                            excluding: editing), scope: scope, info: controller.builtinInfo(combo, scope: scope))
                    } label: { Text(" ") }
                    .accessibilityElement(children: .combine)
                }
                // Fixes act on the saved entry, so only while the keys and place are still its own.
                if let saved = controller.registry.kept.first(where: { $0.id == editing }),
                   saved.combo == combo, saved.scope == scope {
                    let fixes = controller.clashFixes(saved)
                    if !fixes.isEmpty {
                        LabeledContent {
                            HStack {
                                ForEach(fixes) { fix in
                                    Button(fix.title) {
                                        fix.run()
                                        owner = controller.registry.kept.first { $0.id == editing }?.owner
                                    }
                                    .help("Applies now; Edit > Undo brings it back")
                                }
                            }
                        } label: { Text(" ") }
                    }
                }
            }
            .formStyle(.columns)
            if let editing {  // apart from Cancel and Save, at the left
                Button("Delete", role: .destructive) {
                    controller.deleteKept(editing)
                    onDone()
                }
                .pdButton(tip: "Delete this shortcut (Edit > Undo brings it back)")
            }
            }
        } buttons: {
            Button("Cancel", action: onDone).keyboardShortcut(.cancelAction).pdButton(tip: "Close without saving (Esc)")
            Button(editing != nil ? "Save" : pendingID != nil ? "Remember" : "Keep Shortcut", action: save)
                .keyboardShortcut(.defaultAction)
                .pdButton(.filled, tip: "Save it in your list (Return)")
                .disabled(combo == nil)
        }
        .frame(width: Self.width)
        .keycutLook()
        .onAppear {
            controller.reloadSources()
            if editing != nil || pendingID != nil { noteFocused = true }
        }
    }

    private func save() {
        guard let combo else { return }
        let owner = scope == .global ? owner : nil
        if let editing {
            controller.updateKept(editing, combo: combo, note: note, scope: scope, showName: showName, owner: .some(owner))
        } else if let pendingID, controller.registry.pending.contains(where: { $0.id == pendingID && $0.combo == combo }) {
            controller.remember(pendingID, note: note, scope: scope, showName: showName, owner: owner)
        } else {
            controller.addKept(combo, note: note, scope: scope, showName: showName, owner: owner)
        }
        onDone()
    }

    /// The prefilled app and any app picked with Other App… stay a choice even when they aren't running.
    private var apps: [AppRef] {
        var apps = controller.knownApps
        for app in pickedApps + [scope].compactMap({ if case let .app(a) = $0 { a } else { nil } }) + [owner].compactMap({ $0 })
        where !apps.contains(where: { $0.bundleID == app.bundleID }) {
            apps.insert(app, at: 0)
        }
        return apps
    }

    private func menuIcon(_ subject: IconSubject) -> Image {
        AppIcons.menuImage(subject).map { Image(nsImage: $0) } ?? Image(systemName: "app.dashed")  // decorative: a menu item's icon
    }

    /// "Other App…" opens an app chooser on this window; cancelling keeps the previous choice (N4).
    private func pick(_ new: Scope) {
        guard new == Self.otherApp else { scope = new; return }
        chooseApp("Choose the app this shortcut works in.") { scope = .app($0) }
    }

    /// Belongs to: the same choices; "Other App…" opens the same chooser.
    private func pickOwner(_ new: AppRef?) {
        guard new == Self.otherOwner else { owner = new; return }
        chooseApp("Choose the app that provides this global shortcut.") { owner = $0 }
    }

    private func chooseApp(_ message: String, then use: @escaping (AppRef) -> Void) {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.applicationBundle]
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.prompt = "Choose"
        open.message = message
        let done: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = open.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
            let app = AppRef(bundleID: id, name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
            if !pickedApps.contains(app) { pickedApps.append(app) }
            use(app)
        }
        if let window = NSApp.keyWindow { open.beginSheetModal(for: window, completionHandler: done) } else { done(open.runModal()) }
    }
}
