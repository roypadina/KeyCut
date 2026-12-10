import Foundation
import Testing
@testable import KeyCutCore

@Suite("Key identity")
struct KeyComboTests {
    private let hyperN = KeyCombo(keyCode: 45, modifiers: .hyper)

    @Test("NtfyBar text, MaccyPlus carbon JSON, MaccyPlus rule text and symbolichotkeys mask give one identity")
    func normalization() throws {
        #expect(KeyCombo(text: "ctrl+opt+shift+cmd+c") == KeyCombo(keyCode: 8, modifiers: .hyper))
        #expect(KeyCombo(carbonKeyCode: 45, carbonModifiers: 6912) == hyperN)
        #expect(KeyCombo(text: "ctrl+opt+shift+cmd+n") == hyperN)
        #expect(ExternalSources.carbonJSON(#"{"carbonModifiers":6912,"carbonKeyCode":45}"#) == hyperN)
        // ⌃⌥⇧⌘ in NSEvent bits (0x1E0000) plus fn + numeric pad, as arrows and F-keys carry them.
        #expect(KeyCombo(keyCode: 45, eventFlags: 0x1E0000 | 0x800000 | 0x200000) == hyperN)
        #expect(KeyCombo(text: "hyper+n") == hyperN)
        #expect(KeyCombo(text: "cmd+nope") == nil)
        #expect(KeyCombo(text: "meta+c") == nil)
    }

    @Test("display uses a fixed US map and Hyper for all four modifiers")
    func display() {
        #expect(hyperN.display == "Hyper+N")
        #expect(KeyCombo(keyCode: 49, modifiers: [.command]).display == "⌘Space")
        #expect(KeyCombo(keyCode: 8, modifiers: [.control, .option, .command]).display == "⌃⌥⌘C")
        #expect(KeyCombo(keyCode: 123, modifiers: [.option, .command]).display == "⌥⌘←")
        #expect(KeyCombo(keyCode: 24, modifiers: [.command]).display == "⌘=")
    }

    @Test("only ⌘ or ⌃ combos are shortcut candidates")
    func candidates() {
        #expect(KeyCombo(keyCode: 0, modifiers: [.option]).isShortcutCandidate == false)
        #expect(KeyCombo(keyCode: 0, modifiers: [.option, .shift]).isShortcutCandidate == false)
        #expect(KeyCombo(keyCode: 0, modifiers: []).isShortcutCandidate == false)
        #expect(KeyCombo(keyCode: 0, modifiers: [.control]).isShortcutCandidate)
        #expect(KeyCombo(keyCode: 0, modifiers: [.command, .option]).isShortcutCandidate)
    }
}

@Suite("External sources")
struct ExternalSourcesTests {
    @Test("symbolichotkeys: string or bool flags, string or int parameters, unset and disabled skipped")
    func system() {
        let plist: [String: Any] = ["AppleSymbolicHotKeys": [
            "61": ["enabled": "1", "value": ["type": "standard", "parameters": ["32", "49", "786432"]]],
            "64": ["enabled": true, "value": ["parameters": [32, 49, 1048576]]],
            "218": ["enabled": false, "value": ["parameters": [65535, 65535, 0]]],
            "162": ["enabled": false, "value": ["parameters": [65535, 96, 9961472]]],
            "999": ["enabled": 1, "value": ["parameters": [65535, 45, 0x1E0000]]],
            "48": ["enabled": false]
        ]]
        let found = ExternalSources.systemHotkeys(plist: plist, defaults: [])  // plist only: the merge is in CatalogTests
        #expect(found.count == 3)
        #expect(found.contains { $0.combo == KeyCombo(keyCode: 49, modifiers: [.control, .option]) && $0.title == "Select next source in Input menu" })
        #expect(found.contains { $0.combo == KeyCombo(keyCode: 49, modifiers: [.command]) && $0.title == "Show Spotlight search" })
        #expect(found.contains { $0.combo == KeyCombo(keyCode: 45, modifiers: .hyper) && $0.title == "System shortcut #999" })
        #expect(found.allSatisfy { $0.scope == .global && $0.source == .system })
    }

    @Test("NtfyBar: enabled topics' hotkeys, labelled by display label")
    func ntfyBar() {
        let json = #"""
        {"topics":[
          {"label":"Phone codes","topic":"secret-raw-name","copyLatestHotkey":"ctrl+opt+shift+cmd+c","runLatestHotkey":null},
          {"label":"Off","enabled":false,"copyLatestHotkey":"ctrl+opt+shift+cmd+d"},
          {"label":"Bad","copyLatestHotkey":"nonsense"}
        ]}
        """#
        let found = ExternalSources.ntfyBar(configJSON: Data(json.utf8))
        #expect(found == [ExternalShortcut(combo: KeyCombo(keyCode: 8, modifiers: .hyper), scope: .global,
                                           title: "Copy latest (Phone codes)", source: .ntfyBar)])
        #expect(ExternalSources.ntfyBar(configJSON: Data("not json".utf8)).isEmpty)
    }

    @Test("MaccyPlus: global hotkeys, popup-only keys app-scoped, rule shortcuts global, mirrors and stale keys skipped")
    func maccyPlus() {
        let defaults: [String: Any] = [
            "KeyboardShortcuts_popup": #"{"carbonKeyCode":50,"carbonModifiers":4096}"#,
            "KeyboardShortcuts_pin": 0,
            "KeyboardShortcuts_runDefaultAction": #"{"carbonKeyCode":15,"carbonModifiers":256}"#,
            "KeyboardShortcuts_showRemoteClipboard": #"{"carbonKeyCode":48,"carbonModifiers":4096}"#,
            "KeyboardShortcuts_delete": #"{"carbonKeyCode":51,"carbonModifiers":2048}"#,
            "KeyboardShortcuts_action_0F0F": #"{"carbonKeyCode":45,"carbonModifiers":6912}"#,
            "actionRulesV3": [#"{"name":"Notes","enabled":false,"actions":[{"id":"x","shortcut":"ctrl+opt+shift+cmd+n"}]}"#,
                              #"{"name":"Links","actions":[{"id":"y"}]}"#],
            "unrelated": 1
        ]
        let found = ExternalSources.maccyPlus(defaults: defaults)
        #expect(found.count == 4)
        #expect(found.contains { $0.title == "Run default action" && $0.scope == .global && $0.combo == KeyCombo(keyCode: 15, modifiers: [.command]) })
        #expect(!found.contains { $0.combo.keyCode == 48 }, "showRemoteClipboard belongs to a removed feature")
        #expect(found.contains { $0.title == "Open clipboard history" && $0.scope == .global && $0.combo == KeyCombo(keyCode: 50, modifiers: [.control]) })
        #expect(found.contains { $0.title == "Delete (in popup)" && $0.scope.bundleID == ExternalSources.maccyPlusBundleID })
        #expect(found.contains { $0.title == "Rule “Notes”" && $0.scope == .global && $0.combo == KeyCombo(keyCode: 45, modifiers: .hyper) })
    }
}
