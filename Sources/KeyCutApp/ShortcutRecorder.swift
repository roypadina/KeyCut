import AppKit
import KeyCutCore
import SwiftUI

/// Records a key combination into `combo`. Click, then press the keys. Esc cancels, Delete removes it.
/// A local key monitor swallows the keys, so ⌘Q / ⌘W can't trigger menu items while recording. KeyCut's own
/// hot key is paused meanwhile (`isRecordingHotkey`), so pressing it is captured instead of opening the list.
/// `check` runs on the new combo and returns a hint to show (a clash is shown, not blocked).
struct ShortcutRecorder: View {
    @ObservedObject var controller: AppController
    @Binding var combo: KeyCombo?
    @Binding var hint: String?
    var name = "Quick-list shortcut"
    var check: (KeyCombo) -> String? = { _ in nil }
    @State private var monitor: Any?
    @State private var recording = false
    @State private var held = KeyCombo.Modifiers()

    var body: some View {
        HStack(spacing: 4) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(label)
                    .foregroundStyle(recording || combo == nil ? Theme.look.secondaryInk : Theme.look.ink)
                    .frame(minWidth: 120)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(name)
            .accessibilityValue(label)
            .overlay {
                if recording {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .help(recording ? "Press the keys now (Esc cancels)" : "Record a shortcut: click, then press the keys")

            Button("Remove Shortcut", systemImage: "xmark.circle.fill") {
                stop()
                combo = nil
                hint = nil
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(.secondary)
            .buttonStyle(.borderless)
            .help("Remove shortcut")
            .opacity(combo == nil || recording ? 0 : 1)
            .disabled(combo == nil || recording)
            .accessibilityHidden(combo == nil || recording)
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if recording { stop() }
        }
    }

    private var label: String {
        guard recording else { return combo?.display ?? "Record Shortcut" }
        return held.isEmpty ? "Type shortcut…" : KeyCombo(keyCode: 0, modifiers: held).modifierLabels.joined() + "…"
    }

    private func start() {
        controller.reloadSources()  // the conflict check needs the other apps' current shortcuts
        controller.isRecordingHotkey = true
        recording = true
        hint = nil
        removeMonitor()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            MainActor.assumeIsolated {
                if event.type == .flagsChanged {
                    held = KeyCombo.modifiers(eventFlags: UInt64(event.modifierFlags.rawValue))
                } else {
                    handle(event)
                }
            }
            return nil
        }
    }

    private func stop() {
        removeMonitor()
        if recording {
            recording = false
            controller.isRecordingHotkey = false
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        held = []
    }

    private func handle(_ event: NSEvent) {
        let pressed = KeyCombo(keyCode: event.keyCode, eventFlags: UInt64(event.modifierFlags.rawValue))
        if event.keyCode == 0x35, pressed.modifiers.isEmpty {  // Esc
            stop()
            return
        }
        if pressed.modifiers.isEmpty, [0x33, 0x75].contains(event.keyCode) {  // Delete / Forward Delete
            stop()
            combo = nil
            hint = nil
            return
        }
        guard pressed.isShortcutCandidate else {
            NSSound.beep()
            hint = "Use ⌘ or ⌃ with the key (Hyper works too)."
            return
        }
        stop()  // re-enables the hot key, then a new one registers
        combo = pressed
        hint = check(pressed)
    }
}

extension AppController {
    /// The quick-list hotkey's check: anything else that already uses the combo globally.
    func hotkeyHint(_ combo: KeyCombo) -> String? { hint(combo, recording: Self.quickListTitle) }

    /// The Shortcuts-window hotkey's check (the quick-list hotkey counts as a clash here, and the other way round).
    func windowHotkeyHint(_ combo: KeyCombo) -> String? { hint(combo, recording: Self.windowTitle) }

    private func hint(_ combo: KeyCombo, recording title: String) -> String? {
        let clashes = hotkeyConflicts(combo, recording: title)
        return clashes.isEmpty ? nil
            : "\(combo.display) is also used by \(clashes.map(\.title).joined(separator: "; ")). Record a different one, or keep it if that's intended."
    }
}
