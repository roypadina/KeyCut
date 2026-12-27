import AppKit
import Combine
import KeyCutCore

/// What one external source gave on its last read.
enum SourceStatus: Equatable, Sendable {
    case off
    case notFound  // the app or file isn't there
    case unreadable  // there, but KeyCut could not read or parse it
    case found([ExternalShortcut])

    var shortcuts: [ExternalShortcut] {
        if case let .found(list) = self { return list }
        return []
    }
}

@MainActor
final class AppController: ObservableObject {
    @Published var registry: Registry {
        didSet { watcher?.kept = Set(registry.kept.map(\.combo)) }  // kept ⌥ keys and gestures it may pass
    }
    @Published var preferences: KeyCutPreferences {
        didSet {
            preferences.save()
            if oldValue.disabledSources != preferences.disabledSources || oldValue.readSandboxedApps != preferences.readSandboxedApps {
                reloadSources()
            }
            applyHotkey()
            applyWatching()
        }
    }
    @Published private(set) var sources: [ShortcutSource: SourceStatus] = [:] { didSet { rebuildKnown() } }
    /// Built-in combos the user turned on, and found rows already seen (known.json).
    @Published private(set) var knownState = KnownState() { didSet { rebuildKnown() } }
    /// The catalogue that applies on this Mac plus everything read from it: silence, names, found rows.
    @Published private(set) var known = KnownIndex.empty
    /// Visibility presets (presets.json). Display only: no engine reads them.
    @Published private(set) var presetState = PresetState()
    var activePreset: Preset { presetState.activePreset }
    /// App catalogue rows count only for installed apps (tests pin this).
    var isInstalled: (String) -> Bool = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil } {
        didSet { rebuildKnown() }
    }
    @Published var inputMonitoringGranted = false  // CGPreflightListenEventAccess; set by applyWatching (tests set it directly)
    @Published var isWatching = false  // the tap is running; set by applyWatching (tests set it directly)
    /// The quick-list shortcut is being recorded: the hot key is paused so pressing it is captured instead.
    @Published var isRecordingHotkey = false { didSet { applyHotkey() } }
    @Published private(set) var hotkeyRefused = false  // macOS refused the recorded hot key (another app owns it)
    @Published private(set) var windowHotkeyRefused = false
    @Published var supportState: SupportPromptState { didSet { try? store?.state.save(supportState) } }
    /// Uses of listed built-in and menu rows (usage.json), saved a moment after the last press, never in the tap.
    @Published var rowUsage: [String: RowUsage] = [:]
    /// The quick list's manual order (order.json).
    @Published var quickListOrder = QuickListOrder() { didSet { try? store?.order.save(quickListOrder) } }
    private var usageSave: DispatchWorkItem?

    var onQuickListHotkey: (() -> Void)?
    var onWindowHotkey: (() -> Void)?
    /// A kept shortcut with "show its name" on was pressed (never KeyCut's own hotkey, never while KeyCut's UI is key).
    var onShowName: ((KeptShortcut) -> Void)?
    /// True while one of KeyCut's own windows or panel has the keyboard: its keys are never recorded.
    var isOwnUIKey: () -> Bool = { NSApp.isActive || NSApp.keyWindow != nil }

    private let store: KeyCutStore?
    private let sourceReader: @Sendable (Set<ShortcutSource>) -> [ShortcutSource: SourceStatus]
    /// Off the main thread in the app; synchronous in tests and renders (`startsServices: false`), so a fixture's
    /// sources are there right after `reloadSources()`.
    private let readsInBackground: Bool
    private var readGeneration = 0  // a newer read wins; an older one finishing late is dropped
    /// "Reading preference files…" while a background read runs.
    @Published private(set) var readingFiles = false
    private var watcher: KeyWatcher?
    private var hotkeys: GlobalShortcutManager?

    /// `startsServices: false` (screenshot tests): no tap, no hot key, no permission calls, no disk.
    init(store: KeyCutStore? = KeyCutStore(directory: KeyCutStore.defaultDirectory),
         preferences: KeyCutPreferences = .load(),
         sourceReader: @escaping @Sendable (Set<ShortcutSource>) -> [ShortcutSource: SourceStatus] = ExternalSourceReader.read,
         startsServices: Bool = true) {
        self.store = store
        self.preferences = preferences
        let loaded = store?.load()
        registry = loaded?.registry ?? Registry()
        supportState = store?.state.load(default: SupportPromptState()) ?? SupportPromptState()
        self.sourceReader = sourceReader
        readsInBackground = startsServices
        knownState = loaded?.known ?? KnownState()
        presetState = store?.presets.load(default: PresetState()) ?? PresetState()
        rowUsage = store?.usage.load(default: [:]) ?? [:]
        quickListOrder = store?.order.load(default: QuickListOrder()) ?? QuickListOrder()
        let loadedMenus = store?.menus.load(default: MenuCache()) ?? MenuCache()
        menuCache = loadedMenus.migrated { AppDisplayNames.name($0) }  // earlier builds' Services rows, plain keys, bundle-id names
        if menuCache != loadedMenus { try? store?.menus.save(menuCache) }
        if startsServices {
            watcher = KeyWatcher { [weak self] combo in self?.observe(combo) }
            watcher?.kept = Set(registry.kept.map(\.combo))  // didSet doesn't run during init
            hotkeys = GlobalShortcutManager { [weak self] id in id == Self.windowHotkeyID ? self?.onWindowHotkey?() : self?.onQuickListHotkey?() }
            menuReader = MenuScanner.read
            menuReadingAllowed = MenuScanner.isTrusted
            observeActivations()
        }
        // Sources are read on first use (quick list, recorder, Sources tab), not at launch: reading MaccyPlus's
        // container may raise macOS's "access data from other apps" prompt, which must not beat Welcome.
        rebuildKnown()  // didSet doesn't run during init
        applyHotkey()
        applyWatching()
    }

    // MARK: watching

    private func observe(_ combo: KeyCombo) {
        guard !isOwnUIKey(), let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        intake(combo, in: front.bundleIdentifier.map { AppRef(bundleID: $0, name: front.localizedName ?? $0) })
    }

    /// One press in `app` (tests call this directly; the tap goes through `observe`).
    func intake(_ combo: KeyCombo, in app: AppRef?) {
        guard !isOwnUIKey() else { return }  // KeyCut's own panel or window has the keyboard: nothing counted or shown
        guard combo != preferences.windowHotkey else { return }  // KeyCut's own hotkeys are never offered
        let result = registry.observe(combo, in: app, at: Date(), ownHotkey: preferences.quickListHotkey, external: external, known: known)
        switch result {
        case let .counted(id):
            save(kept: true)
            if let k = registry.kept.first(where: { $0.id == id }), k.showsName { onShowName?(k) }
        case .queued: save(pending: true)
        case .dropped, .ignored: break
        }
        if result == .ignored || result == .queued { countListedRow(combo, in: app?.bundleID) }
    }

    /// A press that isn't one of yours counts for the built-in or menu row the quick list lists on those keys (the
    /// panel's own rule, as if opened over `app`): the app's own row first, else one that works everywhere. Only that
    /// row's id, count and time are stored; any other key is not.
    private func countListedRow(_ combo: KeyCombo, in app: String?) {
        let candidates = builtinRows.filter { $0.combo == combo && activePreset.isShown($0) }
        guard !candidates.isEmpty else { return }  // the common case (Default shows no built-in row): no list built per press
        let listed = KeptGroups.make(kept: registry.kept, currentApp: app, builtin: candidates, preset: activePreset).flatMap(\.builtin)
        let here = listed.filter { if case let .app(id) = $0.scope { id == app } else { true } }  // never another app's row
        guard let row = here.first else { return }
        rowUsage[row.id, default: RowUsage()].count += 1
        rowUsage[row.id]?.lastUsed = Date()
        usageSave?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saveUsage() } }
        usageSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    /// Writes usage.json now (5 s after the last counted press, and at quit).
    func saveUsage() {
        guard usageSave != nil else { return }
        usageSave?.cancel()
        usageSave = nil
        try? store?.usage.save(rowUsage)
    }

    /// A built-in, menu or found row's uses as KeyCut counts them: its kept twin's counters, else usage.json while the
    /// row is in your list. nil: never counted (hidden, or a shortcut found in another app's settings).
    func uses(of b: BuiltinShortcut) -> RowUsage? {
        if let k = registry.kept.first(where: { $0.combo == b.combo && $0.scope.bundleID == b.keepScope.bundleID }) {
            return RowUsage(count: k.useCount, lastUsed: k.lastUsed)
        }
        guard b.category != "found", activePreset.isShown(b) else { return nil }
        return rowUsage[b.id] ?? RowUsage()
    }

    // MARK: quick-list order

    /// Manual sort: `id` takes `target`'s place among the rows listed now (`ids`, in their shown order). False when
    /// either isn't one of them (a drop from another section or app).
    @discardableResult
    func moveRow(_ id: String, to target: String, among ids: [String]) -> Bool {
        guard id != target, ids.contains(id), ids.contains(target) else { return false }
        reorderRows(QuickListSorting.moving(id, to: target, in: ids))
        return true
    }

    /// Manual: the listed rows now in this order; rows not listed keep their places, gone ones drop out.
    func reorderRows(_ visible: [String]) {
        let existing = Set(registry.kept.map(\.id.uuidString)).union(builtinRows.map(\.id))
        quickListOrder.rows = QuickListSorting.reorder(visible, in: quickListOrder.rows, existing: existing)
    }

    /// Manual by App: the app section `id` takes `target`'s place. Sections not listed now keep their saved place.
    @discardableResult
    func moveSection(_ id: String, to target: String, among ids: [String]) -> Bool {
        guard id != target, ids.contains(id), ids.contains(target) else { return false }
        reorderSections(QuickListSorting.moving(id, to: target, in: ids))
        return true
    }

    /// Manual by App: the listed sections now in this order; sections not listed now keep their saved place.
    func reorderSections(_ visible: [String]) {
        quickListOrder.apps = QuickListSorting.reorder(visible, in: quickListOrder.apps, existing: Set(quickListOrder.apps).union(visible))
    }

    /// Starts or stops the tap to match the Watching setting and the Input Monitoring grant.
    func applyWatching() {
        guard let watcher else { return }
        let granted = CGPreflightListenEventAccess()
        if !preferences.watching {
            watcher.stop()
            isWatching = false
        } else if granted || UserDefaults.standard.bool(forKey: Self.askedForAccessKey) {
            // Never before the user asked (creating a key tap can raise macOS's prompt, FLW-5). After the ask, try even
            // when the preflight says no: right after a grant it can read stale until a relaunch.
            isWatching = watcher.start()
            if isWatching && sources.isEmpty { loadCheapSources() }  // owners must be known before the first press
        }
        inputMonitoringGranted = granted  // the UI shows the grant itself: a created tap does not prove it
    }

    private static let askedForAccessKey = "askedForInputMonitoring"

    /// Welcome's button: macOS shows its own prompt the first time, then it only opens System Settings itself.
    func requestInputMonitoring() {
        UserDefaults.standard.set(true, forKey: Self.askedForAccessKey)
        _ = CGRequestListenEventAccess()
        applyWatching()
    }

    /// Settings' and the panel's button. The first time it asks instead (FLW-9: one or the other, never both):
    /// KeyCut only appears in the Input Monitoring list after it asked, and macOS's prompt links there itself.
    func openInputMonitoringSettings() {
        guard UserDefaults.standard.bool(forKey: Self.askedForAccessKey) else { return requestInputMonitoring() }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    // MARK: hot key

    private func applyHotkey() {
        guard let hotkeys else { return }
        if isRecordingHotkey {  // both paused: pressing either while recording is captured instead
            hotkeys.set(nil)
            hotkeys.set(nil, id: Self.windowHotkeyID)
        } else {
            hotkeyRefused = !hotkeys.set(preferences.quickListHotkey)
            windowHotkeyRefused = !hotkeys.set(preferences.windowHotkey, id: Self.windowHotkeyID)
        }
    }

    // MARK: sources and conflicts

    func reloadSources() {
        read(preferences.disabledSources) { $0 }
    }

    /// macOS and NtfyBar only (plain files, no prompt); MaccyPlus stays lazy, its container read may prompt.
    private func loadCheapSources() {
        read(preferences.disabledSources.union([.maccyPlus])) { [sources] fresh in
            sources.merging(fresh.filter { $0.key != .maccyPlus }) { _, new in new }
        }
    }

    /// Runs the reader (in the background in the app) and publishes once; `merge` turns the result into `sources`.
    private func read(_ disabled: Set<ShortcutSource>,
                      merge: @escaping @MainActor ([ShortcutSource: SourceStatus]) -> [ShortcutSource: SourceStatus]) {
        let reader = sourceReader
        ExternalSourceReader.includeContainers = preferences.readSandboxedApps
        guard readsInBackground else {
            sources = merge(reader(disabled))
            reattributePending()
            return
        }
        readGeneration += 1
        let generation = readGeneration
        readingFiles = true
        Task.detached(priority: .utility) { [weak self] in
            let fresh = reader(disabled)
            await self?.publish(fresh, generation: generation, merge: merge)
        }
    }

    private func publish(_ fresh: [ShortcutSource: SourceStatus], generation: Int,
                         merge: @MainActor ([ShortcutSource: SourceStatus]) -> [ShortcutSource: SourceStatus]) {
        guard generation == readGeneration else { return }
        readingFiles = false
        sources = merge(fresh)
        reattributePending()
    }

    /// Presses queued before a source loaded move to the combo's global owner.
    private func reattributePending() {
        var updated = registry
        updated.reattribute(external: external, known: known)
        guard updated != registry else { return }  // runs on every panel open: no churn when nothing moved
        registry = updated
        save(pending: true)
    }

    /// Everything outside KeyCut's own list that owns keys globally or in one app: enabled sources plus KeyCut's
    /// quick-list hotkey. Feeds duplicate badges and global owners; any-app rows (Services, App Shortcuts for all
    /// apps) are left out: they are `found` only.
    var external: [ExternalShortcut] {
        let own = [preferences.quickListHotkey.map {
            ExternalShortcut(combo: $0, scope: .global, title: Self.quickListTitle, source: .keyCut)
        }, preferences.windowHotkey.map {
            ExternalShortcut(combo: $0, scope: .global, title: Self.windowTitle, source: .keyCut)
        }].compactMap { $0 }
        return own + allSourceRows.filter { !$0.anyApp && !isRejected($0) }
    }

    /// A reading you said is wrong ("Not NtfyBar" on On This Mac).
    private func isRejected(_ e: ExternalShortcut) -> Bool { menuCache.dismissedClashes.contains(e.rejectedID) }

    private var allSourceRows: [ExternalShortcut] { ShortcutSource.allCases.flatMap { sources[$0]?.shortcuts ?? [] } }

    /// Shortcuts the user set up that KeyCut can read (tier F): offered when pressed, listed under On This Mac.
    var found: [ExternalShortcut] { allSourceRows.filter { !$0.factory && $0.source != .keyCut && !isRejected($0) } }

    /// The catalogue rows that apply on this Mac: every any-app and global row, app rows of installed apps.
    /// Cached: the lists read it on every keystroke; LaunchServices answers `isInstalled` once per rebuild.
    private(set) var catalog: [BuiltinShortcut] = []
    /// Every built-in row that applies on this Mac (cached with `catalog`), app menu rows (tier M) last.
    private(set) var builtinRows: [BuiltinShortcut] = []
    /// App menu rows (tier M) after dedup against the catalogue and found rows (cached with `catalog`).
    private(set) var menuRows: [BuiltinShortcut] = []

    /// The catalogue's categories, then one per app whose menus were read ("menu:<bundle id>", by app name).
    var categories: [BuiltinCategory] {
        var menus: [String: BuiltinCategory] = [:]
        for r in menuRows where menus[r.category] == nil {
            if let app = r.owner { menus[r.category] = BuiltinCategory(id: r.category, name: app.name, bundleIDs: [app.bundleID]) }
        }
        let sorted = menus.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return BuiltinCatalog.categories + sorted
    }

    /// Scan clashes: two global owners, a global hotkey that blocks a menu command, two commands on one key in an app.
    var scanClashes: [ScanClash] {
        ScanClashes.find(kept: registry.kept, external: external, menus: menuCache.apps, dismissed: Set(menuCache.dismissedClashes))
    }

    /// List an ignored clash again (undoable).
    func restoreClash(_ id: String) {
        var cache = menuCache
        guard cache.dismissedClashes.contains(id) else { return }
        cache.dismissedClashes.removeAll { $0 == id }
        setMenuCache(cache)
        registerUndo("Show Clash") { $0.dismissClash(id) }
    }

    /// Ignore on a clash (undoable).
    func dismissClash(_ id: String) {
        var cache = menuCache
        guard !cache.dismissedClashes.contains(id) else { return }
        cache.dismissedClashes.append(id)
        setMenuCache(cache)
        registerUndo("Ignore Clash") { c in
            var back = c.menuCache
            back.dismissedClashes.removeAll { $0 == id }
            c.setMenuCache(back)
        }
    }

    /// shortcut: built on the main actor (≈300 rows, well under a millisecond); move off-main if sources grow large.
    private func rebuildKnown() {
        catalog = BuiltinCatalog.all.filter { if case let .app(id) = $0.scope { isInstalled(id) } else { true } }
        menuRows = menuCache.rows(dedupedAgainst: catalog, found: found)
        builtinRows = makeBuiltinRows() + menuRows
        known = KnownIndex(catalog: catalog, external: allSourceRows, offered: Set(knownState.offered), menus: menuRows)
    }

    /// Every built-in row that applies on this Mac, in display order: the catalogue (installed apps only) plus the
    /// macOS shortcuts still at their factory keys, which open with screenshots, Spotlight, Mission Control, Show
    /// Desktop, Force Quit and Lock Screen.
    private func makeBuiltinRows() -> [BuiltinShortcut] {
        let system = allSourceRows.filter { $0.factory && $0.systemID != nil }.map { e in
            BuiltinShortcut(combo: e.combo, title: e.title, scope: .global, category: BuiltinCatalog.macos,
                            pc: e.systemID.flatMap { BuiltinCatalog.systemPC[$0] }, id: "sys-\(e.systemID ?? 0)")
        }
        let first = BuiltinCatalog.systemOrder.compactMap { id in system.first { $0.id == "sys-\(id)" } }
        let rest = system.filter { !first.contains($0) }
        let fixed = catalog.filter { $0.category == BuiltinCatalog.macos }
        let macos = first + fixed + rest
        let other = catalog.filter { $0.category != BuiltinCatalog.macos }
        return other + macos
    }

    /// The editor's info lines for keys being kept: the standard command and, for one app, its own command.
    func builtinInfo(_ combo: KeyCombo, scope: Scope) -> [String] {
        var lines: [String] = []
        if let t = known.standardTitle(for: combo) { lines.append("Standard: \(t) (most apps)") }
        if let id = scope.bundleID, let r = known.appRows(for: id).first(where: { $0.combo == combo }) {
            lines.append("\(r.owner?.name ?? AppDisplayNames.name(id)): \(r.title)" + (r.isMenu ? " (menu)" : ""))
        }
        return lines
    }

    /// Not Used Lately: hidden while watching is off or Input Monitoring is missing (the use data would be wrong).
    var staleShortcuts: [KeptShortcut] {
        guard preferences.watching, inputMonitoringGranted else { return [] }
        return Stale.stale(registry.kept, now: Date())
    }

    /// Found rows as list rows (search, On This Mac).
    var foundRows: [BuiltinShortcut] { found.map(BuiltinShortcut.init(found:)) }

    // MARK: presets (each change undoable; the eye toggles edit the active preset, D-F)

    private func setPresetState(_ new: PresetState, _ name: String) {
        let old = presetState
        guard new != old else { return }
        presetState = new
        try? store?.presets.save(new)
        registerUndo(name) { $0.setPresetState(old, name) }
    }

    private func editActive(_ name: String, _ change: (inout Preset) -> Void) {
        var state = presetState, preset = state.activePreset
        change(&preset)
        state.update(preset)
        setPresetState(state, name)
    }

    func setShown(_ row: BuiltinShortcut, _ on: Bool) {
        editActive(on ? "Show Shortcut" : "Hide Shortcut") { $0.setShown(row, on) }
    }

    func setShown(category: String, _ on: Bool) {
        let rows = builtinRows
        editActive(on ? "Show Category" : "Hide Category") { $0.setShown(category: category, on, rows: rows) }
    }

    /// The built-in and menu rows of one app that the active preset shows (what Hide <App> takes away).
    func shownRows(of bundleID: String) -> [BuiltinShortcut] {
        builtinRows.filter { $0.scope == .app(bundleID) && activePreset.isShown($0) }
    }

    /// Sidebar › Hide <App>: every built-in and menu row of one app leaves your list; your own shortcuts for it stay. A
    /// category only this app uses (its catalogue category, `menu:<id>`) is hidden whole; a shared one (Browser) loses
    /// only this app's rows. One undo step.
    func hideApp(_ app: AppRef) {
        let rows = shownRows(of: app.bundleID)
        let mine = categories.filter { $0.bundleIDs.contains(app.bundleID) }
        let own = Set(mine.filter { $0.bundleIDs == [app.bundleID] }.map(\.id))
        undoGroup("Hide \(app.name)", count: rows.count) {
            own.forEach { setShown(category: $0, false) }
            rows.filter { !own.contains($0.category) }.forEach { setShown($0, false) }
        }
    }

    func setAllShown(_ on: Bool) {
        let categories = BuiltinCatalog.categories.map(\.id)
        editActive(on ? "Show All Built-in" : "Hide All Built-in") { $0.setAllShown(on, categories: categories) }
    }

    func editPreset(_ name: String, _ change: (inout Preset) -> Void) { editActive(name, change) }

    func selectPreset(_ id: String) {
        var s = presetState
        s.active = id
        setPresetState(s, "Choose Preset")
    }

    func duplicatePreset(_ id: String, name: String) {
        var s = presetState
        s.duplicate(id, name: name)
        setPresetState(s, "New Preset")
    }

    func renamePreset(_ id: String, _ name: String) {
        guard var p = presetState.all.first(where: { $0.id == id }), !p.isBuiltIn else { return }
        p.name = name
        var s = presetState
        s.update(p)
        setPresetState(s, "Rename Preset")
    }

    func deletePreset(_ id: String) {
        var s = presetState
        s.delete(id)
        setPresetState(s, "Delete Preset")
    }

    func resetPreset(_ id: String) {
        var s = presetState
        s.reset(id)
        setPresetState(s, "Reset Preset")
    }

    // MARK: found and built-in rows kept

    /// Keep on On This Mac (one click, the title becomes the description) or from a search hit. Undoable.
    func keep(_ row: BuiltinShortcut) {
        let before = registry.pending
        let k = registry.add(row.combo, note: row.title, scope: row.keepScope, at: Date())
        registry.setOwner(k.id, nil, unset: true)
        save(kept: true, pending: true)
        let removed = dropped(since: before)
        registerUndo("Keep Shortcut") { $0.unkeep(k.id, restoring: removed, name: "Keep Shortcut") }
    }

    /// Ignore on On This Mac: never offered again for that owner (an any-app row: everywhere).
    func ignore(found row: BuiltinShortcut) {
        let entry = IgnoredCombo(combo: row.combo, app: row.owner ?? (row.scope == .anyApp ? nil : row.keepScope.bundleID.map {
            AppRef(bundleID: $0, name: AppDisplayNames.name($0)) }))
        guard !registry.ignored.contains(entry) else { return }
        registry.ignored.append(entry)
        save(ignored: true)
        registerUndo("Ignore Shortcut") { $0.removeIgnored(entry) }
    }

    /// Found rows already seen on On This Mac (its sidebar badge counts the rest).
    func markFoundSeen() {
        let ids = foundRows.map(\.id).filter { !knownState.seen.contains($0) }
        guard !ids.isEmpty else { return }
        knownState.seen += ids
        saveKnown()
    }

    var unseenFound: Int { foundRows.filter { !knownState.seen.contains($0.id) }.count }

    // MARK: app menus (Accessibility, opt-in)

    /// Menu shortcuts read from apps (menus.json).
    @Published private(set) var menuCache = MenuCache()
    /// "Reading menus: Slack (3 of 10)" while a scan runs.
    @Published private(set) var menuProgress: (app: String, index: Int, total: Int)?
    /// Seams: the AX reader and the trust check (nil / false in tests and renders: no AX, no prompt).
    var menuReader: (@Sendable (pid_t, [(combo: KeyCombo, title: String)]) -> MenuRead)?
    var menuReadingAllowed: () -> Bool = { false }
    private var menuScanTask: Task<Void, Never>?
    private var activationObserver: NSObjectProtocol?

    /// Reading menus is on and allowed.
    var readsMenus: Bool { preferences.readMenus && menuReadingAllowed() && menuReader != nil }

    /// Allow…: turns "Read app menus" on, shows the system's alert once, and opens the Accessibility pane.
    func allowMenuReading() {
        preferences.readMenus = true
        guard !menuReadingAllowed() else { return scanMenus(force: true) }
        MenuScanner.requestTrust()
        let modern = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!
        let legacy = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        if !NSWorkspace.shared.open(modern) { NSWorkspace.shared.open(legacy) }
    }

    /// An app that comes to the front and has no menus read for its version is read 3 s later, if still running.
    private func observeActivations() {
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated {
                guard let self, self.readsMenus, let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                      app.activationPolicy == .regular, self.menuCache.needsRead(id, version: Self.version(app)) else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    guard !app.isTerminated, self?.menuScanTask == nil else { return }
                    self?.scanMenus(of: [app], force: false)
                }
            }
        }
    }

    static func version(_ app: NSRunningApplication) -> String {
        let info = app.bundleURL.flatMap { Bundle(url: $0)?.infoDictionary } ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
    }

    /// Scan This Mac's menu phase: every running regular app (KeyCut excluded), one at a time, off the main thread.
    func scanMenus(force: Bool) {
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier
        }
        scanMenus(of: apps, force: force)
    }

    private func scanMenus(of apps: [NSRunningApplication], force: Bool) {
        guard readsMenus, let reader = menuReader else { return }
        let services = (sources[.services]?.shortcuts ?? []).map { (combo: $0.combo, title: $0.title) }
        let jobs = apps.compactMap { app -> (pid: pid_t, id: String, name: String, version: String)? in
            guard let id = app.bundleIdentifier else { return nil }
            let version = Self.version(app)
            guard force || menuCache.needsRead(id, version: version) else { return nil }
            return (app.processIdentifier, id, AppDisplayNames.name(id, running: app), version)
        }
        guard !jobs.isEmpty else { return }
        menuScanTask?.cancel()
        menuScanTask = Task { [weak self] in
            for (i, job) in jobs.enumerated() {
                guard !Task.isCancelled, self?.readsMenus == true else { break }
                self?.menuProgress = (job.name, i + 1, jobs.count)
                let read = await Task.detached(priority: .utility) { reader(job.pid, services) }.value
                self?.store(read, id: job.id, name: job.name, version: job.version)
            }
            self?.menuProgress = nil
            self?.menuScanTask = nil
        }
    }

    /// Scan This Mac / Scan Again: every file source now (the hourly byte pass too), then every open app's menus when
    /// reading menus is allowed. Remembers that a scan ran (the page's "never scanned" state).
    func scanThisMac() {
        ExternalSourceReader.forceScan = true
        reloadSources()
        markScanned()
        scanMenus(force: true)
    }

    /// A scan ran at least once (UI state: the page leaves its "Find Your Shortcuts" state).
    private func markScanned() {
        UserDefaults.standard.set(true, forKey: Self.scannedKey)
        hasScanned = true
    }

    static let scannedKey = "scannedThisMac"
    @Published private(set) var hasScanned = UserDefaults.standard.bool(forKey: AppController.scannedKey)

    /// Setup's Done.
    func finishSetup() {
        var cache = menuCache
        cache.setupDone = Date()
        setMenuCache(cache)
    }

    /// Apps you use (S-6): running now, kept in the Dock, or with kept or waiting shortcuts. Nothing else is read or stored.
    var appsYouUse: Set<String> {
        var ids = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
        let dock = UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") as? [[String: Any]] ?? []
        for tile in dock {
            if let id = (tile["tile-data"] as? [String: Any])?["bundle-identifier"] as? String { ids.insert(id) }
        }
        for k in registry.kept { if let id = k.scope.bundleID { ids.insert(id) } }
        for p in registry.pending { if let id = p.app?.bundleID { ids.insert(id) } }
        return ids
    }

    /// Stop: what was read stays.
    func stopMenuScan() {
        menuScanTask?.cancel()
        menuScanTask = nil
        menuProgress = nil
    }

    private func store(_ read: MenuRead, id: String, name: String, version: String) {
        var cache = menuCache
        let tries = cache.apps[id].map { $0.appVersion == version ? $0.tries + 1 : 1 } ?? 1
        if read.notResponding && read.rows.isEmpty, let old = cache.apps[id] {  // keep the last good read
            cache.apps[id] = AppMenus(name: old.name, appVersion: old.appVersion, scanned: old.scanned, partial: true,
                                      tries: tries, items: old.items)
        } else {
            cache.apps[id] = AppMenus(name: name, appVersion: version, scanned: Date(), partial: read.partial || read.notResponding,
                                      tries: tries, items: read.rows)
        }
        setMenuCache(cache)
    }

    /// Tests and renders: made-up menus without AX.
    func setMenuCache(_ cache: MenuCache) {
        menuCache = cache
        try? store?.menus.save(cache)
        rebuildKnown()
        reattributePending()  // waiting presses that turn out to be menu commands of their app leave New (S-1)
    }

    // MARK: offered built-in keys

    /// "Offer When Pressed" on a built-in row: that combo is asked about in New again, everywhere.
    func setOffered(_ combo: KeyCombo, _ on: Bool) {
        guard knownState.offered.contains(combo) != on else { return }
        if on { knownState.offered.append(combo) } else { knownState.offered.removeAll { $0 == combo } }
        saveKnown()
        registerUndo(on ? "Offer When Pressed" : "Stop Offering") { $0.setOffered(combo, !on) }
    }

    /// Settings › Ignored › Reset Built-in: every built-in key silent again.
    func resetOffered() {
        let before = knownState.offered
        guard !before.isEmpty else { return }
        knownState.offered = []
        saveKnown()
        registerUndo("Reset Built-in") { c in
            c.knownState.offered = before
            c.saveKnown()
        }
    }

    private func saveKnown() {
        guard let store else { return }
        try? store.known.save(knownState)
    }

    /// The row's clashes, minus the ones you chose to ignore.
    func conflicts(for k: KeptShortcut) -> [Conflict] {
        allConflicts(for: k).filter { c in
            c.source == nil || !menuCache.dismissedClashes.contains(Self.clashID(k, c))
        }
    }

    func allConflicts(for k: KeptShortcut) -> [Conflict] {
        ConflictEngine.conflicts(for: k, kept: registry.kept, external: external)
    }

    /// The ignored-clashes id of one row clash; other keys or another app is another clash.
    static func clashID(_ k: KeptShortcut, _ c: Conflict) -> String {
        "row-\(k.id.uuidString)-\(k.combo.keyCode)-\(k.combo.modifiers.rawValue)-\(c.bundleID ?? c.source?.rawValue ?? "")"
    }

    /// Other apps' and macOS's clashes on a row, ignored or not: what "Ignore This Clash" acts on.
    func ignorableClashes(_ k: KeptShortcut) -> [Conflict] { allConflicts(for: k).filter { $0.source != nil } }

    func isClashIgnored(_ k: KeptShortcut) -> Bool {
        let all = ignorableClashes(k)
        return !all.isEmpty && all.allSatisfy { menuCache.dismissedClashes.contains(Self.clashID(k, $0)) }
    }

    /// Ignore (or list again) every outside clash of a row, as one Undo step.
    func setClashIgnored(_ k: KeptShortcut, _ on: Bool) {
        let ids = Set(ignorableClashes(k).map { Self.clashID(k, $0) })
            .filter { menuCache.dismissedClashes.contains($0) != on }.sorted()
        undoGroup(on ? "Ignore Clash" : "Show Clash", count: ids.count) {
            ids.forEach { on ? dismissClash($0) : restoreClash($0) }
        }
    }

    /// Belongs to, from a row menu or the editor; nil is "no app". Your choice from now on (undoable).
    func chooseOwner(_ id: UUID, _ owner: AppRef?) {
        guard let k = registry.kept.first(where: { $0.id == id }), k.scope == .global else { return }
        updateKept(id, combo: k.combo, note: k.note, scope: k.scope, owner: .some(owner))
    }

    /// "Not NtfyBar" on a waiting press.
    func disown(_ pendingID: String) {
        guard let p = registry.pending.first(where: { $0.id == pendingID }) else { return }
        registry.disown(pendingID)
        save(pending: true)
        registerUndo("Change App") { $0.reown(p) }
    }

    /// Undo of `disown`: only that row goes back, with the presses it counted meanwhile.
    private func reown(_ old: PendingShortcut) {
        var row = old
        if let i = registry.pending.firstIndex(where: { $0.combo == old.combo && $0.disowned == true }) {
            let now = registry.pending.remove(at: i)
            row.count = now.count
            row.lastSeen = now.lastSeen
        }
        mergePending(row)
        save(pending: true)
        registerUndo("Change App") { $0.disown(old.id) }
    }

    /// "Not NtfyBar" on an On This Mac row: the reading leaves every list and badge (undoable).
    func reject(found row: BuiltinShortcut) {
        for e in found where BuiltinShortcut(found: e).id == row.id { dismissClash(e.rejectedID) }
    }

    static let quickListTitle = "Open quick list", windowTitle = "Open Shortcuts window"
    static let windowHotkeyID: UInt32 = 2

    /// For a hotkey recorder: what else uses `combo` globally. The hotkey being recorded is left out; KeyCut's other
    /// hotkey counts (two KeyCut hotkeys on the same keys would clash).
    func hotkeyConflicts(_ combo: KeyCombo, recording title: String = AppController.quickListTitle) -> [Conflict] {
        ConflictEngine.conflicts(combo: combo, scope: .global, kept: registry.kept,
                                 external: external.filter { !($0.source == .keyCut && $0.title == title) })
    }

    func defaultScope(for p: PendingShortcut) -> Scope {
        Registry.defaultScope(for: p, external: external)
    }

    // MARK: edits (each one undoable, UND-1; JSON shapes unchanged)

    /// One undo stack for the panel's Undo strip and Edit > Undo in KeyCut's windows.
    let undoManager = UndoManager()
    /// The row an Undo just put back, so a list can reveal it (UND-3).
    @Published private(set) var restored: RowID?

    /// One named undo step. Restores merge, never duplicate: the watcher can queue the same combo again before Undo.
    private func registerUndo(_ name: String, _ body: @escaping @MainActor (AppController) -> Void) {
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { c in MainActor.assumeIsolated { body(c) } }
        undoManager.setActionName(name)
        undoManager.endUndoGrouping()
    }

    /// Several edits as one Undo step ("Delete 3 Shortcuts"). Nothing to do → no step.
    func undoGroup(_ name: String, count: Int = 1, _ body: () -> Void) {
        guard count > 0 else { return }
        undoManager.beginUndoGrouping()
        body()
        undoManager.setActionName(name)  // inside the group: names this step (outside, with no open group, it throws)
        undoManager.endUndoGrouping()
    }

    /// Puts a waiting press back; one already queued again for the same combo + app absorbs it (counts summed).
    private func mergePending(_ p: PendingShortcut) {
        if let i = registry.pending.firstIndex(where: { $0.id == p.id }) {
            registry.pending[i].count += p.count
            registry.pending[i].firstSeen = min(registry.pending[i].firstSeen, p.firstSeen)
            registry.pending[i].lastSeen = max(registry.pending[i].lastSeen, p.lastSeen)
        } else {
            registry.pending.append(p)
        }
    }

    /// The waiting presses an edit dropped (a new entry covers them).
    private func dropped(since before: [PendingShortcut]) -> [PendingShortcut] {
        before.filter { p in !registry.pending.contains { $0.id == p.id } }
    }

    /// `asked`: "Belongs to" was in front of you, so `owner` (nil included) is your choice.
    func remember(_ pendingID: String, note: String, scope: Scope, showName: Bool = false, owner: AppRef? = nil,
                  asked: Bool = true) {
        let unset = !asked && registry.pending.first(where: { $0.id == pendingID })?.disowned != true
        let before = registry.pending
        guard let k = registry.remember(pendingID, note: note, scope: scope, at: Date()) else { return }
        if showName { registry.setShowName(k.id, true) }
        registry.setOwner(k.id, owner, unset: unset)
        save(kept: true, pending: true)
        let removed = dropped(since: before)
        registerUndo("Remember Shortcut") { $0.unkeep(k.id, restoring: removed, name: "Remember Shortcut") }
    }

    private func unkeep(_ id: UUID, restoring removed: [PendingShortcut], name: String) {
        guard let i = registry.kept.firstIndex(where: { $0.id == id }) else { return }
        let k = registry.kept.remove(at: i)
        removed.forEach(mergePending)
        save(kept: true, pending: true)
        registerUndo(name) { $0.rekeep(k, at: i, removing: removed, name: name) }
    }

    private func rekeep(_ k: KeptShortcut, at i: Int, removing removed: [PendingShortcut], name: String) {
        guard !registry.kept.contains(where: { $0.id == k.id }) else { return }
        registry.kept.insert(k, at: min(i, registry.kept.count))
        restored = .kept(k.id)
        registry.pending.removeAll { p in removed.contains { $0.id == p.id } }
        save(kept: true, pending: true)
        registerUndo(name) { $0.unkeep(k.id, restoring: removed, name: name) }
    }

    func addKept(_ combo: KeyCombo, note: String, scope: Scope, showName: Bool = false, owner: AppRef? = nil,
                 asked: Bool = true) {
        let before = registry.pending
        let k = registry.add(combo, note: note, scope: scope, at: Date())
        if showName { registry.setShowName(k.id, true) }
        registry.setOwner(k.id, owner, unset: !asked)
        save(kept: true, pending: true)
        let removed = dropped(since: before)
        registerUndo("Add Shortcut") { $0.unkeep(k.id, restoring: removed, name: "Add Shortcut") }  // as Keep: one Undo
    }

    /// `owner`: nil leaves it as it is; `.some(nil)` clears it (it also goes when the scope stops being Global).
    func updateKept(_ id: UUID, combo: KeyCombo, note: String, scope: Scope, showName: Bool? = nil, owner: AppRef?? = nil,
                    ownerUnset: Bool = false) {
        guard let old = registry.kept.first(where: { $0.id == id }) else { return }
        let before = registry.pending
        registry.update(id, combo: combo, note: note, scope: scope)
        if let showName { registry.setShowName(id, showName) }
        if let owner { registry.setOwner(id, owner, unset: ownerUnset) }
        save(kept: true, pending: true)
        let removed = dropped(since: before)
        registerUndo("Edit Shortcut") { c in
            removed.forEach(c.mergePending)
            c.updateKept(id, combo: old.combo, note: old.note, scope: old.scope, showName: old.showsName,
                         owner: .some(old.owner), ownerUnset: old.ownerUnset == true)  // registers the redo
        }
    }

    /// Scope choices for a new entry: apps KeyCut has seen or kept, plus the running ones with a Dock icon.
    var knownApps: [AppRef] {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { app in
            app.bundleIdentifier.map { AppRef(bundleID: $0, name: app.localizedName ?? $0) }
        }
        let seen = registry.kept.compactMap { k -> AppRef? in if case let .app(a) = k.scope { return a }; return nil }
            + registry.pending.compactMap(\.app) + running
        var byID: [String: AppRef] = [:]
        for app in seen where byID[app.bundleID] == nil && app.bundleID != Bundle.main.bundleIdentifier { byID[app.bundleID] = app }
        return byID.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The row menus' "Show Name When Used" toggle.
    func setShowName(_ id: UUID, _ on: Bool) {
        guard let k = registry.kept.first(where: { $0.id == id }), k.showsName != on else { return }
        registry.setShowName(id, on)
        save(kept: true)
        registerUndo("Show Name When Used") { $0.setShowName(id, !on) }
    }

    func ignoreOnce(_ pendingID: String) {
        guard let p = registry.pending.first(where: { $0.id == pendingID }) else { return }
        registry.ignoreOnce(pendingID)
        save(pending: true)
        registerUndo("Ignore Shortcut") { $0.unignore(p, added: nil) }
    }

    func ignoreForever(_ pendingID: String) {
        guard let p = registry.pending.first(where: { $0.id == pendingID }) else { return }
        let entry = IgnoredCombo(combo: p.combo, app: p.app)
        let added = !registry.ignored.contains(entry)
        registry.ignoreForever(pendingID)
        save(pending: true, ignored: true)
        registerUndo("Ignore Shortcut") { $0.unignore(p, added: added ? entry : nil) }
    }

    /// Undo of an ignore: removes exactly the Ignored entry it added, and the press waits again.
    private func unignore(_ p: PendingShortcut, added: IgnoredCombo?) {
        if let added { registry.ignored.removeAll { $0 == added } }
        mergePending(p)
        restored = .pending(p.id)
        save(pending: true, ignored: added != nil)
        registerUndo("Ignore Shortcut") { added == nil ? $0.ignoreOnce(p.id) : $0.ignoreForever(p.id) }
    }

    func deleteKept(_ id: UUID) {
        unkeep(id, restoring: [], name: "Delete Shortcut")
    }

    func removeIgnored(_ entry: IgnoredCombo) {
        guard registry.ignored.contains(entry) else { return }
        registry.ignored.removeAll { $0 == entry }
        save(ignored: true)
        registerUndo("Remove from Ignored") { c in
            if !c.registry.ignored.contains(entry) { c.registry.ignored.append(entry) }
            c.restored = .ignored(entry.id)
            c.save(ignored: true)
            c.registerUndo("Remove from Ignored") { $0.removeIgnored(entry) }
        }
    }

    private func save(kept: Bool = false, pending: Bool = false, ignored: Bool = false) {
        guard let store else { return }
        if kept { try? store.kept.save(registry.kept) }
        if pending { try? store.pending.save(registry.pending) }
        if ignored { try? store.ignored.save(registry.ignored) }
    }
}

/// Reads each enabled source from disk. Every read is optional and fail-soft. Runs off the main thread: it touches
/// only files, LaunchServices and its own locked cache. Never ~/Library/Containers or Group Containers (MaccyPlus's
/// container is the one existing exception, read only when Settings › Sources opens).
enum ExternalSourceReader {
    static func read(_ disabled: Set<ShortcutSource>) -> [ShortcutSource: SourceStatus] {
        read(disabled, home: FileManager.default.homeDirectoryForCurrentUser)
    }

    static func read(_ disabled: Set<ShortcutSource>, home: URL) -> [ShortcutSource: SourceStatus] {
        var out: [ShortcutSource: SourceStatus] = [:]
        for source in ShortcutSource.allCases where source != .keyCut {
            guard !disabled.contains(source) else { out[source] = .off; continue }
            switch source {
            case .system:
                // The system's defaults table when it can be read (seen on macOS 27), else KeyCut's bundled copy.
                let table = (try? Data(contentsOf: URL(fileURLWithPath: ExternalSources.defaultsTablePath)))
                    .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) }
                    .map(ExternalSources.defaultShortcuts(table:)).flatMap { $0.isEmpty ? nil : $0 }
                let user = plist(home.appendingPathComponent("Library/Preferences/com.apple.symbolichotkeys.plist")) ?? [:]
                let zoom = plist(prefs(home, "com.apple.universalaccess")).map(ExternalSources.zoomHotkeys(defaults:)) ?? []
                out[source] = .found(ExternalSources.systemHotkeys(plist: user, defaults: table ?? ExternalSources.bundledSystemDefaults) + zoom)
            case .ntfyBar:
                let url = home.appendingPathComponent("Library/Application Support/NtfyBar/config.json")
                out[source] = status(url) { .found(ExternalSources.ntfyBar(configJSON: try Data(contentsOf: url))) }
            case .maccyPlus:
                // MaccyPlus is sandboxed: its settings live in its container (older installs: ~/Library/Preferences).
                let candidates = ["Library/Containers/\(ExternalSources.maccyPlusBundleID)/Data/Library/Preferences",
                                  "Library/Preferences"].map {
                    home.appendingPathComponent("\($0)/\(ExternalSources.maccyPlusBundleID).plist")
                }
                let url = candidates.first { FileManager.default.fileExists(atPath: $0.path) }
                out[source] = url.map { url in
                    plist(url).map { .found(ExternalSources.maccyPlus(defaults: $0)) } ?? .unreadable
                } ?? .notFound
            case .appShortcuts:
                out[source] = .found(appShortcuts(home))
            case .services:
                out[source] = plist(prefs(home, "pbs")).map { .found(ExternalSources.services(status: $0)) } ?? .notFound
            case .hotkeyApps:
                // ~/Library/Preferences and (opt-in) sandboxed apps' own preference file; an id with both is read once,
                // from the file written last (the app moved into or out of the sandbox)
                let found = scan(home)
                let both = Set(found.hotkeyDomains).intersection(found.containerDomains)
                func modified(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
                let files = found.hotkeyDomains.map { id -> (String, URL) in
                    guard both.contains(id) else { return (id, prefs(home, id)) }
                    let plain = prefs(home, id), container = containerPrefs(home, id)
                    return (id, modified(container) >= modified(plain) ? container : plain)
                } + found.containerDomains.filter { !both.contains($0) }.map { ($0, containerPrefs(home, $0)) }
                out[source] = .found(files.flatMap { domain, url -> [ExternalShortcut] in
                    guard !skippedHotkeyDomain(domain), let app = installedApp(domain), let defaults = plist(url) else { return [] }
                    return ExternalSources.hotkeyPlist(defaults: defaults, app: app)
                })
            case .raycast:
                out[source] = plist(prefs(home, ExternalSources.raycastBundleID)).map { .found(ExternalSources.raycast(defaults: $0)) } ?? .notFound
            case .rectangle:
                out[source] = plist(prefs(home, ExternalSources.rectangleBundleID)).map { .found(ExternalSources.rectangle(defaults: $0)) } ?? .notFound
            case .siri:
                out[source] = plist(prefs(home, "com.apple.Siri")).map { .found(ExternalSources.siri(defaults: $0)) } ?? .notFound
            case .karabiner:
                let url = home.appendingPathComponent(".config/karabiner/karabiner.json")
                out[source] = status(url) { .found(ExternalSources.karabiner(json: try Data(contentsOf: url))) }
            case .skhd:
                out[source] = (configText(home, [".config/skhd/skhdrc"]) ?? configText(home, [".skhdrc"])).map { .found(ExternalSources.skhd(text: $0)) } ?? .notFound
            case .vsCode:
                // Each editor counts only while it is installed; its rows work in that app.
                let rows = ExternalSources.vsCodeApps.compactMap { folder, id -> [ExternalShortcut]? in
                    guard let app = installedApp(id),
                          let text = configText(home, ["Library/Application Support/\(folder)/User/keybindings.json"]) else { return nil }
                    return ExternalSources.vsCode(jsonc: text, app: app)
                }
                out[source] = rows.isEmpty ? .notFound : .found(rows.flatMap { $0 })
            case .ghostty:
                // Ghostty loads every one of these that exists, in this order.
                let app = installedApp(ExternalSources.ghosttyBundleID) ?? AppRef(bundleID: ExternalSources.ghosttyBundleID, name: "Ghostty")
                out[source] = configText(home, [".config/ghostty/config.ghostty", ".config/ghostty/config",
                                                "Library/Application Support/\(ExternalSources.ghosttyBundleID)/config.ghostty",
                                                "Library/Application Support/\(ExternalSources.ghosttyBundleID)/config"])
                    .map { .found(ExternalSources.ghostty(text: $0, app: app)) } ?? .notFound
            case .keyCut:
                break
            }
        }
        return out
    }

    /// macOS's own domains (the system source covers them), KeyCut, and apps with their own parser.
    private static func skippedHotkeyDomain(_ domain: String) -> Bool {
        domain.hasPrefix("com.apple.") || domain == ".GlobalPreferences" || domain == Bundle.main.bundleIdentifier
            || [ExternalSources.maccyPlusBundleID, ExternalSources.raycastBundleID, ExternalSources.rectangleBundleID,
                ExternalSources.ntfyBarBundleID, "com.padina.keycut"].contains(domain)
    }

    private static func prefs(_ home: URL, _ domain: String) -> URL {
        home.appendingPathComponent("Library/Preferences/\(domain).plist")
    }

    /// A sandboxed app's preference file: the only file KeyCut opens in a container, and only when the user opted in.
    private static func containerPrefs(_ home: URL, _ id: String) -> URL {
        home.appendingPathComponent("Library/Containers/\(id)/Data/Library/Preferences/\(id).plist")
    }

    private static func installedApp(_ bundleID: String) -> AppRef? { appLookup(bundleID) }

    /// Test seam: which bundle ids count as installed apps.
    nonisolated(unsafe) static var appLookup: (String) -> AppRef? = { bundleID in
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
            AppRef(bundleID: bundleID, name: FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: ""))
        }
    }

    /// App Shortcuts: the domains System Settings lists (com.apple.universalaccess), plus any plain preferences file
    /// that holds NSUserKeyEquivalents (the list can be unreadable from here). Containers are never read.
    private static func appShortcuts(_ home: URL) -> [ExternalShortcut] {
        let listed = plist(prefs(home, "com.apple.universalaccess"))?["com.apple.custommenu.apps"] as? [String] ?? []
        let domains = Set(listed + scan(home).keyEquivalentDomains)
        return domains.sorted().flatMap { domain -> [ExternalShortcut] in
            let file = domain == "NSGlobalDomain" ? prefs(home, ".GlobalPreferences") : prefs(home, domain)
            guard let equivalents = plist(file)?["NSUserKeyEquivalents"] as? [String: Any] else { return [] }
            return ExternalSources.appShortcuts(domain: domain, equivalents: equivalents,
                                                app: domain == "NSGlobalDomain" ? nil : installedApp(domain))
        }
    }

    /// Set before a reload to rescan ~/Library/Preferences now (Settings › Sources › Scan Again).
    static var forceScan: Bool {
        get { lock.withLock { force } }
        set { lock.withLock { force = newValue } }
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var force = false
    nonisolated(unsafe) private static var lastScan: (date: Date, result: ScanResult)?

    struct ScanResult {
        var hotkeyDomains: [String] = []
        var keyEquivalentDomains: [String] = []
        var containerDomains: [String] = []  // sandboxed apps whose own preference file holds a hotkey marker
        var withContainers = false
    }

    /// Settings › Sources › "Also read sandboxed apps' hotkeys". Off: no container is touched (MaccyPlus's own read aside).
    static var includeContainers: Bool {
        get { lock.withLock { containers } }
        set { lock.withLock { containers = newValue } }
    }
    nonisolated(unsafe) private static var containers = false

    /// Raw-byte markers of stored hotkeys; only files that contain one are parsed (by value shape, not by these).
    private static let hotkeyMarkers = ["KeyboardShortcuts_", "MASShortcut", "keyCode", "KeyCode", "Shortcut", "shortcut",
                                        "Hotkey", "HotKey", "hotkey", "hotKey"].map { Data($0.utf8) }

    /// One pass over ~/Library/Preferences/*.plist (hundreds of files): the raw bytes are searched for the markers
    /// and only hits are parsed later. At most once an hour, and on Scan Again.
    private static func scan(_ home: URL) -> ScanResult {
        let withContainers = includeContainers
        let cached: ScanResult? = lock.withLock {
            if !force, let last = lastScan, Date().timeIntervalSince(last.date) < 3600, last.result.withContainers == withContainers {
                return last.result
            }
            force = false
            return nil
        }
        if let cached { return cached }
        let folder = home.appendingPathComponent("Library/Preferences")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let ke = Data("NSUserKeyEquivalents".utf8)
        var result = ScanResult()
        for file in files where file.hasSuffix(".plist") {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(file), options: .mappedIfSafe) else { continue }
            let domain = String(file.dropLast(".plist".count))
            if hotkeyMarkers.contains(where: { data.range(of: $0) != nil }) { result.hotkeyDomains.append(domain) }
            if data.range(of: ke) != nil { result.keyEquivalentDomains.append(domain == ".GlobalPreferences" ? "NSGlobalDomain" : domain) }
        }
        if withContainers {  // read-only, each app's own Preferences plist; a refused or failed read is skipped
            result.withContainers = true
            let root = home.appendingPathComponent("Library/Containers")
            for id in (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] where !id.hasPrefix("com.apple.") {
                guard installedApp(id) != nil,  // installed apps only: no other container's file is opened
                      let data = try? Data(contentsOf: containerPrefs(home, id), options: .mappedIfSafe),
                      hotkeyMarkers.contains(where: { data.range(of: $0) != nil }) else { continue }
                result.containerDomains.append(id)
            }
        }
        lock.withLock { lastScan = (Date(), result) }
        return result
    }

    private static func plist(_ url: URL) -> [String: Any]? {
        (try? Data(contentsOf: url)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
    }

    /// The joined text of every listed file (relative to home) that exists; nil when none does.
    private static func configText(_ home: URL, _ paths: [String]) -> String? {
        let texts = paths.compactMap { try? String(contentsOf: home.appendingPathComponent($0), encoding: .utf8) }
        return texts.isEmpty ? nil : texts.joined(separator: "\n")
    }

    private static func status(_ url: URL, _ read: () throws -> SourceStatus) -> SourceStatus {
        guard FileManager.default.fileExists(atPath: url.path) else { return .notFound }
        return (try? read()) ?? .unreadable
    }
}

/// App titles, never a raw bundle id: the running app's name, else the installed bundle's display name, else the
/// catalogue's name or the id's last part. Remembered per id (titles and search ask often).
enum AppDisplayNames {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: String] = [:]

    static func name(_ id: String, running: NSRunningApplication? = nil) -> String {
        if let name = running?.localizedName, !name.isEmpty, name != id { return name }
        if let name = lock.withLock({ known[id] }) { return name }
        var name = BuiltinCatalog.appName(id)
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), let bundle = Bundle(url: url),
           let display = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") ?? bundle.object(forInfoDictionaryKey: "CFBundleName")) as? String,
           !display.isEmpty {
            name = display
        }
        lock.withLock { known[id] = name }
        return name
    }
}
