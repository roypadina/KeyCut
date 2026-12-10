import AppKit
import ApplicationServices
import KeyCutCore

/// What one read of an app's menus gave (already through the privacy filter).
struct MenuRead: Sendable {
    var rows: [MenuItemRow]
    var partial = false  // the budget ran out, or menus that fill only when opened
    var notResponding = false
}

/// The only place KeyCut reads other apps' menus, through Accessibility. Attributes only: it never presses, opens,
/// picks or cancels a menu, never sets an attribute, never activates, launches or unhides an app. Runs off the main
/// thread with a messaging timeout. Only filtered rows (keys, title, menu path) leave this file; raw menu trees and
/// window titles are never stored, published or logged.
enum MenuScanner {
    static func isTrusted() -> Bool { AXIsProcessTrusted() }

    /// The system's Accessibility alert, once, after the user pressed Allow….
    static func requestTrust() {
        // the value of kAXTrustedCheckOptionPrompt (a C global Swift 6 won't read from here)
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static let timeout: Float = 0.25, appBudget: TimeInterval = 3, itemBudget = 1500

    /// One app, by process id. `services`: rows the Services source lists already (dropped here).
    static func read(pid: pid_t, services: [(combo: KeyCombo, title: String)]) -> MenuRead {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)
        var walk = Walk(deadline: Date().addingTimeInterval(appBudget))
        guard let bar: AXUIElement = walk.value(app, kAXMenuBarAttribute) else {
            return MenuRead(rows: [], notResponding: walk.failuresInARow >= 3)
        }
        let top: [AXUIElement] = walk.value(bar, kAXChildrenAttribute) ?? []
        let tree = top.map { item -> RawMenuItem in
            let title: String = walk.value(item, kAXTitleAttribute) ?? ""
            return RawMenuItem(title: title, children: walk.items(under: item, depth: 1))
        }
        let windows: [AXUIElement] = walk.value(app, kAXWindowsAttribute) ?? []
        let windowTitles = Set(windows.compactMap { w -> String? in walk.value(w, kAXTitleAttribute) })
        let rows = MenuFilter.rows(menuBar: tree, windowTitles: windowTitles, services: services)
        // top-level menus with no items at all: menus filled only when opened (JetBrains, Java/Qt apps)
        let empty = tree.dropFirst().allSatisfy { $0.children.isEmpty } && tree.count > 1
        return MenuRead(rows: rows, partial: walk.outOfBudget || empty, notResponding: walk.failuresInARow >= 3)
    }

    /// Budget and timeout bookkeeping for one app.
    private struct Walk {
        let deadline: Date
        var items = 0
        var failuresInARow = 0
        var outOfBudget: Bool { Date() > deadline || items >= MenuScanner.itemBudget }

        mutating func value<T>(_ element: AXUIElement, _ attribute: String) -> T? {
            guard failuresInARow < 3 else { return nil }
            var raw: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &raw)
            if error == .cannotComplete { failuresInARow += 1 } else if error == .success { failuresInARow = 0 }
            return raw as? T
        }

        /// The menu items under a menu bar item or a submenu item: its AXChildren is one AXMenu holding the items.
        mutating func items(under element: AXUIElement, depth: Int) -> [RawMenuItem] {
            guard depth <= MenuFilter.maxDepth, !outOfBudget else { return [] }
            let menus: [AXUIElement] = value(element, kAXChildrenAttribute) ?? []
            var out: [RawMenuItem] = []
            for menu in menus {
                let children: [AXUIElement] = value(menu, kAXChildrenAttribute) ?? []
                for child in children {
                    guard !outOfBudget, failuresInARow < 3 else { break }
                    items += 1
                    out.append(read(child, depth: depth))
                }
            }
            return out
        }

        /// One call for the item's title, keys and children (`AXUIElementCopyMultipleAttributeValues`).
        mutating func read(_ item: AXUIElement, depth: Int) -> RawMenuItem {
            let names = [kAXTitleAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdVirtualKeyAttribute,
                         kAXMenuItemCmdGlyphAttribute, kAXMenuItemCmdModifiersAttribute, kAXChildrenAttribute] as CFArray
            var raw: CFArray?
            let error = AXUIElementCopyMultipleAttributeValues(item, names, AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
            if error == .cannotComplete { failuresInARow += 1 } else if error == .success { failuresInARow = 0 }
            let values = (raw as? [Any]) ?? []
            func at<T>(_ i: Int) -> T? { i < values.count ? values[i] as? T : nil }  // a missing one is an AXValue error: nil
            let title: String = at(0) ?? ""
            let hasSubmenu = !((at(5) as [AXUIElement]?) ?? []).isEmpty
            return RawMenuItem(title: title, char: at(1), virtualKey: (at(2) as NSNumber?)?.intValue,
                               glyph: (at(3) as NSNumber?)?.intValue, modifiers: (at(4) as NSNumber?)?.intValue ?? 0,
                               children: hasSubmenu ? items(under: item, depth: depth + 1) : [])
        }
    }
}
