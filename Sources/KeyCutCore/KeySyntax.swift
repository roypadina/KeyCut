import Foundation

/// Keys as an agent types them (`keycut … --keys`): "opt+m", "⌥M", "cmd+shift+s", "ctrl+opt+cmd+s", "hyper+r";
/// modifier-only "cmd+shift" (held) and "cmd+shift+shift" (⇧ tapped twice while ⌘ is held). Names: cmd/command/⌘,
/// ctrl/control/⌃, opt/option/alt/⌥, shift/⇧, hyper; keys a–z, 0–9, f1–f20, space, return, tab, esc, delete,
/// left/right/up/down, home/end, pageup/pagedown, and punctuation.
public enum KeySyntax {
    public struct Failure: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    public static func parse(_ text: String) throws -> KeyCombo {
        let input = text.trimmingCharacters(in: .whitespaces)
        guard !input.isEmpty else { throw Failure(description: "no keys given") }
        let tokens = input.contains("+") && input.count > 1
            ? input.split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            : symbols(input)
        var held: [KeyCombo.Modifiers] = []
        var key: UInt16?
        for token in tokens {
            if let mod = KeyCombo.modifierTokens[token.lowercased()] {
                guard key == nil else { throw Failure(description: "a modifier after the key in \"\(text)\": put modifiers first") }
                held.append(mod)
            } else if let code = KeyNames.code(forQuery: token), !token.isEmpty {
                guard key == nil else { throw Failure(description: "two keys in \"\(text)\": one key at most") }
                key = code
            } else {
                throw Failure(description: "unknown key or modifier \"\(token)\" in \"\(text)\"")
            }
        }
        let all = held.reduce(into: KeyCombo.Modifiers()) { $0.formUnion($1) }
        if let key { return KeyCombo(keyCode: key, modifiers: all) }
        // Modifier-only: one modifier named twice is tapped twice, the rest held; otherwise all are held.
        let twice = held.filter { m in held.filter { $0 == m }.count > 1 }
        guard Set(twice.map(\.rawValue)).count <= 1, twice.count <= 2 else {
            throw Failure(description: "\"\(text)\": only one modifier can be tapped twice, like cmd+shift+shift")
        }
        guard let tap = twice.first else { return KeyCombo(keyCode: KeyCombo.noKey, modifiers: all) }
        guard let code = ([55, 56, 58, 59] as [UInt16]).first(where: { KeyCombo.modifierKeys[$0] == tap }) else {  // left keys
            throw Failure(description: "\"\(text)\": hyper can't be tapped twice")
        }
        return KeyCombo(keyCode: code, modifiers: all.subtracting(tap))
    }

    /// The typed form `parse` reads back: "opt+m", "ctrl+opt+cmd+s", "hyper+r", "cmd+shift", "cmd+shift+shift".
    public static func text(_ combo: KeyCombo) -> String {
        let names: [(KeyCombo.Modifiers, String)] = [(.control, "ctrl"), (.option, "opt"), (.shift, "shift"), (.command, "cmd")]
        let mods = combo.modifiers == .hyper ? ["hyper"] : names.filter { combo.modifiers.contains($0.0) }.map(\.1)
        if combo.keyCode == KeyCombo.noKey { return mods.joined(separator: "+") }
        if let tap = combo.tappedTwice, let name = names.first(where: { $0.0 == tap })?.1 {
            return (mods + [name, name]).joined(separator: "+")
        }
        let key = KeyNames.codes.filter { $0.value == combo.keyCode }.map(\.key).min { ($0.count, $0) < ($1.count, $1) }
        return (mods + [key ?? KeyNames.label(for: combo.keyCode)]).joined(separator: "+")
    }

    /// "⌥⇧M", "⌘⇧⇧": leading modifier symbols, then the key (if any) as one token.
    private static func symbols(_ s: String) -> [String] {
        var out: [String] = []
        var rest = Substring(s)
        while let c = rest.first, "⌃⌥⇧⌘".contains(c) {
            out.append(String(c))
            rest = rest.dropFirst()
        }
        if !rest.isEmpty { out.append(String(rest)) }
        return out
    }
}
