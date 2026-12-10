import AppKit
import KeyCutCore
import os

// `KeyCut --probe [seconds]`: print the combos the tap sees, then exit. Never starts the app.
if let index = CommandLine.arguments.firstIndex(of: "--probe") {
    let seconds = CommandLine.arguments.dropFirst(index + 1).first.flatMap(Double.init) ?? 20
    Probe.run(seconds: seconds)
}

// Plain AppKit entry (mac-design): the status item, panel and windows are AppKit; no SwiftUI App scene that a
// reopen could turn into an empty Settings window.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
withExtendedLifetime(delegate) { app.run() }

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: AppController?
    private var agentServer: AgentSocket.Server?
    private var status: StatusController?
    private var support: SupportPrompt?

    static var isTestRun: Bool { ProcessInfo.processInfo.environment["KEYCUT_TEST"] == "1" }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let controller = AppController()
        let status = StatusController(controller: controller)
        NSApp.mainMenu = Self.mainMenu(openQuickList: { [weak status] in status?.togglePanel() })
        let support = SupportPrompt(controller: controller)
        SettingsWindow.shared.controller = controller
        ShortcutsWindow.shared.controller = controller
        AccessoryWindows.shared.undoManager = controller.undoManager
        SupportPrompt.shared = support
        controller.onQuickListHotkey = { [weak status] in status?.togglePanel() }
        controller.onShowName = { NameHUD.shared.show($0) }
        controller.onWindowHotkey = { ShortcutsWindow.shared.show(focusSearch: true) }
        status.panel.onClose = { [weak support] in support?.quickListClosed() }
        support.start()
        self.controller = controller
        startAgentServer(controller)
        self.status = status
        self.support = support
        // Sparkle asks on the second launch before any check; never in test runs or a bare `swift run`.
        if !Self.isTestRun, Bundle.main.bundleIdentifier != nil {
            _ = Updates.controller
        }
        // Never in the headless test pipeline. Welcome: first launch only (MBX-18). The guide (or What's New) waits for it.
        guard !Self.isTestRun else { return }
        let quietLaunch = GuideLauncher.launchedAtLogin  // read while launching: the system started this one
        if !UserDefaults.standard.bool(forKey: "didShowWelcome") {
            UserDefaults.standard.set(true, forKey: "didShowWelcome")
            WelcomeWindow.show()
        }
        GuideApp.migrateLegacyState()
        GuideLauncher.start(existingInstall: false, quietLaunch: quietLaunch)  // no earlier release: every user is new
    }

    /// Opening KeyCut again (Finder, Raycast) shows the Shortcuts window: the way in when the icon is hidden (MBX-8).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { ShortcutsWindow.shared.show() }
        GuideLauncher.userOpenedApp()  // opens what a login launch held back
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.saveUsage()  // counts still waiting
        agentServer?.stop()
    }

    /// `keycut` talks to the app over a local socket; each command runs on the main actor through AppController.
    private func startAgentServer(_ controller: AppController) {
        do {
            agentServer = try AgentSocket.Server(handler: AgentExecutor.handler(AgentExecutor(controller: controller)))
        } catch {
            Logger(subsystem: "com.padina.keycut", category: "agent").error("agent socket: \(String(describing: error), privacy: .public)")
        }
    }

    @objc func showSettings() { SettingsWindow.shared.show() }
    @objc func showAbout() { AboutWindow.show() }

    /// The menu bar while a window is open (policy .regular), in the standard order (MNU-1): ⌘, ⌘Q, the editing keys
    /// text fields need (⌘C/⌘V do nothing without an Edit menu in an accessory app), and the Shortcuts window's commands.
    /// No bare ⌫ or Return equivalents: they would fire while typing (KBD-6); ⌫ in a list is `.onDeleteCommand`.
    static func mainMenu(openQuickList: @escaping () -> Void = {}) -> NSMenu {
        let main = NSMenu()
        let shortcuts = ShortcutsWindow.shared
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = menu
            main.addItem(holder)
            return menu
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command,
                  target: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = target
            return i
        }
        _ = submenu("KeyCut", [
            item("About KeyCut", #selector(showAbout)),
            .separator(),
            item("Settings…", #selector(showSettings), ","),
            .separator(),
            item("Hide KeyCut", #selector(NSApplication.hide(_:)), "h"),
            item("Quit KeyCut", #selector(NSApplication.terminate(_:)), "q")
        ])
        _ = submenu("File", [
            ClosureMenuItem("New Shortcut…") { shortcuts.present(EditorRequest()) }.withKey("n"),
            ClosureMenuItem("Find a Free Shortcut…") { if let c = shortcuts.controller { ToolWindows.showFinder(c) } },
            ClosureMenuItem("Scan This Mac…") { shortcuts.scan() },
            .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w")
        ])
        _ = submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            item("Find…", #selector(ShortcutsWindow.find(_:)), "f", target: shortcuts)
        ])
        _ = submenu("View", [
            item("Show Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.control, .command])
        ])
        _ = submenu("Shortcut", [
            item("Edit…", #selector(ShortcutsWindow.editSelected(_:)), target: shortcuts),
            item("Delete", #selector(ShortcutsWindow.deleteSelected(_:)), target: shortcuts),
            item("Show Name When Used", #selector(ShortcutsWindow.toggleShowName(_:)), target: shortcuts),
            item("Stop Ignoring", #selector(ShortcutsWindow.stopIgnoringSelected(_:)), target: shortcuts),
            .separator(),
            item("Remember…", #selector(ShortcutsWindow.rememberSelected(_:)), target: shortcuts),
            item("Dismiss", #selector(ShortcutsWindow.ignoreSelectedOnce(_:)), target: shortcuts),
            item("Ignore Forever", #selector(ShortcutsWindow.ignoreSelectedForever(_:)), target: shortcuts),
            .separator(),
            ClosureMenuItem("Open Quick List", handler: openQuickList)
        ])
        let window = submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:)))
        ])
        NSApp.windowsMenu = window
        let whatsNew = GuideLauncher.hasNews ? [ClosureMenuItem("What's New in KeyCut") { GuideWindow.showNews() }] : []
        let help = submenu("Help", [ClosureMenuItem("KeyCut Guide") { GuideWindow.showTour() }] + whatsNew
                                    + [.separator(), ClosureMenuItem("KeyCut on GitHub") { NSWorkspace.shared.open(KeyCutLinks.repo) }])
        NSApp.helpMenu = help
        return main
    }
}
