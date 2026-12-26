import AppKit
import KeyCutCore
import PadinaDesignSystem
import SwiftUI

/// The shared design system's colours. State is never carried by colour alone: every use has a symbol and a word.
enum Theme {
    static let look = PDTheme()
    static let warn = look.tone(.turn).ink   // amber: duplicate, may be shadowed
    static let good = look.tone(.ready).ink  // green: free
    static let bad = look.tone(.fix).ink     // red: taken
}

extension View {
    /// Set on each window's root: the package's text and accent colours under the system controls, and system tooltips
    /// (every window here is key when used).
    func keycutLook() -> some View {
        environment(\.pdFloats, .system).tint(Theme.look.accent)
    }
}

// MARK: - A group's rows on one card

/// One row's slice of a group's card, so a lazy list stays lazy: the fill, the sides, and the corners of its ends.
struct CardSlice: Shape {
    let first: Bool, last: Bool
    var closed = true  // false: only the edge, without the lines between rows

    func path(in r: CGRect) -> Path {
        let rad = PDRadius.inner, top = first ? rad : 0, bottom = last ? rad : 0
        if closed {
            return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom,
                                          topTrailingRadius: top, style: .continuous).path(in: r)
        }
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY - bottom))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + top))
        if first {
            p.addQuadCurve(to: CGPoint(x: r.minX + rad, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - rad, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + rad), control: CGPoint(x: r.maxX, y: r.minY))
        } else {
            p.move(to: CGPoint(x: r.maxX, y: r.minY))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - bottom))
        if last {
            p.addQuadCurve(to: CGPoint(x: r.maxX - rad, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + rad, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - rad), control: CGPoint(x: r.minX, y: r.maxY))
        }
        return p
    }
}

private struct CardRow: ViewModifier {
    let first: Bool, last: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background(CardSlice(first: first, last: last).fill(Theme.look.surface))
            .overlay(CardSlice(first: first, last: last, closed: false)
                .stroke(contrast == .increased ? Theme.look.ink : Theme.look.stroke, lineWidth: 1)
                .allowsHitTesting(false))
            .padding(.horizontal, 8)
    }
}

extension View {
    /// A selectable row of a window's `List`, with the package's selection look (the list's margin is the room inside it).
    func listRow(selected: Bool) -> some View { pdListSelection(selected) }

    /// A window's page under the system's toolbar: the package's background behind a `List` or an empty state.
    func pageBackground() -> some View { scrollContentBackground(.hidden).background(Theme.look.window) }

    func cardRow(first: Bool, last: Bool) -> some View { modifier(CardRow(first: first, last: last)) }
}

// MARK: - Key cap

/// One capsule per shortcut, read like a menu's key equivalent: "⌃⌥⌘ M", "Hyper C". Hierarchy by weight, not grey.
struct KeyCap: View {
    enum Size { case regular, large }
    let combo: KeyCombo
    var size: Size = .regular

    var body: some View {
        HStack(spacing: 3) {
            if !combo.modifiers.isEmpty {
                Text(combo.modifierLabels.joined()).font(size == .large ? .body : .callout)
            }
            Text(combo.keyLabel).font(size == .large ? .title3.weight(.semibold) : .body.weight(.semibold))
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, size == .large ? 10 : 6)
        .padding(.vertical, size == .large ? 4 : 2)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.quaternary))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.separator))
        .fixedSize()
        .help(combo.display)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(combo.spoken)
    }
}

extension View {
    /// The rows' keycap column: trailing edges line up, and the column starts at the same place for common combos.
    func keycapColumn() -> some View { frame(minWidth: 76, alignment: .trailing) }
}

extension KeyCombo {
    /// VoiceOver reads "⌃" as "up arrowhead": "Control-Option-Command-M", "Hyper-C".
    var spoken: String {
        let mods = modifiers == .hyper ? ["Hyper"]
            : [(Modifiers.control, "Control"), (.option, "Option"), (.shift, "Shift"), (.command, "Command")]
                .filter { modifiers.contains($0.0) }.map(\.1)
        let names = ["↩": "Return", "⇥": "Tab", "⌫": "Delete", "⌦": "Forward Delete", "⎋": "Escape", "↖": "Home",
                     "↘": "End", "⇞": "Page Up", "⇟": "Page Down", "←": "Left Arrow", "→": "Right Arrow",
                     "↓": "Down Arrow", "↑": "Up Arrow", "⌤": "Enter", "(hold)": "Held", "⌘⌘": "Command Twice",
                     "⇧⇧": "Shift Twice", "⌥⌥": "Option Twice", "⌃⌃": "Control Twice"]
        return (mods + [names[keyLabel] ?? keyLabel]).joined(separator: "-")
    }
}

// MARK: - App icons

/// The icon for a scope or a shortcut's owner: the app's own icon, a globe tile for Global, System Settings for macOS.
enum IconSubject: Hashable {
    case global, app(String), macOS, unknown
    case symbol(String)  // a built-in category: an SF Symbol on the same tile as Global

    /// A built-in category's icon: the app for app categories, System Settings for macOS, a symbol otherwise.
    init(category: String) {
        switch category {
        case BuiltinCatalog.macos: self = .macOS
        case BuiltinCatalog.general: self = .symbol("keyboard")
        case BuiltinCatalog.edit: self = .symbol("character.cursor.ibeam")
        case BuiltinCatalog.windows: self = .symbol("macwindow.on.rectangle")
        case "found": self = .symbol("desktopcomputer")
        case "pc": self = .symbol("pc")
        case _ where category.hasPrefix(BuiltinCatalog.menuCategoryPrefix):
            self = .app(String(category.dropFirst(BuiltinCatalog.menuCategoryPrefix.count)))
        default: self = BuiltinCatalog.category(category)?.bundleIDs.first.map(IconSubject.app) ?? .unknown
        }
    }

    init(_ scope: Scope) {
        switch scope {
        case .global: self = .global
        case let .app(app): self = .app(app.bundleID)
        }
    }

    init(_ source: ShortcutSource) {
        switch source {
        case .system: self = .macOS
        case .keyCut: self = .app(Bundle.main.bundleIdentifier ?? "com.padina.keycut")
        default: self = source.app.map { .app($0.bundleID) } ?? .unknown
        }
    }
}

@MainActor
enum AppIcons {
    private static var cache: [String: NSImage?] = [:]

    /// Cached: rows re-render on every keystroke. nil = the app isn't installed.
    static func image(bundleID: String) -> NSImage? {
        if let hit = cache[bundleID] { return hit }
        if bundleID == Bundle.main.bundleIdentifier { cache[bundleID] = NSApp.applicationIconImage; return NSApp.applicationIconImage }
        let image = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
        cache[bundleID] = image
        return image
    }

    /// For AppKit menus (filter, Works in): a sized copy.
    static func menuImage(_ subject: IconSubject, size: CGFloat = 16) -> NSImage? {
        let image: NSImage?
        switch subject {
        case .global: image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        case let .symbol(name): image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        case let .app(id): image = Self.image(bundleID: id) ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
        case .macOS: image = Self.image(bundleID: "com.apple.systempreferences")
        case .unknown: image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
        }
        guard let copy = image?.copy() as? NSImage else { return nil }
        if copy.isTemplate { return copy }  // symbols keep their own point size
        copy.size = NSSize(width: size, height: size)
        return copy
    }
}

/// App icon, or a globe tile with the same silhouette so names line up. Decorative: the name is always next to it.
struct AppIconView: View {
    let subject: IconSubject
    let size: CGFloat

    init(scope: Scope, size: CGFloat) { subject = IconSubject(scope); self.size = size }
    init(source: ShortcutSource, size: CGFloat) { subject = IconSubject(source); self.size = size }
    init(_ subject: IconSubject, size: CGFloat) { self.subject = subject; self.size = size }

    var body: some View {
        Group {
            switch subject {
            case .global:
                tile("globe")
            case let .symbol(name):
                tile(name)
            case let .app(id):
                if let image = AppIcons.image(bundleID: id) { Image(nsImage: image).resizable() } else { dashed }
            case .macOS:
                if let image = AppIcons.image(bundleID: "com.apple.systempreferences") { Image(nsImage: image).resizable() } else { dashed }
            case .unknown:
                dashed
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func tile(_ symbol: String) -> some View {
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(Theme.look.soft)
            .overlay(Image(systemName: symbol).resizable().scaledToFit().padding(size * 0.16).foregroundStyle(Theme.look.accent).accessibilityHidden(true))
    }

    private var dashed: some View {
        Image(systemName: "app.dashed").resizable().scaledToFit().foregroundStyle(Theme.look.secondaryInk).accessibilityHidden(true)
    }
}

/// Who else uses a key: the owning app's icon, macOS / a source's icon, or KeyCut's for one of the user's entries.
struct OwnerIcon: View {
    let conflict: Conflict
    let size: CGFloat

    var body: some View {
        if let id = conflict.bundleID {
            AppIconView(.app(id), size: size)
        } else {
            AppIconView(source: conflict.source ?? .keyCut, size: size)
        }
    }
}

// MARK: - AppKit pop-up menus (non-activating panel)

/// Opens `menu` below `view`. SwiftUI's `Menu` closes on the panel's first click, so every pop-up in the panel is AppKit.
@MainActor
func popUp(_ menu: NSMenu, at point: NSPoint, in view: NSView) {
    let front = { NSWorkspace.shared.frontmostApplication == .current }
    let wasFront = front(), opened = Date()
    if menu.popUp(positioning: nil, at: point, in: view) { return }
    // shortcut: if KeyCut still wasn't active, opening the menu activates it and that closes the menu at once (traced in
    // PullPing): reopen it once. Drop when the panel's activation is reliable on every macOS KeyCut supports.
    if !wasFront, front(), Date().timeIntervalSince(opened) < 0.5 {
        DispatchQueue.main.async { menu.popUp(positioning: nil, at: point, in: view) }
    }
}

/// The package's menu button, with a chevron after the label.
struct PopUpMenuButton<Label: View>: View {
    var chevron = true
    let menu: () -> NSMenu
    @ViewBuilder let label: () -> Label

    var body: some View {
        PDMenuButton(menu: menu) {
            HStack(spacing: 3) {
                label()
                if chevron { Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true) }
            }
        }
    }
}

/// An `NSMenuItem` that runs a closure (menus built for the panel and the Works in pop-up).
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, image: NSImage? = nil, checked: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        self.image = image
        state = checked ? .on : .off
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }

    func withKey(_ key: String, _ mods: NSEvent.ModifierFlags = .command) -> Self {
        keyEquivalent = key
        keyEquivalentModifierMask = mods
        return self
    }
}

// MARK: - Duplicate badges (D1)

/// What a kept row shows for its clashes. ⚠ is a clash: two apps on the same keys. Only a row you were never asked
/// about may show a lone other app as a guess at its owner (`init(_:for:)`).
enum ClashBadge: Equatable {
    case none
    case owner(ShortcutSource)  // one other app on these keys: perhaps the entry just describes its shortcut
    case duplicate
    case shadowed

    /// What one row shows: what you chose wins. The app the row already belongs to is no clash; anyone else is ⚠.
    init(_ conflicts: [Conflict], for k: KeptShortcut) {
        self.init(conflicts)
        guard case .owner = self, k.ownerUnset != true || k.scope != .global,
              let c = conflicts.first(where: { $0.level == .conflict }) else { return }
        self = c.bundleID != nil && c.bundleID == k.listScope.bundleID ? .none : .duplicate
    }

    init(_ conflicts: [Conflict]) {
        let hard = conflicts.filter { $0.level == .conflict }
        if hard.isEmpty {
            self = conflicts.isEmpty ? .none : .shadowed
        } else if let first = hard.first, let source = first.source,
                  hard.allSatisfy({ $0.source == source && $0.bundleID == first.bundleID }) {
            self = .owner(source)  // one owner: the same source and, for per-row owners, the same app
        } else {
            self = .duplicate
        }
    }
}

/// ⚠ for a real clash, a softer ⓘ-style mark for "may be shadowed", a faded "NtfyBar?" for a guessed owner.
struct DuplicateBadge: View {
    let conflicts: [Conflict]
    var combo: KeyCombo?
    var scope: Scope?
    var kept: KeptShortcut?

    private var badge: ClashBadge { kept.map { ClashBadge(conflicts, for: $0) } ?? ClashBadge(conflicts) }

    var body: some View {
        Group {
            switch badge {
            case .none: EmptyView()
            case .owner:
                HStack(spacing: 4) {
                    if let first = conflicts.first(where: { $0.level == .conflict }) { OwnerIcon(conflict: first, size: 12) }
                    Text(Self.ownerName(conflicts) + "?").font(PDType.meta.italic()).foregroundStyle(Theme.look.secondaryInk).lineLimit(1)
                }
            case .duplicate:
                PDPill(text, symbol: "exclamationmark.triangle.fill", role: .turn, iconOnly: true)
            case .shadowed:
                PDPill(text, symbol: "exclamationmark.circle", role: .quiet, iconOnly: true)
            }
        }
        .help(text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    var text: String { Self.text(conflicts, combo: combo, scope: scope, badge: badge) }

    /// The owner as the conflict titles name it ("ChatGPT: Toggle launcher (Global)" → "ChatGPT").
    static func ownerName(_ conflicts: [Conflict]) -> String {
        let hard = conflicts.first { $0.level == .conflict }
        return hard?.title.components(separatedBy: ":").first ?? hard?.source?.title ?? ""
    }

    /// The tooltip and VoiceOver text: one sentence per clash, saying who uses the keys, for what and where.
    static func text(_ conflicts: [Conflict], combo: KeyCombo? = nil, scope: Scope? = nil, badge: ClashBadge? = nil) -> String {
        let keys = combo?.display ?? "these keys"
        let badge = badge ?? ClashBadge(conflicts)
        if badge == .none { return "" }
        if case .owner = badge, let c = conflicts.first(where: { $0.level == .conflict }) {
            let kind = c.otherScope == .global ? "global hotkey" : "shortcut"
            return "Guess: \(ownerName(conflicts))'s \(kind)" + (c.item.map { " “\($0)”" } ?? "")
                + " uses these keys. Right-click to correct."
        }
        return conflicts.map { sentence($0, keys: keys, scope: scope) }.joined(separator: "\n")
    }

    static func sentence(_ c: Conflict, keys: String, scope: Scope?) -> String {
        guard let otherScope = c.otherScope else { return c.title }  // a clash from elsewhere: its own title
        let what = c.item.map { " for “\($0)”" } ?? ""
        guard let owner = c.owner else {  // another entry of yours
            return "Clashes with your entry “\(c.item ?? "untitled")” (\(otherScope.title)): only one of them works"
        }
        switch (c.level, otherScope, scope) {
        case (.mayBeShadowed, _, _) where c.probable:
            return "May not work: \(owner) probably uses \(keys)\(what) everywhere"
        case let (.mayBeShadowed, .app(app), _):
            return "May not work in \(app.name): \(owner) uses \(keys)\(what)"
        case let (.mayBeShadowed, .global, .app(app)?):
            return "May not work in \(app.name): \(owner)'s global hotkey\(what) gets \(keys) first"
        case (.mayBeShadowed, _, _):
            return "May not work: \(owner) uses \(keys)\(what)"
        case (.conflict, .global, _):
            return "\(owner) also uses these keys"
        case (.conflict, _, _):
            return "Clashes with \(owner)\(what) in the same app: only one of them works"
        }
    }
}

/// The live line under a combo being kept: "Free in Slack", or each clash spelled out. Warns, never blocks.
struct ConflictStatusLine: View {
    let conflicts: [Conflict]
    let scope: Scope
    var info: [String] = []  // built-in commands on these keys: "Standard: Copy (most apps)", "Finder: New Folder"

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(info, id: \.self) { line in  // information, never a warning
                Label { Text(line).fixedSize(horizontal: false, vertical: true) } icon: {
                    Image(systemName: "info.circle").foregroundStyle(Theme.look.secondaryInk)
                }
            }
            if conflicts.isEmpty && info.isEmpty {
                Label { Text(scope == .global ? "Free everywhere" : "Free in \(scope.title)") } icon: {
                    Image(systemName: "checkmark.circle").foregroundStyle(Theme.good)
                }
            }
            ForEach(conflicts, id: \.self) { c in
                Label {
                    Text((c.level == .conflict ? "Also used by " : "May be shadowed by ") + c.title)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: c.level == .conflict ? "exclamationmark.triangle.fill" : "exclamationmark.circle")
                        .foregroundStyle(c.level == .conflict ? Theme.warn : Theme.look.secondaryInk)
                }
            }
        }
        .font(.callout)
    }
}
