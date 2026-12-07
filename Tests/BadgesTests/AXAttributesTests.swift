import ApplicationServices
import XCTest
@testable import Badges

final class AXAttributesTests: XCTestCase {
    func testMixedAXArrayOnlyReturnsRealElements() {
        let element = AXUIElementCreateApplication(getpid())
        let mixed: NSArray = [NSNull(), element, "unexpected value"]

        let decoded = AXAttributes.elements(mixed)

        XCTAssertEqual(decoded?.map { CFGetTypeID($0) }, [AXUIElementGetTypeID()])
        XCTAssertTrue(decoded?.first.map { CFEqual($0, element) } ?? false)
    }

    func testEmptyAXArrayIsDistinctFromMalformedOrMissingData() {
        XCTAssertEqual(AXAttributes.elements(NSArray())?.count, 0)
        XCTAssertNil(AXAttributes.elements(["unexpected value"] as NSArray))
        XCTAssertNil(AXAttributes.elements("unexpected value" as NSString))
        XCTAssertNil(AXAttributes.elements(nil))
    }
}
