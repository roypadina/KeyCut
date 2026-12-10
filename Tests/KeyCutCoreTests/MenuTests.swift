import Foundation
import Testing
@testable import KeyCutCore

@Suite("App menus")
struct MenuTests {
    private func k(_ t: String) -> KeyCombo { KeyCombo(text: t)! }

    @Test("MenuKey: modifier bits, letter case, glyphs, virtual keys, nothing")
    func menuKey() {
        #expect(MenuKey.combo(char: "K", virtualKey: nil, glyph: nil, axModifiers: 0) == k("cmd+k"), "0 = ⌘ only; an uppercase letter adds no ⇧")
        #expect(MenuKey.combo(char: "K", virtualKey: nil, glyph: nil, axModifiers: 1) == k("shift+cmd+k"))
        #expect(MenuKey.combo(char: "k", virtualKey: nil, glyph: nil, axModifiers: 1 | 2 | 4) == k("ctrl+opt+shift+cmd+k"))
        #expect(MenuKey.combo(char: "k", virtualKey: nil, glyph: nil, axModifiers: 8) == KeyCombo(keyCode: 40, modifiers: []))
        #expect(MenuKey.combo(char: "k", virtualKey: nil, glyph: nil, axModifiers: 8 | 4) == k("ctrl+k"))
        #expect(MenuKey.combo(char: "?", virtualKey: nil, glyph: nil, axModifiers: 0) == k("shift+cmd+/"))
        #expect(MenuKey.combo(char: nil, virtualKey: nil, glyph: 0x64, axModifiers: 0) == k("cmd+left"))
        #expect(MenuKey.combo(char: nil, virtualKey: nil, glyph: 0x6F, axModifiers: 2) == k("opt+cmd+f1"))
        #expect(MenuKey.combo(char: nil, virtualKey: nil, glyph: 0x17, axModifiers: 0) == k("cmd+delete"))
        #expect(MenuKey.combo(char: nil, virtualKey: 96, glyph: nil, axModifiers: 0) == k("cmd+f5"))
        #expect(MenuKey.combo(char: nil, virtualKey: nil, glyph: 0x14, axModifiers: 0) == nil, "an unknown glyph")
        #expect(MenuKey.combo(char: "", virtualKey: nil, glyph: nil, axModifiers: 0) == nil)
        #expect(MenuKey.combo(char: nil, virtualKey: 0, glyph: nil, axModifiers: 0) == nil)
    }

    private func item(_ title: String, _ char: String? = nil, mods: Int = 0, _ children: [RawMenuItem] = []) -> RawMenuItem {
        RawMenuItem(title: title, char: char, modifiers: mods, children: children)
    }

    @Test("privacy filter: keys only, no Apple menu, no window titles, no digit runs, no paths or long titles, depth")
    func filter() {
        let deep = item("L1", nil, [item("L2", nil, [item("L3", nil, [item("L4", nil, [item("Too deep", "j")])])])])  // a 5th level
        let bar = [
            item("Apple", nil, [item("About This Mac", "a")]),
            item("File", nil, [item("New Message", "n"), item("Open Recent", nil, [item("Plan.pages", "p")]), item("Print", nil)]),
            item("Window", nil, [item("Q3 budget.numbers", "1"), item("Minimize", "m")]),
            item("Bookmarks", nil, [item("My bank", "1"), item("Mail", "2"), item("News", "3"), item("Show All", "b", mods: 1)]),
            item("Go", nil, [item("~/Documents", "d", mods: 1), item(String(repeating: "x", count: 81), "e"), deep,
                              item("Make GIF", "v", mods: 2)])
        ]
        let rows = MenuFilter.rows(menuBar: bar, windowTitles: ["Q3 budget.numbers"],
                                   services: [(combo: k("opt+cmd+v"), title: "Make GIF")])
        #expect(rows.map(\.title) == ["New Message", "Plan.pages", "Minimize", "Show All"])
        #expect(rows.first?.path == ["File"] && rows.first?.combo == k("cmd+n"))
        #expect(rows[1].path == ["File", "Open Recent"])
        // a window-title row with a digit key in a menu of only one digit item is dropped by the window rule
        #expect(!rows.contains { $0.title.contains("budget") })
    }

    @Test("Services submenu skipped (by title, or by its items being the Services' keys); plain and fn keys dropped")
    func servicesAndPlainKeys() {
        let bar = [
            item("Apple", nil, []),
            item("Tool", nil, [item("About Tool", nil), item("Services", nil, [item("Connect VPN", "v", mods: 2)]),
                                item("Extras", nil, [item("Make Note", "u", mods: 2)]), item("Settings…", ",")]),
            item("View", nil, [item("Enter Full Screen", "f", mods: 8), item("Message", "j", mods: 8), item("Period", ".", mods: 8),
                               RawMenuItem(title: "Help Topic", virtualKey: 122, modifiers: 8),
                               RawMenuItem(title: "Cancel", virtualKey: 53, modifiers: 8), item("Bold", "b", mods: 10),
                               item("Insert Link", "k")])
        ]
        let rows = MenuFilter.rows(menuBar: bar, windowTitles: [], services: [(combo: k("opt+cmd+u"), title: "Shortcuts app shortcut")])
        #expect(rows.map(\.title) == ["Settings…", "Help Topic", "Cancel", "Bold", "Insert Link"])
        #expect(rows.first { $0.title == "Bold" }?.combo == k("opt+b"))
    }

    @Test("menus.json written before: Services rows purged, names that are bundle ids fixed")
    func migration() {
        let cache = MenuCache(apps: [
            "com.example.tool": AppMenus(name: "com.example.tool", appVersion: "1", scanned: Date(timeIntervalSince1970: 0), items: [
                MenuItemRow(combo: k("opt+cmd+v"), title: "Connect VPN", path: ["Tool", "Services"]),
                MenuItemRow(combo: k("cmd+k"), title: "Insert Link", path: ["Edit"]),
                MenuItemRow(combo: KeyCombo(keyCode: 3, modifiers: []), title: "Enter Full Screen", path: ["View"])
            ])
        ])
        let fixed = cache.migrated { _ in "Tool" }
        #expect(fixed.apps["com.example.tool"]?.items.map(\.title) == ["Insert Link"])
        #expect(fixed.apps["com.example.tool"]?.name == "Tool")
        #expect(fixed.migrated { _ in "Other" } == fixed)  // a second run changes nothing
        #expect(AppNames.fallback("com.padina.pullping") == "Pullping" && AppNames.fallback("Tool") == "Tool")
    }

    @Test("menus.json: tolerant decode, read-again rules")
    func cache() throws {
        let json = #"{"apps":{"com.example.app":{"name":"App","appVersion":"2.0 (20)","items":[{"combo":{"keyCode":40,"modifiers":8},"title":"Jump","path":["Go"]}],"future":1}},"other":true}"#
        let c = try JSONDecoder().decode(MenuCache.self, from: Data(json.utf8))
        #expect(c.apps["com.example.app"]?.items.first?.title == "Jump")
        #expect(c.apps["com.example.app"]?.tries == 1 && c.dismissedClashes.isEmpty)
        #expect(!c.needsRead("com.example.app", version: "2.0 (20)"))
        #expect(c.needsRead("com.example.app", version: "2.1 (21)"))
        #expect(c.needsRead("com.example.new", version: "1"))
        var partial = c
        partial.apps["com.example.app"]?.partial = true
        partial.apps["com.example.app"]?.tries = 3
        #expect(!partial.needsRead("com.example.app", version: "2.0 (20)"), "three tries per version")
        #expect(try JSONDecoder().decode(MenuCache.self, from: Data("{}".utf8)) == MenuCache())
    }
}
