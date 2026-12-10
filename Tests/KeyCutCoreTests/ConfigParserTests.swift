import Foundation
import Testing
@testable import KeyCutCore

/// Made-up lines in the shapes real config files use (shapes checked against files on a Mac and the tools' docs).
@Suite("Config file parsers")
struct ConfigParserTests {
    private func k(_ t: String) -> KeyCombo { KeyCombo(text: t)! }

    @Test("Key words: plain, wrapped, named; hex gives nothing")
    func keys() {
        #expect(ExternalSources.configKey("[") == 33)
        #expect(ExternalSources.configKey("]") == 30)
        #expect(ExternalSources.configKey("[Slash]") == 44)
        #expect(ExternalSources.configKey("KeyK") == 40)
        #expect(ExternalSources.configKey("key_k") == 40)
        #expect(ExternalSources.configKey("digit_1") == 18)
        #expect(ExternalSources.configKey("bracket_left") == 33)
        #expect(ExternalSources.configKey("delete") == 117)
        #expect(ExternalSources.configKey("backspace") == 51)
        #expect(ExternalSources.configKey("0x2C") == nil)
        #expect(ExternalSources.configKey("numpad_add") == nil)
    }

    @Test("skhd: default-mode hotkeys only, titled by the program")
    func skhd() {
        let text = """
        # window focus
        cmd - return : /Applications/Example.app/Contents/MacOS/example --new
        ctrl + alt - delete : tool --wipe
        hyper - k -> : open -a Notes
        shift + alt - h : yabai -m window --focus west
        ctrl + cmd - 0x2C : tool
        fn - a : tool
        cmd - n [ "example" : tool ]
        :: resize @ : tool
        resize < h : tool
        ctrl - x ; resize

        """
        let rows = ExternalSources.skhd(text: text)
        #expect(rows.map(\.combo) == [k("cmd+return"), k("ctrl+opt+forwarddelete"), k("hyper+k")])
        #expect(rows.map(\.title) == ["Runs example", "Runs tool", "Runs open"])
        #expect(rows.allSatisfy { $0.scope == .global && $0.source == .skhd })
    }

    @Test("Karabiner: selected profile, ⌘ or ⌃ in mandatory, no app conditions")
    func karabiner() throws {
        let manip: (String, [String]) -> [String: Any] = { key, mods in
            ["type": "basic", "from": ["key_code": key, "modifiers": ["mandatory": mods, "optional": ["any"]]],
             "to": [["key_code": "a"]]]
        }
        let root: [String: Any] = ["profiles": [
            ["name": "Other", "selected": false, "complex_modifications": ["rules": [
                ["description": "Unused profile", "manipulators": [manip("u", ["command"])]]]]],
            ["name": "Default", "selected": true, "complex_modifications": ["rules": [
                ["description": "Open launcher", "manipulators": [manip("spacebar", ["left_command", "option"])]],
                ["description": "Caps to escape", "manipulators": [manip("caps_lock", [])]],
                ["description": "Shift arrows", "manipulators": [manip("h", ["shift"])]],
                ["description": "Fn keys", "manipulators": [manip("j", ["fn", "control"])]],
                ["description": "Only in one app", "manipulators": [
                    manip("k", ["control"]).merging(["conditions": [["type": "frontmost_application_if",
                                                                      "bundle_identifiers": ["^com\\.example\\."]]]]) { $1 }]],
                ["description": "Forward delete", "manipulators": [manip("delete_forward", ["control"])]]
            ]]]
        ]]
        let rows = ExternalSources.karabiner(json: try JSONSerialization.data(withJSONObject: root))
        #expect(rows.map(\.combo) == [k("opt+cmd+space"), k("ctrl+forwarddelete")])
        #expect(rows.map(\.title) == ["Open launcher", "Forward delete"])
        #expect(rows.allSatisfy { $0.scope == .global && $0.source == .karabiner })
        #expect(ExternalSources.karabiner(json: Data("not json".utf8)).isEmpty)
    }

    @Test("VS Code: comments and trailing commas, removals and chords skipped, scope = the app")
    func vsCode() {
        let app = AppRef(bundleID: "com.example.editor", name: "Editor")
        let text = """
        // Place your key bindings in this file to override the defaults
        [
            { "key": "cmd+shift+k", "command": "editor.action.deleteLines", "when": "textInputFocus" }, // trailing note
            /* block
               comment */
            { "key": "ctrl+[", "command": "workbench.action.navigateBack" },
            { "key": "cmd+[KeyJ]", "command": "workbench.action.togglePanel", "when": "resourceScheme == 'http://x'" },
            { "key": "cmd+shift+k", "command": "-editor.action.deleteLines" },
            { "key": "cmd+k cmd+c", "command": "editor.action.addCommentLine" },
            { "key": "alt+left", "command": "cursorWordLeft" },
            { "key": "cmd+d", "command": "" },
        ]
        """
        let rows = ExternalSources.vsCode(jsonc: text, app: app)
        #expect(rows.map(\.combo) == [k("cmd+shift+k"), k("ctrl+["), k("cmd+j")])
        #expect(rows.map(\.title) == ["Delete lines", "Navigate back", "Toggle panel"])
        #expect(rows.allSatisfy { $0.scope == .app(app) && $0.owner == app && $0.source == .vsCode })
        #expect(ExternalSources.vsCode(jsonc: "{ broken", app: app).isEmpty)
    }

    @Test("Ghostty: global: prefix, = as a key, sequences and unbinds skipped")
    func ghostty() {
        let app = AppRef(bundleID: ExternalSources.ghosttyBundleID, name: "Ghostty")
        let text = """
        font-size = 13
        # keybind = super+x=close_surface
        keybind = global:super+shift+t=toggle_quick_terminal
        keybind = super+==increase_font_size:1
        keybind = super++=increase_font_size:1
        keybind = all:ctrl+bracket_left=previous_tab
        keybind = super+digit_1=goto_tab:1
        keybind = ctrl+a>n=new_window
        keybind = super+k=unbind
        keybind = alt+left=esc:b
        keybind = clear
        """
        let rows = ExternalSources.ghostty(text: text, app: app)
        #expect(rows.map(\.combo) == [k("shift+cmd+t"), k("cmd+="), k("ctrl+["), k("cmd+1")])
        #expect(rows.map(\.title) == ["Toggle quick terminal", "Increase font size: 1", "Previous tab", "Goto tab: 1"])
        #expect(rows.map(\.scope) == [.global, .app(app), .app(app), .app(app)])
        #expect(rows.allSatisfy { $0.owner == app && $0.source == .ghostty })
    }
}
