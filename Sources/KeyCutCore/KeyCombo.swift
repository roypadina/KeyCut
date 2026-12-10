import Foundation

/// A shortcut's identity: the physical key (macOS virtual key code, its position on an ANSI keyboard) plus
/// ⌃⌥⇧⌘. Never the typed character, so the same keys match under a Hebrew and an English layout.
public struct KeyCombo: Codable, Hashable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
        /// All four, what Caps Lock sends when a tool like Superkey maps it to Hyper.
        public static let hyper: Modifiers = [.control, .option, .shift, .command]
    }

    public let keyCode: UInt16
    public let modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(.hyper)
    }

    /// Device-independent flag bits, the same in `CGEventFlags`, `NSEvent.ModifierFlags` and the symbolic
    /// hotkeys plist. fn, numeric pad and Caps Lock bits are dropped: arrows and F-keys carry them on their own.
    public init(keyCode: UInt16, eventFlags: UInt64) {
        self.init(keyCode: keyCode, modifiers: Self.modifiers(eventFlags: eventFlags))
    }

    public static func modifiers(eventFlags: UInt64) -> Modifiers {
        var m: Modifiers = []
        if eventFlags & 0x20000 != 0 { m.insert(.shift) }
        if eventFlags & 0x40000 != 0 { m.insert(.control) }
        if eventFlags & 0x80000 != 0 { m.insert(.option) }
        if eventFlags & 0x100000 != 0 { m.insert(.command) }
        return m
    }

    /// Carbon `RegisterEventHotKey` masks (KeyboardShortcuts stores these): cmdKey 256, shiftKey 512,
    /// optionKey 2048, controlKey 4096.
    public init?(carbonKeyCode: Int, carbonModifiers: Int) {
        guard (0..<0xFFFF).contains(carbonKeyCode) else { return nil }
        var m: Modifiers = []
        if carbonModifiers & 256 != 0 { m.insert(.command) }
        if carbonModifiers & 512 != 0 { m.insert(.shift) }
        if carbonModifiers & 2048 != 0 { m.insert(.option) }
        if carbonModifiers & 4096 != 0 { m.insert(.control) }
        self.init(keyCode: UInt16(carbonKeyCode), modifiers: m)
    }

    /// Text form used by NtfyBar config.json and MaccyPlus rules: "ctrl+opt+shift+cmd+c" (any order, any case;
    /// "hyper" = all four). Nil when a token or the key is unknown.
    public init?(text: String) {
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = parts.last, let code = KeyNames.codes[key] else { return nil }
        var m: Modifiers = []
        for p in parts.dropLast() {
            guard let mod = Self.modifierTokens[p] else { return nil }
            m.formUnion(mod)
        }
        self.init(keyCode: code, modifiers: m)
    }

    /// Only ⌘ or ⌃ combos are shortcuts. ⌥ and ⇧ alone type characters on a Mac.
    public var isShortcutCandidate: Bool { !modifiers.isDisjoint(with: [.command, .control]) }

    /// ⌥ or ⌥⇧ with a key: types a special character, so KeyCut watches it only when it is kept.
    public var isOptionKey: Bool { !isModifierOnly && Self.optionTyping.contains(modifiers) }
    public static let optionTyping: Set<Modifiers> = [[.option], [.option, .shift]]

    /// Modifier-only shortcuts (no key, kept from a file): `noKey` + the modifiers held down ("⇧⌘ (hold)"), or a
    /// modifier key's own code (kVK_Shift 56…) + the modifiers held while it is tapped twice ("⌘ + ⇧⇧").
    /// 65535 is macOS's own "no key"; the parsers already skip it.
    public static let noKey: UInt16 = 0xFFFF
    public static let modifierKeys: [UInt16: Modifiers] = [
        55: .command, 54: .command, 56: .shift, 60: .shift, 58: .option, 61: .option, 59: .control, 62: .control
    ]
    /// The modifier tapped twice, for a double-tap combo.
    public var tappedTwice: Modifiers? { Self.modifierKeys[keyCode] }
    public var isModifierOnly: Bool { keyCode == Self.noKey || tappedTwice != nil }

    /// The modifier part as chips: ["Hyper"] for all four, else symbols in menu order (⌃ ⌥ ⇧ ⌘).
    public var modifierLabels: [String] {
        if modifiers == .hyper { return ["Hyper"] }
        return Self.order.filter { modifiers.contains($0.0) }.map(\.1)
    }

    public var keyLabel: String { KeyNames.label(for: keyCode) }

    /// "Hyper+C", "⌃⌥⌘C", "⌘Space", "⇧⌘ (hold)", "⌘ + ⇧⇧".
    public var display: String {
        let mods = modifierLabels.joined()
        if keyCode == Self.noKey { return mods + " " + keyLabel }
        if tappedTwice != nil { return mods.isEmpty ? keyLabel : mods + " + " + keyLabel }
        return modifiers == .hyper ? "Hyper+" + keyLabel : mods + keyLabel
    }

    private static let order: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
    static let modifierTokens: [String: Modifiers] = [
        "ctrl": .control, "control": .control, "⌃": .control,
        "opt": .option, "option": .option, "alt": .option, "⌥": .option,
        "shift": .shift, "⇧": .shift,
        "cmd": .command, "command": .command, "⌘": .command,
        "hyper": .hyper
    ]
}

/// Fixed US (ANSI) key code map: display labels and the text names config files use.
public enum KeyNames {
    /// Text names (lowercase) → key code. Carbon kVK_* values (HIToolbox/Events.h).
    public static let codes: [String: UInt16] = {
        var c: [String: UInt16] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
            "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
            "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
            "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46,
            ".": 47, "`": 50,
            "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
            "forwarddelete": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
            "left": 123, "right": 124, "down": 125, "up": 126
        ]
        for (code, label) in functionKeys { c[label.lowercased()] = code }
        return c
    }()

    static let functionKeys: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"
    ]

    private static let special: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 117: "⌦", 53: "⎋", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        114: "Help", 123: "←", 124: "→", 125: "↓", 126: "↑", 76: "⌤",
        KeyCombo.noKey: "(hold)", 55: "⌘⌘", 54: "⌘⌘", 56: "⇧⇧", 60: "⇧⇧", 58: "⌥⌥", 61: "⌥⌥", 59: "⌃⌃", 62: "⌃⌃",
        65: "Num .", 67: "Num *", 69: "Num +", 75: "Num /", 78: "Num -", 81: "Num =", 71: "Num Clear",
        82: "Num 0", 83: "Num 1", 84: "Num 2", 85: "Num 3", 86: "Num 4", 87: "Num 5", 88: "Num 6", 89: "Num 7",
        91: "Num 8", 92: "Num 9"
    ]

    private static let labels: [UInt16: String] = {
        var l = special.merging(functionKeys) { a, _ in a }
        for (name, code) in codes where name.count == 1 && l[code] == nil { l[code] = name.uppercased() }
        return l
    }()

    public static func label(for keyCode: UInt16) -> String { labels[keyCode] ?? "Key \(keyCode)" }
}
