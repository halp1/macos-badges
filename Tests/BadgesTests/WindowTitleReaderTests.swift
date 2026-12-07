import ApplicationServices
import XCTest
@testable import Badges

final class WindowTitleReaderTests: XCTestCase {
    private let app = AXUIElementCreateApplication(1)
    private let main = AXUIElementCreateApplication(2)
    private let other = AXUIElementCreateApplication(3)

    func testMainWindowCountDoesNotRequireReadingOtherWindows() {
        let count = WindowTitleReader.count(of: app) { element, attribute in
            switch attribute {
            case kAXMainWindowAttribute: return main
            case kAXTitleAttribute where CFEqual(element, main): return "Signal (3)" as NSString
            default:
                XCTFail("Unexpected Accessibility request for \(attribute)")
                return nil
            }
        }
        XCTAssertEqual(count, "3")
    }

    func testUnreadableMainWindowFallsBackWithoutReadingItAgain() {
        var mainTitleReads = 0
        let duplicateMain = AXUIElementCreateApplication(2)
        let count = WindowTitleReader.count(of: app) { element, attribute in
            switch attribute {
            case kAXMainWindowAttribute: return main
            case kAXWindowsAttribute: return [duplicateMain, other] as NSArray
            case kAXTitleAttribute where CFEqual(element, main):
                mainTitleReads += 1
                return nil
            case kAXTitleAttribute where CFEqual(element, other): return "Signal (4)" as NSString
            default:
                XCTFail("Unexpected Accessibility request for \(attribute)")
                return nil
            }
        }
        XCTAssertEqual(count, "4")
        XCTAssertEqual(mainTitleReads, 1)
    }

    func testMainWindowZeroClearsCountEvenWhenAnotherWindowHasANumber() {
        let count = WindowTitleReader.count(of: app) { element, attribute in
            switch attribute {
            case kAXMainWindowAttribute: return main
            case kAXWindowsAttribute: return [other] as NSArray
            case kAXTitleAttribute where CFEqual(element, main): return "Signal (0)" as NSString
            case kAXTitleAttribute where CFEqual(element, other): return "Thread (12)" as NSString
            default:
                XCTFail("Unexpected Accessibility request for \(attribute)")
                return nil
            }
        }
        XCTAssertNil(count)
    }
}
