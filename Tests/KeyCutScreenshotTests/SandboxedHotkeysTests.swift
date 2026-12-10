import Foundation
import KeyCutCore
import XCTest
@testable import KeyCutApp

/// The sandboxed-apps opt-in, against a made-up home folder: containers are read only when it is on, only the app's
/// own preference file, and a missing or unreadable file is skipped.
final class SandboxedHotkeysTests: XCTestCase {
    private var home: URL!
    private let lookup = ExternalSourceReader.appLookup

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("keycut-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/Preferences"), withIntermediateDirectories: true)
        ExternalSourceReader.appLookup = { id in id.hasPrefix("com.example.") ? AppRef(bundleID: id, name: "Shot") : nil }
    }

    override func tearDownWithError() throws {
        ExternalSourceReader.appLookup = lookup
        ExternalSourceReader.includeContainers = false
        try? FileManager.default.removeItem(at: home)
    }

    private func write(_ dict: [String: Any], container id: String) throws {
        let dir = home.appendingPathComponent("Library/Containers/\(id)/Data/Library/Preferences")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
            .write(to: dir.appendingPathComponent("\(id).plist"))
    }

    private func hotkeys() -> [ExternalShortcut] {
        ExternalSourceReader.forceScan = true
        let others = Set(ShortcutSource.allCases).subtracting([.hotkeyApps])
        return ExternalSourceReader.read(others, home: home)[.hotkeyApps]?.shortcuts ?? []
    }

    func test_containersOnlyWhenOptedIn() throws {
        try write(["hotkeyCaptureKeyCode": 2, "hotkeyCaptureModifiers": 0x300], container: "com.example.shot")
        try write(["hotkeyKeyCode": 3, "hotkeyModifiers": 0x300], container: "com.other.notinstalled")
        // a container folder without its preference file, and one with an unreadable file
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/Containers/com.example.empty/Data"),
                                                withIntermediateDirectories: true)
        try write(["hotkeyKeyCode": 4, "hotkeyModifiers": 0x300], container: "com.example.locked")
        let locked = home.appendingPathComponent("Library/Containers/com.example.locked/Data/Library/Preferences/com.example.locked.plist")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path) }

        ExternalSourceReader.includeContainers = false
        XCTAssertTrue(hotkeys().isEmpty)

        ExternalSourceReader.includeContainers = true
        let rows = hotkeys()
        XCTAssertEqual(rows.map(\.title), ["Capture"])
        XCTAssertEqual(rows.first?.combo, KeyCombo(text: "shift+cmd+d"))
        XCTAssertEqual(rows.first?.owner?.bundleID, "com.example.shot")
        XCTAssertEqual(rows.first?.scope, .global)
    }

    /// An app with both files is read once, from the one written last (it moved into or out of the sandbox).
    func test_bothFiles_newerWins() throws {
        try write(["hotkeyCaptureKeyCode": 2, "hotkeyCaptureModifiers": 0x300], container: "com.example.shot")
        let plain = home.appendingPathComponent("Library/Preferences/com.example.shot.plist")
        let container = home.appendingPathComponent("Library/Containers/com.example.shot/Data/Library/Preferences/com.example.shot.plist")
        try PropertyListSerialization.data(fromPropertyList: ["hotkeyCaptureKeyCode": 3, "hotkeyCaptureModifiers": 0x300],
                                           format: .binary, options: 0).write(to: plain)
        let old = Date(timeIntervalSinceNow: -86_400), now = Date()
        ExternalSourceReader.includeContainers = true
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: plain.path)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: container.path)
        XCTAssertEqual(hotkeys().map(\.combo), [KeyCombo(text: "shift+cmd+d")!])  // the container is newer
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: plain.path)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: container.path)
        XCTAssertEqual(hotkeys().map(\.combo), [KeyCombo(text: "shift+cmd+f")!])  // the plain file is newer
        ExternalSourceReader.includeContainers = false  // opted out: the plain file is all there is
        XCTAssertEqual(hotkeys().map(\.combo), [KeyCombo(text: "shift+cmd+f")!])
    }
}
