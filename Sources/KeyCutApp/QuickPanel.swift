import AppKit
import KeyCutCore
import SwiftUI

/// The quick list: a non-activating panel under the status item. It takes the keyboard (search field) but never
/// activates KeyCut, so the app Roy was in stays frontmost. Escape or a click elsewhere closes it.
final class QuickPanel: NSPanel {
    var onClose: (() -> Void)?
    let state = PanelState()
    private let controller: AppController

    init(controller: AppController, moreMenu: @escaping () -> NSMenu = NSMenu.init) {
        self.controller = controller
        super.init(contentRect: NSRect(x: 0, y: 0, width: PanelLayout.width, height: PanelLayout.minHeight),
                   styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],  // here, never later
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        contentView = NSHostingView(rootView: PanelView(controller: controller, state: state, moreMenu: moreMenu,
                                                        close: { [weak self] in self?.close() }))
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc: cancel the inline editor, else clear the search, else close.
    override func cancelOperation(_ sender: Any?) {
        if state.cancel() { close() }
    }

    /// ⌘N / ⌘O / ⌘, while the panel is key (KeyCut itself may be inactive, so the menu bar isn't KeyCut's). Never ⌫ or ⌘Z.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard mods == .command else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers {
        case "n": close(); ShortcutsWindow.shared.present(EditorRequest()); return true
        case "o": close(); ShortcutsWindow.shared.show(); return true
        case ",": close(); SettingsWindow.shared.show(); return true
        default: return super.performKeyEquivalent(with: event)
        }
    }

    override func resignKey() {
        super.resignKey()
        close()
    }

    override func close() {
        let wasVisible = isVisible
        super.close()
        if wasVisible { onClose?() }
    }

    /// Resets the transient state for a new opening and sizes the panel once from the list (fixed while typing).
    /// `currentApp` = the app that was frontmost: its shortcuts come first.
    func prepare(currentApp: String?) {
        state.reopen(currentApp: currentApp)
        let r = controller.registry
        // A filter left on from the last opening stays on: size from what it shows (no "1 row + void").
        let groups = KeptGroups.make(kept: r.kept, filter: state.filter, currentApp: currentApp,
                                     builtin: controller.builtinRows, preset: controller.activePreset)
        let flat = controller.preferences.quickListSort != .manualByApp  // one list, no headers, no caps
        let h = PanelLayout.height(
            review: !r.pending.isEmpty,
            groups: flat ? 0 : groups.count,
            rows: groups.reduce(0) { $0 + $1.items.count + (flat ? $1.builtin.count : min($1.builtin.count, PanelLayout.builtinCap + 1)) },
            banner: !controller.preferences.watching || !controller.inputMonitoringGranted,
            stale: controller.preferences.showStale && r.kept.count >= 8 && !controller.staleShortcuts.isEmpty)
        setContentSize(NSSize(width: PanelLayout.width, height: h))
    }

    /// Under the status item when it is on screen, else centred on the screen with the pointer.
    func present(below anchor: NSRect?) {
        let mouse = NSEvent.mouseLocation
        let screen = anchor.flatMap { a in NSScreen.screens.first { $0.frame.intersects(a) } }
            ?? NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        var origin: NSPoint
        if let anchor, visible.intersects(anchor.insetBy(dx: 0, dy: -30)) {
            origin = NSPoint(x: anchor.midX - frame.width / 2, y: anchor.minY - frame.height - 6)
        } else {
            origin = NSPoint(x: visible.midX - frame.width / 2, y: visible.maxY - frame.height - visible.height * 0.15)
        }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - frame.width - 8)
        origin.y = max(origin.y, visible.minY + 8)
        setFrameOrigin(origin)
        makeKeyAndOrderFront(nil)
        state.focusSearch()
    }
}

/// The panel's transient UI state, owned by the panel so AppKit (Esc, reopen) and SwiftUI share it.
@MainActor
final class PanelState: ObservableObject {
    @Published var search = ""
    @Published var keyFilter: KeyFilter?  // nil: the key filter bar is closed
    @Published var filter = AppFilter.all
    @Published var selection: RowID?
    @Published var editingID: String?  // the New row whose inline Remember editor is open
    @Published var draftNote = ""
    @Published var draftScope = Scope.global
    @Published var reviewExpanded = false  // Review opens collapsed every time
    @Published var expanded = Set<GroupID>()  // groups whose built-in rows show past the cap
    @Published var undoText: String?
    @Published var currentApp: String?
    weak var searchField: NSView?

    func reopen(currentApp: String?) {
        self.currentApp = currentApp
        search = ""
        keyFilter = nil
        selection = nil
        reviewExpanded = false
        expanded = []
        undoText = nil
        // A draft survives an accidental click-out (MOD-6 spirit); an empty one doesn't.
        if draftNote.trimmingCharacters(in: .whitespaces).isEmpty { editingID = nil }
    }

    /// Esc. Returns true when nothing was left to cancel and the panel should close.
    func cancel() -> Bool {
        if editingID != nil {
            editingID = nil
            focusSearch()
            return false
        }
        if !search.isEmpty { search = ""; return false }
        if let f = keyFilter { keyFilter = f.isActive ? KeyFilter() : nil; return false }  // clear the bar, then close it
        return true
    }

    /// Typed text or picked keys narrow the list (groups open, no caps).
    var isSearching: Bool { !search.isEmpty || keyFilter?.isActive == true }

    func focusSearch() {
        guard let field = searchField else { return }
        field.window?.makeFirstResponder(field)
    }
}

struct PanelView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var state: PanelState
    var moreMenu: () -> NSMenu = NSMenu.init
    var close: () -> Void = {}

    private var query: ShortcutQuery { ShortcutQuery(state.search, keys: state.keyFilter) }
    private var keptIsEmpty: Bool { controller.registry.kept.isEmpty }

    /// Review ignores the app filter: it is an inbox, and hiding an item behind a filter is how items get lost.
    private var pending: [PendingShortcut] {
        controller.registry.pending.sorted { $0.lastSeen > $1.lastSeen }.filter(query.matches)
    }

    private var visiblePending: [PendingShortcut] {
        Array(pending.prefix(PanelLayout.reviewRows(total: pending.count, expanded: state.reviewExpanded, searching: state.isSearching)))
    }

    private var groups: [KeptGroup] {
        KeptGroups.make(kept: controller.registry.kept, filter: state.filter, query: query, currentApp: state.currentApp,
                        builtin: controller.builtinRows, preset: controller.activePreset, search: state.search)
    }

    /// Search's Built-in section: hidden rows that match (≤ 5).
    private var hiddenHits: (rows: [BuiltinShortcut], more: Int) {
        KeptGroups.hiddenMatches(query, builtin: controller.builtinRows, found: controller.foundRows,
                                 kept: controller.registry.kept, preset: controller.activePreset, currentApp: state.currentApp)
    }

    private var sort: QuickListSort { controller.preferences.quickListSort }
    /// Settings › Show usage counts: each row's uses beside its keys.
    private var countsUses: Bool { controller.preferences.showUsageCounts }

    /// Most Used, Recently Used, Manual: one list, apps mixed.
    private var flatRows: [ListRow] {
        QuickListRows.flat(groups, sort, order: controller.quickListOrder, usage: controller.rowUsage)
    }

    /// Manual by App: the app sections in your order.
    private var appSections: [(group: KeptGroup, rows: [ListRow])] {
        QuickListRows.byApp(groups, order: controller.quickListOrder, usage: controller.rowUsage)
    }

    /// A section's rows now: built-in ones up to `builtinCap` until "Show N More" (the window has no cap).
    private func visibleRows(_ s: (group: KeptGroup, rows: [ListRow])) -> [ListRow] {
        QuickListRows.visible(s.rows, expanded: state.expanded.contains(s.group.id) || state.isSearching)
    }

    /// The manual sorts reorder by drag (and Move Up / Move Down), never while searching: a search hides the neighbours.
    private var reorders: Bool { sort.isManual && !state.isSearching }

    private var sections: [[RowID]] {
        [visiblePending.map { .pending($0.id) }]
            + (sort == .manualByApp ? appSections.map { visibleRows($0).map(\.rowID) } : [flatRows.map(\.rowID)])
            + [hiddenHits.rows.map { .builtin($0.id) }]
    }

    /// Every row the list holds for the current query (the key filter bar's count).
    private var resultCount: Int {
        let hits = hiddenHits
        return pending.count + groups.reduce(0) { $0 + $1.items.count + $1.builtin.count } + hits.rows.count + hits.more
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if state.keyFilter != nil {
                KeyFilterBar(filter: Binding(get: { state.keyFilter ?? KeyFilter() }, set: { state.keyFilter = $0 }), count: resultCount,
                             onClose: { state.keyFilter = nil; state.focusSearch() })
                Divider()
            }
            banner
            if let text = state.undoText { undoStrip(text) }
            content
            Divider()
            footer
        }
        .frame(width: PanelLayout.width)
        .frame(maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator))
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 8) {
            PanelSearchField(text: $state.search, state: state, onCommand: command)
                .help("Search by app, description or keys: hyper+c, ⌘⇧K, ctrl opt k (\"=\" first: exactly those keys)")
            KeyFilterButton(filter: $state.keyFilter) { state.selection = nil }
                .toggleStyle(ChipToggleStyle())
            filterButton
            PopUpMenuButton(chevron: false, menu: moreMenu) {
                Image(systemName: "ellipsis.circle").imageScale(.large)
            }
            .help("More: Settings, About, Quit")
            .accessibilityLabel("More")
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
    }

    /// The label is the indicator: "All Apps", "Global" or the app, each with its icon (PRN-2).
    private var filterButton: some View {
        PopUpMenuButton(menu: filterMenu) {
            HStack(spacing: 4) {
                switch state.filter {
                case .all: Image(systemName: "square.grid.2x2").accessibilityHidden(true); Text("All Apps")
                case .global: AppIconView(.global, size: 16); Text("Global")
                case let .app(id):
                    AppIconView(.app(id), size: 16)
                    Text(KeptGroups.apps(controller.registry.kept).first { $0.app.bundleID == id }?.app.name ?? "App").lineLimit(1)
                }
            }
        }
        .help("Show shortcuts for")
        .accessibilityLabel("Show shortcuts for")
    }

    private func filterMenu() -> NSMenu {
        let menu = NSMenu()
        let kept = controller.registry.kept
        func item(_ title: String, _ subject: IconSubject?, _ f: AppFilter, count: Int? = nil) -> NSMenuItem {
            let i = ClosureMenuItem(title, image: subject.flatMap { AppIcons.menuImage($0) }, checked: state.filter == f) {
                state.filter = f
                state.selection = nil
            }
            if let count { i.badge = NSMenuItemBadge(count: count) }
            return i
        }
        menu.addItem(item("All Apps", nil, .all))
        menu.items.first?.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
        menu.addItem(item("Global", .global, .global, count: kept.filter { $0.listScope == .global }.count))
        let apps = KeptGroups.apps(kept)
        if !apps.isEmpty { menu.addItem(.separator()) }
        for (app, count) in apps { menu.addItem(item(app.name, .app(app.bundleID), .app(app.bundleID), count: count)) }
        return menu
    }

    // MARK: banner (FLW-9)

    @ViewBuilder private var banner: some View {
        if !controller.preferences.watching || !controller.inputMonitoringGranted {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: controller.preferences.watching ? "exclamationmark.triangle.fill" : "pause.circle")
                    .foregroundStyle(controller.preferences.watching ? Theme.warn : .secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    if controller.preferences.watching {
                        Text("KeyCut can't see shortcuts yet").font(.headline)
                        Text("Allow KeyCut in Privacy & Security > Input Monitoring. It only looks at ⌘ and ⌃ combos.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button("Open System Settings…") { controller.openInputMonitoringSettings() }
                            .controlSize(.small)
                        .help("Open Input Monitoring in System Settings")
                    } else {
                        Text("Watching is paused").font(.headline)
                        Button("Resume Watching") { controller.preferences.watching = true }.controlSize(.small).help("Notice the shortcuts you press again")
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            Divider()
        }
    }

    // MARK: undo strip (UND-4: in place, never timed — FLW-18)

    private func undoStrip(_ text: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.uturn.backward").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(text).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Button("Undo") {
                    if controller.undoManager.canUndo { controller.undoManager.undo() }
                    state.undoText = nil
                    state.focusSearch()
                }
                .buttonStyle(.borderless)
                .help("Undo the last change")
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            Divider()
        }
    }

    /// Runs a row action and offers its Undo in place, announced to VoiceOver (A11Y-6).
    private func act(_ text: String, _ action: () -> Void) {
        action()
        state.undoText = text
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: "\(text). Undo available.", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    // MARK: list

    @ViewBuilder private var content: some View {
        let waiting = pending, pending = visiblePending, groups = groups
        if controller.registry.kept.isEmpty && controller.registry.pending.isEmpty {
            ContentUnavailableView {
                Label("No shortcuts yet", systemImage: "keyboard")
            } description: {
                Text("Use a ⌘ or ⌃ shortcut in any app. KeyCut offers to remember the ones you don't know by heart. New here? The KeyCut Guide (?) shows how it works.")
            } actions: {
                Button("New Shortcut…") { close(); ShortcutsWindow.shared.present(EditorRequest()) }.help("Add a shortcut by hand (⌘N)")
            }
            .frame(maxHeight: .infinity)
        } else if waiting.isEmpty && groups.isEmpty && hiddenHits.rows.isEmpty {
            noMatch.frame(maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        if !waiting.isEmpty { reviewSection(waiting: waiting, shown: pending) }
                        if keptIsEmpty {
                            emptyListBlock
                        } else if groups.isEmpty && (!query.isKeySearch || hiddenHits.rows.isEmpty) {  // a key search lists its built-in hits only
                            noMatch.padding(.vertical, 16)
                        }
                        if sort == .manualByApp {
                            let sectionIDs = reorders ? appSections.map(\.group.key) : nil
                            ForEach(appSections, id: \.group.id) { s in
                                Section {
                                    let shown = visibleRows(s)
                                    ForEach(shown) { row in listRow(row, among: reorders ? s.rows.map(\.id) : nil) }
                                    if s.rows.count > shown.count {
                                        Button("Show \(s.rows.count - shown.count) More") { state.expanded.insert(s.group.id) }
                                            .buttonStyle(.borderless)
                                            .padding(.leading, 40)
                                            .frame(height: 24)
                                        .help("Show the rest of this group")
                                    }
                                } header: {
                                    AppSectionHeader(scope: s.group.scope, caption: s.group.isCurrentApp ? "Current app" : nil,
                                                     count: s.group.count, category: s.group.category)
                                        .background(.regularMaterial)
                                        .modifier(Reorderable(id: s.group.key, ids: sectionIDs, move: controller.moveSection))
                                }
                            }
                        } else {
                            let rows = flatRows
                            ForEach(rows) { row in listRow(row, among: reorders ? rows.map(\.id) : nil, showsApp: true) }
                        }
                        if let k = staleRow {
                            Section {
                                // The same entry also lists in its app's group: its own identity here, or SwiftUI draws
                                // one of the two blank. Double-click edits; arrow keys skip it (it is a reminder).
                                ShortcutRow(kept: k, conflicts: controller.conflicts(for: k), indent: sort == .manualByApp ? 40 : 12,
                                            detail: ShortcutRow.lastUsedText(k), showsAppName: sort != .manualByApp)
                                    .onTapGesture(count: 2) { edit(k) }
                                    .rightClickMenu { keptMenu(k) }
                                    .accessibilityAction { edit(k) }
                                    .id("stale-row")
                                Button("Show All") { close(); ShortcutsWindow.shared.show(page: .stale) }
                                    .buttonStyle(.borderless)
                                    .help("Open the shortcuts you haven't used lately")
                                    .padding(.leading, 40)
                                    .frame(height: 24)
                            } header: {
                                HStack {
                                    Text("Not used lately").font(.headline)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .frame(height: 28)
                                .background(.regularMaterial)
                                .accessibilityAddTraits(.isHeader)
                            }
                        }
                        let hits = hiddenHits
                        if !hits.rows.isEmpty {
                            Section {
                                ForEach(hits.rows) { b in builtinRow(b, hidden: true) }
                                if hits.more > 0 {
                                    Button("Show All in Window") {
                                        close()
                                        ShortcutsWindow.shared.show(page: .hidden, search: state.search, keys: state.keyFilter)
                                    }
                                    .buttonStyle(.borderless)
                                    .padding(.leading, 40)
                                    .frame(height: 24)
                                    .help("Open every result in the Shortcuts window")
                                }
                            } header: {
                                HStack {
                                    Text("Built-in").font(.headline)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .frame(height: 28)
                                .background(.regularMaterial)
                                .accessibilityAddTraits(.isHeader)
                            }
                        }
                    }
                    .padding(.bottom, 6)
                }
                .onChange(of: state.selection) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
                .onChange(of: state.editingID) { _, id in
                    if let id { withAnimation(nil) { proxy.scrollTo(RowID.pending(id), anchor: .bottom) } }
                }
            }
        }
    }

    @ViewBuilder private var noMatch: some View {
        if !state.isSearching, state.filter != .all {
            ContentUnavailableView {
                Label(state.filter == .global ? "No Global shortcuts" : "No shortcuts for this app", systemImage: "line.3.horizontal.decrease.circle")
            } actions: {
                Button("Show All Apps") { state.filter = .all }.help("Show shortcuts for all apps")
            }
        } else {
            ContentUnavailableView {
                Label(state.search.isEmpty ? "No shortcuts on \(state.keyFilter?.display ?? "")"
                      : "No shortcuts match “\(state.search)”" + (state.keyFilter?.isActive == true ? " on \(state.keyFilter!.display)" : ""),
                      systemImage: "magnifyingglass")
            } description: {
                Text("Search by app, description or keys, like hyper+c.")
            } actions: {
                Button("Clear Search") {
                    state.search = ""
                    if state.keyFilter != nil { state.keyFilter = KeyFilter() }
                    state.filter = .all
                    state.focusSearch()
                }
                .help("Clear the search")
            }
        }
    }

    /// 0 kept + shortcuts waiting in Review: the first action under the inbox instead of a void (FLW-14).
    private var emptyListBlock: some View {
        VStack(spacing: 6) {
            Divider().padding(.bottom, 10)
            Image(systemName: "keyboard").font(.title2).foregroundStyle(.secondary).accessibilityHidden(true)
            Text("Your list is empty").font(.headline)
            Text("Remember one from Review above, or add one by hand.").font(.callout).foregroundStyle(.secondary)
            Button("New Shortcut…") { close(); ShortcutsWindow.shared.present(EditorRequest()) }.padding(.top, 4).help("Add a shortcut by hand (⌘N)")
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 12)
    }

    /// Review: one row while collapsed (how many wait, Open in Window); expanded, the 3 newest with their buttons and
    /// "+N more" into the window. While searching, every matching row shows.
    private func reviewSection(waiting: [PendingShortcut], shown items: [PendingShortcut]) -> some View {
        Section {
            ForEach(items) { p in
                VStack(spacing: 0) {
                    NewShortcutRow(pending: p, showsButtons: state.editingID != p.id,
                                   remember: { startRemember(p) }, ignore: { ignore(p, forever: $0) })
                        .background(highlight(.pending(p.id)))
                        .onTapGesture(count: 2) { startRemember(p) }
                        .onTapGesture { state.selection = .pending(p.id) }
                        .rightClickMenu { pendingMenu(p) }
                    if state.editingID == p.id { RememberInline(controller: controller, state: state, pending: p, close: close) }
                }
                .background(Self.inboxTint)
                .id(RowID.pending(p.id))
            }
            let more = waiting.count - items.count
            if !items.isEmpty, more > 0 {
                Button("+\(more) more — Open in Window") { openReview() }
                    .buttonStyle(.borderless)
                    .padding(.leading, 40)
                    .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                    .background(Self.inboxTint)
                    .help("See all \(waiting.count) waiting shortcuts in the Shortcuts window")
            }
        } header: {
            HStack(spacing: 8) {
                if state.isSearching {  // every match shows: nothing to fold
                    Image(systemName: "tray.and.arrow.down.fill").foregroundStyle(.tint).frame(width: 20).accessibilityHidden(true)
                } else {
                    Button { toggleReview() } label: {
                        Image(systemName: "chevron.right")
                            .rotationEffect(.degrees(state.reviewExpanded ? 90 : 0))
                            .frame(width: 20)
                    }
                    .buttonStyle(.borderless)
                    .help(state.reviewExpanded ? "Hide the waiting shortcuts" : "Show the \(PanelLayout.reviewCap) newest waiting shortcuts")
                    .accessibilityLabel(state.reviewExpanded ? "Collapse Review" : "Expand Review")
                }
                Text("Review").font(.headline).accessibilityAddTraits(.isHeader)
                Text("\(waiting.count) waiting").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button("Open in Window") { openReview() }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("Open Review in the Shortcuts window")
                    .accessibilityLabel("Open Review in the Shortcuts window")
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .contentShape(Rectangle())
            .onTapGesture { if !state.isSearching { toggleReview() } }  // the whole row folds and unfolds
            .background(.regularMaterial)
            .background(Self.inboxTint)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Review, \(waiting.count) waiting")
        }
    }

    private func toggleReview() {
        state.reviewExpanded.toggle()
        if !state.reviewExpanded { state.editingID = nil }
    }

    private func openReview() {
        close()
        ShortcutsWindow.shared.show(page: .new)
    }

    /// Review reads as its own block, apart from your list: a faint accent wash behind its header and rows.
    static let inboxTint = Color.accentColor.opacity(0.07)

    /// The day's "Not used lately" row: empty search, All Apps, at least 8 kept, no banner, the setting on; picked from
    /// the kept rows the preset lists, the app you were in first.
    private var staleRow: KeptShortcut? {
        guard !state.isSearching, state.filter == .all, controller.registry.kept.count >= 8,
              controller.preferences.showStale else { return nil }
        let listed = Set(groups.flatMap(\.items).map(\.id))
        return Stale.pick(controller.staleShortcuts.filter { listed.contains($0.id) }, day: Stale.dayNumber(Date()),
                          currentApp: state.currentApp)
    }

    /// A row of your list. `among`: the ids it reorders with (manual sorts), nil otherwise. `showsApp`: one list
    /// across apps, so each row names its app.
    private func listRow(_ row: ListRow, among ids: [String]?, showsApp: Bool = false) -> some View {
        Group {
            switch row {
            case let .kept(k): keptRow(k, showsApp: showsApp, among: ids)
            case let .builtin(b): builtinRow(b, showsApp: showsApp, among: ids)
            }
        }
        .modifier(Reorderable(id: row.id, ids: ids, move: controller.moveRow))
    }

    private func keptRow(_ k: KeptShortcut, detail: String? = nil, showsApp: Bool = false, among ids: [String]? = nil) -> some View {
        ShortcutRow(kept: k, conflicts: controller.conflicts(for: k), usage: countsUses ? .count : .none, indent: showsApp ? 12 : 40,
                    detail: detail, showsAppName: showsApp, hidesZero: true)
            .background(highlight(.kept(k.id)))
            .onTapGesture(count: 2) { edit(k) }
            .onTapGesture { state.selection = .kept(k.id) }
            .rightClickMenu { withMoves(keptMenu(k), k.id.uuidString, among: ids) }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { edit(k) }
            .accessibilityAction(named: "Edit") { edit(k) }
            .accessibilityAction(named: k.showsName ? "Stop Showing Name When Used" : "Show Name When Used") {
                controller.setShowName(k.id, !k.showsName)
            }
            .accessibilityAction(named: "Delete") { delete(k) }
            .id(RowID.kept(k.id))
    }

    /// Selection highlight: accent tint, visible in an inactive panel too (controls there may draw grey).
    private func highlight(_ id: RowID) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(state.selection == id ? Color.accentColor.opacity(0.22) : .clear)
            .padding(.horizontal, 6)
    }

    // MARK: actions

    private func startRemember(_ p: PendingShortcut) {
        if state.editingID != p.id {
            state.draftNote = p.ownerNote ?? ""  // the owner's or a found row's name
            state.draftScope = controller.defaultScope(for: p)
        }
        state.selection = .pending(p.id)
        state.editingID = p.id
    }

    private func ignore(_ p: PendingShortcut, forever: Bool) {
        act(forever ? "Ignored \(p.combo.display) for good" + (p.app.map { " in \($0.name)" } ?? "")
                    : "Dismissed \(p.combo.display) " + p.attribution.text) {
            forever ? controller.ignoreForever(p.id) : controller.ignoreOnce(p.id)
        }
        if state.editingID == p.id { state.editingID = nil }
    }

    private func edit(_ k: KeptShortcut) {
        close()
        ShortcutsWindow.shared.present(.edit(k))
    }

    private func delete(_ k: KeptShortcut) {
        act("Deleted “\(k.note.isEmpty ? k.combo.display : k.note)”") { controller.deleteKept(k.id) }
    }

    private func pendingMenu(_ p: PendingShortcut) -> NSMenu {
        let menu = NewShortcutRow.ignoreMenu(p) { ignore(p, forever: $0) }
        menu.insertItem(ClosureMenuItem("Remember…") { startRemember(p) }, at: 0)
        menu.insertItem(.separator(), at: 1)
        if case let .ownedBy(app, _) = p.attribution {
            menu.insertItem(ClosureMenuItem("Not \(app.name)") { act("Removed \(app.name)") { controller.disown(p.id) } }, at: 1)
        }
        return menu
    }

    /// A built-in row (shown, or a search hit): Return / double-click = Keep…; the eye shows or hides it.
    private func builtinRow(_ b: BuiltinShortcut, hidden: Bool = false, showsApp: Bool = false, among ids: [String]? = nil) -> some View {
        BuiltinRow(row: b, pcKeys: controller.activePreset.pcKeys, hidden: hidden,
                   offered: controller.knownState.offered.contains(b.combo), indent: showsApp ? 12 : 40, showsIcon: hidden || showsApp,
                   showsAppName: showsApp, uses: hidden ? nil : controller.uses(of: b), usage: countsUses ? .count : .none,
                   hidesZero: true, toggle: b.category == "found" ? nil : { controller.setShown(b, hidden) })
            .background(highlight(.builtin(b.id)))
            .onTapGesture(count: 2) { keep(b) }
            .onTapGesture { state.selection = .builtin(b.id) }
            .rightClickMenu { withMoves(builtinMenu(b, hidden: hidden), b.id, among: ids) }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { keep(b) }
            .accessibilityAction(named: "Keep") { keep(b) }
            .id(RowID.builtin(b.id))
    }

    /// Keep…: the editor prefilled (keys, the title as the description, where it works).
    private func keep(_ b: BuiltinShortcut) {
        close()
        ShortcutsWindow.shared.present(EditorRequest(combo: b.combo, scope: b.keepScope, note: b.title))
    }

    private func builtinMenu(_ b: BuiltinShortcut, hidden: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("Keep…") { keep(b) })
        guard b.category != "found" else {
            if let app = b.owner { menu.addItem(ClosureMenuItem("Not \(app.name)") { act("Removed \(app.name)") { controller.reject(found: b) } }) }
            return menu
        }
        menu.addItem(ClosureMenuItem(hidden ? "Show" : "Hide") { controller.setShown(b, hidden) })
        if !hidden, b.category != "found" {
            menu.addItem(ClosureMenuItem("Hide All of \(b.categoryName)") { controller.setShown(category: b.category, false) })
        }
        if b.combo.isShortcutCandidate {
            menu.addItem(.separator())
            let on = controller.knownState.offered.contains(b.combo)
            menu.addItem(ClosureMenuItem("Offer When Pressed", checked: on) { controller.setOffered(b.combo, !on) })
        }
        return menu
    }

    /// Manual sorts: Move Up / Move Down at the end of a row's menu (the keyboard and VoiceOver way to reorder).
    private func withMoves(_ menu: NSMenu, _ id: String, among ids: [String]?) -> NSMenu {
        guard let ids, let i = ids.firstIndex(of: id) else { return menu }
        menu.addItem(.separator())
        if i > 0 { menu.addItem(ClosureMenuItem("Move Up") { controller.moveRow(id, to: ids[i - 1], among: ids) }) }
        if i < ids.count - 1 { menu.addItem(ClosureMenuItem("Move Down") { controller.moveRow(id, to: ids[i + 1], among: ids) }) }
        return menu
    }

    private func keptMenu(_ k: KeptShortcut) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("Edit…") { edit(k) })
        menu.addItem(ClosureMenuItem("Show Name When Used", checked: k.showsName) { controller.setShowName(k.id, !k.showsName) })
        let fixes = controller.clashFixes(k), choices = controller.ownerChoices(k)
        for fix in fixes { menu.addItem(ClosureMenuItem(fix.title) { act(fix.title, fix.run) }) }
        if !choices.isEmpty {
            let sub = NSMenu()
            for c in choices { sub.addItem(ClosureMenuItem(c.title, checked: c.checked) { act("Changed app", c.run) }) }
            let item = NSMenuItem(title: "Belongs To", action: nil, keyEquivalent: "")
            item.submenu = sub
            menu.addItem(item)
        }
        menu.addItem(ClosureMenuItem("Delete") { delete(k) })
        return menu
    }

    /// Keys from the search field (it keeps focus): ↑/↓ move, ⌘↑/⌘↓ jump between sections, Return opens.
    private func command(_ c: PanelSearchField.Command) -> Bool {
        switch c {
        case .up: state.selection = PanelNav.move(state.selection, by: -1, in: sections)
        case .down: state.selection = PanelNav.move(state.selection, by: 1, in: sections)
        case .previousSection: state.selection = PanelNav.jump(state.selection, forward: false, in: sections)
        case .nextSection: state.selection = PanelNav.jump(state.selection, forward: true, in: sections)
        case .submit:
            switch state.selection {
            case let .pending(id)?:
                guard let p = controller.registry.pending.first(where: { $0.id == id }) else { return false }
                startRemember(p)
            case let .kept(id)?:
                guard let k = controller.registry.kept.first(where: { $0.id == id }) else { return false }
                edit(k)
            case let .builtin(id)?:
                guard let b = (controller.builtinRows + controller.foundRows).first(where: { $0.id == id }) else { return false }
                keep(b)
            case nil, .ignored?:  // the panel lists no ignored rows
                return false
            }
        }
        return true
    }

    // MARK: footer (MBX-12)

    private var footer: some View {
        HStack(spacing: 8) {
            if controller.activePreset.id != Preset.defaultID {  // under Default the footer is unchanged
                PopUpMenuButton(menu: { PresetMenu.menu(controller) }) { Text(controller.activePreset.name).lineLimit(1) }
                    .help("Preset: \(controller.activePreset.name)")
                    .accessibilityLabel("Preset, \(controller.activePreset.name)")
            }
            Button("New Shortcut…", systemImage: "plus") { close(); ShortcutsWindow.shared.present(EditorRequest()) }
                .help("New Shortcut (⌘N)")
            Button("Find a Free Shortcut…", systemImage: "keyboard") { close(); ToolWindows.showFinder(controller) }.help("Find keys nothing uses yet")
            Spacer()
            Button("KeyCut Guide", systemImage: "questionmark.circle") { close(); GuideWindow.showTour() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)  // no bezel: the footer's three titled buttons keep their full titles
                .help("KeyCut Guide")
            Button("Open Window", systemImage: "macwindow") { close(); ShortcutsWindow.shared.show() }
                .help("Open the Shortcuts window (⌘O)")
        }
        .labelStyle(.titleAndIcon)
        .controlSize(.regular)
        .padding(.horizontal, 12)
        .frame(height: 40)
    }
}

/// The inline Remember editor under its New row: describe → Return. Esc cancels the editor, not the panel.
private struct RememberInline: View {
    @ObservedObject var controller: AppController
    @ObservedObject var state: PanelState
    let pending: PendingShortcut
    let close: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("What it does").gridColumnAlignment(.trailing)
                    TextField("What it does", text: $state.draftNote, prompt: Text("Open the command palette"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .focused($focused)
                        .onSubmit(save)
                }
                GridRow {
                    Text("Works in")
                    PopUpMenuButton(menu: worksInMenu) {
                        HStack(spacing: 4) {
                            AppIconView(scope: state.draftScope, size: 16)
                            Text(state.draftScope == .global ? "Global — every app" : state.draftScope.title).lineLimit(1)
                        }
                    }
                    .accessibilityLabel("Works in, \(state.draftScope.title)")
                    .help("Choose where it works: Global or one app")
                }
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    ConflictStatusLine(conflicts: ConflictEngine.conflicts(
                        combo: pending.combo, scope: state.draftScope, kept: controller.registry.kept,
                        external: controller.external), scope: state.draftScope,
                        info: controller.builtinInfo(pending.combo, scope: state.draftScope))
                }
            }
            .font(.callout)
            HStack {
                Spacer()
                // Key equivalents reach the panel before the focused field: Esc cancels the editor, Return remembers.
                Button("Cancel") { _ = state.cancel() }.keyboardShortcut(.cancelAction).help("Close without saving (Esc)")
                Button("Remember", action: save).keyboardShortcut(.defaultAction).help("Keep it in your list (Return)")
            }
            .controlSize(.small)
        }
        .padding(.leading, 40)
        .padding(.trailing, 12)
        .padding(.bottom, 10)
        .onAppear { focused = true }
    }

    private func save() {
        controller.remember(pending.id, note: state.draftNote, scope: state.draftScope, asked: false)
        state.undoText = "Remembered \(pending.combo.display)"
        state.editingID = nil
        state.draftNote = ""
        state.focusSearch()
    }

    /// Global, the suggested app (pressed here / owner) first, known apps, then Other App… (N4).
    private func worksInMenu() -> NSMenu {
        let menu = NSMenu()
        let pick = { (s: Scope) in ClosureMenuItem(s == .global ? "Global — every app" : s.title,
                                                   image: AppIcons.menuImage(IconSubject(s)),
                                                   checked: state.draftScope == s) { state.draftScope = s } }
        menu.addItem(pick(.global))
        menu.addItem(.separator())
        if let app = pending.app {
            let first = pick(.app(app))
            first.title += pending.isOwned ? " — owner?" : " — pressed here"  // NSMenuItem.subtitle is 14.4+
            menu.addItem(first)
        }
        for app in controller.knownApps where app.bundleID != pending.app?.bundleID { menu.addItem(pick(.app(app))) }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Other App…") {
            close()  // the chooser needs a real window: the full editor, prefilled
            ShortcutsWindow.shared.present(.remember(pending, note: state.draftNote, scope: state.draftScope))
            state.editingID = nil
        })
        return menu
    }
}

/// The panel's search field: AppKit, so ↑/↓, ⌘↑/⌘↓, Return and Esc reach the list while typing stays in the field
/// (`control(_:textView:doCommandBy:)`, the standard pattern for a search-driven list; KBD-6: only keys a one-line
/// field doesn't need).
/// Manual sorts: drag a row (or an app's header) onto another in the same list to take its place; Move Up / Move Down
/// for VoiceOver. A drop of anything else (a row of another section, text from another app) is refused.
private struct Reorderable: ViewModifier {
    let id: String
    let ids: [String]?  // nil: not reordering now
    let move: @MainActor (_ id: String, _ target: String, _ among: [String]) -> Bool

    func body(content: Content) -> some View {
        if let ids, let i = ids.firstIndex(of: id) {
            content
                .draggable(id)
                .dropDestination(for: String.self) { items, _ in items.first.map { move($0, id, ids) } ?? false }
                .accessibilityAction(named: "Move Up") { if i > 0 { _ = move(id, ids[i - 1], ids) } }
                .accessibilityAction(named: "Move Down") { if i < ids.count - 1 { _ = move(id, ids[i + 1], ids) } }
        } else {
            content
        }
    }
}

struct PanelSearchField: NSViewRepresentable {
    enum Command { case up, down, previousSection, nextSection, submit }

    @Binding var text: String
    let state: PanelState
    let onCommand: (Command) -> Bool

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search shortcuts"
        field.delegate = context.coordinator
        field.sendsSearchStringImmediately = true
        field.focusRingType = .default
        field.setAccessibilityLabel("Search shortcuts")
        field.target = context.coordinator  // the ✕ button clears through the action, not a text change
        field.action = #selector(Coordinator.searchChanged(_:))
        state.searchField = field
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: PanelSearchField
        init(parent: PanelSearchField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            searchChanged(field)
        }

        @objc func searchChanged(_ field: NSTextField) {
            guard parent.text != field.stringValue else { return }
            parent.text = field.stringValue
            parent.state.selection = nil
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): return parent.onCommand(.up)
            case #selector(NSResponder.moveDown(_:)): return parent.onCommand(.down)
            case #selector(NSResponder.moveToBeginningOfDocument(_:)): return parent.onCommand(.previousSection)
            case #selector(NSResponder.moveToEndOfDocument(_:)): return parent.onCommand(.nextSection)
            case #selector(NSResponder.insertNewline(_:)): return parent.onCommand(.submit)
            case #selector(NSResponder.cancelOperation(_:)):
                // Esc: clear, then close (the panel decides); the field's own clear-on-Esc would skip the close.
                if parent.state.cancel() { control.window?.close() }
                return true
            default: return false
            }
        }
    }
}
