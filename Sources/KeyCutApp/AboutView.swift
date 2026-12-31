import PadinaDesignSystem
import SwiftUI

/// Custom About window (the standard panel's fixed-height credits box clipped the text).
@MainActor enum AboutWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil { window = make() }
        if let window { AccessoryWindows.shared.show(window) }
    }

    static func make() -> NSWindow {
        let w = NSWindow(contentViewController: NSHostingController(rootView: AboutView()))
        w.title = "About KeyCut"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        return w
    }
}

struct AboutView: View {
    @ObservedObject private var notice = Updates.notice
    private let info = Bundle.main.infoDictionary ?? [:]

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)

            VStack(spacing: 2) {
                Text("KeyCut").font(PDType.sentence)
                Text("Version \(info["CFBundleShortVersionString"] as? String ?? "") (\(info["CFBundleVersion"] as? String ?? ""))")
                    .font(.callout)
                    .foregroundStyle(Theme.look.secondaryInk)
                Button("Check for Updates…") { Updates.check() }.disabled(!notice.canCheck).pdButton(tip: "Check for a newer version of KeyCut").padding(.top, 4)
            }

            VStack(spacing: 8) {
                Text("Made by Roy Padina").font(PDType.title)
                Text("I'm a software engineer from Israel who builds small, focused Mac tools to fix the little annoyances in my own day — then shares them free and open source.")
                Text("If this app saves you time, a coffee on Ko-fi keeps the next one coming. ☕")
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Link(destination: URL(string: "https://ko-fi.com/roypadina")!) {
                    Text("Support on Ko-fi ☕").frame(minWidth: 140)
                }
                .pdButton(.filled, tip: "Open KeyCut's Ko-fi page in your browser")

                Link(destination: URL(string: "https://github.com/roypadina/KeyCut")!) {
                    Text("GitHub").frame(minWidth: 70)
                }
                .pdButton(tip: "Open KeyCut's GitHub page in your browser")
            }

            Link("Report an issue", destination: URL(string: "https://github.com/roypadina/KeyCut/issues")!)
                .font(.callout).foregroundStyle(Theme.look.accent)
                .help("Report a problem on GitHub")

            Divider()

            VStack(spacing: 8) {
                Text("Have an idea, or want to help build it?").font(PDType.title)
                Text("Feature requests and pull requests are welcome. Ko-fi supporters go to the front of the queue.")
                    .font(.callout)
                    .foregroundStyle(Theme.look.secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Link(destination: URL(string: "https://github.com/roypadina/KeyCut/issues/new?template=feature_request.yml")!) {
                        Text("Request a feature").frame(minWidth: 120)
                    }
                    .pdButton(tip: "Suggest a feature on GitHub")

                    Link(destination: URL(string: "https://github.com/roypadina/KeyCut/blob/main/CONTRIBUTING.md")!) {
                        Text("Contribute").frame(minWidth: 90)
                    }
                    .pdButton(tip: "Read how to contribute, on GitHub")
                }
            }

            Text("© Roy Padina · MIT")
                .font(.caption)
                .foregroundStyle(Theme.look.secondaryInk)
        }
        .padding(24)
        .frame(width: 380)
        .foregroundStyle(Theme.look.ink)
        .background(Theme.look.window)
        .keycutLook()
    }
}
