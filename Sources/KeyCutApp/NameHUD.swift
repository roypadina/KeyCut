import AppKit
import KeyCutCore
import PadinaDesignSystem
import SwiftUI

/// "Show its name when I press it": a small popup with the shortcut's description, low on the screen with the
/// pointer, for ~1.2 s. Information only (FLW-18: nothing to act on, announced to VoiceOver). Non-activating and
/// click-through, so it never takes focus or a click; a new press replaces it, never stacks.
@MainActor
final class NameHUD {
    static let shared = NameHUD()

    static let visibleFor: TimeInterval = 1.2
    private var panel: NSPanel?
    private var hide: DispatchWorkItem?
    private var lastAnnounced = Date.distantPast

    /// Builds the panel for `k` without showing it (tests render it through this path).
    static func make(_ k: KeptShortcut) -> NSPanel {
        let host = NSHostingView(rootView: NameHUDView(kept: k))
        host.frame.size = host.fittingSize
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        p.contentView = host
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.level = .statusBar  // above full-screen apps' windows
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        return p
    }

    func show(_ k: KeptShortcut) {
        hide?.cancel()
        panel?.orderOut(nil)
        let p = Self.make(k)
        panel = p
        // The screen with the pointer, centred, in the lower third (where the system's volume HUD used to sit).
        let mouse = NSEvent.mouseLocation
        if let visible = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: visible.midX - p.frame.width / 2, y: visible.minY + visible.height * 0.18))
        }
        p.alphaValue = 1
        p.orderFrontRegardless()  // shown without activating KeyCut or taking key
        announce(k)
        let work = DispatchWorkItem { [weak self, weak p] in
            guard let p, self?.panel === p else { return }
            // A fade only, no slide or scale; with Reduce Motion it simply goes (A11Y-10).
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                p.orderOut(nil)
            } else {
                NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; p.animator().alphaValue = 0 },
                                                     completionHandler: { MainActor.assumeIsolated { p.orderOut(nil) } })
            }
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.visibleFor, execute: work)
    }

    /// VoiceOver hears the description; at most every 0.3 s when keys repeat quickly (A11Y-6).
    private func announce(_ k: KeptShortcut) {
        guard Date().timeIntervalSince(lastAnnounced) >= 0.3 else { return }
        lastAnnounced = Date()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: k.note.isEmpty ? k.combo.spoken : k.spokenName,
                                        .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
}

/// App icon (globe for Global) · description · one keycap, on the card the family's notifications use (opaque).
struct NameHUDView: View {
    let kept: KeptShortcut
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 12) {
            AppIconView(scope: kept.listScope, size: 32)
            Text(kept.note.isEmpty ? kept.combo.display : kept.spokenName)  // "Wispr Flow: Start Notetaker" with an owner
                .font(PDType.headline)
                .foregroundStyle(Theme.look.ink)
                .lineLimit(2)
                .frame(maxWidth: 360, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            KeyCap(combo: kept.combo, size: .large)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Theme.look.hero, in: RoundedRectangle(cornerRadius: PDRadius.island, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: PDRadius.island, style: .continuous)
            .strokeBorder(contrast == .increased ? Theme.look.ink : Theme.look.stroke))
        .foregroundStyle(Theme.look.ink)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
