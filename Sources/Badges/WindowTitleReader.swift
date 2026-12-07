import AppKit
import ApplicationServices

/// Reads unread counts out of an app's window title.
///
/// Some apps never badge their Dock tile and only ever put the count in the title bar —
/// Signal renders `Signal (1)`. Titles come from the same Accessibility API the Dock
/// reader already needs, so this costs no extra permission.
enum WindowTitleReader {
    /// A parenthesised count anywhere in the title: `Signal (1)`, `(12) Slack`,
    /// `Inbox (1,204) — Mail`.
    private static let pattern = try! NSRegularExpression(pattern: #"\(("# + BadgeCount.pattern + #")\)"#)

    static func counts(for bundleIdentifiers: Set<String>) -> [String: String] {
        var out: [String: String] = [:]
        for id in bundleIdentifiers {
            if let count = count(forBundleIdentifier: id) { out[id] = count }
        }
        return out
    }

    static func count(forBundleIdentifier id: String) -> String? {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
            if let count = count(of: AXUIElementCreateApplication(app.processIdentifier)) { return count }
        }
        return nil
    }

    static func count(of app: AXUIElement,
                      read: (AXUIElement, String) -> CFTypeRef? = AXAttributes.attribute) -> String? {
        var count: String?
        visitTitles(of: app, read: read) { title in
            count = parenthesizedCount(in: title)
            return count != nil
        }
        return count == "0" ? nil : count
    }

    /// Every window title the app currently shows — what `--dump-titles` reports, so an app
    /// can be checked before its detection mode is switched over.
    static func titles(forBundleIdentifier id: String) -> [String] {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).flatMap {
            titles(of: AXUIElementCreateApplication($0.processIdentifier))
        }
    }

    static func extractCount(from title: String) -> String? {
        let count = parenthesizedCount(in: title)
        return count == "0" ? nil : count
    }

    private static func parenthesizedCount(in title: String) -> String? {
        let whole = NSRange(title.startIndex..., in: title)
        guard let match = pattern.firstMatch(in: title, range: whole),
              let digits = Range(match.range(at: 1), in: title) else { return nil }
        return BadgeCount.decimalDigits(from: String(title[digits]))
    }

    private static func titles(of app: AXUIElement) -> [String] {
        var titles: [String] = []
        visitTitles(of: app, read: AXAttributes.attribute) {
            titles.append($0)
            return false
        }
        return titles
    }

    /// Read the main window first. The visitor returns true once it has the title it needs.
    private static func visitTitles(of app: AXUIElement,
                                    read: (AXUIElement, String) -> CFTypeRef?,
                                    _ visit: (String) -> Bool) {
        let main = AXAttributes.element(read(app, kAXMainWindowAttribute as String))
        if let main, let title = read(main, kAXTitleAttribute as String) as? String, visit(title) {
            return
        }
        guard let windows = AXAttributes.elements(read(app, kAXWindowsAttribute as String)) else { return }
        for window in windows {
            if let main, CFEqual(main, window) { continue }
            if let title = read(window, kAXTitleAttribute as String) as? String, visit(title) { return }
        }
    }
}
