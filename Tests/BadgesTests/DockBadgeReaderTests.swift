import XCTest
@testable import Badges

final class DockBadgeReaderTests: XCTestCase {
    @MainActor
    func testFailedAccessibilityRelaunchKeepsCurrentProcessRunning() async {
        let finished = expectation(description: "relaunch result handled")
        let openError = CocoaError(.fileNoSuchFile)
        var shownError: CocoaError.Code?

        DockBadgeReader.relaunchApp(
            open: { _, _, completion in completion(nil, openError) },
            terminate: {
                XCTFail("The current app must stay open after a failed relaunch")
                finished.fulfill()
            },
            showError: {
                shownError = ($0 as? CocoaError)?.code
                finished.fulfill()
            }
        )
        await fulfillment(of: [finished], timeout: 2)

        XCTAssertEqual(shownError, openError.code)
    }

    func testTrustedProcessDoesNotNeedASynchronousDockProbe() {
        let hasAccess = DockBadgeReader.hasAccess(isTrusted: true) {
            XCTFail("A trusted process must not wait for the Dock to answer")
            return false
        }
        XCTAssertTrue(hasAccess)
    }

    func testDockProbeDeterminesAccessWhenTrustFlagIsFalse() {
        XCTAssertTrue(DockBadgeReader.hasAccess(isTrusted: false) { true })
        XCTAssertFalse(DockBadgeReader.hasAccess(isTrusted: false) { false })
    }
}
