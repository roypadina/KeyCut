import Foundation

/// One JSON file in `~/Library/Application Support/KeyCut/`. Writes are atomic. A file that no longer decodes
/// is never overwritten blind: it is moved aside as `<name>.bad-<timestamp>.json` and KeyCut starts empty.
public struct JSONFile<Value: Codable>: Sendable {
    public let url: URL

    public init(_ url: URL) { self.url = url }

    public func load(default fallback: @autoclosure () -> Value) -> Value {
        guard let data = try? Data(contentsOf: url) else { return fallback() }
        do {
            return try Self.decoder.decode(Value.self, from: data)
        } catch {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let backup = url.deletingPathExtension().appendingPathExtension("bad-\(stamp).json")
            try? FileManager.default.moveItem(at: url, to: backup)
            return fallback()
        }
    }

    public func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder.encode(value).write(to: url, options: .atomic)
    }

    private static var decoder: JSONDecoder { JSONDecoder() }  // default date form: lossless seconds since 2001

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
}

/// KeyCut's data folder: kept.json, ignored.json, pending.json, state.json, known.json, presets.json, usage.json, order.json.
public struct KeyCutStore: Sendable {
    public let kept: JSONFile<[KeptShortcut]>
    public let ignored: JSONFile<[IgnoredCombo]>
    public let pending: JSONFile<[PendingShortcut]>
    public let state: JSONFile<SupportPromptState>
    public let known: JSONFile<KnownState>
    public let presets: JSONFile<PresetState>
    public let menus: JSONFile<MenuCache>
    public let usage: JSONFile<[String: RowUsage]>  // uses of listed built-in and menu rows, by row id
    public let order: JSONFile<QuickListOrder>  // the quick list's manual order

    public init(directory: URL) {
        kept = JSONFile(directory.appendingPathComponent("kept.json"))
        ignored = JSONFile(directory.appendingPathComponent("ignored.json"))
        pending = JSONFile(directory.appendingPathComponent("pending.json"))
        state = JSONFile(directory.appendingPathComponent("state.json"))
        known = JSONFile(directory.appendingPathComponent("known.json"))
        presets = JSONFile(directory.appendingPathComponent("presets.json"))
        menus = JSONFile(directory.appendingPathComponent("menus.json"))
        usage = JSONFile(directory.appendingPathComponent("usage.json"))
        order = JSONFile(directory.appendingPathComponent("order.json"))
    }

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("KeyCut")
    }

    /// The lists plus known.json, migrating 0.1.0 data on the way (`KnownMigration`). Writes known.json before
    /// ignored.json, so a crash in between leaves legacy rows the next load strips.
    public func load() -> (registry: Registry, known: KnownState) {
        let hadKnown = FileManager.default.fileExists(atPath: known.url.path)
        let storedKnown = hadKnown ? known.load(default: KnownState()) : nil
        let storedIgnored = ignored.load(default: [])
        let m = KnownMigration.migrate(ignored: storedIgnored, known: storedKnown)
        if storedKnown != m.known { try? known.save(m.known) }
        if storedIgnored != m.ignored { try? ignored.save(m.ignored) }
        return (Registry(kept: kept.load(default: []), pending: pending.load(default: []), ignored: m.ignored), m.known)
    }
}

/// 0.1.0 shipped 76 standard combos in ignored.json. They are built in now (silent without being listed), so they
/// leave the file; the ones the user had removed (to be offered them) become `known.offered`.
public enum KnownMigration {
    /// A 0.1.0 file is recognised by content: no known.json and at least one legacy combo ignored everywhere. (A
    /// file written since never holds one unless the user offered it first, and then known.json exists.)
    public static func migrate(ignored: [IgnoredCombo], known: KnownState?) -> (ignored: [IgnoredCombo], known: KnownState) {
        let legacy = BuiltinCatalog.legacyIgnored
        var state = known ?? KnownState()
        if known == nil {
            let everywhere = Set(ignored.filter { $0.app == nil }.map(\.combo))
            if legacy.contains(where: everywhere.contains) {
                state.offered = legacy.filter { !everywhere.contains($0) }
            }
        }
        // Every load: a legacy combo ignored everywhere is the old default unless the user offered it since.
        let offered = Set(state.offered)
        let kept = ignored.filter { !($0.app == nil && legacy.contains($0.combo) && !offered.contains($0.combo)) }
        return (kept, state)
    }
}
