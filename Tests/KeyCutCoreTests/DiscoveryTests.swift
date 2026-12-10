import Foundation
import Testing
@testable import KeyCutCore

@Suite("Discovery parsers")
struct DiscoveryTests {
    private func k(_ text: String) -> KeyCombo { KeyCombo(text: text)! }

    @Test("9. key equivalents: modifiers, capital = ⇧, function keys, shifted symbols, unknown → nil")
    func keyEquivalents() {
        #expect(ExternalSources.keyEquivalent("@$k") == k("shift+cmd+k"))
        #expect(ExternalSources.keyEquivalent("@~^v") == k("ctrl+opt+cmd+v"))
        #expect(ExternalSources.keyEquivalent("@K") == k("shift+cmd+k"))
        #expect(ExternalSources.keyEquivalent("^\u{F702}") == k("ctrl+left"))
        #expect(ExternalSources.keyEquivalent("@?") == k("shift+cmd+/"))
        #expect(ExternalSources.keyEquivalent("@\u{F705}") == k("cmd+f2"))
        #expect(ExternalSources.keyEquivalent("@é") == nil)
        #expect(ExternalSources.keyEquivalent("") == nil)
        #expect(ExternalSources.keyEquivalent("#k") == nil, "an unknown modifier character")
    }

    @Test("9. App Shortcuts: all apps → any-app rows; one app → its rows; ESC-separated menu paths")
    func appShortcuts() {
        let all = ExternalSources.appShortcuts(domain: "NSGlobalDomain", equivalents: ["Show Tab Bar": "@~t", "bad": 5], app: nil)
        #expect(all.count == 1 && all[0].anyApp && all[0].source == .appShortcuts && all[0].title == "Show Tab Bar")
        let notes = AppRef(bundleID: "com.apple.Notes", name: "Notes")
        let one = ExternalSources.appShortcuts(domain: notes.bundleID,
                                               equivalents: ["\u{1B}File\u{1B}Export as PDF…": "@$e"], app: notes)
        #expect(one.first?.title == "Export as PDF…" && one.first?.scope == .app(notes) && one.first?.owner == notes)
        #expect(one.first?.anyApp == false)
    }

    @Test("10. pbs: enabled with a key, switched off, no key, Shortcuts-app service")
    func services() {
        let status: [String: Any] = ["NSServicesStatus": [
            "com.example.Tool - Make GIF - makeGIF": ["key_equivalent": "@~v", "enabled_services_menu": true],
            "com.example.Tool - Off - off": ["key_equivalent": "@~o", "enabled_services_menu": false],
            "com.example.Tool - No Key - x": ["enabled_services_menu": true],
            "(null) - 5F1A-UUID - runShortcutAsService": ["key_equivalent": "@~s"]
        ]]
        let rows = ExternalSources.services(status: status)
        #expect(rows.map(\.title) == ["Make GIF", "Shortcuts app shortcut"])
        #expect(rows.allSatisfy { $0.anyApp && $0.source == .services && $0.ownerName == "Services" })
        #expect(rows.first?.combo == k("opt+cmd+v"))
        #expect(ExternalSources.services(status: ["NSServicesStatus": "broken"]).isEmpty)
        #expect(ExternalSources.services(status: [:]).isEmpty)
    }

    @Test("10. KeyboardShortcuts_ hotkeys, owned by their app, titled in words")
    func keyboardShortcuts() {
        let app = AppRef(bundleID: "com.example.chat", name: "Chat")
        let rows = ExternalSources.keyboardShortcuts(defaults: [
            "KeyboardShortcuts_toggleLauncher": #"{"carbonKeyCode":49,"carbonModifiers":2048}"#,
            "KeyboardShortcuts_unset": "0", "Other": "x"
        ], app: app)
        #expect(rows.count == 1)
        #expect(rows.first?.title == "Toggle launcher" && rows.first?.owner == app && rows.first?.source == .hotkeyApps)
        #expect(rows.first?.combo == k("opt+space"))
        #expect(ExternalSources.keyboardShortcuts(defaults: ["KeyboardShortcuts_x": 7], app: app).isEmpty)
    }

    @Test("10. Raycast: Command-49 (the one real sample); an unknown modifier word gives no row")
    func raycast() {
        let rows = ExternalSources.raycast(defaults: ["raycastGlobalHotkey": "Command-49"])
        #expect(rows.first?.combo == k("cmd+space") && rows.first?.title == "Open Raycast")
        #expect(rows.first?.owner?.bundleID == ExternalSources.raycastBundleID)
        #expect(ExternalSources.raycast(defaults: ["raycastGlobalHotkey": "Hyperspace-49"]).isEmpty)
        #expect(ExternalSources.raycast(defaults: ["raycastGlobalHotkey": "Command-x"]).isEmpty)
        #expect(ExternalSources.raycast(defaults: [:]).isEmpty)
    }

    @Test("10. Rectangle: {keyCode, modifierFlags} entries named by their key; broken entries skipped")
    func rectangle() {
        let rows = ExternalSources.rectangle(defaults: [
            "leftHalf": ["keyCode": 123, "modifierFlags": 786432],
            "broken": ["keyCode": "x"], "SUEnableAutomaticChecks": true,
            "plain": ["keyCode": 0, "modifierFlags": 0]
        ])
        #expect(rows.count == 1)
        #expect(rows.first?.title == "Left half" && rows.first?.combo == k("ctrl+opt+left"))
    }
}
