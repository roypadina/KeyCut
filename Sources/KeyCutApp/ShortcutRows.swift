import AppKit
import KeyCutCore
import SwiftUI

/// The three list parts shared by the quick panel and the Shortcuts window, so the two can't drift.

/// "[▣] Slack   Current app ……… 12": the app's icon and name label the group (one header level only).
struct AppSectionHeader: View {
    let scope: Scope
    var caption: String?
    let count: Int
    var category: String?  // a built-in category group: its icon and name instead of the scope's

    private var title: String { category.flatMap { BuiltinCatalog.category($0)?.name } ?? scope.title }

    var body: some View {
        HStack(spacing: 8) {
            if let category { AppIconView(IconSubject(category: category), size: 20) } else { AppIconView(scope: scope, size: 20) }
            Text(title).font(.headline).foregroundStyle(.primary).lineLimit(1)  // List headers default to grey
            if let caption { Text(caption).font(.callout).foregroundStyle(.secondary) }
            Spacer(minLength: 8)
            Text("\(count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)  // air above each group
        .frame(height: 34)
        .overlay(alignment: .bottom) { Divider().padding(.leading, 40) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, caption?.lowercased(), "\(count) shortcut\(count == 1 ? "" : "s")"]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isHeader)
    }
}

/// A kept shortcut, read like a menu item: description leading, one keycap trailing. The window adds usage columns.
struct ShortcutRow: View {
    let kept: KeptShortcut
    let conflicts: [Conflict]
    /// The window's usage columns: count and last use; the list drops them as it narrows (one choice per list, so
    /// columns stay aligned).
    var usage: Usage = .none
    var indent: CGFloat = 40  // lines the text up with the group header's name
    var detail: String?  // in place of the usage columns: "Last used 6 weeks ago" (Not Used Lately)
    var showsApp = false  // flat sorted lists: which app each row is for
    var showsAppName = false  // the quick list's one list across apps: the app's icon and its name beside the description
    var hidesZero = false  // the quick list: no "—" for an unused one, so the eye goes to the counts that exist

    enum Usage { case none, count, full }
    static let usedWidth: CGFloat = 40, lastUsedWidth: CGFloat = 96

    /// "Never used" / "Last used 6 weeks ago".
    static func lastUsedText(_ k: KeptShortcut) -> String {
        k.lastUsed.map { "Last used " + $0.formatted(.relative(presentation: .named)) } ?? "Never used"
    }

    var body: some View {
        line
        .padding(.leading, indent)
        .padding(.trailing, 12)
        .frame(minHeight: 28)
        .contentShape(Rectangle())
        .help(helpText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([kept.note.isEmpty ? "Untitled" : kept.note, showsAppName ? kept.listScope.title : "", kept.combo.spoken]
            + [DuplicateBadge.text(conflicts, combo: kept.combo, scope: kept.scope, badge: ClashBadge(conflicts, for: kept)), kept.showsName ? "shows its name when pressed" : "",
               usage == .none ? "" : UsageColumns.spoken(kept.useCount, kept.lastUsed)]
                .filter { !$0.isEmpty })
            .joined(separator: ", "))
    }

    private var line: some View {
        HStack(spacing: 8) {
            if showsApp || showsAppName { AppIconView(scope: kept.listScope, size: 16).help(kept.listScope.title) }
            Text(kept.note.isEmpty ? "Untitled" : kept.note)
                .foregroundStyle(kept.note.isEmpty ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.tail)
            if showsAppName { Text(kept.listScope.title).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Spacer(minLength: 8)
            // the icons sit left of the usage columns, so Used, Last used and Keys line up under the window's header
            if kept.showsName {
                Image(systemName: "text.bubble").foregroundStyle(.secondary)
                    .help("Shows its name when you press it")
                    .accessibilityHidden(true)  // in the row's label
            }
            DuplicateBadge(conflicts: conflicts, combo: kept.combo, scope: kept.scope, kept: kept)
            if let detail { Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            UsageColumns(count: kept.useCount, lastUsed: kept.lastUsed, layout: usage, hidesZero: hidesZero)
            KeyCap(combo: kept.combo).keycapColumn()
        }
    }

    private var helpText: String {
        let used = kept.useCount == 0 ? "Not used yet"
            : "Used \(kept.useCount)×" + (kept.lastUsed.map { ", last \($0.formatted(.relative(presentation: .named)))" } ?? "")
        return (kept.note.isEmpty ? "" : kept.note + "\n") + used
    }
}

/// A row's uses, quiet: the count in secondary tabular digits beside the keys ("113×"), and in the window's wide layout
/// the last use. "—" for none in the window's columns; nothing in the quick list (`hidesZero`). Rows KeyCut never counts
/// (hidden, found elsewhere) pass no `count` and keep the column empty, so the keys still line up.
struct UsageColumns: View {
    let count: Int?
    let lastUsed: Date?
    let layout: ShortcutRow.Usage
    var hidesZero = false

    var body: some View {
        if layout != .none {
            Text(count.map { $0 == 0 ? (hidesZero ? "" : "—") : "\($0)×" } ?? "")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: ShortcutRow.usedWidth, alignment: .trailing)
                .help(count.map { Self.help($0, lastUsed) } ?? "")
        }
        if layout == .full {
            Text(count == nil ? "" : lastUsed.map { $0.formatted(.relative(presentation: .named)) } ?? "Never")
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                .frame(width: ShortcutRow.lastUsedWidth, alignment: .trailing)
                .help(count == nil ? "" : lastUsed.map { "Last used " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "Not used yet")
        }
    }

    /// "Used 113 times · last today" / "Not used yet".
    static func help(_ count: Int, _ lastUsed: Date?) -> String {
        count == 0 ? "Not used yet"
            : "Used \(count) time\(count == 1 ? "" : "s")" + (lastUsed.map { " · last \($0.formatted(.relative(presentation: .named)))" } ?? "")
    }

    /// For a row's accessibility label: "used 113 times, last today" / "not used yet".
    static func spoken(_ count: Int, _ lastUsed: Date?) -> String {
        help(count, lastUsed).replacingOccurrences(of: " · ", with: ", ").lowercased()
    }
}

/// A waiting press: keys first (its only identity until described), who it belongs to, then two controls.
struct NewShortcutRow: View {
    let pending: PendingShortcut
    var wide = false
    var showsButtons = true
    let remember: () -> Void
    let ignore: (_ forever: Bool) -> Void

    var body: some View {
        // Full button titles while they fit; icon buttons (same labels for VoiceOver and tooltips) when narrow.
        ViewThatFits(in: .horizontal) {
            line(compact: false)
            line(compact: true)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(pending.combo.spoken), \(pending.attribution.text)" + (pending.count > 1 ? ", \(pending.count) times" : ""))
        .accessibilityAction(named: "Remember", remember)
        .accessibilityAction(named: "Dismiss") { ignore(false) }
        .accessibilityAction(named: "Ignore Forever") { ignore(true) }
    }

    private func line(compact: Bool) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                AppIconView(pending.attribution.icon, size: 20)  // text starts at 40, like the list's descriptions
                Text(pending.attribution.text).lineLimit(1).truncationMode(.tail)
                if pending.count > 1 {
                    Text("· \(pending.count)×").font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                }
            }
            .help("Pressed \(pending.count) time\(pending.count == 1 ? "" : "s"), last \(pending.lastSeen.formatted(.relative(presentation: .named)))")
            .layoutPriority(1)  // the attribution is the essential fact: it truncates last
            Spacer(minLength: 8)
            if wide && !compact {
                Text(pending.lastSeen.formatted(.relative(presentation: .named))).lineLimit(1).fixedSize()
                    .font(.callout).foregroundStyle(.secondary)
            }
            if showsButtons {
                // One click each, no menu: Remember… is the row's one bordered (primary) action; the other two are
                // quiet. Both ignores show the Undo strip in the quick list (Edit > Undo in the window).
                Button("Remember…", systemImage: "plus.circle", action: remember)
                    .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleOnly))
                    .fixedSize()
                    .help("Remember \(pending.combo.display): describe it and keep it in your list")
                    .accessibilityLabel("Remember \(pending.combo.spoken)…")
                Button("Dismiss", systemImage: "xmark") { ignore(false) }
                    .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleOnly))
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .help("Dismiss: ask again the next time you press \(pending.combo.display)")
                    .accessibilityLabel("Dismiss \(pending.combo.spoken)")
                Button("Ignore Forever", systemImage: "nosign") { ignore(true) }
                    .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleOnly))
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .help(foreverHelp)
                    .accessibilityLabel(foreverHelp)
            }
            KeyCap(combo: pending.combo).keycapColumn()  // the same trailing column as your shortcuts
        }
    }

    /// "Never ask about ⇧⌘A in Ghostex again" (everywhere when the press had no app).
    private var foreverHelp: String {
        "Never ask about \(pending.combo.display)" + (pending.app.map { " in \($0.name)" } ?? "") + " again"
    }

    static func ignoreMenu(_ p: PendingShortcut, ignore: @escaping (Bool) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("Dismiss") { ignore(false) })
        let forever = p.app.map { "Ignore Forever in \($0.name)" } ?? "Ignore Forever"
        menu.addItem(ClosureMenuItem(forever) { ignore(true) })
        return menu
    }
}

/// A built-in row (a shortcut every Mac has, or one found on this Mac): the same look as a kept row, "Built-in" or
/// "On a PC: Ctrl+C" where the use count would be, and an eye that shows or hides it. Read-only: Keep… makes it yours.
struct BuiltinRow: View {
    let row: BuiltinShortcut
    var pcKeys = false
    var hidden = false  // a search hit or a Hidden-page row: secondary text, the eye shows it
    var offered = false
    var indent: CGFloat = 40
    var showsIcon = false  // out of its group (search hits): say whose it is
    var showsAppName = false  // the quick list's one list across apps: the app (or category) name beside the title
    var uses: RowUsage?  // nil: KeyCut doesn't count this row (hidden, or found in another app's settings)
    var usage: ShortcutRow.Usage = .none
    var hidesZero = false
    var toggle: (() -> Void)?  // nil: no eye (found rows aren't built in)

    /// "Built-in" where a kept row shows its use count; on the Hidden page and in search every row is built in.
    private var detail: String {
        if row.category == "found" { return row.owner?.name ?? "On This Mac" }
        if pcKeys, let pc = row.pc { return "On a PC: \(pc)" }
        if offered { return "Offered when pressed" }
        // Out of its group (search, a key search) a row says what kind it is; on the Hidden page the header does.
        if hidden { return showsIcon ? "Hidden · " + row.categoryName : (row.menuPath.map { "Menu › " + $0 } ?? "") }
        if let path = row.menuPath { return "Menu › " + path }
        return "Built-in"
    }

    var body: some View {
        HStack(spacing: 8) {
            if showsIcon || row.category == "found" {
                AppIconView(row.owner.map { .app($0.bundleID) } ?? subject, size: 16)
            }
            Text(row.title)
                .foregroundStyle(hidden ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.tail)
            if showsAppName { Text(appName).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Spacer(minLength: 8)
            Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                .help(detailHelp)
            if let toggle {
                // the eye shows the state: open = in your list, slashed = not
                Button(hidden ? "Show" : "Hide", systemImage: hidden ? "eye.slash" : "eye", action: toggle)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(hidden ? "Not in your list: click to put it there" : "In your list: click to take it out")
                    .accessibilityLabel("\(hidden ? "Show" : "Hide") \(row.title)")
            }
            UsageColumns(count: uses?.count, lastUsed: uses?.lastUsed, layout: usage, hidesZero: hidesZero)
            KeyCap(combo: row.combo).keycapColumn()
        }
        .padding(.leading, hidden ? 12 : indent)
        .padding(.trailing, 12)
        .frame(minHeight: 28)
        .contentShape(Rectangle())
        .help(row.pc.map { "\(row.title)\nOn a PC: \($0)" } ?? row.title)
        .accessibilityElement(children: .contain)
        .accessibilityLabel([row.title, showsAppName ? appName : "", row.combo.spoken, detail,
                             usage == .none ? "" : uses.map { UsageColumns.spoken($0.count, $0.lastUsed) } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// The app a row is for ("Safari"), or its category ("Edit", "macOS") when it works everywhere.
    private var appName: String {
        if case let .app(id) = row.scope { return row.owner?.name ?? AppDisplayNames.name(id) }
        return row.categoryName
    }

    /// What the tag beside the keys means, as a sentence.
    private var detailHelp: String {
        if row.category == "found" {
            return "Owned by \(row.owner?.name ?? "an app on this Mac") (\(row.scope == .global || row.scope == .anyApp ? "global hotkey" : "shortcut"))"
        }
        if pcKeys, let pc = row.pc { return "The same command on a Windows PC: \(pc)" }
        if offered { return "KeyCut offers it when you press it (Settings › General › Reset Built-in stops that)" }
        if hidden { return "Built into \(row.categoryName), hidden from your list; the eye shows it" }
        if let path = row.menuPath { return "In the \(path) menu of \(row.categoryName)" }
        return "Built into \(row.categoryName): KeyCut knows it, so it is never offered as new"
    }

    private var subject: IconSubject {
        if case let .app(id) = row.scope { return .app(id) }
        return IconSubject(category: row.category)
    }
}

/// The keyboard button next to search: opens the key filter bar, or closes it (closing clears it).
struct KeyFilterButton: View {
    @Binding var filter: KeyFilter?
    var onOpen: () -> Void = {}

    var body: some View {
        Toggle(isOn: Binding(get: { filter != nil }, set: { on in
            filter = on ? KeyFilter() : nil
            if on { onOpen() }
        })) {
            Label("Filter by Keys", systemImage: "command.square")
        }
        .labelStyle(.iconOnly)
        .help(filter == nil ? "Filter by keys: pick modifiers and a key" : "Close the key filter")
        .accessibilityLabel("Filter by Keys")
    }
}

/// Under the search field: modifier chips (that exact set), one key (typed plain, or a special key from the pop-up),
/// the count, Clear. Nothing is pressed as a combo, so no shortcut fires in another app. Esc clears it, then closes it.
struct KeyFilterBar: View {
    @Binding var filter: KeyFilter
    let count: Int?
    var onClose: () -> Void = {}
    @FocusState private var keyFocused: Bool
    @State private var monitor: Any?

    private static let chips: [(KeyCombo.Modifiers, String, String)] = [
        (.control, "⌃", "Control"), (.option, "⌥", "Option"), (.shift, "⇧", "Shift"), (.command, "⌘", "Command")
    ]
    static let specialKeys: [(UInt16, String)] = [
        (49, "Space"), (36, "Return ↩"), (48, "Tab ⇥"), (51, "Delete ⌫"), (117, "Forward Delete ⌦"), (53, "Escape ⎋"),
        (123, "Left Arrow ←"), (124, "Right Arrow →"), (126, "Up Arrow ↑"), (125, "Down Arrow ↓"), (115, "Home ↖"),
        (119, "End ↘"), (116, "Page Up ⇞"), (121, "Page Down ⇟")
    ] + [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90].map { ($0, KeyNames.label(for: $0)) }

    /// A plain key shows in the field; a special key shows on the pop-up.
    private var plainKey: Bool { filter.keyCode.map { KeyNames.label(for: $0).count == 1 && !Self.isSpecial($0) } ?? false }
    private static func isSpecial(_ code: UInt16) -> Bool { specialKeys.contains { $0.0 == code } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) { pickers }
            HStack(spacing: 6) {
                Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 8)
                Button("Clear") { filter = KeyFilter() }
                    .disabled(!filter.isActive)
                    .help("Clear the key filter (Esc)")
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .onExitCommand(perform: escape)
        .onChange(of: keyFocused) { _, focused in focused ? startKeys() : stopKeys() }
        .onDisappear(perform: stopKeys)
    }

    @ViewBuilder private var pickers: some View {
        ForEach(Self.chips.indices, id: \.self) { i in
            let (mod, symbol, name) = Self.chips[i]
            Toggle(symbol, isOn: Binding(get: { filter.modifiers.contains(mod) }, set: { on in
                if on { filter.modifiers.insert(mod) } else { filter.modifiers.remove(mod) }
            }))
            .toggleStyle(ChipToggleStyle())
            .help(name)
            .accessibilityLabel(name)
        }
        Toggle("Hyper", isOn: Binding(get: { filter.modifiers == .hyper }, set: { filter.modifiers = $0 ? .hyper : [] }))
            .toggleStyle(ChipToggleStyle())
            .help("Hyper = ⌃⌥⇧⌘")
        TextField("Key", text: Binding(get: { plainKey ? KeyNames.label(for: filter.keyCode!) : "" }, set: { text in
            // typing is caught below by key code; this is for paste and dictation (US key names)
            filter.keyCode = text.last.flatMap { KeyNames.code(forQuery: String($0)) } ?? (text.isEmpty ? nil : filter.keyCode)
        }))
        .focused($keyFocused)
        .multilineTextAlignment(.center)
        .frame(width: 44)
        .help("Type a key without modifiers: a letter, digit or punctuation (⌫ clears it)")
        .accessibilityLabel("Key")
        PopUpMenuButton(menu: specialMenu) {
            Text(filter.keyCode.flatMap { code in Self.specialKeys.first { $0.0 == code }.map { KeyNames.label(for: $0.0) } } ?? "Special Key")
                .lineLimit(1)
        }
        .help("Pick a special key: Space, Return, arrows, F1–F20…")
        .accessibilityLabel("Special key")
    }

    private func escape() {
        if filter.isActive { filter = KeyFilter() } else { onClose() }
    }

    private var summary: String {
        guard filter.isActive else { return "Pick modifiers or a key" }
        guard let count else { return "On \(filter.display)" }
        return "\(count) shortcut\(count == 1 ? "" : "s") on \(filter.display)"
    }

    private func specialMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("No Key", checked: filter.keyCode == nil) { filter.keyCode = nil })
        menu.addItem(.separator())
        for (code, name) in Self.specialKeys {
            menu.addItem(ClosureMenuItem(name, checked: filter.keyCode == code) { filter.keyCode = code })
        }
        return menu
    }

    /// While the Key field has focus, a key press is read by its physical key code, so any keyboard layout works (the K
    /// key is K on a Hebrew layout too). Keys with ⌘ or ⌃ go to the field (paste, select all); Tab moves on.
    private func startKeys() {
        stopKeys()
        let home = NSApp.keyWindow  // the field just took focus in it; other windows' typing is never taken
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            let code = event.keyCode
            guard home != nil, event.window === home, event.modifierFlags.intersection([.command, .control]).isEmpty,
                  code != 48 else { return event }
            MainActor.assumeIsolated {
                switch code {
                case 53: escape()
                case 51, 117: filter.keyCode = nil
                default: filter.keyCode = code
                }
            }
            return nil
        }
    }

    private func stopKeys() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// A toggle drawn as a small chip: accent fill with white text when on, a plain control when off.
struct ChipToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .padding(.horizontal, 7)
                .frame(minWidth: 26, minHeight: 20)
                .foregroundStyle(configuration.isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(configuration.isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color(nsColor: .controlColor))))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.separator, lineWidth: configuration.isOn ? 0 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "on" : "off")
    }
}

/// Lets a row switch between title-only and icon-only buttons.
struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    init(_ style: some LabelStyle) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

// MARK: - Right-click menus in the non-activating panel

extension View {
    /// An AppKit right-click / Control-click menu. SwiftUI's `.contextMenu` races the panel's activation like `Menu` does;
    /// this overlay takes only those clicks and lets every other click through to the row.
    func rightClickMenu(_ menu: @escaping () -> NSMenu) -> some View {
        overlay(RightClickCatcher(menu: menu))
    }
}

private struct RightClickCatcher: NSViewRepresentable {
    let menu: () -> NSMenu

    func makeNSView(context: Context) -> CatcherView { CatcherView() }
    func updateNSView(_ view: CatcherView, context: Context) { view.menuProvider = menu }

    final class CatcherView: NSView {
        var menuProvider: (() -> NSMenu)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let e = NSApp.currentEvent else { return nil }
            let secondary = e.type == .rightMouseDown || (e.type == .leftMouseDown && e.modifierFlags.contains(.control))
            return secondary ? super.hitTest(point) : nil
        }

        override func rightMouseDown(with event: NSEvent) { show(event) }
        override func mouseDown(with event: NSEvent) { show(event) }

        private func show(_ event: NSEvent) {
            guard let menu = menuProvider?() else { return }
            popUp(menu, at: convert(event.locationInWindow, from: nil), in: self)
        }
    }
}
