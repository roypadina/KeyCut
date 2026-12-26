import Foundation

/// Kept, pending and ignored shortcuts, and what happens to each key press. Pure: the app persists it.
public struct Registry: Equatable, Sendable {
    public var kept: [KeptShortcut]
    public var pending: [PendingShortcut]
    public var ignored: [IgnoredCombo]

    public static let pendingCap = 50

    public init(kept: [KeptShortcut] = [], pending: [PendingShortcut] = [], ignored: [IgnoredCombo] = []) {
        self.kept = kept
        self.pending = pending
        self.ignored = ignored
    }

    public enum Intake: Equatable, Sendable {
        case dropped  // not a ⌘/⌃ combo (nor a kept ⌥ or modifier-only one), or KeyCut's own hotkey: nothing kept anywhere
        case counted(UUID)  // a kept shortcut: use count + last used updated
        case ignored
        case queued  // new or repeated pending entry
    }

    /// One key press in the frontmost `app`. `ownHotkey` is KeyCut's quick-list hotkey: never offered as unknown.
    /// A combo another source owns globally (`external`) is queued under its owner, not the frontmost app.
    /// Built-in keys (`known`) are silent; a found shortcut that applies here arrives with its name filled in.
    /// Order: own hotkey → kept → ignored by you → built-in silence → queued.
    @discardableResult
    public mutating func observe(_ combo: KeyCombo, in app: AppRef?, at now: Date, ownHotkey: KeyCombo?,
                                 external: [ExternalShortcut] = [], known: KnownIndex = .empty) -> Intake {
        guard combo != ownHotkey else { return .dropped }
        // ⌥ / ⌥⇧ keys and modifier-only gestures (KeyWatcher passes them only when kept): counted, never offered.
        let keptOnly = !combo.isShortcutCandidate || combo.isModifierOnly
        let owner = keptOnly ? nil : Self.globalOwner(of: combo, in: external)
        let target = owner.map { $0.owner } ?? app
        if let index = keptIndex(for: combo, in: app) ?? (owner == nil ? nil : keptIndex(for: combo, in: target)) {
            kept[index].useCount += 1
            kept[index].lastUsed = now
            return .counted(kept[index].id)
        }
        guard !keptOnly else { return .dropped }
        if ignored.contains(where: { $0.matches(combo, in: app) || (owner != nil && $0.matches(combo, in: target)) }) {
            return .ignored
        }
        if known.isSilent(combo, in: app?.bundleID) { return .ignored }
        if let index = pending.firstIndex(where: {
            $0.combo == combo && ($0.disowned == true || $0.app?.bundleID == target?.bundleID)
        }) {
            pending[index].lastSeen = now
            pending[index].count += 1
        } else {
            // An App Shortcut or Service set up for this app or every app: pressed here, named by what it does.
            let note = owner?.title ?? known.found(for: combo, in: app?.bundleID)?.title
            pending.append(PendingShortcut(combo: combo, app: target, firstSeen: now, lastSeen: now,
                                           owner: owner?.source, ownerNote: note))
            if pending.count > Self.pendingCap, let oldest = pending.indices.min(by: { pending[$0].lastSeen < pending[$1].lastSeen }) {
                pending.remove(at: oldest)
            }
        }
        return .queued
    }

    /// The kept entry a press in `app` uses: that app's own entry first, else a global one.
    public func keptIndex(for combo: KeyCombo, in app: AppRef?) -> Int? {
        kept.firstIndex { $0.combo == combo && app != nil && $0.scope.bundleID == app?.bundleID }
            ?? kept.firstIndex { $0.combo == combo && $0.scope == .global }
    }

    /// The global shortcut of macOS or another app (not KeyCut's own) that `combo` triggers, if any.
    public static func globalOwner(of combo: KeyCombo, in external: [ExternalShortcut]) -> ExternalShortcut? {
        // A shortcut the user set up beats a macOS one still at its factory keys (that one only matters when offered).
        let owners = external.filter { $0.combo == combo && $0.scope == .global && $0.source != .keyCut && !$0.anyApp }
        return owners.first { !$0.factory } ?? owners.first
    }

    /// Moves waiting presses of a globally owned combo to their owner (sources load after the press), merging
    /// rows that end up with the same combo + app, and drops presses that turned out to be built in.
    public mutating func reattribute(external: [ExternalShortcut], known: KnownIndex = .empty) {
        var merged: [PendingShortcut] = []
        for var p in pending {
            if known.isSilent(p.combo, in: p.app?.bundleID) { continue }
            if p.disowned != true, let owner = Self.globalOwner(of: p.combo, in: external) {
                p.app = owner.owner
                p.owner = owner.source
                p.ownerNote = owner.title
            }
            if let i = merged.firstIndex(where: { $0.id == p.id }) {
                merged[i].count += p.count
                merged[i].firstSeen = min(merged[i].firstSeen, p.firstSeen)
                merged[i].lastSeen = max(merged[i].lastSeen, p.lastSeen)
            } else {
                merged.append(p)
            }
        }
        pending = merged
    }

    /// Default scope when remembering: Global if another source already owns the combo globally, else the app
    /// it was pressed in (Global when that app is unknown).
    public static func defaultScope(for p: PendingShortcut, external: [ExternalShortcut]) -> Scope {
        if external.contains(where: { $0.combo == p.combo && $0.scope == .global }) { return .global }
        return p.app.map(Scope.app) ?? .global
    }

    @discardableResult
    public mutating func remember(_ pendingID: String, note: String, scope: Scope, at now: Date) -> KeptShortcut? {
        guard let p = pending.first(where: { $0.id == pendingID }) else { return nil }
        pending.removeAll { $0.id == pendingID }  // also when the chosen scope is another app than the row's
        return add(p.combo, note: note, scope: scope, at: now)
    }

    /// A kept entry made by hand ("New Shortcut…", or a free key picked in the finder).
    @discardableResult
    public mutating func add(_ combo: KeyCombo, note: String, scope: Scope, at now: Date) -> KeptShortcut {
        let entry = KeptShortcut(combo: combo, scope: scope, note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                 created: now)
        kept.append(entry)
        // Drop every pending press the new entry now covers (a Global entry covers all apps).
        pending.removeAll { $0.combo == combo && (scope == .global || $0.app?.bundleID == scope.bundleID) }
        return entry
    }

    /// Edit keeps the entry's id, use count and last use; only keys, note and scope change.
    public mutating func update(_ id: UUID, combo: KeyCombo, note: String, scope: Scope) {
        guard let i = kept.firstIndex(where: { $0.id == id }) else { return }
        kept[i].combo = combo
        kept[i].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        kept[i].scope = scope
        if scope != .global { kept[i].owner = nil }  // an owner names a global hotkey's app
        pending.removeAll { $0.combo == combo && (scope == .global || $0.app?.bundleID == scope.bundleID) }
    }

    /// The app a Global entry belongs to (nil: none), as your choice; `unset`: you weren't asked (`ownerUnset`).
    /// Ignored for an app's own entry.
    public mutating func setOwner(_ id: UUID, _ owner: AppRef?, unset: Bool = false) {
        guard let i = kept.firstIndex(where: { $0.id == id }), kept[i].scope == .global else { return }
        kept[i].owner = owner
        kept[i].ownerUnset = unset && owner == nil ? true : nil
    }

    /// "Not NtfyBar" on a waiting press: no app, and it stays that way.
    public mutating func disown(_ pendingID: String) {
        guard let i = pending.firstIndex(where: { $0.id == pendingID }) else { return }
        pending[i].app = nil
        pending[i].owner = nil
        pending[i].ownerNote = nil
        pending[i].disowned = true
    }

    /// The "show its name when I press it" option of one kept entry; off is stored as nil (older shape).
    public mutating func setShowName(_ id: UUID, _ on: Bool) {
        guard let i = kept.firstIndex(where: { $0.id == id }) else { return }
        kept[i].showNameWhenUsed = on ? true : nil
    }

    public mutating func ignoreOnce(_ pendingID: String) {
        pending.removeAll { $0.id == pendingID }
    }

    /// Never offer this combo again in the app it was pressed in.
    public mutating func ignoreForever(_ pendingID: String) {
        guard let p = pending.first(where: { $0.id == pendingID }) else { return }
        let entry = IgnoredCombo(combo: p.combo, app: p.app)
        if !ignored.contains(entry) { ignored.append(entry) }
        pending.removeAll { $0.id == pendingID }
    }
}

/// Duplicate warnings for one combo + scope.
public struct Conflict: Hashable, Sendable {
    public enum Level: Sendable { case conflict, mayBeShadowed }
    public var level: Level
    public var title: String  // "MaccyPlus: Open clipboard history (Global)"
    /// Who else uses the combo; nil = another kept entry (or, in the Free finder, a built-in app command).
    public var source: ShortcutSource?
    /// The app that answers the keys, for its icon; nil for macOS and kept entries.
    public var bundleID: String?
    /// For the badge's sentence: who ("Slack", nil = another entry of yours), what ("Snooze"), where it works, and
    /// whether that hotkey was only guessed from a preference file.
    public var owner: String?
    public var item: String?
    public var otherScope: Scope?
    public var probable = false

    public init(level: Level, title: String, source: ShortcutSource? = nil, bundleID: String? = nil,
                owner: String? = nil, item: String? = nil, otherScope: Scope? = nil, probable: Bool = false) {
        self.level = level
        self.title = title
        self.source = source
        self.bundleID = bundleID
        self.owner = owner
        self.item = item
        self.otherScope = otherScope
        self.probable = probable
    }
}

public enum ConflictEngine {
    /// Global + Global or the same app twice = conflict; Global vs one app = may be shadowed; two apps = fine.
    public static func level(_ a: Scope, _ b: Scope) -> Conflict.Level? {
        switch (a, b) {
        case (.global, .global): .conflict
        case (.global, .app), (.app, .global): .mayBeShadowed
        case let (.app(x), .app(y)): x.bundleID == y.bundleID ? .conflict : nil
        }
    }

    /// Everything else using `combo` where `scope` overlaps. `excluding` = the kept entry being checked.
    public static func conflicts(combo: KeyCombo, scope: Scope, kept: [KeptShortcut], external: [ExternalShortcut],
                                 excluding: UUID? = nil) -> [Conflict] {
        let own = kept.filter { $0.id != excluding && $0.combo == combo }.compactMap { k in
            level(scope, k.scope).map { Conflict(level: $0, title: "KeyCut: \(k.note.isEmpty ? "untitled" : k.note) (\(k.scope.title))",
                                                 item: k.note.isEmpty ? "untitled" : k.note, otherScope: k.scope) }
        }
        let others = external.filter { $0.combo == combo }.compactMap { e in
            // a probable global hotkey (guessed from its value's shape) may clash; it never makes a hard ⚠
            level(scope, e.scope).map { e.probable ? .mayBeShadowed : $0 }.map { Conflict(level: $0, title: "\(e.ownerName): \(e.title) (\(e.scope.title))", source: e.source,
                                         bundleID: e.owner?.bundleID, owner: e.ownerName, item: e.title, otherScope: e.scope,
                                         probable: e.probable) }
        }
        return own + others
    }

    public static func conflicts(for k: KeptShortcut, kept: [KeptShortcut], external: [ExternalShortcut]) -> [Conflict] {
        conflicts(combo: k.combo, scope: k.scope, kept: kept, external: external, excluding: k.id)
    }
}
