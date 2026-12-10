import AppKit
import XCTest
@testable import KeyCutApp

@MainActor
final class GuideTests: XCTestCase {
    private func key(_ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                         characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
    }

    /// ← and → turn pages within the six; Esc closes the window as the user's close.
    func test_keys() {
        let w = GuideWindow.make(pages: GuideApp.tour)
        XCTAssertEqual(w.model.pages.count, GuideApp.tour.count)
        w.keyDown(with: key(123))
        XCTAssertEqual(w.model.page, 0)
        for _ in 0..<(GuideApp.tour.count + 2) { w.keyDown(with: key(124)) }
        XCTAssertEqual(w.model.page, GuideApp.tour.count - 1)
        XCTAssertTrue(w.model.isLast)
        w.keyDown(with: key(123))
        XCTAssertEqual(w.model.page, GuideApp.tour.count - 2)
        let closed = expectation(forNotification: NSWindow.willCloseNotification, object: w)
        w.cancelOperation(nil)
        wait(for: [closed], timeout: 1)
        XCTAssertTrue(w.closedByUser)
        let quit = GuideWindow.make(pages: GuideApp.tour)
        quit.close()  // what quitting does: not the user's close, so not seen
        XCTAssertFalse(quit.closedByUser)
        let commandW = GuideWindow.make(pages: GuideApp.tour)
        commandW.performClose(nil)  // ✕ and ⌘W
        XCTAssertTrue(commandW.closedByUser)
    }
}
