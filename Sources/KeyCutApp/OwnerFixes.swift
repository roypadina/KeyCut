import AppKit
import KeyCutCore
import SwiftUI

/// Correcting a row's app, for the quick list's menu, the window's menus and the editor: one list, so they can't drift.
struct OwnerFix: Identifiable {
    var title: String
    var checked = false
    let run: @MainActor () -> Void
    var id: String { title }
}

extension AppController {
    /// "Not NtfyBar" (while it shows as a guess) and Ignore / Stop Ignoring This Clash.
    func clashFixes(_ k: KeptShortcut) -> [OwnerFix] {
        var out: [OwnerFix] = []
        let shown = conflicts(for: k)
        if case .owner = ClashBadge(shown, for: k), k.ownerUnset == true, k.scope == .global {
            out.append(OwnerFix(title: "Not \(DuplicateBadge.ownerName(shown))") { [weak self] in self?.chooseOwner(k.id, nil) })
        }
        if isClashIgnored(k) {
            out.append(OwnerFix(title: "Stop Ignoring This Clash") { [weak self] in self?.setClashIgnored(k, false) })
        } else if ClashBadge(shown, for: k) != .none, shown.contains(where: { $0.source != nil }) {
            out.append(OwnerFix(title: "Ignore This Clash") { [weak self] in self?.setClashIgnored(k, true) })
        }
        return out
    }

    /// Belongs To (Global entries only): No App, the apps on the same keys first, then the known ones.
    func ownerChoices(_ k: KeptShortcut) -> [OwnerFix] {
        guard k.scope == .global else { return [] }
        let onKeys = ignorableClashes(k).compactMap { c in
            c.bundleID.map { AppRef(bundleID: $0, name: c.owner ?? AppDisplayNames.name($0)) }
        }
        var seen = Set<String>()
        let apps = (onKeys + [k.owner].compactMap { $0 } + knownApps).filter { seen.insert($0.bundleID).inserted }
        return [OwnerFix(title: "No App", checked: k.owner == nil && k.ownerUnset != true) { [weak self] in self?.chooseOwner(k.id, nil) }]
            + apps.map { app in
                OwnerFix(title: app.name, checked: k.owner?.bundleID == app.bundleID) { [weak self] in self?.chooseOwner(k.id, app) }
            }
    }
}

/// The window's context-menu form of the fixes.
struct OwnerMenuItems: View {
    @ObservedObject var controller: AppController
    let kept: KeptShortcut

    var body: some View {
        ForEach(controller.clashFixes(kept)) { fix in Button(fix.title) { fix.run() } }
        let choices = controller.ownerChoices(kept)
        if !choices.isEmpty {
            Menu("Belongs To") {
                ForEach(choices) { c in Toggle(c.title, isOn: Binding(get: { c.checked }, set: { _ in c.run() })) }
            }
        }
    }
}
