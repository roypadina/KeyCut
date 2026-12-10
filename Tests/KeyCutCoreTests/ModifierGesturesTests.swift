import Foundation
import Testing
@testable import KeyCutCore

@Suite("⌥ keys and modifier-only shortcuts")
struct ModifierGesturesTests {
    private let hold = KeyCombo(keyCode: KeyCombo.noKey, modifiers: [.command, .shift])  // push to talk
    private let doubleShift = KeyCombo(keyCode: 56, modifiers: [.command])  // ⌘ held, ⇧ tapped twice
    private let optM = KeyCombo(keyCode: 46, modifiers: [.option])
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let app = AppRef(bundleID: "com.example.notes", name: "Notes")

    private var gestures: ModifierGestures { ModifierGestures(combos: [hold, doubleShift, optM]) }

    /// Plays modifier changes (`[.command]`) and key or mouse-button downs (`nil`) at the given seconds; returns what fired.
    private func play(_ steps: [(Double, KeyCombo.Modifiers?)]) -> [KeyCombo] {
        var g = gestures
        return steps.compactMap { t, mods in
            guard let mods else { g.interrupt(); return nil }
            return g.modifiersChanged(to: mods, at: t)
        }
    }

    @Test("display, spoken parts and JSON of the new forms")
    func forms() throws {
        #expect(hold.display == "⇧⌘ (hold)")  // menu order, as every other combo
        #expect(doubleShift.display == "⌘ + ⇧⇧")
        #expect(KeyCombo(keyCode: 58, modifiers: []).display == "⌥⌥")
        #expect(optM.display == "⌥M")
        #expect(hold.isModifierOnly && doubleShift.isModifierOnly && !optM.isModifierOnly)
        #expect(doubleShift.tappedTwice == .shift && hold.tappedTwice == nil)
        #expect(optM.isOptionKey && KeyCombo(keyCode: 18, modifiers: [.option, .shift]).isOptionKey)
        #expect(!KeyCombo(keyCode: 46, modifiers: [.option, .command]).isOptionKey && !KeyCombo(keyCode: 46, modifiers: [.shift]).isOptionKey)
        #expect(!KeyCombo(keyCode: 58, modifiers: [.option]).isOptionKey, "⌥⌥ is a gesture, not a key")
        let back = try JSONDecoder().decode([KeyCombo].self, from: JSONEncoder().encode([hold, doubleShift]))
        #expect(back == [hold, doubleShift])
    }

    @Test("hold: exactly ⌘⇧, no key, ≥ 0.4 s, fires on release")
    func holdFires() {
        #expect(play([(0, [.command]), (0.05, [.command, .shift]), (1.0, [.command]), (1.1, [])]) == [hold])
        #expect(play([(0, [.command, .shift]), (0.5, [])]) == [hold], "both let go at once")
        #expect(play([(0, [.command, .shift]), (0.3, [])]).isEmpty, "shorter than 0.4 s")
    }

    @Test("typing ⌘⇧S never fires, however slow; a key cancels until the modifiers change")
    func typingNeverFires() {
        #expect(play([(0, [.command, .shift]), (0.1, nil), (0.2, [.command]), (0.3, [])]).isEmpty)
        #expect(play([(0, [.command, .shift]), (0.9, nil), (2.0, [])]).isEmpty, "hesitated, then S, then held on")
        #expect(play([(0, [.command]), (0.1, nil), (0.2, [.command, .shift]), (0.3, nil), (1.5, [.command]), (1.6, [])]).isEmpty)
    }

    @Test("a mouse click cancels both: ⇧⌘-click held on, or a click between the ⇧ taps")
    func clickCancels() {
        #expect(play([(0, [.command]), (0.05, [.command, .shift]), (0.3, nil), (1.2, [.command]), (1.3, [])]).isEmpty,
                "⇧⌘-click to multi-select, held 1 s")
        #expect(play([(0, [.command, .shift]), (0.6, nil), (0.7, nil), (2.0, [])]).isEmpty, "two clicks while held")
        #expect(play([(0, [.command]), (0.1, [.command, .shift]), (0.2, [.command]), (0.25, nil), (0.3, [.command, .shift]),
                      (0.4, [.command])]).isEmpty, "⌘-click between the two ⇧ taps")
        // after the click the modifiers change again: a fresh hold counts
        #expect(play([(0, [.command, .shift]), (0.2, nil), (0.3, [.command]), (0.4, [.command, .shift]), (1.0, [.command])]) == [hold])
    }

    @Test("hold: Caps Lock / fn changes nothing, a superset is no release, another set is no hold")
    func holdEdges() {
        var g = gestures
        #expect(g.modifiersChanged(to: [.command, .shift], at: 0) == nil)
        #expect(g.modifiersChanged(to: [.command, .shift], at: 0.3) == nil, "same set again (fn, Caps Lock)")
        #expect(g.modifiersChanged(to: [.command], at: 0.5) == hold, "measured from the first change")
        #expect(play([(0, [.command, .shift]), (0.5, [.command, .shift, .option]), (0.6, [])]).isEmpty, "⌥ added, then all up")
        #expect(play([(0, [.command, .option]), (1, [])]).isEmpty)
        #expect(play([(0, [.command, .shift, .control]), (1, [.command, .shift]), (1.2, [])]).isEmpty, "⌃ up: ⌘⇧ only 0.2 s")
    }

    @Test("double tap: ⌘ held, ⇧ down twice within 0.4 s, fires on the second ⇧ up, never also a hold")
    func doubleTap() {
        #expect(play([(0, [.command]), (0.1, [.command, .shift]), (0.2, [.command]), (0.3, [.command, .shift]),
                      (0.4, [.command]), (0.5, [])]) == [doubleShift])
        #expect(play([(0, [.command]), (0.1, [.command, .shift]), (0.2, [.command]), (0.3, [.command, .shift]),
                      (1.2, [.command]), (1.3, [])]) == [doubleShift], "second ⇧ held long: still the double tap only")
        #expect(play([(0, [.command]), (0.1, [.command, .shift]), (0.2, [.command]), (0.6, [.command, .shift]),
                      (0.7, [.command])]).isEmpty, "0.5 s between the two ⇧ downs")
    }

    @Test("double tap: a key between or during the taps, ⌘ let go, or ⇧ without ⌘ never fires")
    func doubleTapEdges() {
        #expect(play([(0, [.command]), (0.1, [.command, .shift]), (0.15, nil), (0.2, [.command]), (0.25, [.command, .shift]),
                      (0.3, nil), (0.35, [.command])]).isEmpty, "⌘⇧T twice")
        #expect(play([(0, [.command]), (0.1, [.command, .shift]), (0.2, [.command]), (0.25, nil), (0.3, [.command, .shift]),
                      (0.4, [.command])]).isEmpty, "⌘T between the taps")
        #expect(play([(0, [.command]), (0.1, [.command, .shift]), (0.2, [.command]), (0.3, [.command, .shift]),
                      (0.35, nil), (0.4, [.command])]).isEmpty, "⌘⇧S on the second tap")
        #expect(play([(0, [.command]), (0.1, [.command, .shift]), (0.2, [.command]), (0.25, []), (0.3, [.command]),
                      (0.35, [.command, .shift]), (0.4, [.command])]).isEmpty, "⌘ let go between the taps")
        #expect(play([(0, [.shift]), (0.1, []), (0.2, [.shift]), (0.3, [])]).isEmpty, "⇧⇧ without ⌘")
    }

    @Test("reset forgets a hold in progress; keyed combos are not gestures")
    func resetAndKeyed() {
        var g = gestures
        _ = g.modifiersChanged(to: [.command, .shift], at: 0)
        g.reset()
        #expect(g.modifiersChanged(to: [], at: 1) == nil)
        #expect(ModifierGestures(combos: [optM]).isEmpty)
    }

    @Test("registry: kept ⌥ keys and gestures count, un-kept ones are dropped, never queued")
    func registry() {
        var r = Registry(kept: [KeptShortcut(combo: optM, scope: .global, note: "Start Notetaker"),
                                KeptShortcut(combo: hold, scope: .global, note: "Push to Talk")])
        let ids = r.kept.map(\.id)
        #expect(r.observe(optM, in: app, at: now, ownHotkey: nil) == .counted(ids[0]))
        #expect(r.observe(hold, in: app, at: now, ownHotkey: nil) == .counted(ids[1]))
        #expect(r.kept.map(\.useCount) == [1, 1])
        #expect(r.observe(KeyCombo(keyCode: 18, modifiers: [.option]), in: app, at: now, ownHotkey: nil) == .dropped)
        #expect(r.observe(doubleShift, in: app, at: now, ownHotkey: nil) == .dropped, "⌘ + ⇧⇧ not kept")
        #expect(r.pending.isEmpty)
    }

    @Test("clashes: two kept gestures on the same modifiers are no clash, and none with keyed combos")
    func noClash() {
        let kept = [KeptShortcut(combo: hold, scope: .global, note: "Push to Talk"),
                    KeptShortcut(combo: hold, scope: .global, note: "Again"),
                    KeptShortcut(combo: doubleShift, scope: .global, note: "Hands-Free"),
                    KeptShortcut(combo: KeyCombo(keyCode: 1, modifiers: [.command, .shift]), scope: .global, note: "Save As")]
        #expect(ScanClashes.find(kept: kept, external: [], menus: [:]).isEmpty)
        #expect(ConflictEngine.conflicts(for: kept[2], kept: kept, external: []).isEmpty)
    }
}
