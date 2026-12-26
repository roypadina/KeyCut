import AppKit
import KeyCutCore
import PadinaDesignSystem
import SwiftUI

/// A page of the Shortcuts window's sidebar. Stored as a string (UI state only, WIN-8).
enum SidebarPage: Hashable {
    case all, new, global, ignored, found, stale, hidden
    case app(String)  // bundle id

    init(raw: String) {
        switch raw {
        case "new": self = .new
        case "global": self = .global
        case "ignored": self = .ignored
        case "found": self = .found
        case "stale": self = .stale
        case "hidden": self = .hidden
        case _ where raw.hasPrefix("app:"): self = .app(String(raw.dropFirst(4)))
        default: self = .all
        }
    }

    var raw: String {
        switch self {
        case .all: "all"
        case .new: "new"
        case .global: "global"
        case .ignored: "ignored"
        case .found: "found"
        case .stale: "stale"
        case .hidden: "hidden"
        case let .app(id): "app:\(id)"
        }
    }
}

/// A New / Edit / Remember form to present as a sheet.
struct EditorRequest: Identifiable {
    let id = UUID()
    var combo: KeyCombo?
    var scope: Scope = .global
    var note = ""
    var editing: UUID?
    var pendingID: String?
    var showName = false
    var owner: AppRef?

    static func edit(_ k: KeptShortcut) -> EditorRequest {
        EditorRequest(combo: k.combo, scope: k.scope, note: k.note, editing: k.id, showName: k.showsName, owner: k.owner)
    }

    static func remember(_ p: PendingShortcut, note: String, scope: Scope) -> EditorRequest {
        EditorRequest(combo: p.combo, scope: scope, note: note, pendingID: p.id)
    }
}

/// The window's shared state: the menus (Shortcut menu) and the view read the same selection.
@MainActor
final class ShortcutsModel: ObservableObject {
    @Published var page: SidebarPage {
        didSet {
            UserDefaults.standard.set(page.raw, forKey: Self.pageKey)
            selection = []
        }
    }
    @Published var selection = Set<RowID>()
    @Published var search = ""
    @Published var keyFilter: KeyFilter?  // nil: the key filter bar is closed
    @Published var sheet: EditorRequest?
    @Published var setupMode = false  // On This Mac opened from Welcome: the setup banner with Done
    @Published var foundFilter = FoundPage.Filter.all

    static let pageKey = "shortcutsPage"

    var query: ShortcutQuery { ShortcutQuery(search, keys: keyFilter) }
    /// Typed text or picked keys narrow the page (sections open).
    var isSearching: Bool { !search.isEmpty || keyFilter?.isActive == true }

    init(page: SidebarPage? = nil) {
        self.page = page ?? SidebarPage(raw: UserDefaults.standard.string(forKey: Self.pageKey) ?? "all")
    }
}

/// The Shortcuts window: browse by app and manage. AppKit-hosted like PullPing's main window, so it opens from the
/// status menu, the panel and a Finder/Raycast reopen without a SwiftUI scene. Closing keeps it, so it reopens as left.
@MainActor
final class ShortcutsWindow: NSObject, NSMenuItemValidation {
    static let shared = ShortcutsWindow()
    var controller: AppController?  // set once at launch
    let model = ShortcutsModel()
    private(set) var window: NSWindow?

    static let defaultSize = NSSize(width: 820, height: 560)
    static let minSize = NSSize(width: 640, height: 400)

    /// Builds the window without showing it (tests render it offscreen through this path).
    static func make(controller: AppController, model: ShortcutsModel) -> NSWindow {
        let host = NSHostingController(rootView: ShortcutsView(controller: controller, model: model)
            .frame(minWidth: minSize.width, minHeight: minSize.height))
        host.sceneBridgingOptions = [.toolbars, .title]  // SwiftUI .toolbar / .navigationTitle drive the NSWindow
        // The window's size is the user's; only its minimum comes from the view (IMP-8). A plain contentMinSize was
        // reset to zero by the hosting controller (WindowSizingTests).
        host.sizingOptions = [.minSize]
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        w.toolbarStyle = .unified
        w.isReleasedWhenClosed = false  // the title comes from .navigationTitle
        w.setContentSize(defaultSize)
        w.identifier = AccessoryWindows.sharedUndo  // Edit > Undo undoes deletes and ignores here
        w.center()
        return w
    }

    /// `focusSearch`: the Shortcuts-window hotkey — open or bring it front, ready to type a search.
    func show(page: SidebarPage? = nil, search: String? = nil, keys: KeyFilter? = nil, focusSearch: Bool = false) {
        guard let controller else { return }
        if let page { model.page = page }
        if let search { model.search = search }
        if let keys { model.keyFilter = keys }
        if window == nil {
            let w = Self.make(controller: controller, model: model)
            w.setFrameAutosaveName("ShortcutsWindow")
            window = w
        }
        if let window { AccessoryWindows.shared.show(window) }
        if focusSearch {  // after the window is key (the toolbar's search item exists then)
            DispatchQueue.main.async { [weak self] in self?.find(nil) }
        }
    }

    /// Scan This Mac…: On This Mac with a fresh scan; `setup` adds the Set Up Your List banner (Welcome).
    func scan(setup: Bool = false) {
        show(page: .found)
        model.setupMode = setup
        controller?.scanThisMac()
    }

    /// New / Edit / Remember from anywhere: the form is a sheet on this window (MOD-3).
    func present(_ request: EditorRequest) {
        show()
        model.sheet = request
    }

    // MARK: menu commands (Shortcut menu; dimmed when they don't apply, MNU-8)

    private var isFront: Bool { window?.isKeyWindow == true && window?.attachedSheet == nil }
    private var keptSelection: [KeptShortcut] {
        controller?.registry.kept.filter { model.selection.contains(.kept($0.id)) } ?? []
    }
    private var pendingSelection: [PendingShortcut] {
        controller?.registry.pending.filter { model.selection.contains(.pending($0.id)) } ?? []
    }

    @objc func editSelected(_ sender: Any?) {
        if let k = keptSelection.first { present(.edit(k)) }
    }

    @objc func deleteSelected(_ sender: Any?) {
        guard let controller else { return }
        Self.delete(keptSelection, controller)
        model.selection = []
    }

    @objc func toggleShowName(_ sender: Any?) {
        guard let k = keptSelection.first else { return }
        controller?.setShowName(k.id, !k.showsName)
    }

    @objc func rememberSelected(_ sender: Any?) {
        guard let p = pendingSelection.first, let controller else { return }
        present(.remember(p, note: p.ownerNote ?? "", scope: controller.defaultScope(for: p)))
    }

    @objc func stopIgnoringSelected(_ sender: Any?) {
        guard let controller else { return }
        Self.stopIgnoring(controller.registry.ignored.filter { model.selection.contains(.ignored($0.id)) }, controller)
        model.selection = []
    }

    static func stopIgnoring(_ items: [IgnoredCombo], _ controller: AppController) {
        controller.undoGroup(items.count == 1 ? "Remove from Ignored" : "Remove \(items.count) from Ignored", count: items.count) {
            items.forEach(controller.removeIgnored)
        }
    }

    @objc func ignoreSelectedOnce(_ sender: Any?) { ignoreSelected(forever: false) }
    @objc func ignoreSelectedForever(_ sender: Any?) { ignoreSelected(forever: true) }

    func ignoreSelected(forever: Bool) {
        guard let controller else { return }
        Self.ignore(pendingSelection, forever: forever, controller)
        model.selection = []
    }

    static func delete(_ items: [KeptShortcut], _ controller: AppController) {
        controller.undoGroup(items.count == 1 ? "Delete Shortcut" : "Delete Shortcuts", count: items.count) { items.map(\.id).forEach(controller.deleteKept) }
    }

    static func ignore(_ items: [PendingShortcut], forever: Bool, _ controller: AppController) {
        controller.undoGroup(items.count == 1 ? "Ignore Shortcut" : "Ignore Shortcuts", count: items.count) {
            items.map(\.id).forEach(forever ? controller.ignoreForever : controller.ignoreOnce)
        }
    }

    /// Find… ⌘F: the toolbar search field (bridged from `.searchable`).
    @objc func find(_ sender: Any?) {
        (window?.toolbar?.items.first { $0 is NSSearchToolbarItem } as? NSSearchToolbarItem)?.beginSearchInteraction()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleShowName(_:)) {
            item.state = keptSelection.count == 1 && keptSelection[0].showsName ? .on : .off
        }
        return switch item.action {
        case #selector(editSelected(_:)): isFront && keptSelection.count == 1
        case #selector(deleteSelected(_:)): isFront && !keptSelection.isEmpty
        case #selector(toggleShowName(_:)): isFront && keptSelection.count == 1
        case #selector(rememberSelected(_:)): isFront && pendingSelection.count == 1
        case #selector(ignoreSelectedOnce(_:)), #selector(ignoreSelectedForever(_:)): isFront && !pendingSelection.isEmpty
        case #selector(stopIgnoringSelected(_:)): isFront && model.selection.contains { if case .ignored = $0 { true } else { false } }
        case #selector(find(_:)): isFront
        default: true
        }
    }
}

// MARK: - View

struct ShortcutsView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var model: ShortcutsModel

    private var kept: [KeptShortcut] { controller.registry.kept }
    private var apps: [(app: AppRef, count: Int)] { KeptGroups.apps(kept) }
    private var query: ShortcutQuery { model.query }
    @State private var listWidth: CGFloat = 600
    @AppStorage("shortcutsSort") private var sort = Sort.name.rawValue  // UI state only (WIN-8)
    @AppStorage("shortcutsSortReversed") private var reversed = false  // a second click on the sorted header (LST-2)

    enum Sort: String, CaseIterable {
        case name = "Name", added = "Recently Added", used = "Most Used", recent = "Recently Used"

        /// Name runs A–Z; the others start with the most (newest, most used, latest).
        var ascendsFirst: Bool { self == .name }
    }

    /// The sort reversed: groups and rows in the other order (sorted by name), or the flat list upside down.
    private func ordered(_ groups: [KeptGroup]) -> [KeptGroup] { Self.ordered(groups, sort: sort, reversed: reversed) }

    static func ordered(_ groups: [KeptGroup], sort: String, reversed: Bool) -> [KeptGroup] {
        guard reversed, sort == Sort.name.rawValue else { return groups }
        return groups.reversed().map { g in
            KeptGroup(scope: g.scope, category: g.category, isCurrentApp: g.isCurrentApp, items: g.items.reversed(), builtin: g.builtin.reversed())
        }
    }

    private var isKeptPage: Bool {
        switch model.page {
        case .all, .global, .app: true
        default: false
        }
    }

    /// A narrow window keeps the descriptions readable: last use goes first, then the count.
    private var usage: ShortcutRow.Usage { listWidth >= 560 ? .full : listWidth >= 470 ? .count : .none }

    var body: some View {
        NavigationSplitView {
            ShortcutsSidebar(controller: controller, model: model)
                .listStyle(.sidebar)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
        } detail: {
            content.frame(minWidth: 420)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .pageBackground()
                .foregroundStyle(Theme.look.ink)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if model.keyFilter != nil {
                        VStack(spacing: 0) {
                            KeyFilterBar(filter: Binding(get: { model.keyFilter ?? KeyFilter() }, set: { model.keyFilter = $0 }),
                                         count: keyFilterCount, onClose: { model.keyFilter = nil })
                            Divider()
                        }
                        .background(.bar)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
                .navigationSubtitle(subtitle)
                .background(WindowTitle(title: title))
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("New Shortcut", systemImage: "plus") { model.sheet = EditorRequest() }
                    .help("New Shortcut (⌘N)")
                Button("Find a Free Shortcut", systemImage: "keyboard") { ToolWindows.showFinder(controller) }
                    .help("Find a Free Shortcut")
                KeyFilterButton(filter: $model.keyFilter) { model.page = .all }  // All Shortcuts lists every row on those keys
                    .toggleStyle(.button)
                if model.page == .hidden {
                    let anyHidden = controller.builtinRows.contains { !controller.activePreset.isShown($0) }
                    Button(anyHidden ? "Show All Built-in" : "Hide All Built-in", systemImage: anyHidden ? "eye" : "eye.slash") {
                        controller.setAllShown(anyHidden)
                    }
                    .help(anyHidden ? "Show every built-in shortcut in your list" : "Hide every built-in shortcut")
                }
                Button("KeyCut Guide", systemImage: "questionmark.circle") { GuideWindow.showTour() }
                    .help("KeyCut Guide")
                if isKeptPage {
                    Menu("Sort By", systemImage: "chevron.up.chevron.down") {
                        Picker("Sort By", selection: Binding(get: { sort }, set: { sort = $0; reversed = false })) {
                            ForEach(Sort.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    .menuIndicator(.hidden)
                    .help("Sort by name (grouped by app), recently added or most used")
                }
            }
        }
        .searchable(text: $model.search, placement: .toolbar, prompt: "Search")
        .keycutLook()
        .sheet(item: $model.sheet) { r in
            ShortcutEditorView(controller: controller, combo: r.combo, scope: r.scope, editing: r.editing, note: r.note,
                               pendingID: r.pendingID, showName: r.showName, owner: r.owner, onDone: { model.sheet = nil })
        }
        .onChange(of: apps.map(\.app.bundleID)) { _, ids in
            // An app's last shortcut deleted: its page is gone, so is the selection.
            if case let .app(id) = model.page, !ids.contains(id) { model.page = .all }
        }
        .onAppear { controller.reloadSources() }
        .onChange(of: controller.restored) { _, row in  // after Undo, select what came back (UND-3)
            if let row { model.selection = [row] }
        }
    }

    /// The row that takes the place of `removed` in `order` once they are gone (LST-1: the next row stays selected).
    static func next(after removed: Set<RowID>, in order: [RowID]) -> Set<RowID> {
        guard let first = order.firstIndex(where: removed.contains) else { return [] }
        let rest = order.filter { !removed.contains($0) }
        return rest.isEmpty ? [] : [rest[min(first, rest.count - 1)]]
    }

    private var title: String {
        switch model.page {
        case .all: "All Shortcuts"
        case .new: "Review"
        case .global: "Global"
        case .ignored: "Ignored"
        case .found: "On This Mac"
        case .stale: "Not Used Lately"
        case .hidden: "Library"
        case let .app(id): apps.first { $0.app.bundleID == id }?.app.name ?? AppDisplayNames.name(id)
        }
    }

    /// On every page (WIN-5): "12 shortcuts", "4 waiting".
    private var subtitle: String {
        if model.page == .new {
            let n = controller.registry.pending.count
            return n == 0 ? "Nothing waiting" : "\(n) waiting"
        }
        if model.page == .ignored {
            let n = IgnoredPage.mine(controller.registry.ignored).count
            return n == 0 ? "Nothing ignored" : "\(n) ignored by you"
        }
        if model.page == .found { return "\(controller.foundRows.count + controller.menuRows.count) found" }
        if model.page == .stale { return "\(controller.staleShortcuts.count) not used lately" }
        if model.page == .hidden {
            let rows = controller.builtinRows, n = rows.filter(controller.activePreset.isShown).count
            return "\(n) of \(rows.count) in your list"  // the preset shows in Settings and the presets menu
        }
        let n = pageGroups(query: .all).reduce(0) { $0 + $1.count }
        return "\(n) shortcut\(n == 1 ? "" : "s")"
    }

    // MARK: content

    private var pageFilter: AppFilter {
        switch model.page {
        case .global: .global
        case let .app(id): .app(id)
        default: .all
        }
    }

    private var pageKept: [KeptShortcut] { kept.filter { pageFilter.includes($0) } }

    /// The page's groups: the user's rows and the shown built-in ones, one builder for panel and window.
    /// The key filter bar's count: the rows a kept page lists (other pages show the keys only).
    private var keyFilterCount: Int? {
        guard isKeptPage else { return nil }
        let keys = byKeys
        return pageGroups(query: query).reduce(0) { $0 + $1.items.count + $1.builtin.count }
            + (keys.map { $0.builtin.count + $0.pending.count } ?? 0)
    }

    private func pageGroups(query: ShortcutQuery) -> [KeptGroup] {
        KeptGroups.make(kept: kept, filter: pageFilter, query: query, builtin: controller.builtinRows,
                        preset: controller.activePreset, search: model.search)
    }

    private var allBuiltin: [BuiltinShortcut] { controller.builtinRows + controller.foundRows }

    @ViewBuilder private var content: some View {
        if model.page == .new {
            newPage
        } else if model.page == .ignored {
            IgnoredPage(controller: controller, model: model)
        } else if model.page == .hidden {
            HiddenPage(controller: controller, model: model)
        } else if model.page == .found {
            FoundPage(controller: controller, model: model)
        } else if model.page == .stale {
            StalePage(controller: controller, model: model, usage: usage)
        } else if pageGroups(query: .all).isEmpty && !model.isSearching {
            PDEmpty("No shortcuts yet", text: "Remember one from Review, or add one by hand. New here? The KeyCut Guide (?) shows how it works.",
                    icon: "keyboard", role: .news) {
                Button("New Shortcut…") { model.sheet = EditorRequest() }.pdButton(.filled, tip: "Add a shortcut by hand (⌘N)")
            }
        } else {
            keptPage
        }
    }

    /// A key search ("=⇧⌘K" or the key filter bar): besides your shortcuts, every built-in (hidden ones labelled), found and waiting row on those keys.
    private var byKeys: (builtin: [BuiltinShortcut], pending: [PendingShortcut])? {
        guard query.isKeySearch else { return nil }
        let hits = KeptGroups.hiddenMatches(query, builtin: controller.builtinRows, found: controller.foundRows,
                                            kept: kept, preset: controller.activePreset, currentApp: nil)
        return (hits.rows, controller.registry.pending.filter(query.matches))
    }

    @ViewBuilder private var keptPage: some View {
        let groups = ordered(pageGroups(query: query)), keys = byKeys
        if groups.isEmpty && (keys.map { $0.builtin.isEmpty && $0.pending.isEmpty } ?? true) {
            PDEmpty(model.search.isEmpty ? "No Results on \(model.keyFilter?.display ?? "")"
                    : "No Results for “\(model.search)”" + (model.keyFilter?.isActive == true ? " on \(model.keyFilter!.display)" : ""),
                    text: "Search by description or keys, like hyper+c.", icon: "magnifyingglass", role: .quiet) {
                HStack(spacing: PDSpace.gap) {
                    if model.page != .all { Button("Search All Shortcuts") { model.page = .all }.pdButton(tip: "Search every page") }
                    Button("Search Library") { model.page = .hidden }.pdButton(tip: "Search every built-in shortcut in the Library")
                }
            }
        } else {
            List(selection: $model.selection) {
                if sort == Sort.used.rawValue || sort == Sort.recent.rawValue {  // yours and built-in rows by use, mixed
                    let sorted = QuickListSorting.sorted(groups.flatMap(\.rows), sort == Sort.used.rawValue ? .mostUsed : .recentlyUsed) {
                        $0.key(controller.rowUsage)
                    }
                    let rows = reversed ? Array(sorted.reversed()) : sorted
                    ForEach(rows) { r in
                        switch r {
                        case let .kept(k):
                            ShortcutRow(kept: k, conflicts: controller.conflicts(for: k), usage: usage, indent: 0, showsApp: true)
                                .listRow(selected: model.selection.contains(.kept(k.id)))
                                .tag(RowID.kept(k.id))
                        case let .builtin(b): builtinRow(b, indent: 0, showsIcon: true)
                        }
                    }
                } else if sort != Sort.name.rawValue {  // flat, with the app on each row
                    let items = groups.flatMap(\.items).sorted { reversed ? $0.created < $1.created : $0.created > $1.created }
                    ForEach(items) { k in
                        ShortcutRow(kept: k, conflicts: controller.conflicts(for: k), usage: usage, indent: 0, showsApp: true)
                            .listRow(selected: model.selection.contains(.kept(k.id)))
                            .tag(RowID.kept(k.id))
                    }
                    ForEach(groups.flatMap(\.builtin)) { builtinRow($0, indent: 0, showsIcon: true) }
                } else if model.page == .all || model.page == .global && groups.count > 1 {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.items) { row($0) }
                            ForEach(group.builtin) { builtinRow($0, indent: 28) }
                        } header: {
                            AppSectionHeader(scope: group.scope, count: group.count, category: group.category)
                                .padding(.horizontal, -20)
                        }
                    }
                } else {
                    ForEach(groups.flatMap(\.items)) { row($0) }
                    ForEach(groups.flatMap(\.builtin)) { builtinRow($0, indent: 0) }
                }
                if let keys {
                    if !keys.pending.isEmpty {
                        Section {
                            ForEach(keys.pending) { p in
                                NewShortcutRow(pending: p, wide: true, remember: {
                                    model.sheet = .remember(p, note: p.ownerNote ?? "", scope: controller.defaultScope(for: p))
                                }, ignore: { ShortcutsWindow.ignore([p], forever: $0, controller) })
                                .listRow(selected: model.selection.contains(.pending(p.id)))
                                .tag(RowID.pending(p.id))
                            }
                        } header: { PDHeading("Review") }
                    }
                    if !keys.builtin.isEmpty {
                        Section {
                            ForEach(keys.builtin) { b in
                                BuiltinRow(row: b, pcKeys: controller.activePreset.pcKeys, hidden: true,
                                           offered: controller.knownState.offered.contains(b.combo), indent: 0, showsIcon: true,
                                           toggle: b.category == "found" ? nil : { controller.setShown(b, true) })
                                    .listRow(selected: model.selection.contains(.builtin(b.id)))
                                    .tag(RowID.builtin(b.id))
                            }
                        } header: { PDHeading("Built-in and On This Mac") }
                    }
                }
                if model.page == .all, let limit = controller.activePreset.apps {
                    let outside = kept.filter { k in k.scope.bundleID.map { !limit.contains($0) } ?? false }
                    if !outside.isEmpty {
                        let apps = Set(outside.compactMap(\.scope.bundleID)).count
                        HStack {
                            Text("\(outside.count) shortcut\(outside.count == 1 ? "" : "s") in \(apps) other app\(apps == 1 ? "" : "s") \(outside.count == 1 ? "is" : "are") not in this preset.")
                                .foregroundStyle(Theme.look.secondaryInk)
                            Button("Edit Preset…") { SettingsWindow.shared.show(tab: "Presets") }.pdButton(small: true, tip: "Open Settings › Presets")
                        }
                        .selectionDisabled()
                    }
                }
            }
            .contextMenu(forSelectionType: RowID.self) { ids in
                let k = kept.filter { ids.contains(.kept($0.id)) }
                let b = allBuiltin.filter { ids.contains(.builtin($0.id)) }
                if k.count == 1 {
                    Button("Edit…") { model.sheet = .edit(k[0]) }
                    Toggle("Show Name When Used", isOn: Binding(get: { k[0].showsName },
                                                                 set: { controller.setShowName(k[0].id, $0) }))
                    OwnerMenuItems(controller: controller, kept: k[0])
                }
                if !k.isEmpty { Button(k.count == 1 ? "Delete" : "Delete \(k.count) Shortcuts") { delete(k) } }
                if b.count == 1 { BuiltinMenuItems(controller: controller, row: b[0], shown: true, keep: { keep(b[0]) }) }
                if b.count > 1 { Button("Hide \(b.count)") { b.forEach { controller.setShown($0, false) } } }
            } primaryAction: { ids in
                if let k = kept.first(where: { ids.contains(.kept($0.id)) }) { model.sheet = .edit(k) }
                else if let b = allBuiltin.first(where: { ids.contains(.builtin($0.id)) }) { keep(b) }
            }
            .onDeleteCommand {
                let selection = model.selection  // delete(_:) moves the selection on
                controller.builtinRows.filter { selection.contains(.builtin($0.id)) }.forEach { controller.setShown($0, false) }
                delete(kept.filter { selection.contains(.kept($0.id)) })
            }
            .safeAreaInset(edge: .top, spacing: 0) {  // sticky: outside the scrolling rows
                let grouped = sort == Sort.name.rawValue && (model.page == .all || model.page == .global && groups.count > 1)
                KeptListHeader(usage: usage, indent: grouped ? 28 : 0, sort: $sort, reversed: $reversed)
            }
        }
    }

    /// `showsIcon`: a flat list, where your rows carry their app's icon too.
    private func builtinRow(_ b: BuiltinShortcut, indent: CGFloat, showsIcon: Bool = false) -> some View {
        BuiltinRow(row: b, pcKeys: controller.activePreset.pcKeys, offered: controller.knownState.offered.contains(b.combo),
                   indent: indent, showsIcon: showsIcon, uses: controller.uses(of: b), usage: usage,
                   toggle: { controller.setShown(b, false) })
            .listRow(selected: model.selection.contains(.builtin(b.id)))
            .tag(RowID.builtin(b.id))
    }

    private func keep(_ b: BuiltinShortcut) {
        model.sheet = EditorRequest(combo: b.combo, scope: b.keepScope, note: b.title)
    }

    private func row(_ k: KeptShortcut) -> some View {
        ShortcutRow(kept: k, conflicts: controller.conflicts(for: k), usage: usage, indent: model.page == .all ? 28 : 0)
            .listRow(selected: model.selection.contains(.kept(k.id)))
            .tag(RowID.kept(k.id))
    }

    private func delete(_ items: [KeptShortcut]) {
        guard !items.isEmpty else { return }
        let order = pageGroups(query: query).flatMap(\.items).map { RowID.kept($0.id) }
        ShortcutsWindow.delete(items, controller)
        model.selection = Self.next(after: Set(items.map { .kept($0.id) }), in: order)
    }

    // MARK: New page (bulk triage: select many + ⌫)

    @ViewBuilder private var newPage: some View {
        let items = controller.registry.pending.sorted { $0.lastSeen > $1.lastSeen }.filter(query.matches)
        if controller.registry.pending.isEmpty {
            PDEmpty("Nothing to Review", text: "When you press a shortcut KeyCut doesn't know, it waits here.", icon: "tray", role: .ready)
        } else if items.isEmpty {
            PDEmpty("No Results for “\(model.search)”", text: "Check the spelling or try a new search.", icon: "magnifyingglass", role: .quiet)
        } else {
            List(selection: $model.selection) {
                ForEach(items) { p in
                    NewShortcutRow(pending: p, wide: true, remember: { remember(p) }, ignore: { ignore([p], forever: $0) })
                        .listRow(selected: model.selection.contains(.pending(p.id)))
                        .tag(RowID.pending(p.id))
                }
            }
            .contextMenu(forSelectionType: RowID.self) { ids in
                let p = items.filter { ids.contains(.pending($0.id)) }
                if p.count == 1 {
                    Button("Remember…") { remember(p[0]) }
                    if case let .ownedBy(app, _) = p[0].attribution { Button("Not \(app.name)") { controller.disown(p[0].id) } }
                }
                if !p.isEmpty {
                    Button("Dismiss") { ignore(p, forever: false) }
                    Button("Ignore Forever") { ignore(p, forever: true) }
                }
            } primaryAction: { ids in
                if let p = items.first(where: { ids.contains(.pending($0.id)) }) { remember(p) }
            }
            .onDeleteCommand { ignore(items.filter { model.selection.contains(.pending($0.id)) }, forever: false) }
        }
    }

    private func remember(_ p: PendingShortcut) {
        model.sheet = .remember(p, note: p.ownerNote ?? "", scope: controller.defaultScope(for: p))
    }

    private func ignore(_ items: [PendingShortcut], forever: Bool) {
        let order = controller.registry.pending.sorted { $0.lastSeen > $1.lastSeen }.filter(query.matches).map { RowID.pending($0.id) }
        ShortcutsWindow.ignore(items, forever: forever, controller)
        model.selection = Self.next(after: Set(items.map { .pending($0.id) }), in: order)
    }
}

/// The sidebar: All Shortcuts, New, Global, then every app with its icon and count (SBR-1: two levels, no action rows).
struct ShortcutsSidebar: View {
    @ObservedObject var controller: AppController
    @ObservedObject var model: ShortcutsModel
    private var kept: [KeptShortcut] { controller.registry.kept }
    @Environment(\.sidebarRowSize) private var rowSize

    /// Every app with kept rows or shown built-in rows, within the preset's app limit.
    private var apps: [(app: AppRef, count: Int)] {
        KeptGroups.make(kept: kept, builtin: controller.builtinRows, preset: controller.activePreset)
            .filter { $0.category == nil && $0.scope != .global }
            .compactMap { g in if case let .app(a) = g.scope { (a, g.count) } else { nil } }
            .sorted { $0.app.name.localizedStandardCompare($1.app.name) == .orderedAscending }
    }

    /// App icons follow System Settings › Sidebar icon size (SBR-3).
    private var iconSize: CGFloat {
        switch rowSize {
        case .small: 16
        case .large: 24
        default: 20
        }
    }

    var body: some View {
        List(selection: Binding(get: { Optional(model.page) }, set: { if let p = $0 { model.page = p } })) {
            Section {
                Label("All Shortcuts", systemImage: "keyboard").badge(kept.count).tag(SidebarPage.all)
                Label("Review", systemImage: "tray.and.arrow.down")
                    .badge(controller.registry.pending.count)  // a zero badge isn't drawn
                    .tag(SidebarPage.new)
                Label("Global", systemImage: "globe").badge(kept.filter { $0.listScope == .global }.count).tag(SidebarPage.global)
                // always there: before a first scan it offers Scan This Mac; the badge counts new finds
                Label("On This Mac", systemImage: "desktopcomputer").badge(controller.unseenFound).tag(SidebarPage.found)
                if !StalePage.rows(controller).isEmpty {
                    Label("Not Used Lately", systemImage: "clock.arrow.circlepath")
                        .badge(StalePage.rows(controller).count).tag(SidebarPage.stale)
                }
            }
            if !apps.isEmpty {
                Section("Apps") {
                    ForEach(apps, id: \.app.bundleID) { app, count in
                        SidebarAppRow(app: app, iconSize: iconSize, selected: model.page == .app(app.bundleID),
                                      canHide: !controller.shownRows(of: app.bundleID).isEmpty, hide: { hide(app) })
                            .badge(count)
                            .tag(SidebarPage.app(app.bundleID))
                    }
                }
            }
            Section {  // last, on their own: built-in rows the preset hides, and the combos you never want offered
                Label("Library", systemImage: "books.vertical")
                    .badge(controller.builtinRows.count)
                    .tag(SidebarPage.hidden)
                Label("Ignored", systemImage: "nosign")
                    .badge(IgnoredPage.mine(controller.registry.ignored).count)
                    .tag(SidebarPage.ignored)
            }
        }
    }

    /// Hide <App>: its built-in and menu rows go (one undo step); when nothing of it is left, so is its page.
    private func hide(_ app: AppRef) {
        controller.hideApp(app)
        if model.page == .app(app.bundleID), !apps.contains(where: { $0.app.bundleID == app.bundleID }) { model.page = .all }
    }

}

/// Sets the hosting window's title (WIN-4). `.navigationTitle` bridged only the subtitle in this AppKit-hosted window
/// (the title stayed "Untitled", checked offscreen); the subtitle still comes from `.navigationSubtitle`.
private struct WindowTitle: NSViewRepresentable {
    let title: String
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { view.window?.title = title }  // the view joins its window after the first update
    }
}

/// One app in the sidebar: icon and name, and while hovered or selected an eye that hides the app's built-in and menu
/// rows (also in its context menu and as a VoiceOver action).
struct SidebarAppRow: View {
    let app: AppRef
    let iconSize: CGFloat
    let selected: Bool
    let canHide: Bool
    let hide: () -> Void
    @State private var hovering = false

    private var help: String { "Hide \(app.name)'s built-in and menu shortcuts; yours stay (Edit › Undo brings them back)" }

    var body: some View {
        HStack(spacing: 4) {
            Label { Text(app.name) } icon: { AppIconView(scope: .app(app), size: iconSize) }
            Spacer(minLength: 4)
            if canHide && (hovering || selected) {
                Button("Hide \(app.name)", systemImage: "eye.slash", action: hide)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(help)
                    .accessibilityLabel("Hide \(app.name)")
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            if canHide {
                Button("Hide \(app.name)", action: hide)
                    .help(help)
                    .accessibilityLabel("Hide \(app.name)")
            }
        }
        .accessibilityActions {
            if canHide { Button("Hide \(app.name)", action: hide) }
        }
    }
}

/// Column labels over a kept page's rows, on the rows' own column widths: Shortcut · (icons) · Uses · Last Used · Keys.
/// Shortcut, Uses and Last Used sort, like the Sort menu; a second click on the sorted one reverses it, and ▲/▼ shows
/// which way it runs (LST-2).
struct KeptListHeader: View {
    let usage: ShortcutRow.Usage
    let indent: CGFloat
    @Binding var sort: String
    @Binding var reversed: Bool
    static let rowInset: CGFloat = 16  // the list's own leading and trailing inset around a row (measured in the renders)
    static let legend = "Row icons: ⓘ may not work in an app that uses the same keys · ⚠ clashes with another shortcut · "
        + "speech bubble: shows its name when you press it. Point at an icon to see who."

    var body: some View {
        HStack(spacing: 8) {
            sortLabel("Shortcut", .name, help: "Sort by name, grouped by app")
            Spacer(minLength: 8)
            Image(systemName: "info.circle")
                .help(Self.legend)
                .accessibilityLabel(Self.legend)
            if usage != .none {
                sortLabel("Uses", .used, help: "Sort by most used").frame(width: ShortcutRow.usedWidth, alignment: .trailing)
            }
            if usage == .full {
                sortLabel("Last Used", .recent, help: "Sort by recently used").frame(width: ShortcutRow.lastUsedWidth, alignment: .trailing)
            }
            Text("Keys").keycapColumn()
        }
        .font(PDType.small)
        .foregroundStyle(Theme.look.secondaryInk)
        .padding(.leading, Self.rowInset + indent)
        .padding(.trailing, Self.rowInset + 12)
        .padding(.vertical, 4)
        .background(Theme.look.window)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.look.stroke).frame(height: 1) }
    }

    private func sortLabel(_ title: String, _ order: ShortcutsView.Sort, help: String) -> some View {
        let active = sort == order.rawValue
        let ascending = order.ascendsFirst != (active && reversed)
        return Button {
            if active { reversed.toggle() } else { sort = order.rawValue; reversed = false }
        } label: {
            HStack(spacing: 2) {
                Text(title)
                if active {
                    Image(systemName: ascending ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)  // the direction is the button's value
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(active ? Theme.look.ink : Theme.look.secondaryInk)
        .help(active ? "Sorted \(ascending ? "ascending" : "descending"); click to reverse" : help)
        .accessibilityLabel(title)
        .accessibilityValue(active ? "sorted \(ascending ? "ascending" : "descending")" : "")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// The Ignored page: combos the user chose never to be offered. Delete or "Stop Ignoring" puts a combo back on offer;
/// Edit > Undo ignores it again. Built-in keys are silent without being listed here.
struct IgnoredPage: View {
    @ObservedObject var controller: AppController
    @ObservedObject var model: ShortcutsModel

    static func mine(_ all: [IgnoredCombo]) -> [IgnoredCombo] { all }

    private func sorted(_ entries: [IgnoredCombo]) -> [IgnoredCombo] {
        let q = model.query
        return entries.filter { q.matches(combo: $0.combo, texts: [$0.app?.name ?? "Everywhere"]) }
            .sorted { ($0.app?.name ?? "", $0.combo.display) < ($1.app?.name ?? "", $1.combo.display) }
    }

    var body: some View {
        let all = controller.registry.ignored, mine = sorted(all)
        List(selection: $model.selection) {
            Section {
                if mine.isEmpty {
                    Text(!model.isSearching ? "Nothing yet. Use Ignore Forever on a new shortcut." : "No match.")
                        .foregroundStyle(Theme.look.secondaryInk)
                }
                ForEach(mine) { row($0) }
            } header: { PDHeading("Ignored by You") }
            Section {
                Button("Open Library…") { model.page = .hidden }.pdButton(tip: "Open the Library: every built-in shortcut")
                if !controller.knownState.offered.isEmpty {
                    Button("Reset Built-in") { controller.resetOffered() }
                        .pdButton(tip: "Stop offering the built-in shortcuts you turned on")
                }
            } footer: {
                Text("Standard and macOS shortcuts are built in and never offered.")
                    .font(PDType.meta).foregroundStyle(Theme.look.secondaryInk).fixedSize(horizontal: false, vertical: true)
            }
        }
        .contextMenu(forSelectionType: RowID.self) { ids in
            let items = all.filter { ids.contains(.ignored($0.id)) }
            if !items.isEmpty {
                Button(items.count == 1 ? "Stop Ignoring" : "Stop Ignoring \(items.count)") { stop(items) }
            }
        }
        .onDeleteCommand { stop(all.filter { model.selection.contains(.ignored($0.id)) }) }
    }

    private func row(_ entry: IgnoredCombo) -> some View {
        HStack(spacing: 8) {
            KeyCap(combo: entry.combo)
            Spacer(minLength: 8)
            AppIconView(scope: entry.app.map(Scope.app) ?? .global, size: 16)
            Text(entry.app?.name ?? "Everywhere").foregroundStyle(Theme.look.secondaryInk)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.combo.spoken), \(entry.app.map { "in \($0.name)" } ?? "everywhere")")
        .accessibilityAction(named: "Stop Ignoring") { stop([entry]) }
        .listRow(selected: model.selection.contains(.ignored(entry.id)))
        .tag(RowID.ignored(entry.id))
    }

    private func stop(_ items: [IgnoredCombo]) {
        ShortcutsWindow.stopIgnoring(items, controller)
        model.selection = []
    }
}

/// Context-menu items for one built-in row (window): Keep… · Show/Hide · Hide All of <Category> · Offer When Pressed.
struct BuiltinMenuItems: View {
    @ObservedObject var controller: AppController
    let row: BuiltinShortcut
    let shown: Bool
    let keep: () -> Void

    var body: some View {
        Button("Keep…", action: keep)
        if row.category == "found", let app = row.owner { Button("Not \(app.name)") { controller.reject(found: row) } }
        if row.category != "found" {
            Button(shown ? "Hide" : "Show") { controller.setShown(row, !shown) }
            if shown {
                Button("Hide All of \(row.categoryName)") { controller.setShown(category: row.category, false) }
            }
            if row.combo.isShortcutCandidate {
                Divider()
                Toggle("Offer When Pressed", isOn: Binding(get: { controller.knownState.offered.contains(row.combo) },
                                                           set: { controller.setOffered(row.combo, $0) }))
            }
        }
    }
}

/// The Hidden page: every built-in row the active preset hides, by category. Show one (eye, Return), a category
/// (header button) or everything (toolbar). Hidden is not ignored: these keys are never offered either way.
struct HiddenPage: View {
    @ObservedObject var controller: AppController
    @ObservedObject var model: ShortcutsModel
    /// Every category starts closed (a search opens them all); Collapse All / Expand All above them.
    @State private var expanded: Set<String> = HiddenPage.startExpanded

    static var startExpanded = Set<String>()

    var body: some View {
        let preset = controller.activePreset, rows = controller.builtinRows, query = model.query
        let categories = controller.categories.filter { c in rows.contains { $0.category == c.id } }
        List(selection: $model.selection) {
            let anyOpen = categories.contains { expanded.contains($0.id) }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Every shortcut KeyCut knows, by category. The eye chooses what's in your list: open means it's there.")
                    .foregroundStyle(Theme.look.secondaryInk)
                Spacer(minLength: 8)
                Button(anyOpen ? "Collapse All" : "Expand All") {
                    expanded = anyOpen ? [] : Set(categories.map(\.id))
                }
                .pdButton(small: true, tip: anyOpen ? "Close every group" : "Open every group")
                .accessibilityLabel(anyOpen ? "Collapse all groups" : "Expand all groups")
            }
            .selectionDisabled()
            ForEach(categories) { c in
                let all = rows.filter { $0.category == c.id }
                let listed = all.filter { KeptGroups.matches(query, $0) }  // every row, shown or not; the search narrows
                if !model.isSearching || !listed.isEmpty {
                Section(isExpanded: Binding(get: { expanded.contains(c.id) || model.isSearching },
                                            set: { if $0 { expanded.insert(c.id) } else { expanded.remove(c.id) } })) {
                    ForEach(listed) { b in
                        let shown = preset.isShown(b)
                        BuiltinRow(row: b, pcKeys: preset.pcKeys, hidden: !shown,
                                   offered: controller.knownState.offered.contains(b.combo), indent: 12,
                                   uses: controller.uses(of: b), usage: .count, hidesZero: true,
                                   toggle: { controller.setShown(b, !shown) })
                            .listRow(selected: model.selection.contains(.builtin(b.id)))
                            .tag(RowID.builtin(b.id))
                    }
                } header: {
                    HStack(spacing: 8) {
                        // Its own disclosure button: Section(isExpanded:) draws none outside sidebar lists.
                        Button {
                            if expanded.contains(c.id) { expanded.remove(c.id) } else { expanded.insert(c.id) }
                        } label: {
                            Image(systemName: "chevron.right")
                                .rotationEffect(.degrees(expanded.contains(c.id) || model.isSearching ? 90 : 0))
                                .frame(width: 12)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(expanded.contains(c.id) ? "Collapse \(c.name)" : "Expand \(c.name)")
                        .help(expanded.contains(c.id) ? "Collapse \(c.name)" : "Expand \(c.name)")
                        AppIconView(IconSubject(category: c.id), size: 20)
                        Text(c.name).font(PDType.heading).foregroundStyle(Theme.look.ink)
                        let n = all.filter(preset.isShown).count, anyOut = n < all.count
                        Text("\(n) of \(all.count) in your list").font(PDType.meta).foregroundStyle(Theme.look.secondaryInk)
                        Spacer()
                        Button(anyOut ? "Show All" : "Hide All") { controller.setShown(category: c.id, anyOut) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("\(anyOut ? "Show" : "Hide") all of \(c.name)")
                        .help(anyOut ? "Put every shortcut of \(c.name) in your list" : "Take every shortcut of \(c.name) out of your list")
                    }
                }
                }
            }
        }
        .contextMenu(forSelectionType: RowID.self) { ids in
            let b = rows.filter { ids.contains(.builtin($0.id)) }
            if b.count == 1 {
                BuiltinMenuItems(controller: controller, row: b[0], shown: preset.isShown(b[0]),
                                 keep: { model.sheet = EditorRequest(combo: b[0].combo, scope: b[0].keepScope, note: b[0].title) })
            } else if b.count > 1 {
                let anyOut = b.contains { !preset.isShown($0) }
                Button(anyOut ? "Show \(b.count)" : "Hide \(b.count)") { b.forEach { controller.setShown($0, anyOut) } }
            }
        } primaryAction: { ids in  // Return puts the selection in your list (or, when all of it is, takes it out)
            let b = rows.filter { ids.contains(.builtin($0.id)) }, anyOut = b.contains { !preset.isShown($0) }
            b.forEach { controller.setShown($0, anyOut) }
        }
    }
}

/// On This Mac = Scan This Mac and Set Up Your List: everything found on this Mac by owner, clashes first, one checkbox
/// per row ("In my list"). Shortcuts you set up (found) are kept; app menu commands are shown in the active preset.
/// Every tick is one undo step; Add All is one group.
struct FoundPage: View {
    @ObservedObject var controller: AppController
    @ObservedObject var model: ShortcutsModel
    @State private var expanded = Set<String>()
    @State private var showAll = Set<String>()
    @State private var youUse = Set<String>()

    enum Filter: String, CaseIterable { case all = "All", global = "Global", youUse = "Apps You Use", notInList = "Not in My List" }

    /// A section: an owner and its rows (found rows and the app's menu rows).
    struct Section: Identifiable {
        let id: String  // "macOS", "App Shortcuts", "Services", or a bundle id
        let name: String
        let icon: IconSubject
        var rows: [BuiltinShortcut]
        var tags: String
    }

    static func isKept(_ b: BuiltinShortcut, _ c: AppController) -> Bool {
        c.registry.kept.contains { $0.combo == b.combo && $0.scope.bundleID == b.keepScope.bundleID }
    }

    /// In my list: found rows when kept, menu rows when the preset shows them.
    static func inList(_ b: BuiltinShortcut, _ c: AppController) -> Bool {
        b.isMenu ? c.activePreset.isShown(b) || isKept(b, c) : isKept(b, c)
    }

    private func sections(_ c: AppController, query: ShortcutQuery, filter: Filter) -> [Section] {
        let found = c.found
        func owner(_ e: ExternalShortcut) -> (String, String, IconSubject) {
            switch e.source {
            case .system: ("macOS", "macOS (changed by you)", .macOS)
            case .appShortcuts where e.owner == nil, .services: (e.source.title, e.source.title, .symbol("command"))
            default: (e.owner?.bundleID ?? e.source.rawValue, e.ownerName, e.owner.map { .app($0.bundleID) } ?? .unknown)
            }
        }
        var byID: [String: Section] = [:]
        for e in found {
            let (id, name, icon) = owner(e)
            var row = BuiltinShortcut(found: e)
            row.menuPath = nil
            byID[id, default: Section(id: id, name: name, icon: icon, rows: [], tags: "")].rows.append(row)
        }
        for m in c.menuRows {
            guard let app = m.owner else { continue }
            byID[app.bundleID, default: Section(id: app.bundleID, name: app.name, icon: .app(app.bundleID), rows: [], tags: "")].rows.append(m)
        }
        let probable = Set(found.filter(\.probable).map { BuiltinShortcut(found: $0).id })
        var out: [Section] = []
        for var s in byID.values {
            s.rows = s.rows.filter { b in
                guard KeptGroups.matches(query, b) else { return false }
                switch filter {
                case .all: return true
                case .global: return !b.isMenu && (b.scope == .global || b.scope == .anyApp)
                case .youUse: return youUse.contains(s.id) || !b.isMenu && b.owner == nil
                case .notInList: return !Self.inList(b, c)
                }
            }
            let menus = s.rows.filter(\.isMenu).count, hotkeys = s.rows.count - menus
            let guessed = s.rows.filter { probable.contains($0.id) }.count
            s.tags = [menus > 0 ? "Menus" : nil,
                      hotkeys > 0 ? "\(hotkeys) \(guessed == hotkeys ? "probably global" : s.rows.contains { $0.scope == .global } ? "global" : "set up by you")" : nil]
                .compactMap { $0 }.joined(separator: " · ")
            if !s.rows.isEmpty { out.append(s) }
        }
        let fixed = ["macOS", ShortcutSource.appShortcuts.title, ShortcutSource.services.title]
        return out.sorted { a, b in
            let ra = fixed.firstIndex(of: a.id) ?? (youUse.contains(a.id) ? 10 : 20)
            let rb = fixed.firstIndex(of: b.id) ?? (youUse.contains(b.id) ? 10 : 20)
            return (ra, a.name.lowercased()) < (rb, b.name.lowercased())
        }
    }

    var body: some View {
        let c = controller, query = model.query
        let all = sections(c, query: .all, filter: .all)
        let shown = sections(c, query: query, filter: model.foundFilter)
        let clashes = c.scanClashes
        if !c.hasScanned && all.isEmpty && c.menuProgress == nil {
            PDEmpty("Find Your Shortcuts", text: "KeyCut can list the shortcuts already set up on this Mac.", icon: "desktopcomputer", role: .news) {
                Button("Scan This Mac") { c.scanThisMac() }.keyboardShortcut(.defaultAction)
                    .pdButton(.filled, tip: "List the shortcuts already set up on this Mac (Return)")
            }
        } else {
            List {
                header(all: all, clashes: clashes.count).selectionDisabled()
                if !c.readsMenus { MenuReadingExplainer(controller: c).selectionDisabled().listRowSeparator(.hidden) }
                if model.setupMode { setupBanner.selectionDisabled().listRowSeparator(.hidden) }
                if !clashes.isEmpty {
                    SwiftUI.Section {
                        ForEach(clashes) { ClashRow(controller: c, clash: $0).padding(.horizontal, 8).listRowSeparator(.hidden) }
                    } header: { PDHeading("Clashes", count: clashes.count) }
                }
                if shown.isEmpty {
                    Text(all.isEmpty ? "Nothing found yet. Allow app menus to find more." : "No shortcuts match this filter.")
                        .foregroundStyle(Theme.look.secondaryInk).selectionDisabled()
                    if !all.isEmpty && model.foundFilter != .all { Button("Show All") { model.foundFilter = .all }.pdButton(small: true, tip: "Clear the filter") }
                }
                ForEach(shown) { section in
                    let open = expanded.contains(section.id) || section.rows.count <= 12 || model.isSearching
                    SwiftUI.Section {
                        if open {
                            let rows = showAll.contains(section.id) ? section.rows : Array(section.rows.prefix(section.rows.count <= 12 ? 12 : 8))
                            ForEach(rows) { row($0) }
                            if rows.count < section.rows.count {
                                Button("Show \(section.rows.count - rows.count) More") { showAll.insert(section.id) }.buttonStyle(.borderless).help("Show the rest of this section")
                            }
                        }
                    } header: {
                        sectionHeader(section, open: open)
                    }
                }
            }
            .onAppear {
                youUse = c.appsYouUse
                c.markFoundSeen()
            }
        }
    }

    private func header(all: [Section], clashes: Int) -> some View {
        let c = controller
        let count = all.reduce(0) { $0 + $1.rows.count }, apps = all.filter { $0.icon != .macOS }.count
        let read = c.menuCache.apps.values.map(\.scanned).max()
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(["\(count) shortcut\(count == 1 ? "" : "s") in \(apps) app\(apps == 1 ? "" : "s")",
                      clashes > 0 ? "\(clashes) clash\(clashes == 1 ? "" : "es")" : nil,
                      read.map { "Menus read " + $0.formatted(.relative(presentation: .named)) }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(Theme.look.secondaryInk)
                Spacer()
                Button("Scan Again", systemImage: "arrow.clockwise") { c.scanThisMac() }
                    .pdButton(small: true, tip: "Read the files and open apps' menus again")
                    .disabled(c.menuProgress != nil || c.readingFiles)
            }
            // In the page, not the toolbar: four segments overflowed the toolbar at the window's default width.
            Picker("Show", selection: $model.foundFilter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("All, global hotkeys only, apps you use, or what isn't in your list yet")
            if let p = c.menuProgress {  // determinate, with Stop (FLW-16); what was read stays
                HStack {
                    Text("Reading menus: \(p.app) (\(p.index) of \(p.total))").font(.callout)
                    ProgressView(value: Double(p.index - 1), total: Double(p.total)).frame(maxWidth: 200)
                    Button("Stop") { c.stopMenuScan() }.pdButton(small: true, tip: "Stop reading menus; what was read stays")
                }
            } else if c.readingFiles {
                HStack { ProgressView().controlSize(.small); Text("Reading preference files…").font(.callout) }
            }
        }
    }

    private var setupBanner: some View {
        HStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Tick what you want in your list. It shows when you open KeyCut. You can change it any time here.")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Picker("Basics:", selection: Binding(get: { controller.activePreset.id }, set: { controller.selectPreset($0) })) {
                    ForEach(controller.presetState.all) { Text($0.name).tag($0.id) }
                }
                .fixedSize()
                .help("Choose the preset your ticks go into")
                Button("Done") {
                    controller.finishSetup()
                    model.setupMode = false
                }
                .keyboardShortcut(.defaultAction)
                .pdButton(.filled, tip: "Finish setting up your list (Return)")
            }
        }
        .padding(PDSpace.inner)
        .pdCard()
    }

    private func sectionHeader(_ s: Section, open: Bool) -> some View {
        let c = controller
        let allIn = s.rows.allSatisfy { Self.inList($0, c) }
        return HStack(spacing: 8) {
            if s.rows.count > 12 {
                Button {
                    if expanded.contains(s.id) { expanded.remove(s.id) } else { expanded.insert(s.id) }
                } label: {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(open ? 90 : 0)).frame(width: 12)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(open ? "Collapse \(s.name)" : "Expand \(s.name)")
                .help(open ? "Collapse \(s.name)" : "Expand \(s.name)")
            }
            AppIconView(s.icon, size: 20)
            Text(s.name).font(PDType.heading).foregroundStyle(Theme.look.ink)
            Text("\(s.rows.count)" + (s.tags.isEmpty ? "" : " · " + s.tags)).font(PDType.meta).foregroundStyle(Theme.look.secondaryInk)
            Spacer()
            if !allIn || s.rows.contains(where: \.isMenu) {  // kept rows are removed on your pages, so no Remove All for them alone
                Button(allIn ? "Remove All" : "Add All") { Self.setAll(s.rows, name: s.name, !allIn, c) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(allIn ? "Remove all" : "Add all") of \(s.name)")
                .help(allIn ? "Hide \(s.name)'s menu shortcuts (kept ones stay)" : "Put all of \(s.name)'s shortcuts in your list")
            }
        }
    }

    private func row(_ b: BuiltinShortcut) -> some View {
        let c = controller, kept = Self.isKept(b, c)
        let tag: String = b.menuPath.map { "Menu › " + $0 }
            ?? (c.found.first { BuiltinShortcut(found: $0).id == b.id }.map { e in
                e.source == .system ? "Changed by you" : e.probable ? "Probably global" : e.anyApp ? "All apps" : e.scope == .global ? "Global" : "" } ?? "")
        let guessed = b.isMenu ? nil : b.owner
        return HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { Self.inList(b, c) }, set: { tick(b, $0) })) {
                Text(b.title).lineLimit(1)
            }
            .disabled(kept)  // a kept entry is edited on your pages, never deleted from here
            .help(kept ? "Kept: edit or delete it on your pages" : "Put it in your list")
            .accessibilityLabel("In my list: \(b.title), \(b.combo.spoken)" + (kept ? ", kept" : ""))
            Spacer(minLength: 8)
            Text(kept ? "Kept" : tag).font(PDType.meta).foregroundStyle(Theme.look.secondaryInk).lineLimit(1)
            UsageColumns(count: c.uses(of: b)?.count, lastUsed: c.uses(of: b)?.lastUsed, layout: .count, hidesZero: true)
            KeyCap(combo: b.combo).keycapColumn()
        }
        .padding(.horizontal, 8)
        .listRowSeparatorTint(Theme.look.stroke)
        .contentShape(Rectangle())
        .contextMenu {
            if let guessed { Button("Not \(guessed.name)") { controller.reject(found: b) } }
        }
        .accessibilityActions {
            if let guessed { Button("Not \(guessed.name)") { controller.reject(found: b) } }
        }
    }

    /// Found rows are kept; menu rows are shown (S-2). One undo step each.
    private func tick(_ b: BuiltinShortcut, _ on: Bool) {
        if b.isMenu { controller.setShown(b, on) } else if on { controller.keep(b) }
    }

    /// Add All: show the app's menu category and keep its found rows; Remove All hides the category (kept rows stay).
    static func setAll(_ rows: [BuiltinShortcut], name: String, _ on: Bool, _ c: AppController) {
        let menuCategory = rows.first(where: \.isMenu)?.category
        let found = rows.filter { !$0.isMenu && !isKept($0, c) }
        c.undoGroup(on ? "Show \(rows.count) Shortcuts" : "Hide \(name)", count: rows.count) {
            if let menuCategory { c.setShown(category: menuCategory, on) }
            if on { found.forEach(c.keep) }
        }
    }
}

/// One clash: what, who, and Find a Free Shortcut… / Show in macOS / Ignore.
struct ClashRow: View {
    @ObservedObject var controller: AppController
    let clash: ScanClash

    private var sentence: String {
        let names = clash.owners.map(\.name)
        switch clash.kind {
        case .bothGlobal:
            return "\(names.joined(separator: " and ")) both use it. Only one of them gets it."
        case .blocksMenu:
            return "\(clash.owners[0].name) blocks “\(clash.owners[1].title)” in \(clash.owners[1].name)."
        case .sameApp:
            return "In \(clash.owners[0].name): " + clash.owners.map { "“\($0.title)”" }.joined(separator: " and ") + ". Only the first works."
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            PDPill(clash.isWarning ? "Clash" : "May clash", symbol: clash.isWarning ? "exclamationmark.triangle.fill" : "exclamationmark.circle",
                   role: clash.isWarning ? .turn : .quiet, iconOnly: true)
                .fixedSize()
            KeyCap(combo: clash.combo)
            Text(sentence).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Find a Free Shortcut…") { ToolWindows.showFinder(controller, modifiers: clash.combo.modifiers) }
                .pdButton(.tinted, small: true, tip: "Find free keys with the same modifiers")
            if clash.owners.contains(where: { $0.name == "macOS" }) {
                // shortcut: the Keyboard Shortcuts deep link is unverified on 14/15; it lands in Keyboard settings at worst
                Button("Show in macOS") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                }
                .pdButton(small: true, tip: "Open Keyboard Shortcuts in System Settings")
            }
            Button("Ignore") { controller.dismissClash(clash.id) }.pdButton(small: true, tip: "Hide this clash")
        }
        .padding(.horizontal, PDSpace.inner).padding(.vertical, 7)
        .pdCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(clash.isWarning ? "Clash" : "May clash"): \(clash.combo.spoken). \(sentence)")
    }
}

/// The inline explainer (FLW-8/9): why, what is read, one button. Shown while reading menus is off or not allowed.
struct MenuReadingExplainer: View {
    @ObservedObject var controller: AppController

    var body: some View {
        HStack(alignment: .top, spacing: PDSpace.inner) {
            PDCircle(.news, icon: "desktopcomputer")
            VStack(alignment: .leading, spacing: 4) {
                Text("Read app menus too").font(PDType.heading)
                Text("KeyCut can list the shortcuts in the menus of apps you have open. It reads only each command's name and keys. It never clicks, types or changes anything. Needs Accessibility.")
                    .foregroundStyle(Theme.look.secondaryInk).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Allow…") { controller.allowMenuReading() }.pdButton(.tinted, tip: "Turn on reading app menus and allow Accessibility")
        }
        .padding(PDSpace.inner)
        .pdCard()
    }
}

/// Not Used Lately: a flat list, never-used first, then oldest use first. Same actions as All Shortcuts.
struct StalePage: View {
    @ObservedObject var controller: AppController
    @ObservedObject var model: ShortcutsModel
    var usage: ShortcutRow.Usage = .full

    static func rows(_ c: AppController) -> [KeptShortcut] { c.staleShortcuts }

    var body: some View {
        let query = model.query
        let rows = Self.rows(controller).filter(query.matches)
        List(selection: $model.selection) {
            Text("Shortcuts you kept but haven't pressed in a while. Pressing one takes it off this list.")
                .foregroundStyle(Theme.look.secondaryInk).selectionDisabled()
            ForEach(rows) { k in
                ShortcutRow(kept: k, conflicts: controller.conflicts(for: k), usage: usage == .none ? .none : .count, indent: 0,
                            detail: ShortcutRow.lastUsedText(k), showsApp: true, hidesZero: true)
                    .listRow(selected: model.selection.contains(.kept(k.id)))
                    .tag(RowID.kept(k.id))
            }
        }
        .contextMenu(forSelectionType: RowID.self) { ids in
            let k = rows.filter { ids.contains(.kept($0.id)) }
            if k.count == 1 {
                Button("Edit…") { model.sheet = .edit(k[0]) }
                OwnerMenuItems(controller: controller, kept: k[0])
            }
            if !k.isEmpty { Button(k.count == 1 ? "Delete" : "Delete \(k.count) Shortcuts") { ShortcutsWindow.delete(k, controller) } }
        } primaryAction: { ids in
            if let k = rows.first(where: { ids.contains(.kept($0.id)) }) { model.sheet = .edit(k) }
        }
        .onDeleteCommand { ShortcutsWindow.delete(rows.filter { model.selection.contains(.kept($0.id)) }, controller) }
    }
}
