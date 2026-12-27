import AppKit
import Combine

/// The cleanup service only issues normal requests to regular foreground apps.
protocol ManagedApp: AnyObject {
    var identity: AnyHashable { get }
    var processIdentifier: pid_t { get }
    var localizedName: String? { get }
    var bundleIdentifier: String? { get }
    var activationPolicy: NSApplication.ActivationPolicy { get }
    var icon: NSImage? { get }
    var isTerminated: Bool { get }
    var isHidden: Bool { get }
    func hide() -> Bool
    func unhide() -> Bool
    func terminate() -> Bool
}

extension NSRunningApplication: ManagedApp {
    var identity: AnyHashable { self }
}

extension ManagedApp {
    var eligibleForCleanup: Bool {
        activationPolicy == .regular && !isTerminated && processIdentifier != ProcessInfo.processInfo.processIdentifier
    }
}

/// Keep the running application object. A stale selection must never target a
/// newer process that happens to have inherited a previously selected PID.
struct AppEntry: Identifiable {
    let app: any ManagedApp
    let name: String
    let hidden: Bool
    var id: pid_t { app.processIdentifier }
    var canQuit: Bool { app.eligibleForCleanup && app.bundleIdentifier != "com.apple.finder" }

    init(_ app: any ManagedApp) {
        self.app = app
        name = app.localizedName ?? app.bundleIdentifier ?? "Application"
        hidden = app.isHidden
    }
}

@MainActor
final class AppCleanup: ObservableObject {
    @Published private(set) var apps = [AppEntry]()
    @Published private(set) var hiddenByMullion = [any ManagedApp]()
    @Published var keep: pid_t?
    private var observations = Set<AnyCancellable>()

    private let runningApps: () -> [any ManagedApp]

    init(runningApps: @escaping () -> [any ManagedApp] = { NSWorkspace.shared.runningApplications }) {
        self.runningApps = runningApps
    }

    func start() {
        let workspace = NSWorkspace.shared
        observeFocus(workspace.frontmostApplication)
        let center = workspace.notificationCenter
        center.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] note in
                self?.observeFocus(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
            }
            .store(in: &observations)
        let changes = [NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
                       NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
        Publishers.MergeMany(changes.map { center.publisher(for: $0) })
            .debounce(for: .milliseconds(180), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &observations)
        refresh()
    }

    private func observeFocus(_ app: NSRunningApplication?) {
        guard let app, app.eligibleForCleanup else { return }
        keep = app.processIdentifier
    }

    func refresh() {
        apps = runningApps()
            .filter(\.eligibleForCleanup)
            .map(AppEntry.init)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        hiddenByMullion.removeAll { $0.isTerminated || !$0.isHidden }
        if !apps.contains(where: { $0.id == keep && !$0.hidden }) { keep = nil }
    }

    func hideOthers() -> String {
        refresh()
        guard let keep, let chosen = apps.first(where: { $0.id == keep }) else {
            return "Select an app to keep visible in Clean Up."
        }
        let others = apps.filter { $0.id != chosen.id && !$0.hidden }
        guard !others.isEmpty else { return "There are no other visible apps." }
        return hide(others)
    }

    func hide(_ entries: [AppEntry]) -> String {
        var count = 0
        for entry in entries where entry.app.eligibleForCleanup && !entry.app.isHidden {
            if entry.app.hide() {
                if !hiddenByMullion.contains(where: { $0.identity == entry.app.identity }) { hiddenByMullion.append(entry.app) }
                count += 1
            }
        }
        return count == 0 ? "No apps could be hidden." : "Hid \(count) \(count == 1 ? "app" : "apps")."
    }

    func show(_ entries: [any ManagedApp]) {
        for app in entries where app.eligibleForCleanup && app.isHidden { _ = app.unhide() }
    }

    /// Called only after the user confirms the list in the organizer.
    func requestQuit(_ entries: [AppEntry]) -> String {
        let accepted = entries.filter { $0.canQuit && $0.app.terminate() }.count
        return accepted == 0 ? "No app accepted the quit request." :
            "Asked \(accepted) \(accepted == 1 ? "app" : "apps") to quit. Check for save prompts."
    }
}
