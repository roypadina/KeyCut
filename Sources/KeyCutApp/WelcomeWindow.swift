import ServiceManagement
import SwiftUI
import KeyCutCore
import PadinaDesignSystem

/// First-launch welcome (MBX-18): why the app exists, how to use it, how to get back in without the icon (MBX-8),
/// the quick-list hotkey, the login item (MBX-17) and the Input Monitoring grant (FLW-5: asked here, at first use). Shown once from AppDelegate, again from Settings > General.
@MainActor
enum WelcomeWindow {
    private static var window: NSWindow?
    static var isShowing: Bool { window?.isVisible == true }  // the support card waits while it is up

    static func show() {
        guard let controller = SettingsWindow.shared.controller else { return }
        if window?.isVisible != true {  // rebuilt each time so the permission state is current
            let w = make(controller, onDone: { window?.close() })
            window = w
            // Release the window on close so its view stops listening for app activation.
            Task { @MainActor in
                for await _ in NotificationCenter.default.notifications(named: NSWindow.willCloseNotification, object: w) { break }
                window = nil
            }
        }
        if let window { AccessoryWindows.shared.show(window) }
    }

    static func make(_ controller: AppController, onDone: @escaping () -> Void) -> NSWindow {
        let w = NSWindow(contentViewController: NSHostingController(rootView: WelcomeView(controller: controller, onDone: onDone)))
        w.title = "Welcome"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        return w
    }
}

struct WelcomeView: View {
    @ObservedObject var controller: AppController
    let onDone: () -> Void
    @State private var hint: String?
    @State private var windowHint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to KeyCut").font(PDType.sentence)
                    Text("Your own cheat sheet of the shortcuts worth remembering.")
                        .foregroundStyle(Theme.look.secondaryInk).fixedSize(horizontal: false, vertical: true)
                }
            }
            // Three steps, each with its own control on its line (MBX-18, FLW-5: the permission is asked here, at first use).
            step(1, "Let KeyCut notice shortcuts", "Only ⌘ and ⌃ combos — never your typing. Nothing leaves your Mac.") {
                if controller.inputMonitoringGranted {
                    Label { Text("Allowed") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                } else {
                    // macOS's own prompt the first time; it links to Privacy & Security > Input Monitoring.
                    Button("Allow Input Monitoring…") { controller.requestInputMonitoring() }.pdButton(.tinted, tip: "Open System Settings to let KeyCut notice the shortcuts you press")
                }
            }
            step(2, "Pick keys that open your list", hint ?? "Works from any app. There is no default.") {
                ShortcutRecorder(controller: controller, combo: $controller.preferences.quickListHotkey, hint: $hint, check: controller.hotkeyHint)
            }
            // Optional: the full window, ready to search.
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shortcuts window (optional)").font(PDType.meta).fixedSize()
                    Text(windowHint ?? "Opens it from any app, ready to search.").font(PDType.meta).foregroundStyle(Theme.look.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                ShortcutRecorder(controller: controller, combo: $controller.preferences.windowHotkey, hint: $windowHint,
                                 name: "Shortcuts-window shortcut", check: controller.windowHotkeyHint)
            }
            .padding(.leading, 30)
            // Optional; after a scan it says what was found (FLW-2: no nagging, it never comes back once skipped).
            step(3, "Find what's already on this Mac",
                 controller.hasScanned ? "\(controller.foundRows.count + controller.menuRows.count) found so far."
                     : "Lists the shortcuts your apps and macOS already use, so you can pick the ones to keep in view.") {
                Button(controller.hasScanned ? "Show" : "Scan This Mac…") {
                    if controller.hasScanned { ShortcutsWindow.shared.show(page: .found) } else { ShortcutsWindow.shared.scan(setup: true) }
                }
                .pdButton(tip: controller.hasScanned ? "Open On This Mac" : "List the shortcuts already set up on this Mac")
            }
            step(4, nil, nil) { LaunchAtLoginToggle() }
            // Selects the New to Mac preset: the basics (⌘C, ⌘V…) listed with their PC keys.
            Toggle("I'm new to the Mac. Show the basic shortcuts too.", isOn: Binding(
                get: { controller.activePreset.id == Preset.newToMacID },
                set: { controller.selectPreset($0 ? Preset.newToMacID : Preset.defaultID) }))
                .padding(.leading, 30)
            .help("Use the New to Mac preset: the basics with their PC keys")
            Text("KeyCut lives in the menu bar. A dot on its icon means shortcuts wait in Review: Remember the ones worth keeping, Ignore the rest. Icon hidden? Open KeyCut again from Applications or Raycast.")
                .foregroundStyle(Theme.look.secondaryInk).fixedSize(horizontal: false, vertical: true)
            SupportBox()
            HStack {
                Spacer()
                Button("Done", action: onDone).keyboardShortcut(.defaultAction).pdButton(.filled, tip: "Close the Welcome window (Return)")
            }
        }
        .padding(24)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Theme.look.ink)
        .background(Theme.look.window)
        .keycutLook()
        .onAppear { controller.applyWatching() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.applyWatching()  // the user may have allowed it in System Settings
        }
    }

    /// "① Title ……… [control]" with the detail under the title. Step 3 is the control alone.
    private func step(_ n: Int, _ title: String?, _ detail: String?, @ViewBuilder control: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "\(n).circle.fill").font(.title3).foregroundStyle(.tint).accessibilityLabel("Step \(n)")
            VStack(alignment: .leading, spacing: 2) {
                if let title { Text(title).font(PDType.heading) }
                if let detail {
                    Text(detail).font(PDType.meta).foregroundStyle(Theme.look.secondaryInk).fixedSize(horizontal: false, vertical: true)
                }
            }
            if title != nil { Spacer(minLength: 8) }
            control()
            if title == nil { Spacer(minLength: 0) }
        }
    }
}

/// Settings > General and the welcome window (MBX-17): user action only, status re-read on activation.
struct LaunchAtLoginToggle: View {
    var row = false  // a Settings line: a switch at the right
    @State private var status = SMAppService.mainApp.status

    var body: some View {
        Group {
            if row {
                PDToggle("Open at Login", caption: status == .notFound ? Self.notFound : "", isOn: isOn)
                    .help("Open KeyCut when you log in")
                if status == .requiresApproval { PDBlock { approve.pdButton(small: true, tip: "Open Login Items in System Settings") } }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Open at Login", isOn: isOn).help("Open KeyCut when you log in")
                    if status == .requiresApproval {
                        approve.pdButton(small: true, tip: "Open Login Items in System Settings")
                    } else if status == .notFound {
                        Text(Self.notFound).font(PDType.meta).foregroundStyle(Theme.look.secondaryInk)
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status  // the user may change it in System Settings
        }
    }

    private static let notFound = "Move KeyCut to Applications to open it at login."

    private var isOn: Binding<Bool> {
        Binding(
            get: { status == .enabled },
            set: { on in
                try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                status = SMAppService.mainApp.status
            })
    }

    private var approve: some View {
        Button("Allow in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
    }
}

/// Quiet Ko-fi box (house style H1): the app's own next step stays the primary button, so this one is quiet.
struct SupportBox: View {
    var body: some View {
        PDGroup {
            PDLine("Free and open source", caption: "If KeyCut saves you time, a coffee on Ko-fi keeps the next one coming.", strong: true) {
                Link("Support on Ko-fi ☕", destination: KeyCutLinks.koFi).pdButton(tip: "Open KeyCut's Ko-fi page in your browser")
            }
        }
    }
}
