import AppKit
import ApplicationServices

/// Pushes window-title changes through Accessibility notifications, so title counts update
/// the moment they change instead of on the next poll.
///
/// The Dock posts no notification when a tile's badge changes, so Dock badges still poll.
@MainActor
final class TitleObserver {
    private static let notifications = [
        kAXTitleChangedNotification,
        kAXMainWindowChangedNotification,
        kAXWindowCreatedNotification,
    ]

    private var observers: [pid_t: AXObserver] = [:]
    private var pendingChange = false
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    /// Reconciles observers with `pids`. Cheap enough to call on every poll, which also retries
    /// apps that weren't Accessibility-ready at launch.
    func watch(_ pids: Set<pid_t>) {
        for pid in observers.keys where !pids.contains(pid) {
            remove(pid)
        }
        for pid in pids where observers[pid] == nil {
            add(pid)
        }
    }

    private func add(_ pid: pid_t) {
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let owner = Unmanaged<TitleObserver>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { owner.scheduleChange() }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let observer = created else { return }

        let app = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let registered = Self.notifications.map {
            AXObserverAddNotification(observer, app, $0 as CFString, refcon) == .success
        }
        guard registered.first == true else { return }

        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer
    }

    private func remove(_ pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    /// Apps can retitle several windows in one burst. Collapse that into one read.
    private func scheduleChange() {
        guard !pendingChange else { return }
        pendingChange = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingChange = false
                self.onChange()
            }
        }
    }
}
