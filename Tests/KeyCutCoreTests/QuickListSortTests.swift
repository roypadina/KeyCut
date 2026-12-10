import Foundation
import Testing
@testable import KeyCutCore

@Suite("Quick list sort")
struct QuickListSortTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func key(_ id: String, _ count: Int = 0, daysAgo: Double? = nil) -> QuickListSorting.Key {
        QuickListSorting.Key(id: id, name: id, count: count, lastUsed: daysAgo.map { now.addingTimeInterval(-$0 * 86_400) })
    }
    private func ids(_ keys: [QuickListSorting.Key], _ mode: QuickListSort, order: [String] = []) -> [String] {
        QuickListSorting.sorted(keys, mode, order: order) { $0 }.map(\.id)
    }

    @Test("Most Used: count, then last used, then name")
    func mostUsed() {
        let rows = [key("Paste", 3, daysAgo: 5), key("Copy", 9, daysAgo: 1), key("Undo", 3, daysAgo: 2),
                    key("Zoom"), key("Bold"), key("Find", 3, daysAgo: 2)]
        #expect(ids(rows, .mostUsed) == ["Copy", "Find", "Undo", "Paste", "Bold", "Zoom"])
    }

    @Test("Recently Used: last used first; never used last, by name")
    func recentlyUsed() {
        let rows = [key("Zoom"), key("Paste", 3, daysAgo: 5), key("Bold"), key("Copy", 9, daysAgo: 1), key("Undo", 1, daysAgo: 1)]
        #expect(ids(rows, .recentlyUsed) == ["Copy", "Undo", "Paste", "Bold", "Zoom"])
    }

    @Test("Manual: the saved order; rows it lacks go last in their given order; stale ids change nothing")
    func manual() {
        let rows = [key("a"), key("b"), key("c"), key("d")]
        #expect(ids(rows, .manual, order: ["c", "gone", "a"]) == ["c", "a", "b", "d"])
        #expect(ids(rows, .manualByApp, order: []) == ["a", "b", "c", "d"])
    }

    @Test("moving takes the target's place, up or down")
    func moving() {
        #expect(QuickListSorting.moving("a", to: "c", in: ["a", "b", "c", "d"]) == ["b", "c", "a", "d"])
        #expect(QuickListSorting.moving("d", to: "b", in: ["a", "b", "c", "d"]) == ["a", "d", "b", "c"])
        #expect(QuickListSorting.moving("x", to: "b", in: ["a", "b"]) == ["a", "b"], "not in the list")
    }

    @Test("reorder: a filtered move leaves the other rows in place; new rows join, stale ids go")
    func reorder() {
        // the list is a, s1, b, s2, c; an app filter shows only s1 and s2, and s2 is moved above s1
        let order = ["a", "s1", "b", "s2", "c", "gone"]
        let existing: Set<String> = ["a", "s1", "b", "s2", "c", "new"]
        #expect(QuickListSorting.reorder(["s2", "s1"], in: order, existing: existing) == ["a", "s2", "b", "s1", "c"])
        // a row the order never had joins it, and the moved rows swap their slots
        #expect(QuickListSorting.reorder(["new", "a"], in: ["a", "b"], existing: existing) == ["new", "b", "a"])
        #expect(QuickListSorting.reorder(["b", "a"], in: [], existing: existing) == ["b", "a"])
    }

    @Test("the sort setting: saved by name, an unknown one falls back without resetting the rest")
    func preference() throws {
        var p = KeyCutPreferences()
        #expect(p.quickListSort == .mostUsed)
        p.quickListSort = .manualByApp
        p.showStale = false
        let back = try JSONDecoder().decode(KeyCutPreferences.self, from: JSONEncoder().encode(p))
        #expect(back.quickListSort == .manualByApp && back.showStale == false)
        let future = Data(#"{"quickListSort":"byColour","showStale":false,"watching":false}"#.utf8)
        let decoded = try JSONDecoder().decode(KeyCutPreferences.self, from: future)
        #expect(decoded.quickListSort == .mostUsed && decoded.showStale == false && decoded.watching == false)
    }
}
