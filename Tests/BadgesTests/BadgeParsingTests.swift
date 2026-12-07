import XCTest
@testable import Badges

final class BadgeParsingTests: XCTestCase {
    func testWindowTitleCounts() {
        let cases: [(String, String?)] = [
            ("(3) Signal", "3"),
            ("Signal (3)", "3"),
            ("Inbox (1,204)", "1204"),
            ("Inbox (١٬٢٠٤)", "1204"),
            ("Inbox (1\u{202F}204)", "1204"),
            ("Signal (０３)", "3"),
            ("Signal (0)", nil),
            ("Signal (٠)", nil),
            ("Signal", nil),
            ("", nil),
            ("Inbox (1,2)", nil),
            ("Inbox (3,)", nil),
            ("Inbox (100000000000000000000)", "100000000000000000000"),
        ]
        for (title, expected) in cases {
            XCTAssertEqual(WindowTitleReader.extractCount(from: title), expected, title.debugDescription)
        }
    }

    func testDockLabelsWithoutUnreadActivityAreIgnored() {
        let cases: [(String?, String?)] = [
            (nil, nil),
            ("", nil),
            (" \t\n", nil),
            ("0", nil),
            (" ٠٠ ", nil),
            (" 99+ ", "99+"),
            ("\u{2022}", "\u{2022}"),
            ("New", "New"),
        ]
        for (raw, expected) in cases {
            XCTAssertEqual(DockBadgeReader.badgeLabel(raw), expected, String(reflecting: raw))
        }
    }

    func testDockDisplayFormatsCountsAndKeepsStatusLabels() {
        let cases = [
            ("99+", "99+"),
            ("\u{2022}", ""),
            ("\u{25CF}", ""),
            (" ٠٣ ", "3"),
            ("٩٩+", "99+"),
            ("9+", "9+"),
            ("١٠٠", "99+"),
            ("1,204", "99+"),
            ("100000000000000000000", "99+"),
            ("Paused", "Paus"),
        ]
        for (raw, expected) in cases {
            XCTAssertEqual(IconRenderer.normalize(raw), expected, raw.debugDescription)
        }
    }
}
