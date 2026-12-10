import Foundation

/// Modifier-only shortcuts told apart from typing (Wispr Flow's push to talk ⌘⇧, hands-free ⌘ + ⇧⇧). Pure: KeyWatcher
/// feeds it each modifier change and "a key or mouse button went down", never which.
/// - Hold: exactly these modifiers down, no key pressed, at least `holdMinimum`. Fires on release: only then is "no key"
///   known, so a slow ⌘⇧S never counts.
/// - Double tap: with the other modifiers held, the tapped one goes down twice within `doubleTapWithin`. Fires when it
///   goes up the second time.
/// Any key press or mouse click cancels what is in progress (⇧⌘-click is no push to talk); a double tap never also fires
/// a hold.
public struct ModifierGestures: Sendable {
    public static let holdMinimum: TimeInterval = 0.4
    public static let doubleTapWithin: TimeInterval = 0.4

    public let combos: [KeyCombo]
    private var held: KeyCombo.Modifiers = []
    private var heldSince: TimeInterval = 0
    private var typed = false  // a key went down while `held` was down
    private var firstTap: (combo: KeyCombo, at: TimeInterval)?
    private var armed: KeyCombo?  // second tap is down: fires when it goes up

    public init(combos: some Sequence<KeyCombo>) { self.combos = combos.filter(\.isModifierOnly) }

    public var isEmpty: Bool { combos.isEmpty }

    /// A key or a mouse button went down.
    public mutating func interrupt() {
        typed = true
        firstTap = nil
        armed = nil
    }

    public mutating func reset() { self = Self(combos: combos) }

    /// `now`: the modifiers down after the change; `t`: seconds on a monotonic clock. The gesture it completes, if any.
    public mutating func modifiersChanged(to now: KeyCombo.Modifiers, at t: TimeInterval) -> KeyCombo? {
        guard now != held else { return nil }  // Caps Lock or fn: not a modifier we track
        let before = held, since = heldSince, wasTyped = typed
        held = now
        heldSince = t
        typed = false

        var fired: KeyCombo?
        var nextFirst: (combo: KeyCombo, at: TimeInterval)?
        var nextArmed: KeyCombo?
        for c in combos {
            guard let tap = c.tappedTwice else { continue }
            let base = c.modifiers.subtracting(tap), full = base.union(tap)
            if before == base, now == full {  // the tapped modifier goes down
                if let f = firstTap, f.combo == c, t - f.at <= Self.doubleTapWithin { nextArmed = c } else { nextFirst = (c, t) }
            } else if before == full, now == base {  // ... and up
                if armed == c { fired = c } else if firstTap?.combo == c { nextFirst = firstTap }
            }
        }
        firstTap = nextFirst  // any other change (⌘ let go, ⌥ added) ends a double tap
        armed = nextArmed

        if fired == nil, !wasTyped, now.isStrictSubset(of: before), t - since >= Self.holdMinimum {
            fired = combos.first { $0.keyCode == KeyCombo.noKey && $0.modifiers == before }
        }
        return fired
    }
}
