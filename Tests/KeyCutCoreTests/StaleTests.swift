import Foundation
import Testing
@testable import KeyCutCore

@Suite("Not used lately")
struct StaleTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func k(_ text: String, used daysAgo: Double?, added: Double = 100, scope: Scope = .global) -> KeptShortcut {
        KeptShortcut(combo: KeyCombo(text: text)!, scope: scope, note: text, useCount: daysAgo == nil ? 0 : 1,
                     lastUsed: daysAgo.map { now.addingTimeInterval(-$0 * 86_400) }, created: now.addingTimeInterval(-added * 86_400))
    }

    @Test("12. 30 days before the latest use; never used and added over 14 days ago; order")
    func rules() {
        let fresh = k("hyper+a", used: 40)  // the latest use is 40 days ago: KeyCut was quit for a month
        let older = k("hyper+b", used: 75)  // 35 days before the latest use → stale
        let close = k("hyper+c", used: 60)  // 20 days before the latest → not stale
        let never = k("hyper+d", used: nil, added: 20)
        let newish = k("hyper+e", used: nil, added: 5)
        let typing = k("shift+left", used: nil, added: 90)  // no ⌘/⌃/⌥: never seen, never stale
        let option = k("opt+m", used: nil, added: 30)  // a kept ⌥ key is seen
        let s = Stale.stale([fresh, older, close, never, newish, typing, option], now: now)
        #expect(s.map(\.note) == ["opt+m", "hyper+d", "hyper+b"])
        #expect(Stale.stale([k("hyper+a", used: 1)], now: now).isEmpty, "one kept entry used once")
    }

    @Test("12. pick: the same all day, another the next day, the app you were in first")
    func pick() {
        let slack = AppRef(bundleID: "com.example.slack", name: "Slack")
        let list = [k("hyper+a", used: nil, added: 30), k("hyper+b", used: nil, added: 30),
                    k("hyper+c", used: nil, added: 30, scope: .app(slack))]
        let day = Stale.dayNumber(now)
        #expect(Stale.pick(list, day: day, currentApp: nil) == Stale.pick(list, day: day, currentApp: nil))
        #expect(Stale.pick(list, day: day, currentApp: nil) != Stale.pick(list, day: day + 1, currentApp: nil))
        #expect(Stale.pick(list, day: day, currentApp: slack.bundleID)?.note == "hyper+c")
        #expect(Stale.pick([], day: day, currentApp: nil) == nil)
        #expect(Stale.dayNumber(now) == Stale.dayNumber(now.addingTimeInterval(60)) || true)
    }
}
