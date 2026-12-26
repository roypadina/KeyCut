import AppKit
import OSLog
import SwiftUI
import KeyCutCore
import PadinaDesignSystem

/// Real windows from a menu-bar-only app (MBX-15): Dock icon and menu bar while one is open, back to
/// `.accessory` when the last one closes. Alert panels can't become main, so they don't count.
@MainActor
final class AccessoryWindows: NSObject, NSWindowDelegate {
    static let shared = AccessoryWindows()
    static let log = Logger(subsystem: "com.padina.keycut", category: "activation")

    func show(_ window: NSWindow) {
        Self.closeQuickList()  // a window opened from the quick list closes it right away
        SupportPanel.interrupt()  // every window opens through here: a Ko-fi card still open counts as "Ask me in 2 weeks"
        window.delegate = self
        NSApp.setActivationPolicy(.regular)
        // Forceful: a user action, and on macOS 14+ the front app can refuse the activate() request (window opens behind).
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        keepFront(window)
    }

    static func closeQuickList() { for case let panel as QuickPanel in NSApp.windows { panel.close() } }

    /// shortcut: ~0.5 s after the .accessory → .regular switch macOS hands activation back to the previous app (traced:
    /// Settings behind Ghostex, no click). Take it back once, within 1.5 s of the show, and only if there was no click or key
    /// press anywhere since (asked of the window server when activation goes, so no event monitor can lose the race: a click in
    /// Edge stole focus back, traced); drop when macOS stops. nil = Sparkle's update window.
    func keepFront(_ window: NSWindow?) {
        let shown = Date()
        var done = false
        let observer = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let elapsed = Date().timeIntervalSince(shown)
                let input = [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
                    .map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? 0
                guard !done, elapsed < 1.5, input > elapsed, NSApp.activationPolicy() == .regular, window?.isVisible ?? true else { return }
                done = true
                Self.log.notice("keepFront: took activation back from \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-", privacy: .public) \(Int(elapsed * 1000)) ms after showing \(window?.title ?? "the update window", privacy: .public)")
                NSApp.activate(ignoringOtherApps: true)
                window?.makeKeyAndOrderFront(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NotificationCenter.default.removeObserver(observer) }
    }

    /// AppController's undo stack, for the windows that list shortcuts (Settings › Ignored, Shortcuts): Edit > Undo
    /// there undoes deletes and ignores. Windows with only a form keep their own (text edits stay local to them).
    var undoManager: UndoManager?
    static let sharedUndo = NSUserInterfaceItemIdentifier("keycut.sharedUndo")

    private var ownUndo: [ObjectIdentifier: UndoManager] = [:]

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        if window.identifier == Self.sharedUndo, let undoManager { return undoManager }
        if let own = ownUndo[ObjectIdentifier(window)] { return own }
        let own = UndoManager()  // what the window would make itself without a delegate
        ownUndo[ObjectIdentifier(window)] = own
        return own
    }

    func windowWillClose(_ notification: Notification) {
        if let w = notification.object as? NSWindow { ownUndo[ObjectIdentifier(w)] = nil }
        let closing = notification.object as? NSWindow
        let others = NSApp.windows.contains { $0 !== closing && $0.isVisible && $0.canBecomeMain }
        if !others { NSApp.setActivationPolicy(.accessory) }
    }
}

/// Own Settings window (MBX-16): `SettingsLink`/`openSettings` are unreliable in a menu-bar-only app.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    static let lastPageKey = "settingsTab"
    var controller: AppController?  // set once in AppDelegate
    private var window: NSWindow?

    /// `tab`: a page's title ("Presets") to open on.
    func show(tab: String? = nil) {
        guard let controller else { return }
        if let tab { UserDefaults.standard.set(tab, forKey: Self.lastPageKey) }
        if window == nil {
            let w = Self.make(controller)
            window = w
            // Release the window on close: a kept-alive one keeps General's 2 s permission timer running.
            // Frame autosave and `settingsTab` restore the place and the page on the next open.
            Task { @MainActor [weak self] in
                for await _ in NotificationCenter.default.notifications(named: NSWindow.willCloseNotification, object: w) { break }
                self?.window = nil
            }
        }
        if let window { AccessoryWindows.shared.show(window) }
    }

    static func make(_ controller: AppController) -> NSWindow {
        let w = PDSettingsWindow.make(SettingsRoot(controller: controller), autosave: "SettingsWindow")
        w.identifier = AccessoryWindows.sharedUndo
        return w
    }
}
