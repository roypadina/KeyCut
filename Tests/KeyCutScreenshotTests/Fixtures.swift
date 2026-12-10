import AppKit
import KeyCutCore
@testable import KeyCutApp

/// Made-up data shared by the window, model and render tests. Controllers never touch disk, the tap or a hot key.
@MainActor
enum Fixture {
    static let safari = AppRef(bundleID: "com.apple.Safari", name: "Safari")
    static let notes = AppRef(bundleID: "com.apple.Notes", name: "Notes")
    static let finder = AppRef(bundleID: "com.apple.finder", name: "Finder")

    nonisolated static func fakeSources(_ disabled: Set<ShortcutSource>) -> [ShortcutSource: SourceStatus] {
        // macOS: the bundled defaults, with "Save picture of screen as a file" moved to ⌃⇧⌘S (changed by the user)
        let systemPlist: [String: Any] = ["AppleSymbolicHotKeys": ["28": ["enabled": true, "value": ["parameters": [115, 1, 1441792]]]]]
        let rectangle = AppRef(bundleID: ExternalSources.rectangleBundleID, name: "Rectangle")
        return [
            .system: .found(ExternalSources.systemHotkeys(plist: systemPlist)),
            .ntfyBar: .found([ExternalShortcut(combo: KeyCombo(keyCode: 8, modifiers: .hyper), scope: .global,
                                               title: "Copy latest (Login codes)", source: .ntfyBar)]),
            .maccyPlus: .found([
                ExternalShortcut(combo: KeyCombo(keyCode: 50, modifiers: [.control]), scope: .global,
                                 title: "Open clipboard history", source: .maccyPlus),
                ExternalShortcut(combo: KeyCombo(keyCode: 45, modifiers: .hyper), scope: .global,
                                 title: "Rule “Notes”", source: .maccyPlus)
            ]),
            .services: .found([ExternalShortcut(combo: KeyCombo(keyCode: 9, modifiers: [.option, .command]), scope: .global,
                                                title: "Make GIF from Selection", source: .services, anyApp: true)]),
            .appShortcuts: .found([]), .hotkeyApps: .found([]), .raycast: .notFound,
            .rectangle: .found([ExternalShortcut(combo: KeyCombo(keyCode: 123, modifiers: [.control, .option]), scope: .global,
                                                 title: "Left half", source: .rectangle, owner: rectangle)])
        ].filter { !disabled.contains($0.key) }
    }

    static func controller(kept: [KeptShortcut] = [], pending: [PendingShortcut] = []) -> AppController {
        var prefs = KeyCutPreferences()
        prefs.quickListHotkey = KeyCombo(keyCode: 40, modifiers: .hyper)
        let c = AppController(store: nil, preferences: prefs, sourceReader: fakeSources, startsServices: false)
        c.isInstalled = { _ in true }  // the same catalogue on every Mac the tests run on
        c.registry = Registry(kept: kept, pending: pending)
        c.reloadSources()
        c.isWatching = true
        c.inputMonitoringGranted = true
        return c
    }

    /// 60 kept shortcuts across Global and 14 stock macOS apps (their icons resolve on any Mac).
    static let sixty: [KeptShortcut] = {
        let apps: [(String, String, [String])] = [
            ("com.apple.mail", "Mail", ["Jump to a mailbox", "Mark all messages read", "Move to Archive", "Toggle the message list", "Reply with quote", "Show the sender's other mail"]),
            ("com.apple.Safari", "Safari", ["Show the sidebar", "Pin the tab", "Reopen the last window", "Copy the page link as Markdown", "Open Reading List"]),
            ("com.apple.Notes", "Notes", ["Move note", "Lock the note", "New checklist", "Pin the note"]),
            ("com.apple.finder", "Finder", ["Go to Desktop", "Show hidden files", "Copy the path", "New file here"]),
            ("com.apple.iCal", "Calendar", ["Go to today", "Show the week", "New event from text"]),
            ("com.apple.Music", "Music", ["Love this song", "Show the queue", "Go to the album", "Add to playlist"]),
            ("com.apple.Photos", "Photos", ["Hide the photo", "Rotate left", "Add to album"]),
            ("com.apple.MobileSMS", "Messages", ["Mark as read", "Reply to the last message", "Show info"]),
            ("com.apple.Maps", "Maps", ["Directions home", "Show traffic"]),
            ("com.apple.Preview", "Preview", ["Show the markup toolbar", "Export as PDF", "Adjust size"]),
            ("com.apple.Terminal", "Terminal", ["Clear to start", "Split pane", "Show the inspector"]),
            ("com.apple.systempreferences", "System Settings", ["Search settings"]),
            ("com.apple.TextEdit", "TextEdit", ["Make plain text", "Show the fonts", "Wrap to page"]),
            ("com.apple.reminders", "Reminders", ["Today list", "Flag the reminder", "Complete the reminder", "New list"]),
            ("com.apple.Notes", "Notes", ["Show attachments", "Insert a table", "Search all notes"])
        ]
        let global = ["Copy the login code from my phone", "Minimize every window", "Open the clipboard history",
                      "Toggle the microphone", "Paste as plain text", "Show the calendar", "Lock the screen", "Open the quick note"]
        let letters: [UInt16] = [0, 1, 2, 3, 4, 5, 6, 7, 9, 11, 12, 13, 14, 15, 16, 17, 31, 32, 34, 35, 37, 38, 40, 45, 46]
        let mods: [KeyCombo.Modifiers] = [.hyper, [.control, .option, .command], [.option, .command], [.control, .command], [.shift, .command]]
        var out: [KeptShortcut] = [], n = 0
        func next() -> KeyCombo {  // unique combos: letters first, then the next modifier set
            defer { n += 1 }
            return KeyCombo(keyCode: letters[n % letters.count], modifiers: mods[(n / letters.count + 1) % mods.count])
        }
        out += global.enumerated().map { i, note in
            KeptShortcut(combo: i == 0 ? KeyCombo(keyCode: 8, modifiers: .hyper) : next(), scope: .global, note: note,
                         useCount: 40 - i * 4, lastUsed: Date().addingTimeInterval(Double(-3600 * (i + 1))))
        }
        for (id, name, notes) in apps {
            out += notes.enumerated().map { i, note in
                KeptShortcut(combo: next(), scope: .app(AppRef(bundleID: id, name: name)), note: note, useCount: i * 3,
                             lastUsed: i == 0 ? nil : Date().addingTimeInterval(Double(-86_400 * i)))
            }
        }
        out[9].showNameWhenUsed = true  // a Mail entry with "show its name", so its indicator shows
        // one kept-vs-kept duplicate, so a ⚠ shows
        out.append(KeptShortcut(combo: out[9].combo, scope: out[9].scope, note: "Toggle mute in a call"))
        return out
    }()

    /// Made-up menus of three stock apps: plain commands, one blocked by MaccyPlus's ⌃` (fixture source), two Preview
    /// commands on one key.
    static var menus: MenuCache {
        func row(_ t: String, _ title: String, _ path: String) -> MenuItemRow { MenuItemRow(combo: KeyCombo(text: t)!, title: title, path: [path]) }
        func app(_ name: String, _ rows: [MenuItemRow]) -> AppMenus {
            AppMenus(name: name, appVersion: "1 (1)", scanned: Date().addingTimeInterval(-3600), items: rows)
        }
        return MenuCache(apps: [
            "com.apple.Notes": app("Notes", [row("shift+cmd+n", "New Folder", "File"), row("opt+cmd+f", "Search All Notes", "Edit"),
                                             row("shift+cmd+u", "Checklist", "Format"), row("ctrl+`", "Show Attachments", "View"),
                                             row("ctrl+cmd+t", "Table", "Format")]),
            "com.apple.Preview": app("Preview", [row("ctrl+cmd+a", "Annotate", "Tools"), row("opt+cmd+r", "Rotate Right", "Tools"),
                                                 row("opt+cmd+r", "Reset Zoom", "View"), row("shift+cmd+a", "Adjust Size…", "Tools")]),
            "com.apple.TextEdit": app("TextEdit", [row("shift+cmd+t", "Make Plain Text", "Format"), row("ctrl+cmd+w", "Wrap to Page", "Format")])
        ])
    }

    /// The sixty, with a few not pressed in months (Not Used Lately).
    static let withStale: [KeptShortcut] = {
        var list = sixty
        for i in [12, 20, 31] { list[i].lastUsed = Date().addingTimeInterval(-86_400 * Double(40 + i)) }
        list[25].lastUsed = nil
        list[25].created = Date().addingTimeInterval(-86_400 * 60)
        return list
    }()

    /// `kept` plus the General category shown, a few of its rows pressed (made-up counts): the sorted quick list.
    static func sorted() -> AppController {
        let c = controller(kept: kept)
        c.setShown(category: BuiltinCatalog.general, true)
        let now = Date()
        for (title, count, hoursAgo) in [("Find", 30, 2.0), ("Select All", 9, 30.0), ("Find Next", 4, 50.0)] {
            if let row = c.builtinRows.first(where: { $0.category == BuiltinCatalog.general && $0.title == title }) {
                c.rowUsage[row.id] = RowUsage(count: count, lastUsed: now.addingTimeInterval(-3600 * hoursAgo))
            }
        }
        return c
    }

    static let kept: [KeptShortcut] = {
        let now = Date()
        return [
            KeptShortcut(combo: KeyCombo(keyCode: 8, modifiers: .hyper), scope: .global, note: "Copy the login code from my phone",
                         useCount: 42, lastUsed: now.addingTimeInterval(-3600)),
            KeptShortcut(combo: KeyCombo(keyCode: 46, modifiers: [.control, .option, .command]), scope: .global,
                         note: "Minimize every window", useCount: 7, lastUsed: now.addingTimeInterval(-86_400)),
            KeptShortcut(combo: KeyCombo(keyCode: 1, modifiers: [.control, .command]), scope: .app(safari),
                         note: "Show the sidebar", useCount: 12, lastUsed: now.addingTimeInterval(-7200)),
            KeptShortcut(combo: KeyCombo(keyCode: 46, modifiers: [.control, .option, .command]), scope: .app(notes),
                         note: "Move note", useCount: 0),
            KeptShortcut(combo: KeyCombo(keyCode: 9, modifiers: [.option, .shift, .command]), scope: .app(finder),
                         note: "Go to Desktop", useCount: 3, lastUsed: now.addingTimeInterval(-200_000))
        ]
    }()
}
