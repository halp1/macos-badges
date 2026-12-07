import Foundation

/// Gathers both unread-count sources off the main thread and hands back one snapshot.
///
/// Each source is independent — see `DockBadgeReader` and `WindowTitleReader` — and which
/// of the two a given app's count comes from is decided later, by its `DetectionMode`.
@MainActor
final class BadgeReader {
    private let queue = DispatchQueue(label: "com.local.badges.read", qos: .utility)
    private let readSnapshot: @Sendable (Set<String>) -> Snapshot
    private var isReading = false
    private var pending: (candidates: Set<String>, completion: (Snapshot) -> Void)?

    init(readSnapshot: @escaping @Sendable (Set<String>) -> Snapshot = { titleCandidates in
        let dock = DockBadgeReader.snapshot()
        let titles = WindowTitleReader.counts(for: titleCandidates)
        return Snapshot(dock: dock.badges, titles: titles, hasAccess: dock.hasAccess)
    }) {
        self.readSnapshot = readSnapshot
    }

    struct Snapshot {
        /// Dock badges, keyed by bundle identifier plus `name:<Dock title>` fallback entries.
        var dock: [String: String] = [:]
        /// Window-title counts, keyed by bundle identifier.
        var titles: [String: String] = [:]
        /// True when the Dock actually answered — the only trustworthy access signal.
        var hasAccess = false
    }

    /// Window titles are only read for `titleCandidates`, so apps set to Dock-only detection
    /// cost nothing.
    func read(titleCandidates: Set<String>, _ completion: @escaping (Snapshot) -> Void) {
        if isReading {
            // A slow Accessibility call can span many timer ticks. Keep only the latest request.
            pending = (titleCandidates, completion)
            return
        }
        isReading = true
        queue.async { [readSnapshot] in
            let snapshot = readSnapshot(titleCandidates)
            DispatchQueue.main.async {
                self.isReading = false
                if let next = self.pending {
                    self.pending = nil
                    self.read(titleCandidates: next.candidates, next.completion)
                }
                completion(snapshot)
            }
        }
    }
}
