import AppKit
import Combine

@MainActor
final class MenuBarManager {
    private let store: SettingsStore
    private let reader = BadgeReader()
    private var managed: [ManagedItem] = []
    private var dockBadges: [String: String] = [:]
    private var titleBadges: [String: String] = [:]
    private(set) var hasAccess = false
    private var refreshTimer: Timer?
    private var animationTimer: Timer?
    private var phase = 0
    private var cancellables = Set<AnyCancellable>()
    private var lastLayout: [String] = []
    private lazy var titleObserver = TitleObserver { [weak self] in self?.refresh() }
    /// Bundle identifier by pid. Kept from launch notifications because querying
    /// LaunchServices on every tick is the costliest thing this app would otherwise do.
    private var running: [pid_t: String] = [:]

    /// Set by the app delegate so right-click menus can open Settings.
    var openSettings: (() -> Void)?

    init(store: SettingsStore) {
        self.store = store

        store.changed
            .debounce(for: .milliseconds(60), scheduler: RunLoop.main)
            .sink { [weak self] in self?.apply() }
            .store(in: &cancellables)

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateRunning()
                    self?.refresh()
                }
            }
        }

        updateRunning()
        apply()
    }

    // MARK: - Reconcile

    func apply() {
        let layout = enabledItems.map { "\($0.id)|\($0.bundleIdentifier)" }
        if layout != lastLayout {
            rebuild()
            lastLayout = layout
        } else {
            for m in managed {
                if let fresh = store.data.items.first(where: { $0.id == m.config.id }) {
                    m.config = fresh
                }
                // Settings such as icon size change the drawing without changing the item.
                m.drawn = nil
            }
        }
        restartTimers()
        refresh()
    }

    private var enabledItems: [MenuBarItem] {
        store.data.items.filter(\.enabled)
    }

    private func rebuild() {
        for m in managed {
            NSStatusBar.system.removeStatusItem(m.statusItem)
        }
        managed = []

        // macOS inserts each new status item to the left of the previous one, so build
        // back-to-front to end up with the same order as the settings list.
        for config in enabledItems.reversed() {
            let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            let m = ManagedItem(config: config, statusItem: statusItem, manager: self)
            statusItem.button?.target = m
            statusItem.button?.action = #selector(ManagedItem.clicked(_:))
            statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            statusItem.button?.imagePosition = .imageOnly
            managed.insert(m, at: 0)
        }
    }

    private func restartTimers() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: store.data.refreshRate.interval,
                                            repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }

        animationTimer?.invalidate()
        guard store.data.unreadAnimation != .none else { return }
        animationTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.phase += 1
                self.redraw()
            }
        }
    }

    // MARK: - Refresh

    private func updateRunning() {
        running = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier { running[app.processIdentifier] = id }
        }
    }

    func refresh() {
        let titleCandidates = Set(enabledItems.filter(\.detection.readsTitle).map(\.bundleIdentifier))
        titleObserver.watch(Set(running.filter { titleCandidates.contains($0.value) }.keys))
        reader.read(titleCandidates: titleCandidates) { [weak self] snapshot in
            guard let self else { return }
            let changed = snapshot.dock != self.dockBadges
                || snapshot.titles != self.titleBadges
                || snapshot.hasAccess != self.hasAccess
            self.dockBadges = snapshot.dock
            self.titleBadges = snapshot.titles
            self.hasAccess = snapshot.hasAccess
            if changed {
                Log.debug("access=\(snapshot.hasAccess) dock=\(snapshot.dock) titles=\(snapshot.titles)")
                // Recorded so `defaults read com.local.badges diagnostics` reports the state of
                // the real app process. Running the binary from a terminal is misleading: TCC
                // attributes those calls to the terminal, which may have its own grant.
                UserDefaults.standard.set(
                    "access=\(snapshot.hasAccess) dock=\(snapshot.dock.count) titles=\(snapshot.titles.count) items=\(self.managed.count)",
                    forKey: "diagnostics"
                )
            }
            self.redraw()
        }
    }

    /// Resolves an app's unread count through whichever source its `DetectionMode` allows.
    /// `.auto` prefers the Dock badge and falls back to the window title, which is what makes
    /// title-only apps like Signal work without being configured.
    private func badge(for config: MenuBarItem) -> String? {
        let mode = config.detection
        if mode.readsDock,
           let dock = dockBadges[config.bundleIdentifier] ?? dockBadges["name:" + config.name] {
            return dock
        }
        if mode.readsTitle { return titleBadges[config.bundleIdentifier] }
        return nil
    }

    private func redraw() {
        let settings = store.data
        let runningIDs = Set(running.values)
        for m in managed {
            let config = m.config
            let badge = self.badge(for: config)
            let running = runningIDs.contains(config.bundleIdentifier)

            var hidden = false
            var dimmed = false

            if !running {
                switch settings.whenNotRunning {
                case .alwaysShow: break
                case .dim: dimmed = true
                case .hide: hidden = true
                }
            }
            if badge == nil {
                switch settings.whenNoUnread {
                case .alwaysShow: break
                case .dim: dimmed = true
                case .hide: hidden = true
                }
            }

            let options = IconRenderer.Options(
                size: settings.iconSize.points,
                badge: badge,
                dimmed: dimmed,
                animation: settings.unreadAnimation,
                phase: phase
            )
            let state = DrawnState(hidden: hidden, options: options)
            // Every assignment makes AppKit re-render and re-snapshot the status item, so
            // only touch it when what it shows actually changed.
            guard state != m.drawn else { continue }
            m.drawn = state

            if m.statusItem.isVisible == hidden { m.statusItem.isVisible = !hidden }
            guard !hidden else { continue }

            let image = IconRenderer.statusImage(for: config, options: options)
            m.statusItem.button?.image = image
            m.statusItem.button?.toolTip = badge.map { "\(config.name) — \($0)" } ?? config.name
            Log.debug("draw \(config.name): badge=\(badge ?? "nil") dimmed=\(dimmed) size=\(image.size) visible=\(m.statusItem.isVisible)")
        }
    }

    // MARK: - Actions

    fileprivate func handleClick(_ m: ManagedItem, event: NSEvent?) {
        let isRightClick = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)
        if isRightClick {
            showMenu(for: m)
        } else {
            activate(m.config)
        }
    }

    private func activate(_ config: MenuBarItem) {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: config.bundleIdentifier)

        guard let app = running.first else {
            guard let url = config.url else { return }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg)
            return
        }

        switch store.data.clickBehavior {
        case .showOnly:
            app.unhide()
            app.activate(options: [.activateAllWindows])
        case .showOrHide:
            if app.isActive {
                app.hide()
            } else {
                app.unhide()
                app.activate(options: [.activateAllWindows])
            }
        case .showAndHideOthers:
            app.unhide()
            app.activate(options: [.activateAllWindows])
            for other in NSWorkspace.shared.runningApplications
            where other.activationPolicy == .regular
                && other.processIdentifier != app.processIdentifier
                && other.bundleIdentifier != Bundle.main.bundleIdentifier {
                other.hide()
            }
        }
    }

    private func showMenu(for m: ManagedItem) {
        let config = m.config
        let menu = NSMenu()

        let badgeText = badge(for: config)
        let header = NSMenuItem(title: badgeText.map { "\(config.name) — \($0) unread" } ?? config.name,
                                action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let open = NSMenuItem(title: config.isRunning ? "Bring to Front" : "Launch \(config.name)",
                              action: #selector(ManagedItem.openApp), keyEquivalent: "")
        open.target = m
        menu.addItem(open)

        if config.isRunning {
            let quit = NSMenuItem(title: "Quit \(config.name)", action: #selector(ManagedItem.quitApp),
                                  keyEquivalent: "")
            quit.target = m
            menu.addItem(quit)
        }

        menu.addItem(.separator())
        let hideItem = NSMenuItem(title: "Remove from Menu Bar", action: #selector(ManagedItem.disableSelf),
                                  keyEquivalent: "")
        hideItem.target = m
        menu.addItem(hideItem)

        let settings = NSMenuItem(title: "Badges Settings…", action: #selector(ManagedItem.showSettings),
                                  keyEquivalent: ",")
        settings.target = m
        menu.addItem(settings)

        menu.addItem(.separator())
        let quitSelf = NSMenuItem(title: "Quit Badges", action: #selector(NSApplication.terminate(_:)),
                                  keyEquivalent: "q")
        quitSelf.target = NSApp
        menu.addItem(quitSelf)

        m.statusItem.menu = menu
        m.statusItem.button?.performClick(nil)
        m.statusItem.menu = nil
    }

    fileprivate func openApp(_ config: MenuBarItem) { activate(config) }

    fileprivate func quitApp(_ config: MenuBarItem) {
        NSRunningApplication.runningApplications(withBundleIdentifier: config.bundleIdentifier)
            .forEach { $0.terminate() }
    }

    fileprivate func disable(_ config: MenuBarItem) {
        store.setEnabled(false, for: config.id)
    }

    fileprivate func requestSettings() { openSettings?() }
}

// MARK: - Per-item controller

struct DrawnState: Equatable {
    var hidden: Bool
    var size: CGFloat = 0
    var badge: String?
    var dimmed = false
    var animation: ActivityAnimation = .none
    /// Only meaningful while a badge is animating, so a still icon never differs by phase.
    var phase = 0

    init(hidden: Bool, options: IconRenderer.Options) {
        self.hidden = hidden
        guard !hidden else { return }
        size = options.size
        badge = options.badge
        dimmed = options.dimmed
        animation = options.animation
        phase = options.badge != nil && options.animation != .none ? options.phase : 0
    }
}

@MainActor
private final class ManagedItem: NSObject {
    var config: MenuBarItem
    var drawn: DrawnState?
    let statusItem: NSStatusItem
    private weak var manager: MenuBarManager?

    init(config: MenuBarItem, statusItem: NSStatusItem, manager: MenuBarManager) {
        self.config = config
        self.statusItem = statusItem
        self.manager = manager
    }

    @objc func clicked(_ sender: Any?) {
        manager?.handleClick(self, event: NSApp.currentEvent)
    }

    @objc func openApp() { manager?.openApp(config) }
    @objc func quitApp() { manager?.quitApp(config) }
    @objc func disableSelf() { manager?.disable(config) }
    @objc func showSettings() { manager?.requestSettings() }
}
