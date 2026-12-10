import Foundation

/// An app menu item's key equivalent as reported by Accessibility → a `KeyCombo`.
public enum MenuKey {
    /// `axModifiers` (AXAttributeConstants.h): 0 = ⌘ only; Shift 1<<0, Option 1<<1, Control 1<<2, NoCommand 1<<3.
    /// The key: the character when printable (letters lowercased: ⇧ comes from the mask only), else the virtual key,
    /// else the glyph (Menus.h). Anything else: no combo.
    public static func combo(char: String?, virtualKey: Int?, glyph: Int?, axModifiers: Int) -> KeyCombo? {
        var mods: KeyCombo.Modifiers = axModifiers & (1 << 3) != 0 ? [] : [.command]
        if axModifiers & (1 << 0) != 0 { mods.insert(.shift) }
        if axModifiers & (1 << 1) != 0 { mods.insert(.option) }
        if axModifiers & (1 << 2) != 0 { mods.insert(.control) }
        if let char, char.count == 1, let c = char.first, !c.isWhitespace, !(c.unicodeScalars.first.map { $0.value < 0x20 } ?? true),
           let (code, shifted) = ExternalSources.keyCode(for: Character(c.lowercased())) {
            // a shifted symbol ("?") is its key plus ⇧, as the user presses it
            return KeyCombo(keyCode: code, modifiers: shifted ? mods.union(.shift) : mods)
        }
        // shortcut: virtual key 0 (A) is skipped: an item without keys may report 0 there (unverified on real apps);
        // a real ⌘A arrives as the character "A".
        if let virtualKey, (1..<0x80).contains(virtualKey) {
            return KeyCombo(keyCode: UInt16(virtualKey), modifiers: mods)
        }
        if let glyph, let code = glyphs[glyph] { return KeyCombo(keyCode: code, modifiers: mods) }
        return nil
    }

    /// Menus.h glyph codes (checked in the SDK) → virtual key codes.
    static let glyphs: [Int: UInt16] = {
        var g: [Int: UInt16] = [0x02: 48, 0x04: 76, 0x09: 49, 0x0A: 117, 0x0B: 36, 0x17: 51, 0x1B: 53, 0x62: 116, 0x64: 123,
                                0x65: 124, 0x66: 115, 0x68: 126, 0x69: 119, 0x6A: 125, 0x6B: 121]
        let fKeys: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]  // F1…F12
        for (i, code) in fKeys.enumerated() { g[0x6F + i] = code }
        return g
    }()
}
