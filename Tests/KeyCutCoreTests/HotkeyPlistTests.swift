import Foundation
import Testing
@testable import KeyCutCore

/// Made-up values in the shapes real apps store (shapes checked against files on a Mac, values invented).
@Suite("Generic hotkey scanner")
struct HotkeyPlistTests {
    private let app = AppRef(bundleID: "com.example.tool", name: "Tool")
    private func k(_ t: String) -> KeyCombo { KeyCombo(text: t)! }
    private func archive(keyCode: Int, flags: Int) throws -> Data {
        let tree: [String: Any] = ["$archiver": "NSKeyedArchiver", "$version": 100000, "$top": ["root": 1],
                                   "$objects": ["$null", ["KeyCode": keyCode, "ModifierFlags": flags, "$class": 2],
                                                ["$classname": "MASShortcut", "$classes": ["MASShortcut", "NSObject"]]]]
        return try PropertyListSerialization.data(fromPropertyList: tree, format: .binary, options: 0)
    }

    @Test("H1–H6 shapes, probable flags, titles")
    func shapes() throws {
        let defaults: [String: Any] = [
            "KeyboardShortcuts_toggleLauncher": #"{"carbonKeyCode":49,"carbonModifiers":2304}"#,  // H1 ⌥⌘Space
            "ShortcutListener_forceEnableShortcut": try archive(keyCode: 8, flags: 0x1E0000),  // H2 Hyper+C
            "hotkey": Data(#"{"keyCode":37,"modifierFlags":1572864}"#.utf8),  // H3 ⌥⌘L
            "hotKey": #"{"label":"x","keyCode":40,"modifiers":4352}"#,  // H4 Carbon ⌃⌘K
            "commandBarShortcut": "control+option+shift+command:49",  // H5 Hyper+Space
            "appsShortcut": "11:4352",  // H6 ⌃⌘B
            "nested": ["innerHotkey": ["keyCode": 2, "modifierFlags": 1048576]]  // H3 one level down, ⌘D
        ]
        let rows = ExternalSources.hotkeyPlist(defaults: defaults, app: app)
        let byTitle = Dictionary(uniqueKeysWithValues: rows.map { ($0.title, $0) })
        #expect(byTitle["Toggle launcher"]?.combo == k("opt+cmd+space") && byTitle["Toggle launcher"]?.probable == false)
        #expect(byTitle["Force enable"]?.combo == k("hyper+c") && byTitle["Force enable"]?.probable == false)
        #expect(byTitle["Hotkey"]?.combo == k("opt+cmd+l") && byTitle["Hotkey"]?.probable == true)
        #expect(byTitle["Hot key"]?.combo == k("ctrl+cmd+k"))
        #expect(byTitle["Command bar"]?.combo == k("hyper+space"))
        #expect(byTitle["Apps"]?.combo == k("ctrl+cmd+b"))
        #expect(byTitle["Inner"]?.combo == k("cmd+d"))
        #expect(rows.count == 7)
        #expect(rows.allSatisfy { $0.owner == app && $0.scope == .global && $0.source == .hotkeyApps })
    }

    @Test("skipped: Enabled sibling off, bools, empty, 65535, no ⌘/⌃, names without a hotkey shape, ambiguous masks")
    func skipped() {
        let defaults: [String: Any] = [
            "micMuteShortcut": "control+option+shift+command:46", "micMuteShortcutEnabled": false,
            "keepAwakeShortcut": "shift+command:40", "keepAwakeEnabled": false,
            "pinShortcut.enabled": false, "pinShortcut": "command:35",
            "switcherShortcut": "option:48",  // ⌥ only: types a character
            "toggleShortcut": "", "boolShortcut": true, "zeroShortcut": 0,
            "unsetShortcut": "65535:4352",
            "windowFrameHotkey": "{{0, 0}, {800, 600}}",  // a name match, no hotkey shape
            "frame": ["keyCode": 4, "modifierFlags": 0x30],  // neither NSEvent nor Carbon bits
            "label": "11:4352"  // a hotkey-shaped string under a name that isn't shortcut-like
        ]
        #expect(ExternalSources.hotkeyPlist(defaults: defaults, app: app).isEmpty)
    }

    @Test("H8: sibling KeyCode + Modifiers integers; titles from the prefix; only an exact Enabled/Disabled sibling skips")
    func keyCodePairs() {
        let defaults: [String: Any] = [
            "hotkeyKeyCode": 8, "hotkeyModifiers": 0x900,  // Carbon ⌥⌘C, base name → the app's name
            "hotkeyPanelKeyCode": 3, "hotkeyPanelModifier": 0x120000,  // NSEvent ⇧⌘F, singular "Modifier"
            "toggleShortcutkeycode": 40, "toggleShortcutMODIFIERS": 0x1100,  // ⌃⌘K, any case
            "captureKeyCode": 2, "captureModifiers": 0x300, "captureEnabled": false,  // turned off: no row
            "recordKeyCode": 15, "recordModifiers": 0x300, "recordDisabled": true,  // turned off: no row
            "hotkeyDisabled_1": 1,  // numbered flag: not guessed, the base hotkey stays
            "zoomKeyCode": 6, "zoomModifiers": 0x200,  // ⇧ only: not a shortcut
            "lonelyKeyCode": 9, "oddKeyCode": 4, "oddModifiers": 0x7  // no modifiers sibling; ambiguous mask
        ]
        let rows = ExternalSources.hotkeyPlist(defaults: defaults, app: app)
        #expect(rows.map(\.title) == ["Panel", "Toggle", "Tool"])
        #expect(rows.map(\.combo) == [k("shift+cmd+f"), k("ctrl+cmd+k"), k("opt+cmd+c")])
        #expect(rows.allSatisfy { $0.owner == app && $0.scope == .global && $0.probable })
    }

    @Test("mask rule: NSEvent, Carbon, ambiguous")
    func maskRule() {
        #expect(ExternalSources.maskCombo(keyCode: 8, mask: 1_048_576) == k("cmd+c"))
        #expect(ExternalSources.maskCombo(keyCode: 8, mask: 0x1100) == k("ctrl+cmd+c"))
        #expect(ExternalSources.maskCombo(keyCode: 8, mask: 0x2000) == nil)
        #expect(ExternalSources.maskCombo(keyCode: 65535, mask: 0x100) == nil)
    }

    @Test("Siri: a row only when the keys present agree; Zoom keys only while turned on")
    func siriZoom() {
        func entry(_ code: Int, _ mask: Int, on: Bool = true) -> [String: Any] {
            ["enabled": on, "value": ["parameters": [32, code, mask], "type": "SAE1.0"]]
        }
        let agree = ExternalSources.siri(defaults: ["KeyboardShortcutSAE": entry(49, 1_179_648),
                                                    "CustomizedKeyboardShortcutSAE": entry(49, 1_179_648),
                                                    "KeyboardShortcutPreSAE": ["enabled": true, "value": ["type": "x"]]])
        #expect(agree.map(\.combo) == [k("shift+cmd+space")] && agree.first?.title == "Talk to Siri")
        #expect(ExternalSources.siri(defaults: ["KeyboardShortcutSAE": entry(49, 1_179_648),
                                                "CustomizedKeyboardShortcutSAE": entry(3, 1_179_648)]).isEmpty)
        #expect(ExternalSources.siri(defaults: ["KeyboardShortcutSAE": entry(49, 1_179_648, on: false)]).isEmpty)
        let zoomKeys: [String: Any] = ["AX_ZOOM_TOGGLE": ["charCode": 56, "keyCode": 28, "modifiers": 1_572_864]]
        #expect(ExternalSources.zoomHotkeys(defaults: ["closeViewCustomHotkeyKey": zoomKeys]).isEmpty)
        let on = ExternalSources.zoomHotkeys(defaults: ["closeViewHotkeysEnabled": true, "closeViewCustomHotkeyKey": zoomKeys])
        #expect(on.first?.combo == k("opt+cmd+8") && on.first?.title == "Zoom: toggle")
    }

    @Test("a probable hotkey only ever makes a soft clash")
    func probableClash() {
        let e = ExternalShortcut(combo: k("hyper+space"), scope: .global, title: "Command bar", source: .hotkeyApps, owner: app,
                                 probable: true)
        let mine = KeptShortcut(combo: k("hyper+space"), scope: .global, note: "Mine")
        #expect(ConflictEngine.conflicts(for: mine, kept: [mine], external: [e]).map(\.level) == [.mayBeShadowed])
    }
}
