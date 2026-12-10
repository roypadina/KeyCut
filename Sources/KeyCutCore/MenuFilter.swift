import Foundation

/// One menu item as read from an app (a plain tree; never stored as is).
public struct RawMenuItem: Sendable {
    public var title: String
    public var char: String?
    public var virtualKey: Int?
    public var glyph: Int?
    public var modifiers: Int
    public var children: [RawMenuItem]

    public init(title: String, char: String? = nil, virtualKey: Int? = nil, glyph: Int? = nil, modifiers: Int = 0,
                children: [RawMenuItem] = []) {
        self.title = title
        self.char = char
        self.virtualKey = virtualKey
        self.glyph = glyph
        self.modifiers = modifiers
        self.children = children
    }

    var combo: KeyCombo? { MenuKey.combo(char: char, virtualKey: virtualKey, glyph: glyph, axModifiers: modifiers) }
}

/// One kept menu item: keys, title and the menu path ("File", "Edit › Find"). Nothing else is stored.
public struct MenuItemRow: Codable, Hashable, Sendable {
    public var combo: KeyCombo
    public var title: String
    public var path: [String]

    public init(combo: KeyCombo, title: String, path: [String]) {
        self.combo = combo
        self.title = title
        self.path = path
    }
}

/// The privacy filter for app menus, applied where they are read, before anything is kept:
/// 1. only items with a key equivalent; 2. the Apple menu (first menu bar item) is skipped; 3. items titled like one of
/// the app's windows are dropped (Window menus list documents); 4. a menu with 3 or more items on digit keys drops all
/// its digit items (bookmarks, tabs, mailboxes carry user data); 5. titles with "/" or "~/", or over 80 characters,
/// are dropped; 6. depth ≤ 4, and items that repeat a Services row are dropped; 7. the app menu's Services submenu is
/// skipped (Services are their own source, once): known by its title in the usual languages, or by its items being on
/// the Services' keys; 8. a key with no ⌘, ⌃ or ⌥ on a letter, digit or punctuation key is dropped: a plain key, or
/// Globe/fn + key, which KeyCombo cannot hold (Enter Full Screen is fn-F, not F).
public enum MenuFilter {
    public static let maxDepth = 4

    public static func rows(menuBar: [RawMenuItem], windowTitles: Set<String>,
                            services: [(combo: KeyCombo, title: String)] = []) -> [MenuItemRow] {
        var out: [MenuItemRow] = []
        func walk(_ items: [RawMenuItem], path: [String], depth: Int) {
            guard depth <= maxDepth else { return }
            let digitItems = items.filter { $0.combo.map(isDigitKey) ?? false }.count
            for item in items {
                if !item.children.isEmpty {
                    walk(item.children, path: path + [item.title], depth: depth + 1)
                    continue
                }
                guard let combo = item.combo, !item.title.isEmpty else { continue }  // rule 1
                if isPlainKey(combo) { continue }  // rule 8
                if digitItems >= 3, isDigitKey(combo) { continue }  // rule 4
                if windowTitles.contains(item.title) { continue }  // rule 3
                if item.title.contains("/") || item.title.count > 80 { continue }  // rule 5 ("~/" contains "/")
                if services.contains(where: { $0.combo == combo && $0.title == item.title }) { continue }  // rule 6
                out.append(MenuItemRow(combo: combo, title: item.title, path: path))
            }
        }
        for (i, top) in menuBar.enumerated() where i > 0 {  // rule 2: the Apple menu is the system's
            let items = i == 1 ? top.children.filter { !isServicesMenu($0, services: services) } : top.children  // rule 7
            walk(items, path: [top.title], depth: 1)
        }
        return out
    }

    /// The Services submenu's title in the languages apps commonly ship.
    public static let servicesTitles: Set<String> = [
        "Services", "Dienste", "Servicios", "Servizi", "Voorzieningen", "Serviços", "Tjänster", "Tjenester", "Palvelut",
        "Usługi", "Služby", "Szolgáltatások", "Hizmetler", "Службы", "Послуги", "שירותים", "خدمات", "サービス", "服务", "服務", "서비스"
    ]

    static func isServicesMenu(_ item: RawMenuItem, services: [(combo: KeyCombo, title: String)]) -> Bool {
        guard !item.children.isEmpty else { return false }
        if servicesTitles.contains(item.title) { return true }
        let keyed = item.children.compactMap(\.combo)
        return !keyed.isEmpty && keyed.allSatisfy { c in services.contains { $0.combo == c } }
    }

    /// No ⌘, ⌃ or ⌥ on a letter, digit or punctuation key (F-keys and special keys stay).
    public static func isPlainKey(_ combo: KeyCombo) -> Bool {
        let label = combo.keyLabel
        return combo.modifiers.isDisjoint(with: [.command, .control, .option]) && label.count == 1
            && label.unicodeScalars.allSatisfy(\.isASCII)
    }

    static func isDigitKey(_ combo: KeyCombo) -> Bool {
        let label = combo.keyLabel
        return label.count == 1 && label.first?.isNumber == true
    }
}
