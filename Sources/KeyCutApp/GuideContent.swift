import SwiftUI
import KeyCutCore
import PadinaDesignSystem

/// KeyCut's side of the guide kit (GuideState.swift + GuideWindow.swift are app-agnostic): the adapter, the pages and
/// their pictures. A change users can see updates this file in the same change: a `news` page stamped NEXT (or, for a
/// feature that has one, `updated:` NEXT + `changed:`), every `tour` page that describes it, and the CHANGELOG.
@MainActor
enum GuideApp {
    static let name = "KeyCut"
    /// The shared look with the app's accent: the guide window's colours.
    static let theme = Theme.look
    static let releaseNotes = KeyCutLinks.repo.appendingPathComponent("releases")
    static var version: String { SupportPrompt.appVersion }
    /// Other windows the guide waits for: Welcome, the support card, a shortcut being recorded.
    static var isBusy: Bool {
        WelcomeWindow.isShowing || SupportPanel.isShowing || SettingsWindow.shared.controller?.isRecordingHotkey == true
    }
    static func present(_ window: NSWindow) { AccessoryWindows.shared.show(window) }

    /// A release with Added/Changed entries that deliberately gets no What's New page: set to that version.
    static let reviewedFor = "0.1.1"

    static let tour: [GuidePage] = [
        GuidePage(tour: "menu-bar", introduced: "0.1.0",
                  title: "KeyCut lives in the menu bar",
                  text: "A dot on its icon means shortcuts wait in Review. Click the icon, or press your quick-list keys, to see your list from any app, most used first. ⋯ › Sort Quick List picks Recently Used, or your own order by drag.",
                  picture: "The menu bar with KeyCut's icon and its dot, over the quick list.", art: .menuBar),
        GuidePage(tour: "new", introduced: "0.1.0",
                  title: "Shortcuts wait in Review",
                  text: "Press a ⌘ or ⌃ shortcut KeyCut doesn't know and it waits in Review, folded into one row. Remember… keeps it with a few words, Dismiss asks again next time, Ignore Forever never asks, and Undo takes any of them back.",
                  picture: "Review opened, with two waiting shortcuts, their Remember, Dismiss and Ignore Forever buttons, and an Undo strip.", art: .newItems),
        GuidePage(tour: "window", introduced: "0.1.0",
                  title: "Your list, by app",
                  text: "The Shortcuts window lists what you keep by app, with Global, Not Used Lately, Library and Ignored in the sidebar. Open it from the quick list or with your window keys.",
                  picture: "The Shortcuts window: its sidebar and one app's shortcuts.", art: .window),
        GuidePage(tour: "find", introduced: "0.1.0",
                  title: "Find any shortcut",
                  text: "Search by name, app or keys, like hyper+c. The ⌘ button opens the key filter: pick modifiers and a key to see everything on them. Find a Free Shortcut shows keys nothing uses yet.",
                  picture: "The search field, the key filter with ⇧ and ⌘ picked, and Find a Free Shortcut.", art: .find),
        GuidePage(tour: "scan", introduced: "0.1.0",
                  title: "See what's already on this Mac",
                  text: "Scan This Mac lists the shortcuts your apps and macOS already use, and where two of them clash. Allow Accessibility if you want app menus too; KeyCut reads only names and keys.",
                  picture: "On This Mac: a clash between two apps, the Accessibility row and one app's shortcuts.", art: .scan),
        GuidePage(tour: "yours", introduced: "0.1.0",
                  title: "Make it yours",
                  text: "Presets switch what shows: New to Mac adds the basics with their PC keys, Only Mine shows just your own. The eye shows or hides a built-in shortcut, and \"Show its name when I press it\" pops up a reminder.",
                  picture: "The preset picker, a hidden built-in row with its eye, and the name popup.", art: .yours)
    ]

    /// What's New pages, one per feature worth showing after an update. Everything in 0.1.0 is in the tour.
    static let news: [GuidePage] = [
        GuidePage(news: "owner", introduced: "0.2.0",
                  title: "Correct a shortcut's app",
                  text: "Right-click a row. Belongs To picks the app behind a Global shortcut, Not NtfyBar drops a wrong guess, and Ignore This Clash hides a warning you don't need. You can undo each one.",
                  picture: "A shortcut row guessed as NtfyBar's, with its right-click menu: Not NtfyBar, Ignore This Clash and Belongs To.", art: .owner),
        GuidePage(news: "update-choice", introduced: "0.3.0",
                  title: "Choose when to hear about updates",
                  text: "In Settings › General › Updates, choose when a pop-up tells you about a new version: when it is out, once a week or never. Settings and the menu always show it. Drag the pop-up to move it, or choose Later to see it tomorrow or in a week.",
                  picture: "The Updates settings with Once a week selected and a new version ready.", art: .updates),
        GuidePage(news: "fixes", introduced: "0.1.2", updated: "0.2.0", changed: "Lists the fixes in this update",
                  title: "Fixes in this update",
                  text: "A Global shortcut saved with No app no longer shows another app's icon just because that app uses the same keys. It shows a warning instead, such as \"NtfyBar also uses these keys\".",
                  picture: "Two shortcut rows: one saved with No app carries a warning mark, the other a guess at its app.", art: .fixed)
    ]

    /// Pilot builds before the kit kept the guide in guide.json: a "seen" there carries over once, then the file goes.
    static func migrateLegacyState(_ store: GuideStore = GuideLauncher.store,
                                   file: URL = KeyCutStore.defaultDirectory.appendingPathComponent("guide.json")) {
        guard let data = try? Data(contentsOf: file) else { return }
        if store.newsSeenVersion == nil, let old = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           old["guideSeen"] as? Bool == true {
            let seen = old["lastGuideVersion"] as? String ?? version
            store.tourDue = false
            store.tourSeenVersion = seen
            store.newsSeenVersion = seen
        }
        try? FileManager.default.removeItem(at: file)
    }
}

/// One picture per page; a What's New page adds its case here and its view in `GuidePicture`.
enum GuideArt: CaseIterable { case updates, menuBar, newItems, window, find, scan, yours, owner, fixed }

/// One page's picture: KeyCut's own rows and keycaps with made-up, fixed entries (stable renders).
struct GuidePicture: View {
    let art: GuideArt

    private static let safari = AppRef(bundleID: BuiltinCatalog.safariID, name: "Safari")
    private static let mail = AppRef(bundleID: BuiltinCatalog.mailID, name: "Mail")
    private static let terminal = AppRef(bundleID: BuiltinCatalog.terminalID, name: "Terminal")
    private static func k(_ text: String) -> KeyCombo { KeyCombo(text: text) ?? KeyCombo(keyCode: 0, modifiers: .command) }
    private static let kept = [
        KeptShortcut(combo: k("shift+cmd+l"), scope: .app(safari), note: "Show the sidebar"),
        KeptShortcut(combo: k("opt+cmd+i"), scope: .app(safari), note: "Open the inspector"),
        KeptShortcut(combo: k("shift+cmd+d"), scope: .app(mail), note: "Send the message")
    ]
    private static let pending = [
        PendingShortcut(combo: k("opt+cmd+t"), app: terminal, firstSeen: Date(timeIntervalSinceReferenceDate: 0),
                        lastSeen: Date(timeIntervalSinceReferenceDate: 0)),
        PendingShortcut(combo: k("ctrl+cmd+n"), app: mail, firstSeen: Date(timeIntervalSinceReferenceDate: 0),
                        lastSeen: Date(timeIntervalSinceReferenceDate: 0))
    ]

    var body: some View {
        switch art {
        case .updates:
            UpdateSettingsRows(checks: .constant(true), choice: .constant(.weekly), automaticInstall: false,
                               version: "2.7.0", canCheck: true, showWhatsNew: {}, openReleaseNotes: {}, check: {})
                .frame(width: 440)
        case .menuBar: menuBar
        case .newItems: newItems
        case .window: window
        case .find: find
        case .scan: scan
        case .yours: yours
        case .owner: owner
        case .fixed: fixed
        }
    }

    /// A Global entry on NtfyBar's keys: asked about (saved with No App) it warns, never asked it reads as a guess.
    private func ntfyRow(_ note: String, noApp: Bool) -> some View {
        var k = KeptShortcut(combo: Self.k("hyper+c"), scope: .global, note: note)
        k.ownerUnset = noApp ? nil : true
        let other = ExternalShortcut(combo: k.combo, scope: .global, title: "Copy latest", source: .ntfyBar)
        return ShortcutRow(kept: k, conflicts: ConflictEngine.conflicts(combo: k.combo, scope: k.scope, kept: [], external: [other]),
                           indent: 12, showsAppName: true)
    }

    private var owner: some View {
        VStack(alignment: .trailing, spacing: 6) {
            card(width: 440) { ntfyRow("Copy the login code", noApp: false) }
            card(width: 220) {  // drawn: a real context menu can't be rendered offscreen
                ForEach(["Edit…", "Show Name When Used", "Not NtfyBar", "Ignore This Clash", "Belongs To", "Delete"], id: \.self) { title in
                    HStack {
                        Text(title).font(.system(size: 13))
                        Spacer()
                        if title == "Belongs To" { Image(systemName: "chevron.right").foregroundStyle(.secondary) }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 3)
                }
            }
            .padding(.trailing, 40)
        }
    }

    private var fixed: some View {
        card(width: 440) {
            ntfyRow("Copy the login code", noApp: true)
            ntfyRow("Paste the last link", noApp: false)
        }
    }

    /// A small window-like card around rows.
    private func card(width: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.vertical, 6)
            .frame(width: width)
            .foregroundStyle(Theme.look.ink)
            .background(Theme.look.window, in: RoundedRectangle(cornerRadius: PDRadius.inner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: PDRadius.inner, style: .continuous).strokeBorder(Theme.look.stroke))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    private func caption(_ text: String, _ combo: KeyCombo) -> some View {
        HStack(spacing: 6) {
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize()
            KeyCap(combo: combo)
        }
    }

    private var menuBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Spacer()
                Image(systemName: "wifi")
                Image(nsImage: StatusController.badgedIcon).renderingMode(.template)
                Text("Mon 9:41")
            }
            .font(.system(size: 13))
            .padding(.horizontal, 14)
            .frame(height: 26)
            .background(.bar)
            HStack {
                Spacer(minLength: 8)
                card(width: 330) {  // one list across apps, most used first
                    ForEach([Self.kept[0], Self.kept[2], Self.kept[1]]) { ShortcutRow(kept: $0, conflicts: [], indent: 12, showsAppName: true) }
                }
                .padding(.top, 10)
                .padding(.trailing, 16)
            }
            Spacer(minLength: 0)
            caption("Your quick-list keys", Self.k("hyper+k"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16)
                .padding(.bottom, 24)
        }
    }

    private var newItems: some View {
        card(width: 556) {  // laid out as wide as the quick list, so the rows keep their full button titles
            HStack(spacing: 8) {
                Image(systemName: "chevron.down").frame(width: 20)
                Text("Review").font(PDType.heading)
                PDPill("2 waiting", symbol: "tray.and.arrow.down", role: .turn, filled: true)
                Spacer()
                Button("Open in Window") {}.pdButton(small: true, tip: "Open Review in the Shortcuts window")
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            ForEach(Self.pending) { NewShortcutRow(pending: $0, remember: {}, ignore: { _ in }) }
            Divider().padding(.vertical, 4)
            HStack(spacing: 8) {
                PDDone("Dismissed ⇧⌘L in Terminal")
                Spacer()
                Button("Undo") {}.pdButton(.tinted, small: true, tip: "Undo the last change")
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
        }
        .scaleEffect(0.9)
        .frame(width: 500)
    }

    private var window: some View {
        VStack(spacing: 10) {
            card(width: 470) {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 3) {
                        sidebarRow("All Shortcuts", "keyboard", 3, selected: true)
                        sidebarRow("Review", "tray.and.arrow.down", 2)
                        sidebarRow("Global", "globe", 1)
                        sidebarRow("On This Mac", "desktopcomputer", 12)
                        sidebarRow("Not Used Lately", "clock.arrow.circlepath", 1)
                        Text("Apps").font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 2)
                        sidebarApp(Self.safari, 2)
                        sidebarApp(Self.mail, 1)
                        sidebarRow("Library", "books.vertical", 312)
                        sidebarRow("Ignored", "nosign", 3)
                    }
                    .font(.callout)
                    .padding(.horizontal, 10)
                    .frame(width: 170, alignment: .leading)
                    Divider()
                    VStack(alignment: .leading, spacing: 0) {
                        AppSectionHeader(scope: .app(Self.safari), count: 2)
                        ForEach(Self.kept.prefix(2)) { ShortcutRow(kept: $0, conflicts: []) }
                        AppSectionHeader(scope: .app(Self.mail), count: 1)
                        ShortcutRow(kept: Self.kept[2], conflicts: [])
                    }
                }
            }
            caption("Your window keys", Self.k("hyper+o"))
        }
        .padding(.top, 8)
    }

    private func sidebarRow(_ title: String, _ symbol: String, _ count: Int, selected: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 16)
            Text(title)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .background(selected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 4))
    }

    private func sidebarApp(_ app: AppRef, _ count: Int) -> some View {
        HStack(spacing: 6) {
            AppIconView(.app(app.bundleID), size: 16)
            Text(app.name)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }

    /// The catalogue's rows on ⇧⌘K (Finder, Terminal, Xcode): the key filter's result in the picture.
    private static let onShiftCmdK = BuiltinCatalog.all.filter { $0.combo == k("shift+cmd+k") }

    private var find: some View {
        card(width: 470) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                Text("Search shortcuts").foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 8).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
            .padding(.horizontal, 12).padding(.vertical, 6)
            HStack(spacing: 6) {
                ForEach([("⌃", false), ("⌥", false), ("⇧", true), ("⌘", true)], id: \.0) { symbol, on in
                    Toggle(symbol, isOn: .constant(on)).toggleStyle(ChipToggleStyle()).help(symbol)
                }
                Toggle("Hyper", isOn: .constant(false)).toggleStyle(ChipToggleStyle()).help("Hyper = ⌃⌥⇧⌘")
                Text("K").frame(width: 36, height: 20)
                    .background(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
                Spacer()
                Text("\(Self.onShiftCmdK.count) shortcuts on ⇧⌘K").font(.callout).foregroundStyle(.secondary)
            }
            .controlSize(.small)
            .padding(.horizontal, 12).padding(.vertical, 4)
            ForEach(Self.onShiftCmdK) { BuiltinRow(row: $0, showsIcon: true) }
            Divider().padding(.vertical, 4)
            HStack {
                Button("Find a Free Shortcut…", systemImage: "keyboard") {}.pdButton(tip: "Find keys nothing uses yet")
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 2)
        }
    }

    private var scan: some View {
        card(width: 490) {
            Text("12 shortcuts in 5 apps · 1 clash").font(.callout).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 4)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                PDPill("Clash", symbol: "exclamationmark.triangle.fill", role: .turn, iconOnly: true)
                KeyCap(combo: Self.k("opt+space"))
                Text("Launcher and Notes Helper both use it. Only one of them gets it.").font(.callout)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            Divider()
            HStack(alignment: .top, spacing: 10) {
                PDCircle(.news, icon: "desktopcomputer", size: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Read app menus too").font(PDType.heading)
                    Text("Needs Accessibility. KeyCut reads only each command's name and keys.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Allow…") {}.pdButton(.tinted, small: true, tip: "Turn on reading app menus and allow Accessibility")
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            Divider()
            AppSectionHeader(scope: .app(Self.terminal), count: 2)
            ForEach([("New Tab", "cmd+t", true), ("Split Pane", "cmd+d", false)], id: \.0) { title, keys, on in
                HStack {
                    Toggle(title, isOn: .constant(on)).help("Put it in your list")
                    Spacer()
                    KeyCap(combo: Self.k(keys))
                }
                .padding(.horizontal, 12).padding(.vertical, 2)
            }
        }
    }

    private var yours: some View {
        VStack(spacing: 12) {
            card(width: 470) {
                HStack {
                    Text("Preset")
                    Picker("Preset", selection: .constant("New to Mac")) {
                        ForEach(["Default", "New to Mac", "Only Mine"], id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .help("Switch to another preset")
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
                // A real catalogue row that New to Mac leaves hidden (Edit isn't one of its categories).
                BuiltinRow(row: BuiltinCatalog.all.first { $0.title == "Paste and Match Style" }!,
                           hidden: true, showsIcon: true, toggle: {})
                Toggle("Show its name when I press it", isOn: .constant(true))
                    .help("A small popup with the description appears for a moment each time you press it")
                    .padding(.horizontal, 12).padding(.vertical, 4)
            }
            NameHUDView(kept: Self.kept[2])
        }
        .padding(.top, 8)
    }
}
