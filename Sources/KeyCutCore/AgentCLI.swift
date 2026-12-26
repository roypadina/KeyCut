import Foundation

/// The `keycut` command line: every command, its options, help, and the parse of argv. Shared by the CLI (help, usage
/// errors without the app) and the app (which runs the parsed command through AppController).
public enum AgentCLI {
    public struct Command: Sendable {
        public let name: String  // "shortcuts add"
        public let usage: String  // after the name
        public let summary: String
        public let example: String
        let values: Set<String>  // options that take a value
        let flags: Set<String>  // options without one
        let required: Set<String>
        let positionals: ClosedRange<Int>
    }

    /// One parsed call.
    public struct Invocation: Equatable, Sendable {
        public var command: String
        public var positionals: [String] = []
        public var options: [String: String] = [:]
        public var flags: Set<String> = []
        public var json = false
        public var help: String?  // set: print this instead of running anything

        public func option(_ name: String) -> String? { options[name] }
        public func has(_ flag: String) -> Bool { flags.contains(flag) }
    }

    public struct UsageError: Error, Equatable, CustomStringConvertible {
        public let description: String
        public init(description: String) { self.description = description }
    }

    private static func c(_ name: String, _ usage: String, _ summary: String, _ example: String, values: Set<String> = [],
                          flags: Set<String> = [], required: Set<String> = [], positionals: ClosedRange<Int> = 0...0) -> Command {
        Command(name: name, usage: usage, summary: summary, example: example, values: values, flags: flags, required: required,
                positionals: positionals)
    }

    public static let commands: [Command] = [
        c("shortcuts list", "[--app <app>] [--global] [--search <text>]",
          "List your shortcuts (id, keys, name, where, owner, uses). --app matches the app it works in or its owner; --global every Global one; --search the name or an app name.",
          "keycut shortcuts list --app \"Wispr Flow\"", values: ["app", "search"], flags: ["global"]),
        c("shortcuts add", "--keys <keys> --name <text> (--app <app> | --global [--owner <app>]) [--show-name on|off]",
          "Add a shortcut to your list. --owner: the app a Global shortcut belongs to (it lists under that app).",
          "keycut shortcuts add --keys opt+m --name \"Start Notetaker\" --global --owner \"Wispr Flow\" --show-name on",
          values: ["keys", "name", "app", "show-name", "owner"], flags: ["global"], required: ["keys", "name"]),
        c("shortcuts rename", "<shortcut> --name <text> [--in <app>|global]", "Rename (describe) a shortcut.",
          "keycut shortcuts rename opt+m --name \"Start Notetaker\"", values: ["name", "in"], required: ["name"], positionals: 1...1),
        c("shortcuts edit", "<shortcut> [--keys <keys>] [--name <text>] [--app <app> | --global] [--owner <app>|none] [--show-name on|off] [--in <app>|global]",
          "Change a shortcut's keys, name, where it works, owner (Global only; none removes it) or show-name.",
          "keycut shortcuts edit opt+m --owner \"Wispr Flow\" --name \"Start Notetaker\"",
          values: ["keys", "name", "app", "show-name", "in", "owner"], flags: ["global"], positionals: 1...1),
        c("shortcuts remove", "<shortcut> [--in <app>|global]", "Remove a shortcut from your list.", "keycut shortcuts remove cmd+shift+s --in Safari",
          values: ["in"], positionals: 1...1),
        c("shortcuts ignore-clash", "<shortcut> [--in <app>|global]",
          "Ignore the clash mark of one shortcut (another app or macOS on the same keys).",
          "keycut shortcuts ignore-clash hyper+c", values: ["in"], positionals: 1...1),
        c("review not-owner", "<waiting> [--in <app>]", "The guessed app doesn't own it: keep it waiting with no app.",
          "keycut review not-owner hyper+c", values: ["in"], positionals: 1...1),
        c("review list", "", "List the shortcuts waiting in Review.", "keycut review list"),
        c("review remember", "<waiting> --name <text> [--app <app> | --global [--owner <app>|none]] [--show-name on|off]",
          "Keep a waiting shortcut with a name.", "keycut review remember hyper+u --name \"Open Ghostex\" --global",
          values: ["name", "app", "show-name", "in", "owner"], flags: ["global"], required: ["name"], positionals: 1...1),
        c("review dismiss", "<waiting> [--in <app>]", "Dismiss: ask again the next time it is pressed.", "keycut review dismiss hyper+u",
          values: ["in"], positionals: 1...1),
        c("review ignore-forever", "<waiting> [--in <app>]", "Never ask about it again (see ignored list).",
          "keycut review ignore-forever ctrl+cmd+n", values: ["in"], positionals: 1...1),
        c("library list", "[--category <id>] [--app <app>]",
          "Without options: the built-in categories with how many rows show. With one: its rows (id, keys, title, shown).",
          "keycut library list --category general", values: ["category", "app"]),
        c("library show", "(--row <id> | --category <id> | --app <app>)", "Show built-in rows in your list (the active preset).",
          "keycut library show --category general", values: ["row", "category", "app"]),
        c("library hide", "(--row <id> | --category <id> | --app <app>)", "Hide built-in rows from your list.",
          "keycut library hide --app com.apple.Safari", values: ["row", "category", "app"]),
        c("library offer", "<row> on|off",
          "Offer When Pressed: a built-in shortcut (row id or keys) waits in Review when pressed (on), or stays silent (off).",
          "keycut library offer cmd+shift+t on", positionals: 2...2),
        c("library reset-offered", "", "Reset Built-in: stop offering every built-in shortcut you turned on.",
          "keycut library reset-offered"),
        c("presets list", "", "List presets; * marks the one in use.", "keycut presets list"),
        c("presets switch", "<preset>", "Use another preset (name or id).", "keycut presets switch \"Only Mine\"", positionals: 1...1),
        c("presets create", "<name> [--from <preset>]", "A new preset, copied from the one in use or --from.",
          "keycut presets create Work --from Default", values: ["from"], positionals: 1...1),
        c("presets rename", "<preset> <name>", "Rename one of your presets.", "keycut presets rename Work \"Work Mac\"", positionals: 2...2),
        c("presets delete", "<preset>", "Delete one of your presets.", "keycut presets delete Work", positionals: 1...1),
        c("presets reset", "<preset>", "Reset a built-in preset to how it shipped.", "keycut presets reset Default", positionals: 1...1),
        c("ignored list", "", "List the shortcuts you chose to ignore.", "keycut ignored list"),
        c("ignored remove", "<id>", "Stop ignoring one (it is offered again when pressed).", "keycut ignored remove 45-8-com.apple.Safari",
          positionals: 1...1),
        c("clashes list", "[--ignored]",
          "List clashes: two global owners, a hotkey over an app's menu command, two commands on one key. --ignored: the ids you ignored.",
          "keycut clashes list", flags: ["ignored"]),
        c("clashes ignore", "<clash id>", "Ignore a clash: it leaves the list.", "keycut clashes ignore global-15-15", positionals: 1...1),
        c("clashes unignore", "<clash id>", "List an ignored clash again (ids: keycut clashes list --ignored).",
          "keycut clashes unignore global-15-15", positionals: 1...1),
        c("order list", "", "The quick list's own order: every row (Manual) and the app groups (Manual by App), with their ids.",
          "keycut order list"),
        c("order move", "<row> (--before <row> | --after <row>)", "Manual: put a row before or after another.",
          "keycut order move opt+m --before cmd+shift", values: ["before", "after"], positionals: 1...1),
        c("order move-app", "<group> (--before <group> | --after <group>)",
          "Manual by App: put an app's group before or after another (global, a category id like general, or an app).",
          "keycut order move-app Safari --before global", values: ["before", "after"], positionals: 1...1),
        c("order reset", "", "Forget the manual order: rows and groups go back to their A–Z places.", "keycut order reset"),
        c("scan run", "", "Scan This Mac: read every source again (and open apps' menus when allowed), then report.",
          "keycut scan run"),
        c("settings list", "", "Every setting with its value.", "keycut settings list"),
        c("settings get", "<key>", "One setting's value.", "keycut settings get sort", positionals: 1...1),
        c("settings set", "<key> <value>", "Change a setting.", "keycut settings set sort manual-by-app", positionals: 2...2),
    ]

    public static func command(_ name: String) -> Command? { commands.first { $0.name == name } }

    /// argv after the program name. `--json` anywhere; `help`, `--help` and `-h` give help instead of running.
    public static func parse(_ args: [String]) throws -> Invocation {
        var args = args
        let json = args.contains("--json")
        args.removeAll { $0 == "--json" }
        let wantsHelp = args.contains { $0 == "--help" || $0 == "-h" }
        args.removeAll { $0 == "--help" || $0 == "-h" }
        if args.first == "help" {
            return Invocation(command: "help", json: json, help: help(args.dropFirst().joined(separator: " ")))
        }
        guard let group = args.first else { return Invocation(command: "help", json: json, help: help("")) }
        let groups = Set(commands.map { String($0.name.split(separator: " ")[0]) })
        guard groups.contains(group) else { throw UsageError(description: "unknown command \"\(group)\" (keycut help lists them)") }
        guard args.count > 1, let spec = command("\(group) \(args[1])") else {
            if wantsHelp || args.count == 1 { return Invocation(command: "help", json: json, help: help(group)) }
            throw UsageError(description: "unknown command \"\(group) \(args[1])\" (keycut help \(group) lists them)")
        }
        if wantsHelp { return Invocation(command: "help", json: json, help: help(spec.name)) }

        var inv = Invocation(command: spec.name, json: json)
        var i = 2
        while i < args.count {
            let a = args[i]
            if a.hasPrefix("--") {
                let name = String(a.dropFirst(2))
                if spec.flags.contains(name) {
                    inv.flags.insert(name)
                } else if spec.values.contains(name) {
                    guard i + 1 < args.count else { throw UsageError(description: "\(a) needs a value") }
                    i += 1
                    inv.options[name] = args[i]
                } else {
                    throw UsageError(description: "\(spec.name) has no option \(a) (usage: keycut \(spec.name) \(spec.usage))")
                }
            } else {
                inv.positionals.append(a)
            }
            i += 1
        }
        guard spec.positionals.contains(inv.positionals.count) else {
            throw UsageError(description: "usage: keycut \(spec.name) \(spec.usage)")
        }
        if let missing = spec.required.subtracting(inv.options.keys).sorted().first {
            throw UsageError(description: "--\(missing) is required (usage: keycut \(spec.name) \(spec.usage))")
        }
        if inv.options["app"] != nil && inv.has("global") { throw UsageError(description: "use --app or --global, not both") }
        if inv.options["app"] != nil && inv.options["owner"] != nil {
            throw UsageError(description: "--owner is for Global shortcuts; an app's own shortcut already belongs to it")
        }
        if spec.name == "shortcuts add", inv.options["app"] == nil, !inv.has("global") {
            throw UsageError(description: "say where it works: --app <app> or --global")
        }
        if spec.name == "library show" || spec.name == "library hide", inv.options.count != 1 {
            throw UsageError(description: "give one of --row, --category or --app")
        }
        if spec.name.hasPrefix("order move"), (inv.options["before"] == nil) == (inv.options["after"] == nil) {
            throw UsageError(description: "give one of --before or --after")
        }
        if spec.name == "library offer", onOff(inv.positionals[1]) == nil { throw UsageError(description: "library offer takes on or off") }
        if let v = inv.options["show-name"], onOff(v) == nil { throw UsageError(description: "--show-name takes on or off") }
        if let keys = inv.options["keys"] {
            let combo = try keysOrUsage(keys)
            guard combo.isShortcutCandidate || combo.isOptionKey || combo.isModifierOnly else {
                throw UsageError(description: "KeyCut never sees \(combo.display) pressed: use ⌘ or ⌃, ⌥ or ⌥⇧ with a key, or modifiers only")
            }
        }
        return inv
    }

    /// on/yes/true/1 and off/no/false/0.
    public static func onOff(_ v: String) -> Bool? {
        switch v.lowercased() {
        case "on", "yes", "true", "1": true
        case "off", "no", "false", "0": false
        default: nil
        }
    }

    public static func keysOrUsage(_ text: String) throws -> KeyCombo {
        do { return try KeySyntax.parse(text) } catch let f as KeySyntax.Failure { throw UsageError(description: f.description) }
    }

    // MARK: help

    public static let keySyntax = """
        KEYS
          Modifiers first, joined by +: cmd (⌘), ctrl (⌃), opt (⌥, alt), shift (⇧), hyper (all four).
          Keys: a–z, 0–9, f1–f20, space, return, tab, esc, delete, forwarddelete, left, right, up, down,
          home, end, pageup, pagedown, and - = [ ] ; ' , . / \\ `. Symbols work too: ⌥M, ⇧⌘S.
            opt+m            ⌥M
            cmd+shift+s      ⇧⌘S
            ctrl+opt+cmd+s   ⌃⌥⌘S
            hyper+r          ⌃⌥⇧⌘R
            cmd+shift        ⇧⌘ held, no key (modifier-only, e.g. push to talk)
            cmd+shift+shift  ⌘ held, ⇧ tapped twice (modifier-only)
        """

    public static let referencing = """
        ADDRESSING
          <shortcut>  an id from `keycut shortcuts list` (the first 8 characters are enough), or its keys
                      (opt+m) when they are unique; --in <app>|global narrows keys to one place.
          <waiting>   an id from `keycut review list`, or its keys.
          <app>       a bundle id (com.apple.Safari) or an app name (Safari, "Wispr Flow").
          <preset>    a preset's name or id.
          <row>       a quick-list row: an id from `keycut order list` or `keycut library list --category <id>`
                      (your shortcuts: the first 8 characters are enough), or its keys when they are unique.
          <group>     global, a category id (general, edit, windows, macos) or an app.
          <clash id>  an id from `keycut clashes list`.
        """

    public static let footer = """
        OUTPUT
          Text by default; --json on any command prints JSON instead.
        EXIT CODES
          0 ok · 1 failed · 2 usage error · 3 KeyCut is not running · 4 not found or ambiguous
        KeyCut must be running: the command talks to the app, which applies every change (undo works, the
        windows update). Every setting key and its values: keycut help settings; current values: keycut settings list.
        """

    /// "": everything; a group ("shortcuts"); or one command ("shortcuts add").
    public static func help(_ topic: String) -> String {
        let topic = topic.trimmingCharacters(in: .whitespaces)
        if let spec = command(topic) {
            return "keycut \(spec.name)\(spec.usage.isEmpty ? "" : " " + spec.usage)\n  \(spec.summary)\n  Example: \(spec.example)\n\n"
                + (spec.name.hasPrefix("settings ") ? settingsHelp + "\n\n"
                    : spec.values.contains("keys") || spec.positionals.upperBound > 0 ? keySyntax + "\n\n" + referencing + "\n\n" : "")
                + footer
        }
        let list = commands.filter { topic.isEmpty || $0.name.hasPrefix(topic + " ") }
        guard !list.isEmpty else { return "keycut: no help for \"\(topic)\"\n\n" + help("") }
        let lines = list.map { "  keycut \($0.name)\($0.usage.isEmpty ? "" : " " + $0.usage)\n      \($0.summary)\n      e.g. \($0.example)" }
        let intro = topic.isEmpty ? "keycut: manage KeyCut (shortcuts, Review, Library, presets, settings) from the command line.\n\nCOMMANDS\n"
            : "COMMANDS\n"
        return intro + lines.joined(separator: "\n") + "\n  keycut help [command]   this help; also keycut <command> --help\n\n"
            + keySyntax + "\n\n" + referencing + "\n\n" + settingsHelp + "\n\n" + footer
    }

    static var settingsHelp: String {
        "SETTINGS (keycut settings get|set <key> [value])\n"
            + AgentSettings.all.map { "  \($0.key.padding(toLength: 22, withPad: " ", startingAt: 0)) \($0.values)  \($0.summary)" }
                .joined(separator: "\n")
    }
}

/// Every setting the app has, as `keycut settings` keys. The app answers get/set for each; a test keeps the Settings
/// window and this list in step.
public enum AgentSettings {
    public struct Setting: Sendable {
        public let key: String
        public let values: String
        public let summary: String
    }

    private static func s(_ key: String, _ values: String, _ summary: String) -> Setting { Setting(key: key, values: values, summary: summary) }

    public static let sortValues: [String: QuickListSort] = [
        "most-used": .mostUsed, "recently-used": .recentlyUsed, "manual": .manual, "manual-by-app": .manualByApp
    ]

    public static let all: [Setting] = [
        s("quick-list-hotkey", "<keys>|none", "Opens the quick list from any app"),
        s("window-hotkey", "<keys>|none", "Opens the Shortcuts window from any app"),
        s("sort", "most-used|recently-used|manual|manual-by-app", "How the quick list is ordered"),
        s("usage-counts", "on|off", "Each shortcut's use count in the quick list"),
        s("show-stale", "on|off", "One shortcut you haven't used lately in the quick list"),
        s("watching", "on|off", "Watch for new shortcuts"),
        s("read-menus", "on|off", "Read open apps' menus (needs Accessibility, allowed in the app)"),
        s("read-sandboxed-apps", "on|off", "Also read sandboxed apps' hotkeys (macOS asks once)"),
        s("launch-at-login", "on|off", "Open KeyCut at login"),
        s("updates.automatic", "on|off", "Check for updates automatically"),
        s("guide.tour-due", "on|off", "Show the KeyCut Guide at the next launch"),
        s("preset.search-hidden", "on|off", "Search finds hidden built-in shortcuts (preset in use)"),
        s("preset.pc-keys", "on|off", "Show PC keys (preset in use)"),
        s("preset.apps", "all|<bundle id>,<bundle id>…", "Which apps the lists hold (preset in use)"),
    ] + ShortcutSource.allCases.filter { $0 != .keyCut }.map { s("source.\($0.rawValue)", "on|off", "Read shortcuts from \($0.title)") }

    public static func setting(_ key: String) -> Setting? { all.first { $0.key == key } }
}
