import Foundation

/// What the quick list's search field means. A query made only of modifiers and at most one key ("hyper+c",
/// "Hyper C", "⌃⌥⇧⌘C", "cmd+shift+k", "⌘⇧K", "ctrl opt k") is a shortcut and matches on identity; anything
/// else matches app names and descriptions as text. "=" before keys ("=⇧⌘K") means exactly those keys. The key
/// filter bar adds `.keys`: its picks AND the typed query.
public enum ShortcutQuery: Equatable, Sendable {
    case all
    case combo(modifiers: KeyCombo.Modifiers, keyCode: UInt16?)
    case text(String)
    case exact(KeyCombo)
    indirect case keys(KeyFilter, ShortcutQuery)

    public init(_ raw: String, keys: KeyFilter? = nil) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let typed: ShortcutQuery = if q.isEmpty { .all }
            else if q.hasPrefix("="), let combo = Self.parseExact(String(q.dropFirst())) { .exact(combo) }
            else { Self.parseCombo(q) ?? .text(q) }
        self = if let keys, keys.isActive { .keys(keys, typed) } else { typed }  // an empty bar filters nothing
    }

    /// The exact-keys search text for a combo ("=⇧⌘K").
    public static func text(for combo: KeyCombo) -> String { "=" + combo.display }

    /// A search by keys ("=⇧⌘K" or the key filter bar): lists every row on those keys, hidden built-ins included.
    public var isKeySearch: Bool {
        switch self {
        case .exact, .keys: true
        default: false
        }
    }

    static func parseExact(_ q: String) -> KeyCombo? {
        if case let .combo(mods, key?)? = parseCombo(q) { return KeyCombo(keyCode: key, modifiers: mods) }
        return KeyNames.code(forQuery: q.trimmingCharacters(in: .whitespaces)).map { KeyCombo(keyCode: $0, modifiers: []) }
    }

    /// Modifier words or symbols plus at most one key; at least one modifier (a lone "c" is a word).
    static func parseCombo(_ q: String) -> ShortcutQuery? {
        var mods: KeyCombo.Modifiers = []
        var key: UInt16?
        for token in q.lowercased().split(whereSeparator: { $0 == " " || $0 == "+" }).map(String.init) {
            var rest = Substring(token)
            while let first = rest.first, let m = symbols[first] {  // leading ⌃⌥⇧⌘ glued to the key: "⌘⇧k"
                mods.formUnion(m)
                rest = rest.dropFirst()
            }
            guard !rest.isEmpty else { continue }
            if let m = words[String(rest)] {
                mods.formUnion(m)
            } else if key == nil, let code = KeyNames.code(forQuery: String(rest)) {
                key = code
            } else {
                return nil
            }
        }
        return mods.isEmpty ? nil : .combo(modifiers: mods, keyCode: key)
    }

    /// Kept shortcuts: shortcut queries need these modifiers (more are fine) and the key; text matches the note,
    /// the scope's app name or the owner's ("hex" lists every Hex shortcut).
    public func matches(_ k: KeptShortcut) -> Bool {
        matches(combo: k.combo, texts: [k.note, k.scope.title, k.owner?.name ?? ""])
    }

    public func matches(_ p: PendingShortcut) -> Bool {
        matches(combo: p.combo, texts: [p.app?.name ?? ""])
    }

    public func matches(combo: KeyCombo, texts: [String]) -> Bool {
        switch self {
        case .all: true
        case let .combo(mods, key): combo.modifiers.isSuperset(of: mods) && (key == nil || key == combo.keyCode)
        case let .text(t): texts.contains { $0.localizedCaseInsensitiveContains(t) }
        case let .exact(c): combo == c
        case let .keys(filter, typed): filter.matches(combo) && typed.matches(combo: combo, texts: texts)
        }
    }

    private static let symbols: [Character: KeyCombo.Modifiers] = ["⌃": .control, "^": .control, "⌥": .option, "⇧": .shift, "⌘": .command]
    private static let words: [String: KeyCombo.Modifiers] = [
        "ctrl": .control, "control": .control, "opt": .option, "option": .option, "alt": .option,
        "shift": .shift, "cmd": .command, "command": .command, "hyper": .hyper
    ]
}

/// The key filter bar: exactly these modifiers (when any is picked) and this key (when picked). Keys are picked, never
/// pressed as a combo, so nothing fires in other apps.
public struct KeyFilter: Equatable, Sendable {
    public var modifiers: KeyCombo.Modifiers
    public var keyCode: UInt16?

    public init(modifiers: KeyCombo.Modifiers = [], keyCode: UInt16? = nil) {
        self.modifiers = modifiers
        self.keyCode = keyCode
    }

    public var isActive: Bool { !modifiers.isEmpty || keyCode != nil }

    public func matches(_ combo: KeyCombo) -> Bool {
        (modifiers.isEmpty || combo.modifiers == modifiers) && (keyCode == nil || combo.keyCode == keyCode)
    }

    /// "⇧⌘", "Hyper K", "K"; empty when nothing is picked.
    public var display: String {
        let mods = KeyCombo(keyCode: 0, modifiers: modifiers).modifierLabels.joined()
        guard let keyCode else { return mods }
        return mods + (modifiers == .hyper ? " " : "") + KeyNames.label(for: keyCode)
    }
}

/// The quick list's app filter: everything, Global only, or one app's own shortcuts.
public enum AppFilter: Hashable, Sendable {
    case all
    case global
    case app(String)  // bundle id

    /// A kept entry: by where lists put it (a Global entry with an owner counts as its owner's).
    public func includes(_ k: KeptShortcut) -> Bool { includes(k.listScope) }

    public func includes(_ scope: Scope) -> Bool {
        switch self {
        case .all: true
        case .global: scope == .global
        case let .app(id): scope.bundleID == id
        }
    }
}

public extension KeyNames {
    /// A key typed in a search query: config names ("space", "f5", "c") or the display label ("←", "⌫").
    static func code(forQuery token: String) -> UInt16? {
        codes[token.lowercased()] ?? (0..<128).first { label(for: UInt16($0)).lowercased() == token.lowercased() }.map(UInt16.init)
    }
}

/// "Find a free shortcut": for one modifier set and scope, the state of every key on a US keyboard.
public enum FreeShortcutFinder {
    public enum Status: Sendable {
        case free
        case standard  // a standard command most apps have (built in: Copy, Find…)
        case shadowed  // a global shortcut elsewhere may shadow it, or it may shadow an app's own
        case taken
    }

    public struct Key: Identifiable, Sendable {
        public var combo: KeyCombo
        public var status: Status
        public var owners: [Conflict]  // who uses it (empty for free and standard)
        public var standardTitle: String?  // what the standard command is: "Copy"
        public var id: UInt16 { combo.keyCode }
    }

    /// US keyboard rows: F-keys, digits, then the three letter rows with their punctuation.
    public static let rows: [[String]] = [
        (1...12).map { "f\($0)" },
        ["`", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "="],
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p", "[", "]", "\\"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l", ";", "'"],
        ["z", "x", "c", "v", "b", "n", "m", ",", ".", "/"]
    ]

    /// `known`: built-in commands. A standard key is `.standard` with its title; an app's catalogue key is `.taken`
    /// for that app and `.shadowed` for Global (it works only while the app is in front).
    public static func grid(modifiers: KeyCombo.Modifiers, scope: Scope, kept: [KeptShortcut],
                            external: [ExternalShortcut], known: KnownIndex = .empty) -> [[Key]] {
        rows.map { row in
            row.compactMap { KeyNames.codes[$0] }.map { code in
                let combo = KeyCombo(keyCode: code, modifiers: modifiers)
                var owners = ConflictEngine.conflicts(combo: combo, scope: scope, kept: kept, external: external)
                for id in known.appIDs.sorted() where scope == .global || scope.bundleID == id {
                    for r in known.appRows(for: id) where r.combo == combo {
                        owners.append(Conflict(level: scope == .global ? .mayBeShadowed : .conflict,
                                               title: "\(r.owner?.name ?? BuiltinCatalog.appName(id)): \(r.title)", bundleID: id))
                    }
                }
                let standard = known.standardTitle(for: combo)
                let status: Status = owners.contains { $0.level == .conflict } ? .taken
                    : standard != nil ? .standard
                    : owners.isEmpty ? .free : .shadowed
                return Key(combo: combo, status: status, owners: owners, standardTitle: standard)
            }
        }
    }
}
