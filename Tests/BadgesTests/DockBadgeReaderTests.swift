import XCTest
@testable import Badges

final class DockBadgeReaderTests: XCTestCase {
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
