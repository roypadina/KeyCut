import Foundation

/// Where a built-in row applies. Never persisted (`Scope` is the persisted form).
public enum BuiltinScope: Hashable, Sendable {
    case global  // handled by macOS itself, whatever app is in front
    case anyApp  // a standard command most apps have
    case app(String)  // bundle id
}

/// A shortcut every Mac has: KeyCut knows it, never asks about it, and lists it only when the user shows it.
public struct BuiltinShortcut: Hashable, Sendable, Identifiable {
    public var combo: KeyCombo
    public var title: String
    public var scope: BuiltinScope
    public var category: String
    public var pc: String?  // the Windows key for the same action, checked against Microsoft's and Google's pages
    public var id: String  // persisted in presets.json: "<keyCode>-<mods>-<global|any|bundle id>", or "sys-<symbolic id>"
    /// The app that answers the keys, when the row stands for a shortcut found on this Mac (never in the catalogue).
    public var owner: AppRef?
    /// An app menu row's menu ("Go", "File › Export"); not persisted.
    public var menuPath: String?

    public init(combo: KeyCombo, title: String, scope: BuiltinScope, category: String, pc: String? = nil,
                owner: AppRef? = nil, id: String? = nil) {
        self.combo = combo
        self.title = title
        self.scope = scope
        self.category = category
        self.pc = pc
        self.owner = owner
        let where_: String = switch scope {
        case .global: "global"
        case .anyApp: "any"
        case let .app(bundleID): bundleID
        }
        self.id = id ?? "\(combo.keyCode)-\(combo.modifiers.rawValue)-\(where_)"
    }

    /// Tier B (General): left out of search while hidden.
    public var basic: Bool { category == BuiltinCatalog.general }

    /// Tier M: a command read from an app's menu bar (category "menu:<bundle id>", id "m-<keyCode>-<mods>-<bundle id>").
    public init(menu row: MenuItemRow, app: AppRef) {
        self.init(combo: row.combo, title: row.title, scope: .app(app.bundleID), category: BuiltinCatalog.menuCategoryPrefix + app.bundleID,
                  owner: app, id: "m-\(row.combo.keyCode)-\(row.combo.modifiers.rawValue)-\(app.bundleID)")
        menuPath = row.path.isEmpty ? nil : row.path.joined(separator: " › ")
    }

    public var isMenu: Bool { category.hasPrefix(BuiltinCatalog.menuCategoryPrefix) }
}

/// A group of built-in rows on the Hidden page and in the lists. App categories list only when one of their apps
/// is installed.
public struct BuiltinCategory: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var bundleIDs: [String]  // empty = not tied to an app

    public init(id: String, name: String, bundleIDs: [String]) {
        self.id = id
        self.name = name
        self.bundleIDs = bundleIDs
    }
}

/// The bundled catalogue. Rows were checked on 2026-12-04 against Apple's "Mac keyboard shortcuts" page, the Safari,
/// Terminal and Mail user guides, Apple's archived Xcode shortcut table (plus its testing guide and WWDC21 for
/// ⌘U / ⇧⌘B), Google's Chrome shortcut page and Microsoft's Edge page; the ⌃ and ⌥ text rows match AppKit's
/// StandardKeyBinding.dict. Rows that could not be confirmed were left out. PC keys come from Microsoft's
/// "Keyboard shortcuts in Windows" page and Chrome's Windows column. Add an app in one block, by pull request.
public enum BuiltinCatalog {
    public static let general = "general", edit = "edit", windows = "windows", macos = "macos", finderCategory = "finder"
    public static let finderID = "com.apple.finder", safariID = "com.apple.Safari", terminalID = "com.apple.Terminal"
    public static let mailID = "com.apple.mail", xcodeID = "com.apple.dt.Xcode", chromeID = "com.google.Chrome"
    public static let edgeID = "com.microsoft.edgemac"

    public static let categories: [BuiltinCategory] = [
        BuiltinCategory(id: general, name: "General", bundleIDs: []),
        BuiltinCategory(id: edit, name: "Edit", bundleIDs: []),
        BuiltinCategory(id: windows, name: "Windows & Tabs", bundleIDs: []),
        BuiltinCategory(id: macos, name: "macOS", bundleIDs: []),
        BuiltinCategory(id: "finder", name: "Finder", bundleIDs: [finderID]),
        BuiltinCategory(id: "browser", name: "Browser", bundleIDs: [safariID, chromeID, edgeID]),
        BuiltinCategory(id: "terminal", name: "Terminal", bundleIDs: [terminalID]),
        BuiltinCategory(id: "mail", name: "Mail", bundleIDs: [mailID]),
        BuiltinCategory(id: "xcode", name: "Xcode", bundleIDs: [xcodeID])
    ]

    public static func category(_ id: String) -> BuiltinCategory? { categories.first { $0.id == id } }

    /// App menu categories: "menu:<bundle id>", one per app whose menus were read. In no built-in preset.
    public static let menuCategoryPrefix = "menu:"

    /// Display names of the catalogue's apps (the app may be named otherwise on disk; this is for titles only).
    public static func appName(_ bundleID: String) -> String {
        [finderID: "Finder", safariID: "Safari", terminalID: "Terminal", mailID: "Mail", xcodeID: "Xcode",
         chromeID: "Chrome", edgeID: "Microsoft Edge"][bundleID] ?? AppNames.fallback(bundleID)
    }

    /// Every catalogue row, in display order inside each category (most used first).
    public static let all: [BuiltinShortcut] =
        block(general, .anyApp, generalRows) + block(edit, .anyApp, editRows) + block(windows, .anyApp, windowsRows)
        + block(macos, .global, macosFixedRows)
        + block("finder", .app(finderID), finderRows)
        + block("browser", .app(safariID), safariRows) + block("browser", .app(chromeID), chromeRows)
        + block("browser", .app(edgeID), edgeRows)
        + block("terminal", .app(terminalID), terminalRows) + block("mail", .app(mailID), mailRows)
        + block("xcode", .app(xcodeID), xcodeRows)

    /// Row text: `combo`, title, optional PC key, and `G` when a row of an any-app block is global (macOS handles it).
    typealias Row = (combo: String, title: String, pc: String?, global: Bool)

    static func block(_ category: String, _ scope: BuiltinScope, _ rows: [Row]) -> [BuiltinShortcut] {
        rows.compactMap { r in
            KeyCombo(text: r.combo).map {
                BuiltinShortcut(combo: $0, title: r.title, scope: r.global ? .global : scope, category: category, pc: r.pc)
            }
        }
    }

    private static func r(_ combo: String, _ title: String, pc: String? = nil, global: Bool = false) -> Row {
        (combo, title, pc, global)
    }

    // MARK: General (tier B), display order

    static let generalRows: [Row] = [
        r("cmd+c", "Copy", pc: "Ctrl+C"), r("cmd+v", "Paste", pc: "Ctrl+V"), r("cmd+x", "Cut", pc: "Ctrl+X"),
        r("cmd+z", "Undo", pc: "Ctrl+Z"), r("shift+cmd+z", "Redo", pc: "Ctrl+Y"), r("cmd+a", "Select All", pc: "Ctrl+A"),
        r("cmd+s", "Save", pc: "Ctrl+S"), r("cmd+o", "Open", pc: "Ctrl+O"), r("cmd+n", "New", pc: "Ctrl+N"),
        r("cmd+p", "Print", pc: "Ctrl+P"), r("cmd+w", "Close", pc: "Ctrl+W"), r("cmd+q", "Quit", pc: "Alt+F4"),
        r("cmd+t", "New Tab", pc: "Ctrl+T"), r("shift+cmd+t", "Reopen Closed Tab", pc: "Ctrl+Shift+T"),
        r("cmd+f", "Find", pc: "Ctrl+F"), r("cmd+g", "Find Next", pc: "Ctrl+G"), r("shift+cmd+g", "Find Previous", pc: "Ctrl+Shift+G"),
        r("cmd+e", "Varies by app (Use Selection for Find, Eject)"), r("cmd+h", "Hide App"), r("opt+cmd+h", "Hide Others"),
        r("cmd+m", "Minimize", pc: "Win+Down"), r("cmd+,", "Settings"), r("cmd+b", "Bold", pc: "Ctrl+B"),
        r("cmd+i", "Italic", pc: "Ctrl+I"), r("cmd+u", "Underline", pc: "Ctrl+U"), r("cmd+r", "Reload", pc: "F5"),
        r("cmd+l", "Go to the address or location field", pc: "Ctrl+L"), r("cmd+k", "Varies by app (Clear, Insert Link)"),
        r("cmd+=", "Zoom In", pc: "Ctrl+Plus"), r("cmd+-", "Zoom Out", pc: "Ctrl+Minus"), r("cmd+0", "Actual Size", pc: "Ctrl+0")
    ] + (1...9).map { r("cmd+\($0)", "Tab or view \($0)", pc: "Ctrl+\($0)") } + [
        r("cmd+tab", "Next app", pc: "Alt+Tab", global: true), r("shift+cmd+tab", "Previous app", global: true),
        r("cmd+`", "Next window"), r("shift+cmd+`", "Previous window"),
        r("cmd+space", "Spotlight or your launcher", pc: "Win", global: true),
        r("ctrl+space", "Previous input source", pc: "Win+Space", global: true),
        r("ctrl+tab", "Next tab", pc: "Ctrl+Tab"), r("ctrl+shift+tab", "Previous tab", pc: "Ctrl+Shift+Tab"),
        r("cmd+delete", "Delete to the start of the line / Move to Trash"), r("opt+cmd+delete", "Delete (varies by app)"),
        r("cmd+left", "Start of line"), r("cmd+right", "End of line"),
        r("cmd+up", "Start of document", pc: "Ctrl+Home"), r("cmd+down", "End of document", pc: "Ctrl+End"),
        r("shift+cmd+left", "Select to the start of the line", pc: "Shift+Home"),
        r("shift+cmd+right", "Select to the end of the line", pc: "Shift+End"),
        r("shift+cmd+up", "Select to the start of the document", pc: "Ctrl+Shift+Home"),
        r("shift+cmd+down", "Select to the end of the document"),
        r("opt+cmd+left", "Previous tab or pane (varies by app)"), r("opt+cmd+right", "Next tab or pane (varies by app)"),
        r("opt+cmd+up", "Varies by app"), r("opt+cmd+down", "Varies by app"),
        r("shift+cmd+=", "Zoom In (⌘+)")
    ]

    // MARK: Edit (tier C)

    static let editRows: [Row] = [
        r("ctrl+a", "Move to the start of the line"), r("ctrl+e", "Move to the end of the line"),
        r("ctrl+b", "Move back one character"), r("ctrl+f", "Move forward one character"),
        r("ctrl+n", "Move down one line"), r("ctrl+p", "Move up one line"),
        r("ctrl+d", "Delete forward (terminals: end of input)"), r("ctrl+k", "Delete to the end of the line"),
        r("ctrl+l", "Centre the cursor (terminals: clear the screen)"), r("ctrl+c", "Interrupt the running command (terminals)"),
        r("ctrl+r", "Search command history (terminals)"), r("ctrl+u", "Delete the line (terminals)"),
        r("ctrl+w", "Delete the previous word (terminals)"), r("ctrl+z", "Suspend the running command (terminals)"),
        r("ctrl+h", "Delete backward"), r("ctrl+y", "Paste what ⌃K deleted"), r("ctrl+o", "Insert a new line after the cursor"),
        r("ctrl+t", "Swap the two characters around the cursor"), r("ctrl+v", "Page down"),
        r("ctrl+cmd+space", "Emoji & Symbols", pc: "Win+Period"), r("ctrl+cmd+d", "Look up the word under the pointer"),
        r("opt+shift+cmd+v", "Paste and Match Style", pc: "Ctrl+Shift+V"), r("opt+cmd+c", "Copy Style"),
        r("opt+cmd+v", "Paste Style"), r("cmd+;", "Find the next misspelled word"), r("shift+cmd+;", "Show Spelling and Grammar"),
        r("opt+left", "Move to the previous word", pc: "Ctrl+Left"), r("opt+right", "Move to the next word", pc: "Ctrl+Right"),
        r("opt+shift+left", "Select the previous word", pc: "Ctrl+Shift+Left"),
        r("opt+shift+right", "Select the next word", pc: "Ctrl+Shift+Right"),
        r("opt+up", "Move to the start of the paragraph"), r("opt+down", "Move to the end of the paragraph"),
        r("opt+delete", "Delete the previous word", pc: "Ctrl+Backspace"),
        r("opt+forwarddelete", "Delete the next word", pc: "Ctrl+Delete")
    ]

    // MARK: Windows & Tabs (tier C)

    static let windowsRows: [Row] = [
        r("ctrl+cmd+f", "Enter or exit full screen", pc: "F11"), r("opt+cmd+w", "Close All Windows"),
        r("opt+cmd+m", "Minimize All"), r("cmd+[", "Back", pc: "Alt+Left"), r("cmd+]", "Forward", pc: "Alt+Right"),
        r("shift+cmd+s", "Save As / Duplicate")
    ]

    // MARK: macOS (tier S): Apple-menu rows, not symbolic hotkeys

    static let macosFixedRows: [Row] = [
        r("opt+cmd+escape", "Force Quit", pc: "Ctrl+Shift+Esc"), r("ctrl+cmd+q", "Lock Screen", pc: "Win+L"),
        r("shift+cmd+q", "Log Out"), r("opt+shift+cmd+q", "Log Out immediately")
    ]

    // MARK: Apps (tier A)

    static let finderRows: [Row] = [
        r("shift+cmd+n", "New Folder", pc: "Ctrl+Shift+N"), r("cmd+i", "Get Info", pc: "Alt+Enter"), r("cmd+d", "Duplicate"),
        r("cmd+delete", "Move to Trash"), r("cmd+y", "Quick Look"), r("shift+cmd+g", "Go to Folder"),
        r("cmd+up", "Open the enclosing folder", pc: "Alt+Up"), r("cmd+down", "Open the selected item"),
        r("ctrl+cmd+n", "New Folder with Selection"), r("opt+cmd+n", "New Smart Folder"), r("opt+cmd+i", "Show Inspector"),
        r("opt+cmd+y", "Quick Look slideshow"), r("shift+cmd+delete", "Empty Trash"),
        r("opt+shift+cmd+delete", "Empty Trash without asking"), r("cmd+e", "Eject"), r("cmd+k", "Connect to Server"),
        r("cmd+r", "Show Original (of an alias)"), r("ctrl+cmd+a", "Make Alias"), r("opt+cmd+v", "Move the copied items here"),
        r("shift+cmd+c", "Go to Computer"), r("shift+cmd+d", "Go to Desktop"), r("shift+cmd+f", "Go to Recents"),
        r("shift+cmd+h", "Go to Home"), r("shift+cmd+i", "Go to iCloud Drive"), r("shift+cmd+k", "Go to Network"),
        r("shift+cmd+o", "Go to Documents"), r("shift+cmd+r", "Go to AirDrop"), r("shift+cmd+u", "Go to Utilities"),
        r("opt+cmd+l", "Go to Downloads"), r("cmd+1", "View as Icons"), r("cmd+2", "View as List"),
        r("cmd+3", "View as Columns"), r("cmd+4", "View as Gallery"), r("cmd+j", "Show View Options"),
        r("cmd+/", "Show or hide the status bar"), r("opt+cmd+p", "Show or hide the path bar"),
        r("opt+cmd+s", "Show or hide the sidebar"), r("opt+cmd+t", "Show or hide the toolbar"),
        r("shift+cmd+p", "Show or hide the preview"), r("shift+cmd+t", "Show or hide the tab bar"),
        r("ctrl+cmd+t", "Add to the sidebar"), r("ctrl+shift+cmd+t", "Add to the Dock")
    ]

    static let safariRows: [Row] = [
        r("shift+cmd+\\", "Tab Overview"), r("shift+cmd+r", "Show Reader"), r("shift+cmd+d", "Add to Reading List"),
        r("ctrl+cmd+1", "Bookmarks sidebar"), r("ctrl+cmd+2", "Reading List sidebar"), r("shift+cmd+h", "Go to the homepage"),
        r("shift+cmd+[", "Previous tab"), r("shift+cmd+]", "Next tab")
    ]

    static let chromeRows: [Row] = [
        r("shift+cmd+n", "New Incognito window", pc: "Ctrl+Shift+N"), r("cmd+d", "Bookmark this tab", pc: "Ctrl+D"),
        r("cmd+y", "History", pc: "Ctrl+H"), r("shift+cmd+j", "Downloads", pc: "Ctrl+J"),
        r("shift+cmd+r", "Reload ignoring the cache", pc: "Ctrl+Shift+R"), r("opt+cmd+i", "Developer Tools"),
        r("shift+cmd+b", "Show or hide the bookmarks bar", pc: "Ctrl+Shift+B"),
        r("shift+cmd+delete", "Clear browsing data", pc: "Ctrl+Shift+Delete"),
        r("shift+cmd+d", "Bookmark all tabs", pc: "Ctrl+Shift+D"), r("opt+cmd+b", "Bookmark manager", pc: "Ctrl+Shift+O"),
        r("opt+cmd+j", "JavaScript Console"), r("opt+cmd+u", "View Source", pc: "Ctrl+U"),
        r("shift+cmd+m", "Switch profile or browse as a guest", pc: "Ctrl+Shift+M")
    ]

    static let edgeRows: [Row] = [
        r("shift+cmd+n", "New InPrivate window"), r("cmd+d", "Save this tab as a favorite"), r("cmd+y", "History"),
        r("opt+cmd+l", "Downloads"), r("shift+cmd+r", "Reload ignoring the cache"), r("shift+cmd+c", "Developer tools"),
        r("shift+cmd+b", "Show or hide the favorites bar"), r("shift+cmd+delete", "Clear browsing data"),
        r("shift+cmd+d", "Save all tabs as favorites"), r("shift+cmd+v", "Paste as plain text"),
        r("opt+cmd+j", "JavaScript Console"), r("shift+cmd+m", "Switch profile or browse as a guest")
    ]

    static let terminalRows: [Row] = [
        r("shift+cmd+n", "New Command"), r("shift+cmd+k", "New Remote Connection"), r("cmd+d", "Split the window into two panes"),
        r("shift+cmd+d", "Close the split pane"), r("cmd+i", "Show or hide the Inspector"), r("shift+cmd+i", "Rename the tab"),
        r("cmd+k", "Clear to the start"), r("cmd+l", "Clear to the previous mark"), r("cmd+up", "Jump to the previous mark"),
        r("cmd+down", "Jump to the next mark"), r("cmd+u", "Mark"), r("shift+cmd+u", "Unmark"),
        r("shift+cmd+a", "Select between marks"), r("shift+cmd+v", "Paste the selection"), r("ctrl+cmd+v", "Paste escaped text"),
        r("cmd+r", "Allow mouse reporting on/off"), r("opt+cmd+r", "Soft reset"), r("shift+cmd+\\", "Show all tabs"),
        r("cmd+home", "Scroll to the top"), r("cmd+end", "Scroll to the bottom"), r("cmd+pageup", "Page up"),
        r("cmd+pagedown", "Page down")
    ]

    static let mailRows: [Row] = [
        r("shift+cmd+n", "Get New Mail"), r("cmd+r", "Reply"), r("shift+cmd+r", "Reply All"), r("shift+cmd+f", "Forward"),
        r("shift+cmd+e", "Redirect"), r("shift+cmd+d", "Send"), r("shift+cmd+a", "Attach files"),
        r("shift+cmd+v", "Paste as Quotation"), r("shift+cmd+u", "Mark as read or unread"), r("shift+cmd+j", "Move to Junk"),
        r("opt+cmd+j", "Erase Junk Mail"), r("ctrl+cmd+a", "Archive"), r("cmd+l", "Turn the message filter on or off"),
        r("cmd+0", "Show the Mail viewer"), r("ctrl+cmd+s", "Show or hide the Mail sidebar"), r("opt+cmd+b", "Add a Bcc field"),
        r("opt+cmd+r", "Add a Reply-To field")
    ]

    static let xcodeRows: [Row] = [
        r("cmd+b", "Build"), r("cmd+r", "Run"), r("cmd+.", "Stop"), r("cmd+u", "Test"), r("cmd+i", "Profile"),
        r("shift+cmd+b", "Analyze"), r("shift+cmd+k", "Clean"), r("shift+cmd+o", "Open Quickly"),
        r("shift+cmd+f", "Find in Project"), r("shift+cmd+y", "Show or hide the debug area"),
        r("cmd+0", "Show or hide the navigator"), r("cmd+/", "Comment the selection"), r("cmd+\\", "Add or remove a breakpoint"),
        r("cmd+y", "Turn breakpoints on or off"), r("ctrl+6", "Document items (jump bar)"), r("ctrl+cmd+e", "Edit All in Scope"),
        r("ctrl+cmd+left", "Go Back"), r("ctrl+cmd+right", "Go Forward"), r("ctrl+cmd+up", "Jump to the counterpart file"),
        r("opt+cmd+[", "Move the line up"), r("opt+cmd+]", "Move the line down"), r("opt+cmd+left", "Fold"),
        r("opt+cmd+right", "Unfold")
    ]

    // MARK: macOS symbolic hotkeys: the fallback when the system's defaults table can't be read

    /// Representable, default-on rows of the system defaults table (macOS 27.2.1), keyed by symbolic-hotkey id. The
    /// user's plist overlays them (`ExternalSources.systemHotkeys`). PC keys by id in `systemPC`.
    public static let systemDefaults: [(id: Int, combo: KeyCombo, title: String)] = [
        (28, "shift+cmd+3", "Save picture of screen as a file"), (29, "ctrl+shift+cmd+3", "Copy picture of screen to the clipboard"),
        (30, "shift+cmd+4", "Save picture of selected area as a file"),
        (31, "ctrl+shift+cmd+4", "Copy picture of selected area to the clipboard"),
        (184, "shift+cmd+5", "Screenshot and recording options"), (64, "cmd+space", "Show Spotlight search"),
        (32, "ctrl+up", "Mission Control"), (34, "ctrl+shift+up", "Mission Control (slow motion)"),
        (36, "f11", "Show Desktop"), (37, "shift+f11", "Show Desktop (slow motion)"),
        (65, "opt+cmd+space", "Show Finder search window"), (60, "ctrl+space", "Select the previous input source"),
        (61, "ctrl+opt+space", "Select next source in Input menu"),
        (33, "ctrl+down", "Application windows"), (35, "ctrl+shift+down", "Application windows (slow motion)"),
        (79, "ctrl+left", "Move left a space"), (80, "ctrl+shift+left", "Move left a space (slow motion)"),
        (81, "ctrl+right", "Move right a space"), (82, "ctrl+shift+right", "Move right a space (slow motion)"),
        (52, "opt+cmd+d", "Turn Dock hiding on/off"), (27, "cmd+`", "Move focus to next window"), (233, "cmd+m", "Minimize"),
        (98, "shift+cmd+/", "Show Help menu"), (59, "cmd+f5", "Turn VoiceOver on or off"),
        (162, "opt+cmd+f5", "Show Accessibility controls"), (159, "ctrl+return", "Show contextual menu"),
        (12, "ctrl+f1", "Turn keyboard access on or off"), (7, "ctrl+f2", "Move focus to the menu bar"),
        (8, "ctrl+f3", "Move focus to the Dock"), (9, "ctrl+f4", "Move focus to active or next window"),
        (10, "ctrl+f5", "Move focus to the window toolbar"), (11, "ctrl+f6", "Move focus to the floating window"),
        (13, "ctrl+f7", "Change the way Tab moves focus"), (57, "ctrl+f8", "Move focus to the status menus")
    ].compactMap { id, text, title in KeyCombo(text: text).map { (id, $0, title) } }

    /// Windows keys for macOS rows, by symbolic-hotkey id.
    public static let systemPC: [Int: String] = [28: "PrtScn", 30: "Win+Shift+S", 184: "Win+Shift+S", 32: "Win+Tab",
                                                  36: "Win+D", 79: "Ctrl+Win+Left", 81: "Ctrl+Win+Right", 64: "Win"]

    /// The order macOS rows open with in their category (2.12); the rest follow in the defaults table's order.
    public static let systemOrder: [Int] = [28, 30, 184, 64, 32, 36]

    // MARK: the 0.1.0 ignore list, frozen

    /// KeyCut 0.1.0 shipped these combos ignored. They stay silent in every app, whoever owns them (decision D-B),
    /// and they are how a 0.1.0 ignored.json is recognised. Never edit this list.
    public static let legacyIgnored: [KeyCombo] = {
        let cmd: KeyCombo.Modifiers = [.command], shiftCmd: KeyCombo.Modifiers = [.shift, .command]
        let optCmd: KeyCombo.Modifiers = [.option, .command], ctrl: KeyCombo.Modifiers = [.control]
        var list: [(String, KeyCombo.Modifiers)] = []
        for key in ["c", "v", "x", "z", "a", "s", "w", "q", "t", "n", "f", "g", "p", "o", "r", "l", "h", "m",
                    "b", "i", "u", "e", "k", ",", "`", "=", "-", "0", "space", "tab", "delete",
                    "left", "right", "up", "down"] + (1...9).map(String.init) {
            list.append((key, cmd))
        }
        for key in ["z", "g", "tab", "`", "left", "right", "up", "down", "t"] { list.append((key, shiftCmd)) }
        for key in ["h", "left", "right", "up", "down", "delete"] { list.append((key, optCmd)) }
        for key in ["tab", "space", "a", "b", "c", "d", "e", "f", "k", "l", "n", "p", "r", "u", "w", "z"] {
            list.append((key, ctrl))
        }
        list.append(("tab", [.control, .shift]))
        return list.compactMap { key, mods in KeyNames.codes[key].map { KeyCombo(keyCode: $0, modifiers: mods) } }
    }()
}

/// App titles that are never a raw bundle id.
public enum AppNames {
    /// The last part of a bundle id, capitalised ("com.padina.pullping" → "Pullping"); a plain name stays as it is.
    public static func fallback(_ bundleID: String) -> String {
        let last = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        return last.prefix(1).uppercased() + last.dropFirst()
    }
}
