import AppKit
import ApplicationServices

/// Keep a history for each live AX window. A title change must not break Restore.
struct WindowHistory {
    private var frames: [CGRect] = []
    var previous: CGRect? { frames.last }

    mutating func record(_ frame: CGRect) {
        guard previous != frame else { return }
        frames.append(frame)
        if frames.count > 10 { frames.removeFirst() }
    }

    mutating func didRestore() { _ = frames.popLast() }
}

@MainActor
final class WindowService: NSObject {
    private final class Window {
        let id = UUID().uuidString
        let app: NSRunningApplication
        let element: AXUIElement
        var history = WindowHistory()

        init(app: NSRunningApplication, element: AXUIElement) {
            self.app = app
            self.element = element
        }

        func model(_ snapshot: WindowSnapshot, display: DisplayInfo) -> DesktopWindow {
            let identifier = app.bundleIdentifier ?? app.executableURL?.path ?? "pid.\(app.processIdentifier)"
            return DesktopWindow(id: id, pid: app.processIdentifier, bundleID: identifier,
                                 appName: app.localizedName ?? identifier, title: snapshot.title,
                                 frame: snapshot.frame, displayID: display.id)
        }
    }

    var gap: CGFloat = 0
    var isTrusted: Bool { AXIsProcessTrusted() }
    private var edgeMonitor: EdgeSnapMonitor?
    private var lastExternal: NSRunningApplication?
    private var tracked: [AXUIElement: Window] = [:]
    private let workspace = NSWorkspace.shared

    override init() {
        super.init()
        if let app = workspace.frontmostApplication, Self.eligible(app) { lastExternal = app }
        workspace.notificationCenter.addObserver(self, selector: #selector(activated),
                                                name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.notificationCenter.addObserver(self, selector: #selector(terminated),
                                                name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    }

    @objc private func activated(_ note: Notification) {
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           Self.eligible(app) { lastExternal = app }
    }

    @objc private func terminated(_ note: Notification) {
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            tracked = tracked.filter { $0.value.app != app }
        }
    }

    static func eligible(_ app: NSRunningApplication) -> Bool {
        app != .current && app.activationPolicy == .regular && !app.isTerminated && !app.isHidden
    }

    func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        // macOS registers the requesting bundle and presents its own consent UI.
        // Opening the Settings pane concurrently can show a stale list.
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func displays() -> [DisplayInfo] {
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else { return [] }
        return screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32,
                  !screen.visibleFrame.isEmpty else { return nil }
            return DisplayInfo(id: id, name: screen.localizedName,
                               frame: WindowGeometry.flip(screen.frame, primaryTop: top),
                               visibleFrame: WindowGeometry.flip(screen.visibleFrame, primaryTop: top))
        }
    }

    private func track(_ element: AXUIElement, app: NSRunningApplication) -> Window {
        if let existing = tracked[element], existing.app == app { return existing }
        let window = Window(app: app, element: element)
        tracked[element] = window
        return window
    }

    func windows() -> [DesktopWindow] {
        guard isTrusted else { return [] }
        let screens = displays()
        let visible = VisibleWindows()
        let pids = Set(visible.processIDs)
        var result: [(Int, DesktopWindow)] = []
        for app in workspace.runningApplications where pids.contains(app.processIdentifier) && Self.eligible(app) {
            let root = AXUIElementCreateApplication(app.processIdentifier).withTimeout()
            guard let elements = root.attribute(kAXWindowsAttribute) as? [AXUIElement] else { continue }
            let open = Set(elements)
            tracked = tracked.filter { $0.value.app != app || open.contains($0.key) }
            for element in elements {
                guard let snapshot = try? element.withTimeout().snapshot(),
                      let rank = visible.order(of: snapshot.frame, for: app.processIdentifier),
                      let display = WindowGeometry.display(for: snapshot.frame, in: screens) else { continue }
                result.append((rank, track(element, app: app).model(snapshot, display: display)))
            }
        }
        return result.sorted { $0.0 < $1.0 }.map(\.1)
    }

    private func resolve(_ id: String?) throws -> (Window, WindowSnapshot) {
        guard isTrusted else { throw WindowError.access }
        if let id {
            guard let window = tracked.values.first(where: { $0.id == id }),
                  Self.eligible(window.app) else { throw WindowError.unavailable }
            let current = try window.element.snapshot()
            guard VisibleWindows().order(of: current.frame, for: window.app.processIdentifier) != nil else {
                throw WindowError.unavailable
            }
            return (window, current)
        }

        // Stay on the fast path for hotkeys. When Mullion has focus, look behind
        // its own window and ensure the last active app is still on this Space.
        if let app = workspace.frontmostApplication, Self.eligible(app) {
            lastExternal = app
            let root = AXUIElementCreateApplication(app.processIdentifier).withTimeout()
            guard let element = root.element(kAXFocusedWindowAttribute) ?? root.element(kAXMainWindowAttribute)
            else { throw WindowError.noWindow }
            return (track(element, app: app), try element.snapshot())
        }

        let visible = VisibleWindows()
        let pids = visible.processIDs
        let first = pids.lazy.compactMap { NSRunningApplication(processIdentifier: $0) }.first(where: Self.eligible)
        let prior = lastExternal.flatMap { Self.eligible($0) && pids.contains($0.processIdentifier) ? $0 : nil }
        guard let app = prior ?? first else { throw WindowError.noWindow }
        let root = AXUIElementCreateApplication(app.processIdentifier).withTimeout()
        if let element = root.element(kAXFocusedWindowAttribute) ?? root.element(kAXMainWindowAttribute),
           let snapshot = try? element.snapshot(),
           visible.order(of: snapshot.frame, for: app.processIdentifier) != nil {
            return (track(element, app: app), snapshot)
        }
        guard let fallback = windows().first else { throw WindowError.noWindow }
        return try resolve(fallback.id)
    }

    func focusedWindow() -> DesktopWindow? {
        guard let (window, snapshot) = try? resolve(nil),
              let display = WindowGeometry.display(for: snapshot.frame, in: displays()) else { return nil }
        return window.model(snapshot, display: display)
    }

    func raise(windowID: String) {
        guard let (window, _) = try? resolve(windowID) else { return }
        window.app.activate(options: [])
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
    }

    func perform(_ action: TileAction, windowID: String? = nil) throws {
        let (window, current) = try resolve(windowID)
        let screens = displays()
        guard let screen = WindowGeometry.display(for: current.frame, in: screens) else { throw WindowError.noDisplay }
        let target: CGRect
        switch action {
        case .restore:
            guard let previous = window.history.previous else { throw WindowError.noHistory }
            // Do not strand a window on a disconnected monitor.
            if screens.contains(where: { $0.visibleFrame.intersects(previous) }) {
                target = previous
            } else {
                target = CGRect(origin: screen.visibleFrame.origin, size: previous.size)
            }
        case .nextDisplay, .previousDisplay:
            guard let frame = WindowGeometry.transferred(current.frame, from: screen, in: screens,
                                                         forward: action == .nextDisplay)
            else { throw WindowError.onlyDisplay }
            target = frame
        default:
            guard let frame = WindowGeometry.tiled(action, in: screen.visibleFrame, current: current.frame, gap: gap)
            else { throw WindowError.noDisplay }
            target = frame
        }
        try place(window, from: current.frame, to: target, action: action)
    }

    func move(windowID: String, to frame: CGRect) throws {
        let (window, current) = try resolve(windowID)
        try place(window, from: current.frame, to: frame)
    }

    private func place(_ window: Window, from current: CGRect, to target: CGRect,
                       action: TileAction? = nil, dragStart: CGRect? = nil) throws {
        let prior = dragStart ?? current
        if current != target {
            do {
                try window.element.place(from: current, to: target, action: action)
            } catch {
                // A partial move can still be undone if the resize was rejected.
                if action != .restore, let actual = try? window.element.snapshot().frame, actual != current {
                    window.history.record(prior)
                }
                throw error
            }
        }
        if action == .restore {
            window.history.didRestore()
        } else if prior != target {
            window.history.record(prior)
        }
    }

    func setEdgeSnapping(_ enabled: Bool) {
        if enabled && edgeMonitor == nil { edgeMonitor = EdgeSnapMonitor(service: self) }
        if !enabled {
            edgeMonitor?.stop()
            edgeMonitor = nil
        }
    }

    func snap(_ element: AXUIElement, app: NSRunningApplication, from start: CGRect,
              to target: CGRect, action: TileAction) {
        guard isTrusted, Self.eligible(app), let snapshot = try? element.snapshot() else { return }
        try? place(track(element, app: app), from: snapshot.frame, to: target, action: action, dragStart: start)
    }
}
