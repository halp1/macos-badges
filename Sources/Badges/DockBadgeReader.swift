import AppKit
import ApplicationServices

/// Reads unread badge labels out of the Dock using the Accessibility API.
///
/// Dock tiles expose their badge text as the (undocumented but stable) `AXStatusLabel`
/// attribute, and the app they represent through `AXURL`. That is the only public way to
/// observe another app's badge, so Accessibility permission is required.
enum DockBadgeReader {
    /// `AXIsProcessTrusted()` is latched at process start: a process that launched before
    /// the user granted access keeps reporting `false` for its whole lifetime. So trust is
    /// determined functionally — by trying a real Accessibility read on the Dock — and the
    /// flag is only a fast path.
    static var hasAccess: Bool { hasAccess(isTrusted: AXIsProcessTrusted(), probeDock: canReadDock) }

    static func hasAccess(isTrusted: Bool, probeDock: () -> Bool) -> Bool {
        isTrusted || probeDock()
    }

    static var isTrustedFlag: Bool { AXIsProcessTrusted() }

    static func canReadDock() -> Bool {
        guard let dock = dockElement() else { return false }
        return AXAttributes.elements(AXAttributes.attribute(dock, kAXChildrenAttribute as String)) != nil
    }

    static func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    private static func dockElement() -> AXUIElement? {
        guard let dock = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        return AXUIElementCreateApplication(dock.processIdentifier)
    }

    typealias OpenApplication = (URL, NSWorkspace.OpenConfiguration,
                                 @escaping @Sendable (NSRunningApplication?, Error?) -> Void) -> Void

    /// Relaunches the app after Accessibility access was granted to a running process.
    @MainActor
    static func relaunchApp(
        open: OpenApplication = { url, config, completion in
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: completion)
        },
        terminate: @escaping @MainActor () -> Void = { NSApp.terminate(nil) },
        showError: @escaping @MainActor (Error) -> Void = { error in NSAlert(error: error).runModal() }
    ) {
        let url = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = true
        open(url, config) { application, error in
            DispatchQueue.main.async {
                guard application != nil, error == nil else {
                    showError(error ?? CocoaError(.fileReadUnknown, userInfo: [
                        NSLocalizedDescriptionKey: "Badges could not relaunch."
                    ]))
                    return
                }
                terminate()
            }
        }
    }

    /// `badges` is keyed by bundle identifier, plus `name:<Dock title>` entries as a
    /// fallback for apps whose bundle can't be resolved. `hasAccess` reports whether the
    /// Dock actually answered — the only trustworthy access signal.
    static func snapshot() -> (badges: [String: String], hasAccess: Bool) {
        guard let dock = dockElement(),
              let children = AXAttributes.elements(AXAttributes.attribute(dock, kAXChildrenAttribute as String))
        else { return ([:], false) }

        var out: [String: String] = [:]
        for child in children {
            walk(child, depth: 1, into: &out)
        }
        return (out, true)
    }

    static func scan() -> [String: String] { snapshot().badges }

    private static func walk(_ element: AXUIElement, depth: Int, into out: inout [String: String]) {
        guard depth <= 4 else { return }

        if let label = badgeLabel(AXAttributes.attribute(element, "AXStatusLabel") as? String) {
            if let url = AXAttributes.attribute(element, "AXURL") as? NSURL,
               let id = Bundle(url: url as URL)?.bundleIdentifier {
                out[id] = label
            }
            if let title = AXAttributes.attribute(element, kAXTitleAttribute as String) as? String {
                out["name:" + title] = label
            }
        }

        if let children = AXAttributes.elements(AXAttributes.attribute(element, kAXChildrenAttribute as String)) {
            for child in children {
                walk(child, depth: depth + 1, into: &out)
            }
        }
    }

    static func badgeLabel(_ raw: String?) -> String? {
        guard let label = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !label.isEmpty, BadgeCount.decimalDigits(from: label) != "0" else { return nil }
        return label
    }

    /// True when the app has a Dock tile at all — badges are unreadable otherwise.
    static func isInDock(bundleIdentifier: String) -> Bool {
        guard let persistent = UserDefaults(suiteName: "com.apple.dock")?
            .array(forKey: "persistent-apps") as? [[String: Any]] else { return false }
        for entry in persistent {
            guard let tile = entry["tile-data"] as? [String: Any] else { continue }
            if let id = tile["bundle-identifier"] as? String, id == bundleIdentifier { return true }
            if let fileData = tile["file-data"] as? [String: Any],
               let path = fileData["_CFURLString"] as? String,
               let bundle = Bundle(url: URL(fileURLWithPath: path.replacingOccurrences(of: "file://", with: ""))),
               bundle.bundleIdentifier == bundleIdentifier {
                return true
            }
        }
        return false
    }
}
