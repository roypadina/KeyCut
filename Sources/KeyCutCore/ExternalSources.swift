import Foundation

/// Read-only parsers for shortcuts other software owns. Each takes already-loaded data and is fail-soft:
/// anything it can't read is skipped, never thrown.
public enum ExternalSources {
    public static let maccyPlusBundleID = "com.royp.MaccyPlus"
    public static let ntfyBarBundleID = "com.padina.ntfybar"
    public static let raycastBundleID = "com.raycast.macos"
    public static let rectangleBundleID = "com.knollsoft.Rectangle"
    public static let ghosttyBundleID = "com.mitchellh.ghostty"
    /// VS Code, then Cursor (Cursor's id is its ToDesktop build id): their keybindings.json folders and bundle ids.
    public static let vsCodeApps = [("Code", "com.microsoft.VSCode"), ("Cursor", "com.todesktop.230313mzl4w4u92")]

    // MARK: macOS (~/Library/Preferences/com.apple.symbolichotkeys.plist + the system's defaults table)

    /// One default of the system's keyboard-shortcut table (or KeyCut's bundled copy of it).
    public struct SystemDefault: Sendable {
        public var id: Int
        public var combo: KeyCombo?  // nil = no default key
        public var title: String?
        public var onByDefault = true
        public var globe = false  // the default uses the Globe/fn key, which KeyCombo can't tell apart (D-E)

        public init(id: Int, combo: KeyCombo?, title: String?, onByDefault: Bool = true, globe: Bool = false) {
            self.id = id
            self.combo = combo
            self.title = title
            self.onByDefault = onByDefault
            self.globe = globe
        }
    }

    public static let defaultsTablePath =
        "/System/Library/ExtensionKit/Extensions/KeyboardSettings.appex/Contents/Resources/en.lproj/DefaultShortcutsTable.xml"

    /// The system's own defaults table (`DefaultShortcutsTable.xml`, a tree of groups). Leaves carry
    /// `sybmolichotkey` (Apple's spelling) = id, `key` (65535 = none), `modifier` (NSEvent mask), `name`
    /// ("DO_NOT_LOCALIZE: …"), optional `enabled` and `showEnable`, `slow_sybmolichotkey` (same key plus ⇧).
    /// Touch Bar leaves and display-only nodes are skipped.
    public static func defaultShortcuts(table: Any) -> [SystemDefault] {
        var out: [SystemDefault] = []
        func walk(_ node: Any) {
            if let list = node as? [Any] { list.forEach(walk); return }
            guard let n = node as? [String: Any] else { return }
            n.values.forEach { if $0 is [Any] || $0 is [String: Any] { walk($0) } }
            guard let id = int(n["sybmolichotkey"]) else { return }
            if (n["identifier"] as? String)?.hasPrefix("touchbar.") == true { return }
            let name = (n["name"] as? String).map { $0.replacingOccurrences(of: "DO_NOT_LOCALIZE: ", with: "") }
            let on = n["enabled"].map(truthy) ?? true, shown = n["showEnable"].map(truthy) ?? true
            let code = int(n["key"]) ?? 65535, mask = int(n["modifier"]) ?? 0
            let combo = code == 65535 || !(0..<0xFFFF).contains(code) ? nil : KeyCombo(keyCode: UInt16(code), eventFlags: UInt64(mask))
            // In the table the fn bit means Globe, arrows included (window tiling 240–243 is Globe-⌃-arrow); its plain
            // arrow rows (Mission Control 32) carry no fn bit.
            let globe = mask & 0x800000 != 0
            out.append(SystemDefault(id: id, combo: combo, title: name, onByDefault: on && shown, globe: globe))
            if let slow = int(n["slow_sybmolichotkey"]), let combo {
                out.append(SystemDefault(id: slow, combo: KeyCombo(keyCode: combo.keyCode, modifiers: combo.modifiers.union(.shift)),
                                         title: name.map { "\($0) (slow motion)" }, onByDefault: on && shown, globe: globe))
            }
        }
        walk(table)
        return out
    }

    /// KeyCut's bundled copy, used when the table can't be read (older macOS, moved file).
    public static var bundledSystemDefaults: [SystemDefault] {
        BuiltinCatalog.systemDefaults.map { SystemDefault(id: $0.id, combo: $0.combo, title: $0.title) }
    }

    /// macOS shortcuts merged by symbolic-hotkey id: the user's plist (`AppleSymbolicHotKeys`: `enabled`,
    /// `value.parameters` = [character, key code, NSEvent mask]) over the defaults. At its default → `factory`
    /// (built in, silent); changed by the user → found (offered when pressed); turned off → left out; not in the
    /// plist → the default when it has a key and is on by default.
    public static func systemHotkeys(plist: [String: Any], defaults: [SystemDefault] = bundledSystemDefaults) -> [ExternalShortcut] {
        var table: [Int: SystemDefault] = [:]
        for d in defaults where table[d.id] == nil { table[d.id] = d }
        let entries = plist["AppleSymbolicHotKeys"] as? [String: Any] ?? [:]
        var out: [ExternalShortcut] = []
        var seen = Set<Int>()
        func row(_ id: Int, _ combo: KeyCombo, factory: Bool) -> ExternalShortcut? {
            guard !combo.modifiers.isEmpty || KeyNames.functionKeys[combo.keyCode] != nil else { return nil }
            let title = systemNames[id] ?? table[id]?.title ?? "System shortcut #\(id)"
            return ExternalShortcut(combo: combo, scope: .global, title: title, source: .system, factory: factory, systemID: id)
        }
        for (key, raw) in entries {
            guard let id = Int(key), let entry = raw as? [String: Any] else { continue }
            seen.insert(id)
            guard truthy(entry["enabled"]), let value = entry["value"] as? [String: Any],
                  let params = value["parameters"] as? [Any], params.count >= 3,
                  let code = int(params[1]), code != 65535, (0..<0xFFFF).contains(code),
                  let mask = int(params[2]) else { continue }
            let combo = KeyCombo(keyCode: UInt16(code), eventFlags: UInt64(mask))
            let def = table[id]
            if def?.globe == true && def?.combo == combo { continue }  // a Globe default, unchanged
            if let r = row(id, combo, factory: def == nil || def?.combo == combo) { out.append(r) }
        }
        for d in table.values where !seen.contains(d.id) && d.onByDefault && !d.globe {
            if let combo = d.combo, let r = row(d.id, combo, factory: true) { out.append(r) }
        }
        return out.sorted { ($0.title, $0.systemID ?? 0) < ($1.title, $1.systemID ?? 0) }
    }

    // MARK: NtfyBar (~/Library/Application Support/NtfyBar/config.json)

    /// Enabled topics' `copyLatestHotkey` / `runLatestHotkey` ("ctrl+opt+shift+cmd+c"); NtfyBar registers them
    /// as global hotkeys. Titles use the topic's display label, never the raw topic name.
    public static func ntfyBar(configJSON: Data) -> [ExternalShortcut] {
        guard let root = try? JSONSerialization.jsonObject(with: configJSON) as? [String: Any],
              let topics = root["topics"] as? [[String: Any]] else { return [] }
        return topics.flatMap { topic -> [ExternalShortcut] in
            guard topic["enabled"] as? Bool ?? true else { return [] }
            let label = topic["label"] as? String ?? "topic"
            return [("copyLatestHotkey", "Copy latest"), ("runLatestHotkey", "Run command on latest")].compactMap { key, action in
                (topic[key] as? String).flatMap(KeyCombo.init(text:)).map {
                    ExternalShortcut(combo: $0, scope: .global, title: "\(action) (\(label))", source: .ntfyBar)
                }
            }
        }
    }

    // MARK: MaccyPlus (defaults domain com.royp.MaccyPlus)

    /// `KeyboardShortcuts_<name>`: a JSON string `{"carbonModifiers":6912,"carbonKeyCode":45}`, `0` = unset.
    /// `popup` and `runDefaultAction` are global hotkeys; `pin`, `delete` and `togglePreview` are disabled
    /// globally and only work inside MaccyPlus's popup. Other names are left over from removed features
    /// (`showRemoteClipboard`) and skipped. `action_<uuid>` keys mirror the rules' shortcuts, so they are skipped
    /// here and read from `actionRulesV3` instead, where every action shortcut of every rule (enabled or not) is
    /// registered as a global hotkey.
    public static func maccyPlus(defaults: [String: Any]) -> [ExternalShortcut] {
        let maccy = AppRef(bundleID: maccyPlusBundleID, name: "MaccyPlus")
        var out: [ExternalShortcut] = []
        for (key, value) in defaults where key.hasPrefix("KeyboardShortcuts_") {
            let name = String(key.dropFirst("KeyboardShortcuts_".count))
            guard let title = maccyNames[name], let combo = carbonJSON(value) else { continue }
            let popupOnly = ["pin", "delete", "togglePreview"].contains(name)
            out.append(ExternalShortcut(combo: combo, scope: popupOnly ? .app(maccy) : .global, title: title, source: .maccyPlus))
        }
        for rule in (defaults["actionRulesV3"] as? [Any]) ?? [] {
            guard let json = jsonObject(rule) else { continue }
            let ruleName = json["name"] as? String ?? "rule"
            for action in (json["actions"] as? [[String: Any]]) ?? [] {
                guard let combo = (action["shortcut"] as? String).flatMap(KeyCombo.init(text:)) else { continue }
                out.append(ExternalShortcut(combo: combo, scope: .global, title: "Rule “\(ruleName)”", source: .maccyPlus))
            }
        }
        return out.sorted { $0.title < $1.title }
    }

    // MARK: key equivalents (App Shortcuts, Services)

    /// `NSUserKeyEquivalents` / Services syntax: leading `@` ⌘, `$` ⇧, `~` ⌥, `^` ⌃, then the key character.
    /// shortcut: characters map with the US (ANSI) layout like the rest of KeyCut; on another layout the physical key
    /// can differ. Upgrade with UCKeyTranslate if users report it.
    public static func keyEquivalent(_ text: String) -> KeyCombo? {
        let chars = Array(text)
        guard let last = chars.last else { return nil }
        var mods: KeyCombo.Modifiers = []
        for c in chars.dropLast() {
            switch c {
            case "@": mods.insert(.command)
            case "$": mods.insert(.shift)
            case "~": mods.insert(.option)
            case "^": mods.insert(.control)
            default: return nil
            }
        }
        guard let (code, shift) = keyCode(for: last) else { return nil }
        if shift { mods.insert(.shift) }
        return KeyCombo(keyCode: code, modifiers: mods)
    }

    private static let shiftedUS: [Character: String] = [
        "?": "/", "+": "=", "{": "[", "}": "]", ":": ";", "\"": "'", "<": ",", ">": ".", "|": "\\", "_": "-",
        "~": "`", "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0"
    ]

    static func keyCode(for c: Character) -> (UInt16, Bool)? {
        if let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1 {
            switch scalar.value {
            case 0xF700: return (126, false)
            case 0xF701: return (125, false)
            case 0xF702: return (123, false)
            case 0xF703: return (124, false)
            case 0xF704...0xF70F: return KeyNames.codes["f\(scalar.value - 0xF704 + 1)"].map { ($0, false) }
            case 0xF728: return (117, false)
            case 0xF729: return (115, false)
            case 0xF72B: return (119, false)
            case 0xF72C: return (116, false)
            case 0xF72D: return (121, false)
            case 0x08, 0x7F: return (51, false)
            case 0x0D: return (36, false)
            case 0x09: return (48, false)
            case 0x1B: return (53, false)
            case 0x20: return (49, false)
            default: break
            }
        }
        if c.isLetter, c.isASCII, c.isUppercase { return KeyNames.codes[String(c).lowercased()].map { ($0, true) } }
        if let base = shiftedUS[c] { return KeyNames.codes[base].map { ($0, true) } }
        return KeyNames.codes[String(c).lowercased()].map { ($0, false) }
    }

    // MARK: App Shortcuts (System Settings › Keyboard › Keyboard Shortcuts › App Shortcuts)

    /// One domain's `NSUserKeyEquivalents` ([menu title: key equivalent]). `NSGlobalDomain` = all applications →
    /// any-app rows; a bundle id → that app's rows. A title with ESC separators ("\u{1B}File\u{1B}Export…") is a
    /// menu path: its last part is the title.
    public static func appShortcuts(domain: String, equivalents: [String: Any], app: AppRef?) -> [ExternalShortcut] {
        let everywhere = domain == "NSGlobalDomain"
        return equivalents.compactMap { title, value -> ExternalShortcut? in
            guard let text = value as? String, let combo = keyEquivalent(text) else { return nil }
            let name = title.split(separator: "\u{1B}").last.map(String.init) ?? title
            guard !name.isEmpty else { return nil }
            if everywhere {
                return ExternalShortcut(combo: combo, scope: .global, title: name, source: .appShortcuts, anyApp: true)
            }
            let owner = app ?? AppRef(bundleID: domain, name: domain)
            return ExternalShortcut(combo: combo, scope: .app(owner), title: name, source: .appShortcuts, owner: owner)
        }
        .sorted { $0.title < $1.title }
    }

    // MARK: Services (~/Library/Preferences/pbs.plist › NSServicesStatus)

    /// Keys "<bundle id> - <menu title> - <message>", values with `key_equivalent`; entries switched off in the
    /// Services menu or without a key are skipped. A Shortcuts-app service has no readable name.
    public static func services(status: [String: Any]) -> [ExternalShortcut] {
        guard let all = status["NSServicesStatus"] as? [String: Any] else { return [] }
        return all.compactMap { key, raw -> ExternalShortcut? in
            guard let entry = raw as? [String: Any], let text = entry["key_equivalent"] as? String,
                  let combo = keyEquivalent(text) else { return nil }
            if let on = entry["enabled_services_menu"], !truthy(on) { return nil }
            let parts = key.components(separatedBy: " - ")
            let title = key.hasSuffix("runShortcutAsService") ? "Shortcuts app shortcut"
                : parts.count >= 3 ? parts[1..<(parts.count - 1)].joined(separator: " - ") : key
            return ExternalShortcut(combo: combo, scope: .global, title: title, source: .services, anyApp: true)
        }
        .sorted { $0.title < $1.title }
    }

    // MARK: other apps' global hotkeys

    /// `KeyboardShortcuts_<name>` keys of one app (the sindresorhus KeyboardShortcuts library): global hotkeys.
    public static func keyboardShortcuts(defaults: [String: Any], app: AppRef) -> [ExternalShortcut] {
        defaults.compactMap { key, value -> ExternalShortcut? in
            guard key.hasPrefix("KeyboardShortcuts_"), let combo = carbonJSON(value) else { return nil }
            let name = String(key.dropFirst("KeyboardShortcuts_".count))
            return ExternalShortcut(combo: combo, scope: .global, title: words(name), source: .hotkeyApps, owner: app)
        }
        .sorted { $0.title < $1.title }
    }

    // MARK: generic hotkey values in other apps' preference files (shapes H2–H6; H1 = keyboardShortcuts)

    /// One app's preferences, searched two levels deep (top level and one nested dictionary; lists are skipped) for
    /// values shaped like a stored hotkey. Recognised by value shape, not key name (names alone match window frames and
    /// migration flags): H2 a MASShortcut keyed archive (`KeyCode` + `ModifierFlags` in `$objects`), H3 `{keyCode,
    /// modifierFlags}`, H4 `{keyCode, modifiers}` (dictionary, or JSON in data or a string), H5 "control+option:49" and
    /// H6 "11:4352" strings under a shortcut-like key name. Archives are read as plain property lists, never unarchived.
    /// H3–H6 rows are `probable`. A row whose `<name>Enabled` sibling is false is skipped.
    public static func hotkeyPlist(defaults: [String: Any], app: AppRef) -> [ExternalShortcut] {
        var out = keyboardShortcuts(defaults: defaults, app: app)
        func walk(_ dict: [String: Any], depth: Int) {
            out += keyCodePairs(in: dict, app: app)
            for (key, value) in dict where !key.hasPrefix("KeyboardShortcuts_") {
                if let (combo, probable) = hotkeyValue(value, key: key), combo.isShortcutCandidate,
                   !disabledBySibling(key, in: dict) {
                    out.append(ExternalShortcut(combo: combo, scope: .global, title: hotkeyTitle(key), source: .hotkeyApps,
                                                owner: app, probable: probable))
                } else if depth < 2, let nested = value as? [String: Any] {
                    walk(nested, depth: depth + 1)
                }
            }
        }
        walk(defaults, depth: 1)
        return out.sorted { ($0.title, $0.combo.display) < ($1.title, $1.combo.display) }
    }

    /// H8: sibling integers `<prefix>KeyCode` + `<prefix>Modifiers` (or `Modifier`, any case), the mask by the mask
    /// rule. Titled by the prefix without "hotkey"/"shortcut" ("hotkeyQuickCapture" → "Quick capture"; none → the app).
    /// Skipped only when `<prefix>Enabled` is false or `<prefix>Disabled` is true; numbered flags are not guessed.
    static func keyCodePairs(in dict: [String: Any], app: AppRef) -> [ExternalShortcut] {
        let lowered = Dictionary(dict.keys.map { ($0.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        return dict.keys.compactMap { key -> ExternalShortcut? in
            guard key.lowercased().hasSuffix("keycode"), let code = int(dict[key]) else { return nil }
            let prefix = String(key.dropLast("keycode".count))
            guard let modsKey = lowered[(prefix + "modifiers").lowercased()] ?? lowered[(prefix + "modifier").lowercased()],
                  let mask = int(dict[modsKey]), let combo = maskCombo(keyCode: code, mask: mask), combo.isShortcutCandidate,
                  !(dict[prefix + "Enabled"].map { !truthy($0) } ?? false), !(dict[prefix + "Disabled"].map(truthy) ?? false)
            else { return nil }
            var name = prefix
            for word in ["hotkey", "shortcut"] {
                if name.lowercased().hasPrefix(word) { name = String(name.dropFirst(word.count)) }
                if name.lowercased().hasSuffix(word) { name = String(name.dropLast(word.count)) }
            }
            return ExternalShortcut(combo: combo, scope: .global, title: name.isEmpty ? app.name : words(name), source: .hotkeyApps,
                                    owner: app, probable: true)
        }
    }

    private static let shortcutKeyName = try! NSRegularExpression(pattern: "shortcut|hot ?key|keybind", options: .caseInsensitive)

    static func hotkeyValue(_ value: Any, key: String) -> (KeyCombo, Bool)? {
        // H2: a keyed archive (data starting "bplist") whose objects hold KeyCode + ModifierFlags
        if let data = value as? Data, data.starts(with: Data("bplist".utf8)),
           let archive = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let objects = archive["$objects"] as? [Any] {
            for case let o as [String: Any] in objects {
                if let code = int(o["KeyCode"]), let mask = int(o["ModifierFlags"]) { return combo(code, nsEvent: mask).map { ($0, false) } }
            }
            return nil
        }
        // H3/H4: a dictionary, or JSON in data or a string
        if let dict = (value as? [String: Any]) ?? jsonObject(value), let code = int(dict["keyCode"]) {
            if let mask = int(dict["modifierFlags"]) { return combo(code, nsEvent: mask).map { ($0, true) } }
            if let mask = int(dict["modifiers"]) { return maskCombo(keyCode: code, mask: mask).map { ($0, true) } }
            return nil
        }
        // H5/H6: strings, only under a shortcut-like key name
        guard let text = value as? String, !text.isEmpty,
              shortcutKeyName.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)) != nil else { return nil }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, let last = Int(parts[1]) else { return nil }
        if let code = Int(parts[0]) { return maskCombo(keyCode: code, mask: last).map { ($0, true) } }  // H6 "keyCode:mask"
        let code = last  // H5 "control+option:keyCode"
        var mods: KeyCombo.Modifiers = []
        for word in parts[0].lowercased().split(separator: "+") {
            switch word {
            case "control", "ctrl": mods.insert(.control)
            case "option", "opt", "alt": mods.insert(.option)
            case "shift": mods.insert(.shift)
            case "command", "cmd": mods.insert(.command)
            default: return nil
            }
        }
        guard (0..<0xFFFF).contains(code), code != 65535 else { return nil }
        return (KeyCombo(keyCode: UInt16(code), modifiers: mods), true)
    }

    private static func combo(_ code: Int, nsEvent mask: Int) -> KeyCombo? {
        guard (0..<0xFFFF).contains(code), code != 65535 else { return nil }
        return KeyCombo(keyCode: UInt16(code), eventFlags: UInt64(mask))
    }

    /// The mask rule: ≥ 0x10000 = NSEvent flags; only bits of 0x1F00 = Carbon; anything else = no row.
    public static func maskCombo(keyCode: Int, mask: Int) -> KeyCombo? {
        guard (0..<0xFFFF).contains(keyCode), keyCode != 65535 else { return nil }
        if mask >= 0x10000 { return KeyCombo(keyCode: UInt16(keyCode), eventFlags: UInt64(mask)) }
        if mask & ~0x1F00 == 0 { return KeyCombo(carbonKeyCode: keyCode, carbonModifiers: mask) }
        return nil
    }

    /// `<name>Enabled`, `<base>Enabled` (the name without Shortcut/Hotkey) or `<name>.enabled` set to false.
    static func disabledBySibling(_ key: String, in dict: [String: Any]) -> Bool {
        let base = ["Shortcut", "HotKey", "Hotkey", "KeyCombo"].reduce(key) { k, suffix in
            k.hasSuffix(suffix) ? String(k.dropLast(suffix.count)) : k
        }
        return [key + "Enabled", base + "Enabled", key + ".enabled"].contains { name in
            dict[name].map { !truthy($0) } ?? false
        }
    }

    /// "ShortcutListener_forceEnableShortcut" → "Force enable"; "commandBarShortcut" → "Command bar".
    static func hotkeyTitle(_ key: String) -> String {
        var name = key.split(separator: "_").last.map(String.init) ?? key
        for suffix in ["Shortcut", "HotKey", "Hotkey", "KeyCombo"] where name.hasSuffix(suffix) && name.count > suffix.count {
            name = String(name.dropLast(suffix.count))
        }
        return words(name)
    }

    // MARK: Siri and Zoom (macOS)

    /// `com.apple.Siri`: `KeyboardShortcutSAE` and `CustomizedKeyboardShortcutSAE`, each `{enabled, value{parameters
    /// [char, keyCode, NSEvent mask], type}}`. Which key is live isn't documented, so a row only when every enabled
    /// one present agrees on the keys (press-and-hold presets store no key code).
    public static func siri(defaults: [String: Any]) -> [ExternalShortcut] {
        let combos = ["KeyboardShortcutSAE", "CustomizedKeyboardShortcutSAE"].compactMap { name -> KeyCombo?? in
            guard let entry = defaults[name] as? [String: Any] else { return nil }
            guard truthy(entry["enabled"]), let value = entry["value"] as? [String: Any],
                  let params = value["parameters"] as? [Any], params.count >= 3,
                  let code = int(params[1]), let mask = int(params[2]) else { return .some(nil) }
            return .some(combo(code, nsEvent: mask))
        }
        guard let first = combos.first, let combo = first, combos.allSatisfy({ $0 == combo }), combo.isShortcutCandidate else { return [] }
        return [ExternalShortcut(combo: combo, scope: .global, title: "Talk to Siri", source: .siri)]
    }

    /// Accessibility Zoom keys (`com.apple.universalaccess` › `closeViewCustomHotkeyKey`, `{charCode, keyCode,
    /// modifiers}` per action), only while `closeViewHotkeysEnabled` is on.
    public static func zoomHotkeys(defaults: [String: Any]) -> [ExternalShortcut] {
        guard truthy(defaults["closeViewHotkeysEnabled"]), let keys = defaults["closeViewCustomHotkeyKey"] as? [String: Any] else { return [] }
        return keys.compactMap { name, raw -> ExternalShortcut? in
            guard let entry = raw as? [String: Any], let code = int(entry["keyCode"]), let mask = int(entry["modifiers"]),
                  let combo = maskCombo(keyCode: code, mask: mask), combo.isShortcutCandidate else { return nil }
            let action = name.replacingOccurrences(of: "AX_ZOOM_", with: "").replacingOccurrences(of: "_", with: " ").lowercased()
            return ExternalShortcut(combo: combo, scope: .global, title: "Zoom: " + action, source: .system)
        }
        .sorted { $0.title < $1.title }
    }

    /// Raycast's main hotkey: `raycastGlobalHotkey` = "Command-49" (modifier words, then the key code).
    public static func raycast(defaults: [String: Any]) -> [ExternalShortcut] {
        guard let text = defaults["raycastGlobalHotkey"] as? String else { return [] }
        var parts = text.split(separator: "-").map(String.init)
        guard let code = parts.popLast().flatMap(Int.init), (0..<0xFFFF).contains(code) else { return [] }
        var mods: KeyCombo.Modifiers = []
        for word in parts {
            switch word.lowercased() {
            case "command", "cmd": mods.insert(.command)
            case "option", "opt", "alt": mods.insert(.option)
            case "control", "ctrl": mods.insert(.control)
            case "shift": mods.insert(.shift)
            default: return []  // a word this version doesn't know: no row rather than a wrong one
            }
        }
        return [ExternalShortcut(combo: KeyCombo(keyCode: UInt16(code), modifiers: mods), scope: .global,
                                 title: "Open Raycast", source: .raycast)]
    }

    /// Rectangle: top-level entries `{keyCode, modifierFlags}` (NSEvent mask), named by the key ("leftHalf").
    public static func rectangle(defaults: [String: Any]) -> [ExternalShortcut] {
        defaults.compactMap { key, value -> ExternalShortcut? in
            guard let entry = value as? [String: Any], let code = int(entry["keyCode"]), (0..<0xFFFF).contains(code),
                  let mask = int(entry["modifierFlags"]) else { return nil }
            let combo = KeyCombo(keyCode: UInt16(code), eventFlags: UInt64(mask))
            guard combo.isShortcutCandidate else { return nil }
            return ExternalShortcut(combo: combo, scope: .global, title: words(key), source: .rectangle)
        }
        .sorted { $0.title < $1.title }
    }

    /// "toggleLauncher" → "Toggle launcher".
    static func words(_ name: String) -> String {
        var out = ""
        for c in name {
            if c.isUppercase, !out.isEmpty { out += " " + c.lowercased() } else { out.append(c) }
        }
        return out.prefix(1).uppercased() + out.dropFirst()
    }

    // MARK: config files (each grammar checked against a real file's shape and the tool's documentation)

    /// Named keys shared by the config parsers (lowercased) → key codes; letters, digits and punctuation come from
    /// `KeyNames.codes`.
    private static let configKeyNames: [String: UInt16] = {
        var m: [String: UInt16] = ["return": 36, "enter": 36, "return_or_enter": 36, "tab": 48, "space": 49, "spacebar": 49,
                                   "backspace": 51, "delete_or_backspace": 51, "delete": 117, "escape": 53, "esc": 53, "forwarddelete": 117,
                                   "delete_forward": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121, "page_up": 116,
                                   "page_down": 121, "left": 123, "right": 124, "down": 125, "up": 126, "left_arrow": 123,
                                   "right_arrow": 124, "down_arrow": 125, "up_arrow": 126, "arrow_left": 123, "arrow_right": 124,
                                   "arrow_down": 125, "arrow_up": 126, "arrowleft": 123, "arrowright": 124, "arrowdown": 125,
                                   "arrowup": 126, "hyphen": 27, "equal_sign": 24, "open_bracket": 33, "close_bracket": 30,
                                   "backslash": 42, "semicolon": 41, "quote": 39, "grave_accent_and_tilde": 50, "comma": 43,
                                   "period": 47, "slash": 44, "minus": 27, "equal": 24, "bracketleft": 33, "bracketright": 30, "bracket_left": 33,
                                   "bracket_right": 30,
                                   "backquote": 50]
        for (name, code) in KeyNames.codes where m[name] == nil { m[name] = code }
        return m
    }()

    /// A key word from a config file: "a", "[", "key_a", "KeyA", "Digit1", "f5", "arrow_left", "[Slash]". "delete" is
    /// forward delete in every one of these tools. Hex key codes (skhd `0x2C`) give no row (spec 1d).
    static func configKey(_ raw: String) -> UInt16? {
        var k = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if k.count > 2, k.hasPrefix("["), k.hasSuffix("]") { k = String(k.dropFirst().dropLast()) }
        if k.hasPrefix("key_") { k = String(k.dropFirst(4)) } else if k.count == 4, k.hasPrefix("key") { k = String(k.dropFirst(3)) }
        if k.hasPrefix("digit") { k = String(k.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "_")) }
        return configKeyNames[k]
    }

    private static func modifier(_ word: String) -> KeyCombo.Modifiers? {
        switch word.lowercased() {
        case "cmd", "command", "lcmd", "rcmd", "super", "left_command", "right_command", "left_gui", "right_gui", "meta": .command
        case "ctrl", "control", "lctrl", "rctrl", "left_control", "right_control": .control
        case "alt", "opt", "option", "lalt", "ralt", "left_option", "right_option", "left_alt", "right_alt": .option
        case "shift", "lshift", "rshift", "left_shift", "right_shift": .shift
        case "hyper": .hyper
        case "meh": [.control, .option, .shift]
        default: nil  // fn, caps_lock, any…: not a KeyCombo modifier, so no row
        }
    }

    /// skhd (`~/.config/skhd/skhdrc`): `mods - key : command` in the default mode. Modes (`::name`, `mode < …`),
    /// mode switches (`;`), process maps (`[ … ]`) and fn are skipped. skhd's hotkeys are global. The command is a
    /// shell line that may hold paths, so the title names only the program it runs.
    public static func skhd(text: String) -> [ExternalShortcut] {
        text.split(whereSeparator: \.isNewline).compactMap { line -> ExternalShortcut? in
            let l = line.trimmingCharacters(in: .whitespaces)
            guard !l.isEmpty, !l.hasPrefix("#"), !l.hasPrefix("::"), !l.contains(" < "),
                  let colon = l.range(of: ":") else { return nil }
            var keysym = String(l[..<colon.lowerBound]).replacingOccurrences(of: "->", with: "").trimmingCharacters(in: .whitespaces)
            guard !keysym.contains(";"), !keysym.contains("[") else { return nil }
            var mods: KeyCombo.Modifiers = []
            if let dash = keysym.range(of: " - ") ?? keysym.range(of: "-", options: .backwards) {
                for word in keysym[..<dash.lowerBound].split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                    guard let m = modifier(word) else { return nil }
                    mods.formUnion(m)
                }
                keysym = String(keysym[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
            guard let code = configKey(keysym) else { return nil }
            let combo = KeyCombo(keyCode: code, modifiers: mods)
            guard combo.isShortcutCandidate else { return nil }
            let command = l[colon.upperBound...].trimmingCharacters(in: .whitespaces)
            let program = command.split(separator: " ").first.map { String($0.split(separator: "/").last ?? $0) } ?? "a command"
            return ExternalShortcut(combo: combo, scope: .global, title: "Runs \(program)", source: .skhd)
        }
    }

    /// Karabiner-Elements (`~/.config/karabiner/karabiner.json`): the selected profile's complex modifications whose
    /// `from` has a key code and ⌘ or ⌃ among `modifiers.mandatory`, titled by the rule's description. Global; rules
    /// limited to some apps by a condition are skipped (their app list is a pattern, not a bundle id).
    public static func karabiner(json: Data) -> [ExternalShortcut] {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let profiles = root["profiles"] as? [[String: Any]],
              let profile = profiles.first(where: { truthy($0["selected"]) }) ?? profiles.first,
              let rules = (profile["complex_modifications"] as? [String: Any])?["rules"] as? [[String: Any]] else { return [] }
        return rules.flatMap { rule -> [ExternalShortcut] in
            let title = rule["description"] as? String ?? "Karabiner rule"
            return ((rule["manipulators"] as? [[String: Any]]) ?? []).compactMap { m -> ExternalShortcut? in
                guard (m["type"] as? String ?? "basic") == "basic", m["conditions"] == nil || !hasAppCondition(m["conditions"]),
                      let from = m["from"] as? [String: Any], let keyName = from["key_code"] as? String,
                      let code = configKey(keyName),
                      let mandatory = (from["modifiers"] as? [String: Any])?["mandatory"] as? [String] else { return nil }
                var mods: KeyCombo.Modifiers = []
                for word in mandatory {
                    guard let mod = modifier(word) else { return nil }
                    mods.formUnion(mod)
                }
                let combo = KeyCombo(keyCode: code, modifiers: mods)
                guard combo.isShortcutCandidate else { return nil }
                return ExternalShortcut(combo: combo, scope: .global, title: title, source: .karabiner)
            }
        }
    }

    private static func hasAppCondition(_ value: Any?) -> Bool {
        ((value as? [[String: Any]]) ?? []).contains { ($0["type"] as? String)?.hasPrefix("frontmost_application") == true }
    }

    /// VS Code / Cursor (`…/User/keybindings.json`, JSON with comments): the user's own bindings. A command starting with
    /// "-" removes a default, an empty one disables a key: no row. Chords ("cmd+k cmd+c") are skipped. Scope: that app.
    public static func vsCode(jsonc: String, app: AppRef) -> [ExternalShortcut] {
        guard let data = stripJSONComments(jsonc).data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap { entry -> ExternalShortcut? in
            guard let key = entry["key"] as? String, !key.contains(" "), let command = entry["command"] as? String,
                  !command.isEmpty, !command.hasPrefix("-") else { return nil }
            let parts = key.split(separator: "+").map(String.init)
            guard let last = parts.last, let code = configKey(last) else { return nil }
            var mods: KeyCombo.Modifiers = []
            for word in parts.dropLast() {
                guard let m = modifier(word) else { return nil }
                mods.formUnion(m)
            }
            let combo = KeyCombo(keyCode: code, modifiers: mods)
            guard combo.isShortcutCandidate else { return nil }
            return ExternalShortcut(combo: combo, scope: .app(app), title: words(command.split(separator: ".").last.map(String.init) ?? command),
                                    source: .vsCode, owner: app)
        }
    }

    /// Removes // and /* */ comments outside strings (VS Code's JSON with comments), and trailing commas.
    static func stripJSONComments(_ text: String) -> String {
        var out = "", inString = false, escaped = false
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i], next = text.index(after: i) < text.endIndex ? text[text.index(after: i)] : nil
            if inString {
                out.append(c)
                if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false }
                i = text.index(after: i)
                continue
            }
            if c == "\"" { inString = true; out.append(c); i = text.index(after: i); continue }
            if c == "/", next == "/" { while i < text.endIndex, text[i] != "\n" { i = text.index(after: i) }; continue }
            if c == "/", next == "*" {
                i = text.index(i, offsetBy: 2, limitedBy: text.endIndex) ?? text.endIndex
                while i < text.endIndex, !(text[i] == "*" && text.index(after: i) < text.endIndex && text[text.index(after: i)] == "/") {
                    i = text.index(after: i)
                }
                i = text.index(i, offsetBy: 2, limitedBy: text.endIndex) ?? text.endIndex
                continue
            }
            out.append(c)
            i = text.index(after: i)
        }
        return out.replacingOccurrences(of: ",\\s*([\\]}])", with: "$1", options: .regularExpression)
    }

    /// Ghostty (`~/.config/ghostty/config`): `keybind = [prefix:]trigger=action`. `global:` (any combination of the
    /// all/global/unconsumed/performable prefixes) makes it system-wide; else it works in Ghostty. Sequences (`>`),
    /// `clear`, `unbind` and `ignore` give no row.
    public static func ghostty(text: String, app: AppRef) -> [ExternalShortcut] {
        text.split(whereSeparator: \.isNewline).compactMap { line -> ExternalShortcut? in
            let l = line.trimmingCharacters(in: .whitespaces)
            guard !l.hasPrefix("#"), let eq = l.firstIndex(of: "="),
                  l[..<eq].trimmingCharacters(in: .whitespaces) == "keybind" else { return nil }
            var value = l[l.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            var global = false
            while let prefix = ["global:", "all:", "unconsumed:", "performable:"].first(where: { value.hasPrefix($0) }) {
                if prefix == "global:" { global = true }
                value = String(value.dropFirst(prefix.count))
            }
            // "super+==action": an "=" right after "+" is the key, the next one ends the trigger.
            guard var split = value.firstIndex(of: "=") else { return nil }
            if split > value.startIndex, value[value.index(before: split)] == "+" {
                guard let next = value[value.index(after: split)...].firstIndex(of: "=") else { return nil }
                split = next
            }
            let trigger = String(value[..<split]), action = String(value[value.index(after: split)...])
            guard !trigger.contains(">"), !["unbind", "ignore", ""].contains(action) else { return nil }
            let parts = trigger.split(separator: "+").map(String.init)
            guard let last = parts.last, let code = configKey(last) else { return nil }
            var mods: KeyCombo.Modifiers = []
            for word in parts.dropLast() {
                guard let m = modifier(word) else { return nil }
                mods.formUnion(m)
            }
            let combo = KeyCombo(keyCode: code, modifiers: mods)
            guard combo.isShortcutCandidate else { return nil }
            let name = action.split(separator: ":").map { $0.replacingOccurrences(of: "_", with: " ") }.joined(separator: ": ")
            return ExternalShortcut(combo: combo, scope: global ? .global : .app(app), title: name.prefix(1).uppercased() + name.dropFirst(),
                                    source: .ghostty, owner: app)
        }
    }

    // MARK: helpers

    static func carbonJSON(_ value: Any) -> KeyCombo? {
        guard let json = jsonObject(value), let code = int(json["carbonKeyCode"]), let mods = int(json["carbonModifiers"]) else {
            return nil
        }
        return KeyCombo(carbonKeyCode: code, carbonModifiers: mods)
    }

    static func jsonObject(_ value: Any) -> [String: Any]? {
        let data = (value as? String).map { Data($0.utf8) } ?? (value as? Data)
        return data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    static func int(_ value: Any?) -> Int? {
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }

    static func truthy(_ value: Any?) -> Bool {
        if let n = value as? NSNumber { return n.boolValue }
        if let s = value as? String { return s == "1" || s.lowercased() == "true" || s.lowercased() == "yes" }
        return false
    }

    private static let maccyNames: [String: String] = [
        "popup": "Open clipboard history", "runDefaultAction": "Run default action",
        "pin": "Pin (in popup)", "delete": "Delete (in popup)",
        "togglePreview": "Toggle preview (in popup)"
    ]

    /// Known `AppleSymbolicHotKeys` ids (System Settings > Keyboard > Keyboard Shortcuts names).
    static let systemNames: [Int: String] = {
        var n: [Int: String] = [
            7: "Move focus to the menu bar", 8: "Move focus to the Dock", 9: "Move focus to active or next window",
            10: "Move focus to window toolbar", 11: "Move focus to floating window", 12: "Turn keyboard access on or off",
            13: "Change the way Tab moves focus", 15: "Turn zoom on or off", 17: "Zoom in", 19: "Zoom out",
            21: "Invert colors", 23: "Turn image smoothing on or off", 25: "Increase contrast", 26: "Decrease contrast",
            27: "Move focus to next window", 28: "Save picture of screen as a file", 29: "Copy picture of screen to the clipboard",
            30: "Save picture of selected area as a file", 31: "Copy picture of selected area to the clipboard",
            32: "Mission Control", 33: "Application windows", 36: "Show Desktop", 51: "Move focus to the window drawer",
            52: "Turn Dock hiding on/off", 57: "Move focus to the status menus", 59: "Turn VoiceOver on or off",
            60: "Select the previous input source", 61: "Select next source in Input menu", 64: "Show Spotlight search",
            65: "Show Finder search window", 79: "Move left a space", 81: "Move right a space", 98: "Show Help menu",
            160: "Show Launchpad", 162: "Show Accessibility controls", 163: "Show Notification Center",
            175: "Turn Do Not Disturb on/off", 184: "Screenshot and recording options", 190: "Quick Note",
            159: "Show contextual menu", 233: "Minimize", 34: "Mission Control (slow motion)",
            35: "Application windows (slow motion)", 37: "Show Desktop (slow motion)",
            80: "Move left a space (slow motion)", 82: "Move right a space (slow motion)"
        ]
        for d in 1...16 { n[117 + d] = "Switch to Desktop \(d)" }
        return n
    }()
}
