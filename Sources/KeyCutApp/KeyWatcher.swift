import AppKit
import CoreGraphics
import KeyCutCore

/// The capture seam: the only code that knows how keys are seen. Everything else gets `KeyCombo`s.
/// A listen-only event tap (Input Monitoring permission): it can't change or block a key press.
@MainActor
final class KeyWatcher {
    /// Session tap: sees keys after remappers (Superkey's Hyper, Karabiner). Fallback if combos owned by another
    /// app's Carbon hotkey never show up: `.cghidEventTap`. Check with `KeyCut --probe`.
    static let tapLocation: CGEventTapLocation = .cgSessionEventTap

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let onCombo: (KeyCombo) -> Void

    /// Kept combos. A ⌥ or ⌥⇧ key press (typing a special character) is passed on only when it is one of these; the
    /// modifier-only ones are watched as gestures.
    var kept: Set<KeyCombo> = [] {
        didSet {
            guard kept != oldValue else { return }
            optionKeys = kept.filter(\.isOptionKey)
            gestures = ModifierGestures(combos: kept)
        }
    }
    fileprivate private(set) var optionKeys: Set<KeyCombo> = []
    private var gestures = ModifierGestures(combos: [])

    init(onCombo: @escaping (KeyCombo) -> Void) {
        self.onCombo = onCombo
    }

    var isRunning: Bool { tap != nil }

    /// False when macOS refuses the tap (Input Monitoring not granted).
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        // mouse-downs only cancel modifier gestures (⇧⌘-click); nothing about them is read
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue | 1 << CGEventType.flagsChanged.rawValue
                               | 1 << CGEventType.leftMouseDown.rawValue | 1 << CGEventType.rightMouseDown.rawValue
                               | 1 << CGEventType.otherMouseDown.rawValue)
        guard let tap = CGEvent.tapCreate(tap: Self.tapLocation, place: .headInsertEventTap, options: .listenOnly,
                                          eventsOfInterest: mask, callback: keyWatcherCallback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
        gestures.reset()
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        gestures.reset()  // presses were missed while off: a stale hold must not fire later
    }

    fileprivate func interrupted() { gestures.interrupt() }

    fileprivate func modifiersChanged(_ flags: UInt64) {
        guard !gestures.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let combo = gestures.modifiersChanged(to: KeyCombo.modifiers(eventFlags: flags), at: now) { onCombo(combo) }
    }

    fileprivate func deliver(_ combo: KeyCombo) {
        onCombo(combo)
    }
}

/// Runs on the main run loop (the tap's source is added there).
private func keyWatcherCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    let pass = Unmanaged.passUnretained(event)
    guard let userInfo else { return pass }
    let watcher = Unmanaged<KeyWatcher>.fromOpaque(userInfo).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { watcher.reenable() }
        return pass
    }
    let flags = event.flags
    if type == .flagsChanged {
        MainActor.assumeIsolated { watcher.modifiersChanged(flags.rawValue) }
        return pass
    }
    if type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown {
        MainActor.assumeIsolated { watcher.interrupted() }  // ⇧⌘-click is no ⌘⇧ hold
        return pass
    }
    guard type == .keyDown else { return pass }
    MainActor.assumeIsolated { watcher.interrupted() }  // that a key went down, never which: ⌘⇧S is no ⌘⇧ hold
    // Privacy: a key press without ⌘ or ⌃ is typing. Dropped before its key code is even read, except ⌥ and ⌥⇧ while
    // one of those is kept: then the code is only compared with the kept ones.
    let mods = KeyCombo.modifiers(eventFlags: flags.rawValue)
    let optionKey = KeyCombo.optionTyping.contains(mods)
    guard !mods.isDisjoint(with: [.command, .control]) || (optionKey && MainActor.assumeIsolated({ !watcher.optionKeys.isEmpty }))
    else { return pass }
    guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return pass }
    let combo = KeyCombo(keyCode: UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)), modifiers: mods)
    guard !optionKey || MainActor.assumeIsolated({ watcher.optionKeys.contains(combo) }) else { return pass }
    MainActor.assumeIsolated { watcher.deliver(combo) }
    return pass
}

/// `KeyCut --probe [seconds]`: install the same tap and print each combo it sees with the frontmost app, nothing
/// else. Shows whether combos another app owns as a global hotkey reach the tap at all.
@MainActor
enum Probe {
    static func run(seconds: TimeInterval) -> Never {
        _ = NSApplication.shared  // keeps NSWorkspace's frontmost app current
        let watcher = KeyWatcher { combo in
            print("\(combo.display)\t\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-")")
            fflush(stdout)
        }
        guard watcher.start() else {
            FileHandle.standardError.write(Data("""
                KeyCut --probe: macOS refused the event tap. Allow Input Monitoring for the app that runs this \
                command (your terminal when started from one) in System Settings > Privacy & Security.\n
                """.utf8))
            exit(1)
        }
        FileHandle.standardError.write(Data("Watching \(Int(seconds)) s (only ⌘/⌃ combos are shown)…\n".utf8))
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        watcher.stop()
        exit(0)
    }
}
