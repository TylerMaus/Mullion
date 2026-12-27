import SwiftUI

@main
struct MullionApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = MullionDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class MullionDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = Organizer(service: WindowService(), store: ProfileStore())
    private var organizer: NSWindow!
    private lazy var menuBar = MenuBar(model: model)
    private var hud: NSPanel?
    private var accessTimer: Timer?
    private var refreshTarget = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.openOrganizer = { [weak self] in self?.present() }
        model.closeOrganizer = { [weak self] in self?.dismiss() }
        model.showHUD = { [weak self] notice in self?.showHUD(notice) ?? false }
        model.start()
        configureWindow()
        configureMenus()
        menuBar.install()
        let event = NSAppleEventManager.shared().currentAppleEvent
        let login = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
            || event?.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem)?.booleanValue == true
        if login {
            NSApp.setActivationPolicy(.accessory)
        } else {
            present()
        }
        DispatchQueue.main.async { [weak self] in
            self?.model.requestInitialAccess(for: Bundle.main.bundleURL)
        }
        accessTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.checkAccess() }
        }
        accessTimer?.tolerance = 0.5
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        present()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        accessTimer?.invalidate()
        model.service.setEdgeSnapping(false)
    }

    private func configureWindow() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 984, height: 683),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Mullion"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = .windowBackgroundColor
        let hosting = NSHostingView(rootView: OrganizerView(model: model))
        hosting.sizingOptions = []
        window.contentView = hosting
        window.minSize = NSSize(width: 905, height: 608)
        window.center()
        window.setFrameAutosaveName("MullionOrganizer")
        window.delegate = self
        organizer = window
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        dismiss()
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        model.checkAccess()
        // Returning from the window picker must not discard an explicit choice.
        if model.editor == nil && model.page == .snap {
            model.refreshWindows(keepingSelection: !refreshTarget)
        }
        refreshTarget = false
        model.cleanup.refresh()
    }

    func applicationDidResignActive(_ notification: Notification) {
        refreshTarget = true
        if let command = model.shortcuts.recording {
            model.shortcuts.cancelRecording(command)
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if organizer?.isVisible == true, model.editor == nil, model.page == .snap {
            model.refreshWindows(keepingSelection: true)
        }
    }

    private func present() {
        guard let organizer else { return }
        NSApp.setActivationPolicy(.regular)
        if organizer.isMiniaturized { organizer.deminiaturize(nil) }
        organizer.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func dismiss() {
        guard organizer.isVisible, organizer.attachedSheet == nil else { return }
        if let command = model.shortcuts.recording { model.shortcuts.cancelRecording(command) }
        organizer.orderOut(nil)
        refreshTarget = true
        model.notice = nil
        NSApp.setActivationPolicy(.accessory)
    }

    private func showHUD(_ notice: Notice) -> Bool {
        guard !organizer.isKeyWindow, let screen = NSScreen.main else { return false }
        hud?.orderOut(nil)
        let content = NSHostingView(rootView: Feedback(notice: notice).frame(maxWidth: 390).padding(14))
        let size = content.fittingSize
        let rect = NSRect(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.minY + 38,
                          width: size.width, height: size.height)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .transient]
        panel.contentView = content
        panel.orderFrontRegardless()
        hud = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + (notice.warning ? 5 : 2.2)) { [weak self, weak panel] in
            guard let self, let panel, self.hud === panel else { return }
            panel.orderOut(nil)
            self.hud = nil
        }
        return true
    }

    private func configureMenus() {
        let bar = NSMenu()
        func submenu(_ name: String) -> NSMenu {
            let item = bar.addItem(withTitle: name, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: name)
            item.submenu = menu
            return menu
        }
        let app = submenu("Mullion")
        app.addItem(withTitle: "About Mullion", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Mullion", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Mullion", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = submenu("Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let window = submenu("Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    @objc private func openSettings() {
        model.page = .settings
        present()
    }
}
