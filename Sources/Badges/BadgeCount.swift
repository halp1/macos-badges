import Foundation

enum BadgeCount {
    // Unicode decimal digits, optionally grouped in thousands.
    static let pattern = #"(?:\d{1,3}(?:[,\u066C\u00A0\u202F]\d{3})+|\d+)"#
    private static let wholeCount = try! NSRegularExpression(pattern: #"\A"# + pattern + #"\z"#)

    static func decimalDigits(from label: String) -> String? {
        guard wholeCount.firstMatch(in: label, range: NSRange(label.startIndex..., in: label)) != nil else {
            return nil
        }
        let digits = label.compactMap { $0.wholeNumberValue.map(String.init) }.joined()
        let significant = digits.drop(while: { $0 == "0" })
        return significant.isEmpty ? "0" : String(significant)
    }
}
