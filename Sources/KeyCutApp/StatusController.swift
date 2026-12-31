import AppKit
import Combine
import KeyCutCore

/// The status item (MBX-2): left click toggles the quick list, right/Control-click opens the menu (MBX-13).
/// A dot on the icon = new shortcuts waiting; dimmed = not watching (MBX-5).
@MainActor
final class StatusController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let controller: AppController
    private(set) var panel: QuickPanel!
    private var observation: AnyCancellable?

    init(controller: AppController) {
        self.controller = controller
        super.init()
        panel = QuickPanel(controller: controller, moreMenu: { [weak self] in self?.makeMenu(forPanel: true) ?? NSMenu() })
        item.autosaveName = "main"
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        observation = controller.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateIcon() }  // after the change lands
        }
        updateIcon()
    }

    private func updateIcon() {
        guard let button = item.button else { return }
        let waiting = controller.registry.pending.count
        button.image = waiting > 0 ? Self.badgedIcon : Self.icon
        let active = controller.preferences.watching && controller.inputMonitoringGranted
        button.appearsDisabled = !active
        let state = !active
            ? (controller.preferences.watching ? "needs Input Monitoring" : "watching paused")
            : waiting > 0 ? "\(waiting) shortcut\(waiting == 1 ? "" : "s") to review" : "watching"
        // No toolTip: on macOS 27 a status-item tooltip can stick on screen and follow the pointer (stray banner).
        button.setAccessibilityLabel("KeyCut, \(state)")
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            togglePanel()
        }
    }

    func togglePanel() {
        if panel.isVisible { panel.close(); return }
        SupportPanel.interrupt()  // KeyCut's own UI: an unanswered Ko-fi card counts as "Ask me in 2 weeks"
        controller.reloadSources()  // conflict badges reflect the other apps' current settings
        controller.applyWatching()  // a grant made in System Settings since takes effect now
        controller.supportState.quickListOpens += 1
        // Still the app the user was in: the panel never activates KeyCut. Its shortcuts are listed first.
        let front = NSWorkspace.shared.frontmostApplication
        panel.prepare(currentApp: front == .current ? nil : front?.bundleIdentifier)
        panel.present(below: item.button?.window?.frame)
    }

    // MARK: menu (MBX-11)

    private func showMenu() {
        item.menu = makeMenu()
        item.button?.performClick(nil)  // opens the menu with the right highlight
        item.menu = nil  // the next click reaches `clicked` again
    }

    /// The status menu; the panel's ⋯ shows the same one, so Settings and Quit are one click away (MBX-12).
    func makeMenu(forPanel: Bool = false) -> NSMenu {
        let menu = NSMenu()
        if SupportPanel.isShowing {  // the receipt card is mouse-only; same three answers here (MBX-22)
            menu.addItem(.sectionHeader(title: "Support KeyCut"))
            menu.addItem(action("Tip a Coffee on Ko-fi ☕", #selector(supportTip)))
            menu.addItem(action("Ask Me in 2 Weeks", #selector(supportSnooze)))
            menu.addItem(action("Don't Ask Again", #selector(supportNever)))
            menu.addItem(.separator())
        }
        menu.addItem(Self.showing(controller.preferences.quickListHotkey, on: action("Open Quick List", #selector(openPanel))))
        menu.addItem(Self.showing(controller.preferences.windowHotkey, on: action("Open Shortcuts Window", #selector(openWindow))))
        let waiting = controller.registry.pending.count
        if waiting > 0 {  // the panel's triage, keyboard-reachable from the menu too (MBX-22)
            menu.addItem(action("Review \(waiting) Shortcut\(waiting == 1 ? "" : "s")…", #selector(reviewNew)))
        }
        menu.addItem(action("New Shortcut…", #selector(newShortcut)))
        menu.addItem(action(forPanel ? "Show Ignored…" : "Ignored Shortcuts…", #selector(openIgnored)))
        menu.addItem(PresetMenu.item(controller))
        menu.addItem(SortMenu.item(controller))
        menu.addItem(action("Find a Free Shortcut…", #selector(findFree)))
        menu.addItem(action("Scan This Mac…", #selector(scanMac)))
        menu.addItem(.separator())
        let update = action(Updates.menuTitle, #selector(checkForUpdates))
        if !Updates.notice.canCheck { update.action = nil }
        menu.addItem(update)
        menu.addItem(action("Settings…", #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(action("KeyCut Guide", #selector(openGuide)))
        let allNews = action("Show All What's New Pages", #selector(openAllNews))  // hold ⌥: unreleased pages too, for review
        allNews.keyEquivalentModifierMask = .option
        allNews.isAlternate = true
        menu.addItem(allNews)
        if GuideLauncher.hasNews {
            let news = action("What's New in KeyCut", #selector(openNews))
            if GuideLauncher.hasPendingNews { news.badge = NSMenuItemBadge(string: "New") }  // waits here after a login launch
            menu.addItem(news)
        }
        menu.addItem(action("About KeyCut", #selector(openAbout)))
        menu.addItem(action("Support on Ko-fi ☕", #selector(openKoFi)))
        let preview = action("Show Support Prompt Now", #selector(previewSupport))  // hold ⌥: never recorded
        preview.keyEquivalentModifierMask = .option
        preview.isAlternate = true
        menu.addItem(preview)
        menu.addItem(.separator())
        menu.addItem(action("Quit KeyCut", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        return menu
    }

    /// A KeyCut hotkey shown as the item's key equivalent (KBD-1). Shown, not bound: the global hot key does the work.
    /// shortcut: special keys (F-keys, arrows) get no equivalent; add a key map if one is picked as a hotkey.
    static func showing(_ hotkey: KeyCombo?, on item: NSMenuItem) -> NSMenuItem {
        guard let hotkey, hotkey.keyLabel.count == 1 else { return item }
        item.keyEquivalent = hotkey.keyLabel.lowercased()
        var mask: NSEvent.ModifierFlags = []
        if hotkey.modifiers.contains(.control) { mask.insert(.control) }
        if hotkey.modifiers.contains(.option) { mask.insert(.option) }
        if hotkey.modifiers.contains(.shift) { mask.insert(.shift) }
        if hotkey.modifiers.contains(.command) { mask.insert(.command) }
        item.keyEquivalentModifierMask = mask
        return item
    }

    private func action(_ title: String, _ selector: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        menuItem.target = target ?? self
        return menuItem
    }

    @objc private func openPanel() { togglePanel() }
    @objc private func openWindow() { ShortcutsWindow.shared.show() }
    @objc private func scanMac() { ShortcutsWindow.shared.scan() }
    @objc private func reviewNew() { ShortcutsWindow.shared.show(page: .new) }
    @objc private func openIgnored() { ShortcutsWindow.shared.show(page: .ignored) }
    @objc private func newShortcut() { ShortcutsWindow.shared.present(EditorRequest()) }
    @objc private func findFree() { ToolWindows.showFinder(controller) }
    @objc private func checkForUpdates() { Updates.menuAction() }
    @objc private func openSettings() { SettingsWindow.shared.show() }
    @objc private func openGuide() { GuideWindow.showTour() }
    @objc private func openNews() { GuideWindow.showNews() }
    @objc private func openAllNews() { GuideWindow.showAllNews() }
    @objc private func openAbout() { AboutWindow.show() }
    @objc private func openKoFi() { NSWorkspace.shared.open(KeyCutLinks.koFi) }
    @objc private func previewSupport() { SupportPrompt.shared?.present(record: false) }
    @objc private func supportTip() { SupportPanel.respond(.support); SupportPanel.close() }
    @objc private func supportSnooze() { SupportPanel.respond(.snooze); SupportPanel.close() }
    @objc private func supportNever() { SupportPanel.respond(.never); SupportPanel.close() }

    /// Frame of the status item on screen, for the Ko-fi card's fly-back animation.
    var statusItemFrame: NSRect? { item.button?.window?.frame }

    // MARK: icon

    /// Template image bundled by Scripts/package_app.sh; `swift run` has no bundle resources, so it falls back to an SF Symbol.
    static let icon: NSImage = {
        let image = NSImage(named: "menubar") ?? NSImage(systemSymbolName: "command.square", accessibilityDescription: nil) ?? NSImage()
        image.isTemplate = true
        return image
    }()

    /// The same glyph with a dot cut into its top-right corner: a shape change, so it reads without colour.
    static let badgedIcon: NSImage = {
        let base = icon
        let size = base.size
        let image = NSImage(size: size, flipped: false) { rect in
            base.draw(in: rect)
            let d = rect.width * 0.42
            let dot = NSRect(x: rect.maxX - d, y: rect.maxY - d, width: d, height: d)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}

enum KeyCutLinks {
    static let koFi = URL(string: "https://ko-fi.com/roypadina")!
    static let repo = URL(string: "https://github.com/roypadina/KeyCut")!
}

/// Status menu (and the panel's ⋯) › Preset: one checked item per preset, then Edit Presets…. Two clicks from anywhere.
/// Sort Quick List: the four orders, the current one checked (the same choice as Settings › General).
@MainActor
enum SortMenu {
    static func item(_ controller: AppController) -> NSMenuItem {
        let item = NSMenuItem(title: "Sort Quick List", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Sort Quick List")
        for mode in QuickListSort.allCases {
            menu.addItem(ClosureMenuItem(mode.title, checked: controller.preferences.quickListSort == mode) {
                controller.preferences.quickListSort = mode
            })
        }
        menu.addItem(.separator())
        let counts = controller.preferences.showUsageCounts
        menu.addItem(ClosureMenuItem("Show Usage Counts", checked: counts) { controller.preferences.showUsageCounts = !counts })
        item.submenu = menu
        return item
    }
}

@MainActor
enum PresetMenu {
    static func item(_ controller: AppController) -> NSMenuItem {
        let item = NSMenuItem(title: "Preset", action: nil, keyEquivalent: "")
        item.submenu = menu(controller)
        return item
    }

    static func menu(_ controller: AppController) -> NSMenu {
        let menu = NSMenu(title: "Preset")
        for p in controller.presetState.all {
            let title = p.name + (controller.presetState.isEdited(p.id) ? " (Edited)" : "")
            menu.addItem(ClosureMenuItem(title, checked: p.id == controller.activePreset.id) { controller.selectPreset(p.id) })
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Edit Presets…") { SettingsWindow.shared.show(tab: "Presets") })
        return menu
    }
}
