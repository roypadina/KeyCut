import AppKit
import KeyCutCore
import SwiftUI
import XCTest
@testable import KeyCutApp

/// Dev-only: renders README screenshots offscreen, with made-up data only. Skipped unless RENDER_SCREENSHOTS=<dir>.
/// Usage: RENDER_SCREENSHOTS=$PWD/docs/screenshots swift test --filter ScreenshotRenderTests
@MainActor
final class ScreenshotRenderTests: XCTestCase {
    private func render<V: View>(_ view: V, name: String, dir: String, dark: Bool = false) throws {
        // Windows draw their own background; an offscreen host doesn't, so paint the window colour behind.
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor))
            .environment(\.controlActiveState, .key))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        win.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let png = try XCTUnwrap(try capture(host).representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
    }

    /// An empty 2x (Retina) bitmap of `size` points. Offscreen windows have no screen, so
    /// `bitmapImageRepForCachingDisplay` would give 1x.
    private func blank(_ size: NSSize) throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((size.width * 2).rounded(.up)), pixelsHigh: Int((size.height * 2).rounded(.up)),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        return rep
    }

    /// The view drawn at 2x.
    private func capture(_ view: NSView) throws -> NSBitmapImageRep {
        let rep = try blank(view.bounds.size)
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    /// Draws `rep` over what is already there. `NSImageRep.draw(in:)` copies, so its transparent corners would punch holes.
    private func over(_ rep: NSImageRep, in rect: NSRect) {
        rep.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
    }

    /// `draw` (in points) into a 2x bitmap of `size` points.
    private func drawn(_ size: NSSize, _ draw: () -> Void) throws -> NSBitmapImageRep {
        let rep = try blank(size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// A factory-built window at its real size, title bar included (the frame view is drawn, not only the content).
    private func renderWindow(_ make: () -> NSWindow, name: String, dir: String) throws {
        try renderWindow(make, name: name, dir: dir, sidebar: Optional<EmptyView>.none)
    }

    private func renderWindow(_ make: () -> NSWindow, name: String, dir: String, sidebar: (some View)?) throws {
        for dark in [false, true] {
            let w = make()
            w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            for _ in 0..<3 {
                w.contentView?.layoutSubtreeIfNeeded()
                w.layoutIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            }
            let view = try XCTUnwrap(w.contentView?.superview ?? w.contentView)
            let rep = try capture(view)
            let final = try sidebar.map { try withSidebar(rep, view: view, dark: dark, sidebar: $0) } ?? rep
            let png = try XCTUnwrap(final.representation(using: .png, properties: [:]))
            let file = dark ? name.replacingOccurrences(of: ".png", with: "-dark.png") : name
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file))
        }
    }

    /// macOS 26+ draws the sidebar on Liquid Glass, which an offscreen capture leaves blank (its rows too). Draw the
    /// same sidebar view, hosted plainly, over a flat fill where the glass sidebar sits. The glass itself is not shown.
    private func withSidebar(_ base: NSBitmapImageRep, view: NSView, dark: Bool, sidebar: some View) throws -> NSBitmapImageRep {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        guard let glass = all(view).first(where: { String(describing: type(of: $0)).contains("GlassEffectView") && $0.frame.height > 200 })
        else { return base }
        let r = view.convert(glass.bounds, from: glass).insetBy(dx: 8, dy: 8)
        let list = NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height - 36)  // below the traffic lights
        // Offscreen, the sidebar material draws opaque white and the selection a black bar: a plain inset list on the
        // fill instead, with no selection (the page shows in the window title).
        let host = NSHostingView(rootView: sidebar.listStyle(.inset).scrollContentBackground(.hidden)
            .frame(width: list.width, height: list.height)
            .background(dark ? Color(white: 0.19) : Color(white: 0.94))
            .environment(\.colorScheme, dark ? .dark : .light))
        host.frame = NSRect(origin: .zero, size: list.size)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let holder = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        holder.appearance = host.appearance
        holder.contentView = host
        for _ in 0..<3 { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        let side = try capture(host)
        return try drawn(view.bounds.size) {
            // The glass sidebar's margin draws nothing offscreen: the window background goes under it.
            NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                NSColor.windowBackgroundColor.setFill()
                NSRect(origin: .zero, size: view.bounds.size).fill()
            }
            over(base, in: NSRect(origin: .zero, size: view.bounds.size))
            (dark ? NSColor(white: 0.19, alpha: 1) : NSColor(white: 0.94, alpha: 1)).setFill()
            NSBezierPath(roundedRect: r, xRadius: 14, yRadius: 14).fill()
            over(side, in: list)
        }
    }

    private var dir: String {
        get throws {
            guard let dir = ProcessInfo.processInfo.environment["RENDER_SCREENSHOTS"] else {
                throw XCTSkip("set RENDER_SCREENSHOTS=<dir> to render")
            }
            return dir
        }
    }

    /// KeyCut's own icon (a test run has no app bundle, so it would draw as a folder).
    override func setUp() {
        super.setUp()
        let icon = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../docs/AppIcon-1024.png")
        if let image = NSImage(contentsOf: icon) { NSApplication.shared.applicationIconImage = image }
    }

    /// The editor as production shows it: a sheet (title line at the top), at the view's own size.
    func test_renderEditor() throws {
        let dir = try dir
        let c = Fixture.controller(kept: Fixture.kept)
        let k = Fixture.kept[0]
        let p = PendingShortcut(combo: KeyCombo(keyCode: 32, modifiers: .hyper), app: Fixture.safari, firstSeen: Date(), lastSeen: Date())
        for dark in [false, true] {
            let suffix = dark ? "-dark.png" : ".png"
            try render(ShortcutEditorView(controller: c, combo: nil, scope: .global, onDone: {}),
                       name: "new-shortcut" + suffix, dir: dir, dark: dark)
            try render(ShortcutEditorView(controller: c, combo: k.combo, scope: k.scope, editing: k.id, note: k.note, showName: true,
                                          onDone: {}),
                       name: "edit-shortcut" + suffix, dir: dir, dark: dark)
            try render(ShortcutEditorView(controller: c, combo: p.combo, scope: .app(Fixture.safari), note: "Open the command palette",
                                          pendingID: p.id, onDone: {}),
                       name: "remember-shortcut" + suffix, dir: dir, dark: dark)
        }
    }

    /// The real panel at its computed size (prepare = what opening does), over a desktop-grey backdrop so the
    /// material reads as it would on screen.
    private func renderPanel(_ c: AppController, currentApp: String? = nil, name: String, dir: String,
                             setup: (PanelState) -> Void = { _ in }) throws {
        for dark in [false, true] {
            let panel = QuickPanel(controller: c)
            panel.prepare(currentApp: currentApp)
            setup(panel.state)
            panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let view = try XCTUnwrap(panel.contentView)
            for _ in 0..<3 {
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            }
            let rep = try capture(view)
            let size = view.bounds.size, pad: CGFloat = 16
            let out = try drawn(NSSize(width: size.width + 2 * pad, height: size.height + 2 * pad)) {
                (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.86, alpha: 1)).setFill()
                NSRect(x: 0, y: 0, width: size.width + 2 * pad, height: size.height + 2 * pad).fill()
                over(rep, in: NSRect(x: pad, y: pad, width: size.width, height: size.height))
            }
            let png = try XCTUnwrap(out.representation(using: .png, properties: [:]))
            let file = dark ? name.replacingOccurrences(of: ".png", with: "-dark.png") : name
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file))
        }
    }

    func test_renderPanel() throws {
        let dir = try dir
        let now = Date()
        let ghostex = AppRef(bundleID: "com.apple.Terminal", name: "Terminal")
        let slack = AppRef(bundleID: "com.apple.MobileSMS", name: "Messages")
        let roysState = [  // Roy's live state: 0 kept + 4 New
            PendingShortcut(combo: KeyCombo(keyCode: 37, modifiers: [.shift, .command]), app: ghostex, firstSeen: now, lastSeen: now.addingTimeInterval(-30)),
            PendingShortcut(combo: KeyCombo(keyCode: 32, modifiers: .hyper), app: ghostex, firstSeen: now, lastSeen: now.addingTimeInterval(-90), count: 3),
            PendingShortcut(combo: KeyCombo(keyCode: 1, modifiers: [.control, .option, .command]), app: slack, firstSeen: now, lastSeen: now.addingTimeInterval(-200)),
            PendingShortcut(combo: KeyCombo(keyCode: 8, modifiers: .hyper), app: ShortcutSource.ntfyBar.app, firstSeen: now,
                            lastSeen: now.addingTimeInterval(-400), owner: .ntfyBar, ownerNote: "Copy latest (Login codes)")
        ]
        try renderPanel(Fixture.controller(), name: "panel-empty.png", dir: dir)
        try renderPanel(Fixture.controller(pending: roysState), name: "panel-new-only.png", dir: dir)
        try renderPanel(Fixture.controller(pending: roysState), name: "panel-remember-inline.png", dir: dir) { s in
            s.reviewExpanded = true  // the inline editor sits under its row
            s.editingID = roysState[1].id
            s.selection = .pending(roysState[1].id)
            s.draftNote = "Open the command palette"
            s.draftScope = .app(ghostex)
        }
        let three = [Fixture.kept[0], Fixture.kept[1], Fixture.kept[2]]
        // Review with 5 waiting: one folded row when the panel opens; expanded, the 3 newest and "+2 more"
        let fiveWaiting = [(32, "com.apple.Terminal", "Terminal"), (8, "com.apple.MobileSMS", "Messages"), (1, "com.apple.Notes", "Notes"),
                           (37, "com.apple.Safari", "Safari"), (40, "com.apple.mail", "Mail")].enumerated().map { i, entry in
            PendingShortcut(combo: KeyCombo(keyCode: UInt16(entry.0), modifiers: i % 2 == 0 ? .hyper : [.shift, .command]),
                            app: AppRef(bundleID: entry.1, name: entry.2), firstSeen: now, lastSeen: now.addingTimeInterval(Double(-60 * (i + 1))),
                            count: i == 0 ? 3 : 1)
        }
        try renderPanel(Fixture.controller(kept: three, pending: fiveWaiting), name: "panel-review-collapsed.png", dir: dir)
        try renderPanel(Fixture.controller(kept: three, pending: fiveWaiting), name: "panel-review-expanded.png", dir: dir) {
            $0.reviewExpanded = true
        }
        try renderPanel(Fixture.controller(kept: three), currentApp: "com.apple.Safari", name: "panel-3.png", dir: dir)
        let sixtyNew = [PendingShortcut(combo: KeyCombo(keyCode: 32, modifiers: .hyper), app: ghostex, firstSeen: now, lastSeen: now)]
        try renderPanel(Fixture.controller(kept: Fixture.sixty, pending: sixtyNew), currentApp: "com.apple.mail", name: "panel-60.png", dir: dir) { s in
            s.selection = QuickListRows.flat(KeptGroups.make(kept: Fixture.sixty, currentApp: "com.apple.mail"), .mostUsed,
                                             order: QuickListOrder(), usage: [:])[1].rowID
        }
        try renderPanel(Fixture.controller(kept: Fixture.sixty), name: "panel-search.png", dir: dir) { $0.search = "hyper+c" }
        // nine kept (the row needs at least eight), one not pressed in months: the day's row is the last section
        try renderPanel(Fixture.controller(kept: Array(Fixture.withStale.prefix(8)) + [Fixture.withStale[12]]),
                        name: "panel-stale.png", dir: dir)
        // two kept results and a Built-in section ("show": Mail's "Show the sender's other mail" and others, then hidden rows)
        try renderPanel(Fixture.controller(kept: Fixture.kept), currentApp: "com.apple.finder", name: "panel-search-builtin.png", dir: dir) {
            $0.search = "show"
        }
        try renderPanel(Fixture.controller(kept: Fixture.kept), name: "panel-no-match.png", dir: dir) { $0.search = "sla" }
        try renderPanel(Fixture.controller(kept: Fixture.sixty), name: "panel-filter-app.png", dir: dir) { $0.filter = .app("com.apple.Notes") }
        // A key search for ⌘K ("=⌘K"): your entry, the waiting press, every built-in row on ⌘K (hidden ones labelled)
        // sorted by Uses: your shortcuts and the shown built-in rows mixed, each with its count and last use
        UserDefaults.standard.set(ShortcutsView.Sort.used.rawValue, forKey: "shortcutsSort")
        try renderWindow({ ShortcutsWindow.make(controller: Fixture.sorted(), model: ShortcutsModel(page: .all)) },
                         name: "window-all-uses.png", dir: dir)
        UserDefaults.standard.removeObject(forKey: "shortcutsSort")
        let cmdK = KeyCombo(keyCode: 2, modifiers: [.shift, .command])  // ⇧⌘D: not built in for Notes, so a press there waits in New
        let messages = AppRef(bundleID: "com.apple.MobileSMS", name: "Messages")
        let keysKept = Fixture.kept + [KeptShortcut(combo: cmdK, scope: .app(messages), note: "Show the details", useCount: 9)]
        let keysPending = [PendingShortcut(combo: cmdK, app: AppRef(bundleID: "com.apple.Notes", name: "Notes"), firstSeen: now,
                                           lastSeen: now, count: 2)]
        try renderPanel(Fixture.controller(kept: keysKept, pending: keysPending), name: "panel-search-keys.png", dir: dir) {
            $0.search = ShortcutQuery.text(for: cmdK)
        }
        // The key filter bar: ⇧⌘ and the K key picked (the same rows as "=⇧⌘K"), then ⌘ alone
        try renderPanel(Fixture.controller(kept: keysKept, pending: keysPending), name: "panel-key-filter.png", dir: dir) {
            $0.keyFilter = KeyFilter(modifiers: [.shift, .command], keyCode: 2)
        }
        try renderPanel(Fixture.controller(kept: Fixture.kept), name: "panel-key-filter-cmd.png", dir: dir) {
            $0.keyFilter = KeyFilter(modifiers: .command)
        }
        let newToMac = Fixture.controller(kept: three)
        newToMac.selectPreset(Preset.newToMacID)
        try renderPanel(newToMac, currentApp: "com.apple.finder", name: "panel-new-to-mac.png", dir: dir)
        let noAccess = Fixture.controller(kept: three)
        noAccess.isWatching = false
        noAccess.inputMonitoringGranted = false
        try renderPanel(noAccess, name: "panel-no-permission.png", dir: dir)
        try renderPanel(Fixture.controller(kept: three, pending: Array(roysState.dropFirst())), name: "panel-undo.png", dir: dir) {
            $0.undoText = "Dismissed ⇧⌘L in Terminal"
        }
        try renderPanel(Fixture.controller(kept: three, pending: Array(roysState.dropFirst())), name: "panel-undo-long.png", dir: dir) {
            $0.undoText = "Deleted “Paste the plain text of the last copied item into the front window without any of its formatting or links, then move the pointer back where it was, keep the clipboard history unchanged and say aloud what was pasted so that nothing is lost on the way”"
        }
        // Sort Quick List: Most Used mixes your rows and shown built-in ones across apps; Manual by App, your app order
        try renderPanel(Fixture.sorted(), currentApp: "com.apple.Safari", name: "panel-sort-most-used.png", dir: dir)
        let byApp = Fixture.sorted()
        byApp.preferences.quickListSort = .manualByApp
        byApp.quickListOrder.apps = ["app:com.apple.finder", "global", "category:general"]
        try renderPanel(byApp, currentApp: "com.apple.Safari", name: "panel-sort-by-app.png", dir: dir)
    }

    func test_renderOther() throws {
        let dir = try dir
        let c = Fixture.controller(kept: Fixture.kept)
        let noAccess = Fixture.controller()
        noAccess.isWatching = false
        noAccess.inputMonitoringGranted = false
        let width = SettingsLayoutMetrics.windowWidth
        c.registry.ignored += [IgnoredCombo(combo: KeyCombo(keyCode: 32, modifiers: .hyper), app: Fixture.safari),
                               IgnoredCombo(combo: KeyCombo(keyCode: 2, modifiers: [.control, .option, .command]))]
        for dark in [false, true] {
            let suffix = dark ? "-dark.png" : ".png"
            try render(GeneralSettingsView(controller: c).frame(width: width, height: 600), name: "settings-general" + suffix, dir: dir, dark: dark)
            try render(IgnoredSettingsView(controller: c).frame(width: width, height: 480), name: "settings-ignored" + suffix, dir: dir, dark: dark)
            try render(SourcesSettingsView(controller: c).frame(width: width, height: 520), name: "settings-sources" + suffix, dir: dir, dark: dark)
            let presets = Fixture.controller(kept: Fixture.kept)
            presets.duplicatePreset(Preset.defaultID, name: "Coding")
            presets.setShown(category: BuiltinCatalog.edit, true)
            presets.setShown(category: "terminal", true)
            presets.editPreset("Apps") { $0.apps = [BuiltinCatalog.terminalID, BuiltinCatalog.xcodeID] }
            try render(PresetsSettingsView(controller: presets).frame(width: width, height: 600), name: "settings-presets" + suffix, dir: dir, dark: dark)
        }
        try renderWindow({ WelcomeWindow.make(noAccess, onDone: {}) }, name: "welcome.png", dir: dir)
        try renderWindow({ AboutWindow.make() }, name: "about.png", dir: dir)
        // Every tour and news page (NEXT ones too): README names here, and by id into $RENDER_GUIDE for review.
        let guideDir = ProcessInfo.processInfo.environment["RENDER_GUIDE"]
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("guide-renders/KeyCut").path
        try FileManager.default.createDirectory(atPath: guideDir, withIntermediateDirectories: true)
        for (i, page) in GuideApp.tour.enumerated() {
            try renderWindow({ GuideWindow.make(pages: GuideApp.tour, page: i) }, name: "guide-\(i + 1).png", dir: dir)
            try renderWindow({ GuideWindow.make(pages: GuideApp.tour, page: i) }, name: "tour-\(page.id).png", dir: guideDir)
        }
        // A made-up single news page (review folder only): badge, changed line, Show in Guide, All Release Notes.
        let sample = GuidePage(news: "sample", introduced: "0.1.0", updated: "0.2.0", changed: "The key filter is now a bar under the search field.",
                               title: "Filter by keys", text: "Pick ⌃ ⌥ ⇧ ⌘ and a key to see everything on them, with a count.",
                               picture: "The key filter bar.", art: .find, guide: "find")
        try renderWindow({ GuideWindow.make(pages: [sample], labels: [GuidePageLabel(badge: "Updated in 0.2.0", changed: sample.changed)],
                                            isNews: true, title: "What's New in KeyCut") }, name: "news-sample.png", dir: guideDir)
        for (i, page) in GuideApp.news.enumerated() {
            try renderWindow({ GuideWindow.make(pages: GuideApp.news, isNews: true, page: i, title: "What's New in KeyCut") },
                             name: "news-\(page.id).png", dir: guideDir)
        }
        let stats = SupportStats(opens: 64, kept: 18, uses: 412)
        try render(SupportPromptView(stats: stats, settled: true), name: "support-card-light.png", dir: dir)
        try render(SupportPromptView(stats: stats, settled: true), name: "support-card-dark.png", dir: dir, dark: true)
    }

    func test_renderShortcutsWindow() throws {
        let dir = try dir
        let pending = [
            PendingShortcut(combo: KeyCombo(keyCode: 32, modifiers: .hyper), app: AppRef(bundleID: "com.apple.Terminal", name: "Terminal"),
                            firstSeen: Date(), lastSeen: Date().addingTimeInterval(-120), count: 3),
            PendingShortcut(combo: KeyCombo(keyCode: 8, modifiers: .hyper), app: ShortcutSource.ntfyBar.app, firstSeen: Date(),
                            lastSeen: Date().addingTimeInterval(-900), owner: .ntfyBar, ownerNote: "Copy latest (Login codes)")
        ]
        let full = Fixture.controller(kept: Fixture.sixty, pending: pending)
        full.registry.ignored += [IgnoredCombo(combo: KeyCombo(keyCode: 37, modifiers: [.shift, .command]), app: AppRef(bundleID: "com.apple.Terminal", name: "Terminal")),
                                  IgnoredCombo(combo: KeyCombo(keyCode: 2, modifiers: [.control, .option, .command])),
                                  IgnoredCombo(combo: KeyCombo(keyCode: 32, modifiers: .hyper), app: Fixture.safari)]
        let small = Fixture.controller(kept: Fixture.kept, pending: pending)
        small.registry.ignored = full.registry.ignored
        let cases: [(String, AppController, SidebarPage)] = [
            ("window-all-60", full, .all), ("window-app", full, .app("com.apple.mail")), ("window-new", full, .new),
            ("window-ignored", small, .ignored),  // a short app list, so the sidebar's bottom Ignored section is in view
            ("window-found", small, .found), ("window-hidden", small, .hidden),
            ("window-stale", Fixture.controller(kept: Fixture.withStale), .stale),
            ("window-empty", Fixture.controller(), .all)
        ]
        // sorted by Uses: your shortcuts and the shown built-in rows mixed, each with its count and last use
        UserDefaults.standard.set(ShortcutsView.Sort.used.rawValue, forKey: "shortcutsSort")
        try renderWindow({ ShortcutsWindow.make(controller: Fixture.sorted(), model: ShortcutsModel(page: .all)) },
                         name: "window-all-uses.png", dir: dir)
        UserDefaults.standard.removeObject(forKey: "shortcutsSort")
        let cmdK = KeyCombo(keyCode: 2, modifiers: [.shift, .command])  // ⇧⌘D: not built in for Notes, so a press there waits in New
        let keys = Fixture.controller(kept: Fixture.kept + [KeptShortcut(combo: cmdK, scope: .app(AppRef(bundleID: "com.apple.MobileSMS", name: "Messages")),
                                                                         note: "Show the details", useCount: 9)],
                                      pending: [PendingShortcut(combo: cmdK, app: AppRef(bundleID: "com.apple.Notes", name: "Notes"),
                                                                firstSeen: Date(), lastSeen: Date(), count: 2)])
        let keysModel = ShortcutsModel(page: .all)
        keysModel.search = ShortcutQuery.text(for: cmdK)
        try renderWindow({ ShortcutsWindow.make(controller: keys, model: keysModel) }, name: "window-search-keys.png", dir: dir,
                         sidebar: ShortcutsSidebar(controller: keys, model: ShortcutsModel(page: .app("-"))))
        let barModel = ShortcutsModel(page: .all)
        barModel.keyFilter = KeyFilter(modifiers: [.shift, .command], keyCode: 2)
        try renderWindow({ ShortcutsWindow.make(controller: keys, model: barModel) }, name: "window-key-filter.png", dir: dir,
                         sidebar: ShortcutsSidebar(controller: keys, model: ShortcutsModel(page: .app("-"))))
        try renderWindow({
            let w = ShortcutsWindow.make(controller: keys, model: barModel)
            w.setContentSize(ShortcutsWindow.minSize)
            return w
        }, name: "window-key-filter-min.png", dir: dir, sidebar: ShortcutsSidebar(controller: keys, model: ShortcutsModel(page: .app("-"))))
        // Scan This Mac: setup mode with clashes and three apps' menus; and the never-scanned state
        let scanned = Fixture.controller(kept: Fixture.kept)
        scanned.setMenuCache(Fixture.menus)
        let setup = ShortcutsModel(page: .found)
        setup.setupMode = true
        try renderWindow({ ShortcutsWindow.make(controller: scanned, model: setup) }, name: "window-setup.png", dir: dir,
                         sidebar: ShortcutsSidebar(controller: scanned, model: ShortcutsModel(page: .app("-"))))
        let empty = AppController(store: nil, preferences: KeyCutPreferences(), sourceReader: { _ in [:] }, startsServices: false)
        empty.isInstalled = { _ in true }
        try renderWindow({ ShortcutsWindow.make(controller: empty, model: ShortcutsModel(page: .found)) }, name: "window-scan-first.png",
                         dir: dir, sidebar: ShortcutsSidebar(controller: empty, model: ShortcutsModel(page: .app("-"))))
        HiddenPage.startExpanded = [BuiltinCatalog.general]  // one render with General open
        try renderWindow({ ShortcutsWindow.make(controller: small, model: ShortcutsModel(page: .hidden)) },
                         name: "window-hidden-general.png", dir: dir,
                         sidebar: ShortcutsSidebar(controller: small, model: ShortcutsModel(page: .app("-"))))
        HiddenPage.startExpanded = []  // the default: every group closed
        for (name, c, page) in cases {
            let model = ShortcutsModel(page: page)
            let sidebar = ShortcutsSidebar(controller: c, model: ShortcutsModel(page: .app("-")))  // see withSidebar
            try renderWindow({ ShortcutsWindow.make(controller: c, model: model) }, name: "\(name).png", dir: dir, sidebar: sidebar)
            try renderWindow({
                let w = ShortcutsWindow.make(controller: c, model: model)
                w.setContentSize(ShortcutsWindow.minSize)
                return w
            }, name: "\(name)-min.png", dir: dir, sidebar: sidebar)
        }
    }

    /// The name popup as it appears on a press, light and dark, over a desktop-grey backdrop.
    func test_renderNameHUD() throws {
        let dir = try dir
        let cases = [("name-hud", KeptShortcut(combo: KeyCombo(keyCode: 46, modifiers: [.control, .option, .command]),
                                               scope: .app(AppRef(bundleID: "com.apple.mail", name: "Mail")), note: "Toggle mute in a call")),
                     ("name-hud-global", KeptShortcut(combo: KeyCombo(keyCode: 8, modifiers: .hyper), scope: .global,
                                                      note: "Copy the login code from my phone"))]
        for (name, k) in cases {
            for dark in [false, true] {
                let p = NameHUD.make(k)
                p.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let view = try XCTUnwrap(p.contentView)
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                let rep = try capture(view)
                let size = view.bounds.size, pad: CGFloat = 24
                let out = try drawn(NSSize(width: size.width + 2 * pad, height: size.height + 2 * pad)) {
                    (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.86, alpha: 1)).setFill()
                    NSRect(x: 0, y: 0, width: size.width + 2 * pad, height: size.height + 2 * pad).fill()
                    over(rep, in: NSRect(x: pad, y: pad, width: size.width, height: size.height))
                }
                try XCTUnwrap(out.representation(using: .png, properties: [:]))
                    .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + (dark ? "-dark.png" : ".png")))
            }
        }
    }

    func test_renderFinder() throws {
        let dir = try dir
        let c = Fixture.controller(kept: Fixture.kept)
        let finder = { (view: FreeShortcutView) in ToolWindows.make("Find a Free Shortcut", view, min: NSSize(width: 640, height: 400)) }
        try renderWindow({ finder(FreeShortcutView(controller: c, selected: 8)) }, name: "finder.png", dir: dir)
        try renderWindow({ finder(FreeShortcutView(controller: c, modifiers: [.command])) }, name: "finder-standard.png", dir: dir)
        try renderWindow({ finder(FreeShortcutView(controller: c, word: "clipboard", selected: 37)) }, name: "finder-memorable.png", dir: dir)
    }
}
