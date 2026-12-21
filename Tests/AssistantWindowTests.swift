import XCTest
import AppKit
@testable import ResearchOverlay

final class AssistantWindowTests: XCTestCase {
    func testUtilityPanelCanReceiveInputWithoutBeingMainWindow() async {
        await MainActor.run {
            let window = AssistantWindowFactory.make(mode: .utilityPanel, floating: true, exclusion: false)
            defer { window.close() }
            XCTAssertTrue(window is NSPanel)
            XCTAssertTrue(window.styleMask.contains(.nonactivatingPanel))
            XCTAssertTrue(window.canBecomeKey)
            XCTAssertFalse(window.canBecomeMain)
            XCTAssertFalse(window.hidesOnDeactivate)
            XCTAssertEqual(window.level, .floating)
        }
    }
    func testBaselineRemainsAStandardWindowAndPreservesOptions() async {
        await MainActor.run {
            let window = AssistantWindowFactory.make(mode: .standard, floating: false, exclusion: true)
            defer { window.close() }
            XCTAssertFalse(window is NSPanel)
            XCTAssertFalse(window.styleMask.contains(.nonactivatingPanel))
            XCTAssertEqual(window.level, .normal)
            XCTAssertEqual(window.sharingType, .none)
        }
    }
}
