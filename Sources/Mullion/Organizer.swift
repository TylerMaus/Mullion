import AppKit
import Combine

@MainActor
protocol WindowManaging: AnyObject {
    var gap: CGFloat { get set }
    var isTrusted: Bool { get }
    func requestAccess()
    func setEdgeSnapping(_ enabled: Bool)
    func displays() -> [DisplayInfo]
    func windows() -> [DesktopWindow]
    func focusedWindow() -> DesktopWindow?
    func perform(_ action: TileAction, windowID: String?) throws
    func move(windowID: String, to frame: CGRect) throws
    func raise(windowID: String)
}
extension WindowService: WindowManaging {}

enum SectionPage: String, CaseIterable, Identifiable {
    case snap = "Snap windows"
    case profiles = "Profiles"
    case cleanup = "Clean up"
    case shortcuts = "Shortcuts"
    case settings = "Settings"

    var id: Self { self }
    var icon: String {
        switch self {
        case .snap: "rectangle.split.2x1"
        case .profiles: "square.stack"
        case .cleanup: "sparkles"
        case .shortcuts: "keyboard"
        case .settings: "gearshape"
        }
    }
}

enum EditorAction: Identifiable {
    case create, rename(WorkspaceProfile), replace(WorkspaceProfile), access

    var id: String {
        switch self {
        case .create: "Save profile"
        case .rename: "Rename profile"
        case .replace: "Update layout"
        case .access: "Window access"
        }
    }
}

struct Notice: Identifiable {
    let id = UUID()
    let message: String
    let warning: Bool
}

@MainActor
final class Organizer: ObservableObject {
    let service: WindowManaging
    let store: ProfileStore
    let shortcuts: ShortcutManager
    let cleanup: AppCleanup
    private let defaults: UserDefaults
    private var subscriptions = Set<AnyCancellable>()

    @Published var page = SectionPage.snap
    @Published var editor: EditorAction?
    @Published var notice: Notice?
    @Published private(set) var trusted = false
    @Published private(set) var windows: [DesktopWindow] = []
    @Published private(set) var displays: [DisplayInfo] = []
    @Published var selection: String?
    @Published private(set) var undo: [WindowPlacement] = []
    @Published var gap: Int {
        didSet {
            defaults.set(gap, forKey: "windowGap")
            service.gap = CGFloat(gap)
        }
    }
    @Published var edgeSnapping: Bool {
        didSet {
            defaults.set(edgeSnapping, forKey: "edgeSnapping")
            service.setEdgeSnapping(trusted && edgeSnapping)
        }
    }
    @Published var dismissAfterAction: Bool {
        didSet { defaults.set(!dismissAfterAction, forKey: "stayOpen") }
    }
    var openOrganizer: (() -> Void)?
    var closeOrganizer: (() -> Void)?
    var showHUD: ((Notice) -> Bool)?

    var target: DesktopWindow? { windows.first { $0.id == selection } }

    init(service: WindowManaging, store: ProfileStore, defaults: UserDefaults = .standard, cleanup: AppCleanup? = nil) {
        self.cleanup = cleanup ?? AppCleanup()
        self.service = service
        self.store = store
        self.defaults = defaults
        shortcuts = ShortcutManager(defaults: defaults)
        gap = min(24, max(0, defaults.integer(forKey: "windowGap")))
        edgeSnapping = defaults.bool(forKey: "edgeSnapping")
        dismissAfterAction = !defaults.bool(forKey: "stayOpen")
        service.gap = CGFloat(gap)
        store.objectWillChange.merge(with: shortcuts.objectWillChange)
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &subscriptions)
    }

    func start() {
        cleanup.start()
        shortcuts.onTrigger = { [weak self] in self?.run($0) }
        shortcuts.start(profileIDs: store.profiles.map(\.id))
        store.$profiles.dropFirst().map { $0.map(\.id) }.sink { [weak self] ids in
            self?.shortcuts.updateProfiles(ids)
        }.store(in: &subscriptions)
        checkAccess()
    }

    func checkAccess() {
        let allowed = service.isTrusted
        guard trusted != allowed else { return }
        trusted = allowed
        service.setEdgeSnapping(trusted && edgeSnapping)
        if trusted, case .access = editor { editor = nil }
        refreshWindows()
    }

    /// Prompt once for this installation. Never prompt again on a timer or
    /// grant access on the user's behalf.
    func requestInitialAccess(for bundle: URL) {
        guard bundle.pathExtension == "app" else { return }
        let key = "accessibilityRequestPath"
        guard defaults.string(forKey: key) != bundle.path else { return }
        defaults.set(bundle.path, forKey: key)
        if !service.isTrusted { service.requestAccess() }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
           NSWorkspace.shared.open(url) { return }
        service.requestAccess()
    }

    func refreshWindows(keepingSelection: Bool = false) {
        displays = service.displays()
        windows = trusted ? service.windows() : []
        if keepingSelection, target != nil { return }
        let focused = windows.isEmpty ? nil : service.focusedWindow()?.id
        selection = windows.first(where: { $0.id == focused })?.id ?? windows.first?.id
    }

    func inform(_ message: String, warning: Bool = false) {
        let next = Notice(message: message, warning: warning)
        if showHUD?(next) == true { return }
        notice = next
        DispatchQueue.main.asyncAfter(deadline: .now() + (warning ? 6 : 3.5)) { [weak self] in
            if self?.notice?.id == next.id { self?.notice = nil }
        }
    }

    @discardableResult
    private func requireAccess() -> Bool {
        checkAccess()
        guard !trusted else { return true }
        openOrganizer?()
        editor = .access
        return false
    }

    func prepare(_ action: EditorAction) {
        switch action {
        case .access, .rename: break
        case .create, .replace:
            guard requireAccess() else { return }
            refreshWindows(keepingSelection: true)
        }
        editor = action
    }

    /// Menu and global shortcuts operate on the front window. The organizer
    /// itself has a window picker, so an explicit click targets that selection.
    func run(_ command: ShortcutCommand) {
        switch command {
        case .showOrganizer: openOrganizer?()
        case .hideOthers: inform(cleanup.hideOthers())
        case .arrangeAll: arrange(.grid)
        case .undoArrangement: undoArrangement()
        case .tile(let action): tile(action, fromPicker: false)
        case .profile(let id):
            if let profile = store.profiles.first(where: { $0.id == id }) { apply(profile) }
        }
    }

    func tile(_ action: TileAction, fromPicker: Bool = true) {
        guard requireAccess() else { return }
        guard !fromPicker || target != nil else {
            inform("Open a regular window on this desktop, then refresh the list.", warning: true)
            return
        }
        do {
            try service.perform(action, windowID: fromPicker ? selection : nil)
            if fromPicker, dismissAfterAction, let selection {
                service.raise(windowID: selection)
                closeOrganizer?()
            } else if fromPicker {
                refreshWindows(keepingSelection: true)
            }
        } catch {
            inform(error.localizedDescription, warning: true)
            if fromPicker { refreshWindows(keepingSelection: true) }
        }
    }

    func arrange(_ layout: Arrangement) {
        guard requireAccess() else { return }
        refreshWindows(keepingSelection: true)
        guard !windows.isEmpty else {
            inform("There are no visible windows to arrange.", warning: true)
            return
        }
        move(layout.placements(windows: windows, displays: displays, gap: CGFloat(gap)),
             total: windows.count, verb: "Arranged")
    }

    func apply(_ profile: WorkspaceProfile) {
        guard requireAccess() else { return }
        refreshWindows(keepingSelection: true)
        let placements = profile.placements(windows: windows, displays: displays)
        guard !placements.isEmpty else {
            inform("Open the windows for “\(profile.name)” on this desktop and apply again.", warning: true)
            return
        }
        move(placements, total: profile.windows.count, verb: "Restored")
    }

    func undoArrangement() {
        guard requireAccess() else { return }
        guard !undo.isEmpty else {
            inform("There’s no arrangement to undo.", warning: true)
            return
        }
        refreshWindows(keepingSelection: true)
        let available = Set(windows.map(\.id))
        let targets = undo.filter { item in
            available.contains(item.windowID) && displays.contains { $0.visibleFrame.intersects(item.frame) }
        }
        move(targets, total: undo.count, verb: "Restored", undoing: true)
    }

    private func move(_ placements: [WindowPlacement], total: Int, verb: String, undoing: Bool = false) {
        var originals = [WindowPlacement]()
        var completed = Set<String>()
        for item in placements {
            guard let window = windows.first(where: { $0.id == item.windowID }) else { continue }
            do {
                if window.frame != item.frame {
                    try service.move(windowID: item.windowID, to: item.frame)
                    originals.append(WindowPlacement(windowID: window.id, frame: window.frame))
                }
                completed.insert(window.id)
            } catch { continue }
        }
        if undoing {
            // Leave unavailable windows for a future retry, e.g. when an app is unhidden.
            undo.removeAll { completed.contains($0.windowID) }
        } else if !originals.isEmpty {
            undo = originals
        }
        let partial = completed.count < total
        if dismissAfterAction && !partial { closeOrganizer?() }
        let noun = total == 1 ? "window" : "windows"
        let result = partial
            ? "\(verb) \(completed.count) of \(total) \(noun). Some were unavailable or couldn’t be moved."
            : "\(verb) \(total) \(noun)."
        inform(result, warning: partial)
    }
}
