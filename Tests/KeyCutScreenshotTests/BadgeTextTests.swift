import KeyCutCore
import XCTest
@testable import KeyCutApp

/// The row badges' tooltip (and VoiceOver) sentences say who uses the keys, for what and where.
@MainActor
final class BadgeTextTests: XCTestCase {
    private let slack = AppRef(bundleID: "com.example.chat", name: "Slack")
    private let notes = AppRef(bundleID: "com.example.notes", name: "Notes")
    private let keys = KeyCombo(text: "ctrl+opt+cmd+s")!

    func test_sentences() {
        let menu = Conflict(level: .mayBeShadowed, title: "Slack: Snooze (Slack)", owner: "Slack", item: "Snooze", otherScope: .app(slack))
        XCTAssertEqual(DuplicateBadge.text([menu], combo: keys, scope: .global), "May not work in Slack: Slack uses ⌃⌥⌘S for “Snooze”")
        let hotkey = Conflict(level: .mayBeShadowed, title: "x", owner: "NtfyBar", item: "Copy latest", otherScope: .global)
        XCTAssertEqual(DuplicateBadge.text([hotkey], combo: keys, scope: .app(notes)),
                       "May not work in Notes: NtfyBar's global hotkey for “Copy latest” gets ⌃⌥⌘S first")
        let guessed = Conflict(level: .mayBeShadowed, title: "x", owner: "Tool", item: "Hotkey", otherScope: .global, probable: true)
        XCTAssertEqual(DuplicateBadge.text([guessed], combo: keys, scope: .global), "May not work: Tool probably uses ⌃⌥⌘S for “Hotkey” everywhere")
        let clash = Conflict(level: .conflict, title: "x", owner: "Raycast", item: "Search", otherScope: .global)
        let mine = Conflict(level: .conflict, title: "KeyCut: Other (Global)", item: "Other", otherScope: .global)
        XCTAssertEqual(DuplicateBadge.text([clash, mine], combo: keys, scope: .global),
                       "Clashes with Raycast's global hotkey for “Search”: only one of them gets ⌃⌥⌘S\n"
                       + "Clashes with your entry “Other” (Global): only one of them works")
        let own = Conflict(level: .conflict, title: "NtfyBar: Copy latest (Global)", source: .ntfyBar, owner: "NtfyBar", item: "Copy latest",
                           otherScope: .global)
        XCTAssertEqual(DuplicateBadge.text([own], combo: keys, scope: .global), "Owned by NtfyBar (global hotkey): “Copy latest”")
    }
}
