import SwiftUI
import XCTest
@testable import Mullion

private final class TestDefaults: UserDefaults {
    var values = [String: Any]()
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
}

@MainActor
private final class SampleDesktop: WindowManaging {
    var gap: CGFloat = 0
    var isTrusted = true
    var snaps = [(TileAction, String?)]()
    var raised: String?
    var refused: String?
    var edgeSnapping = false
    var screens = [
        DisplayInfo(id: 1, name: "Built-in Display", frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                    visibleFrame: CGRect(x: 0, y: 30, width: 1440, height: 810)),
        DisplayInfo(id: 2, name: "Studio Display", frame: CGRect(x: -1920, y: -250, width: 1920, height: 1080),
                    visibleFrame: CGRect(x: -1920, y: -220, width: 1920, height: 1050))
    ]
    var live = [
        DesktopWindow(id: "one", pid: 1, bundleID: "com.apple.Safari", appName: "Safari", title: "Design research",
                      frame: CGRect(x: 105, y: 64, width: 900, height: 612), displayID: 1),
        DesktopWindow(id: "two", pid: 2, bundleID: "com.apple.Notes", appName: "Notes", title: "Project brief",
                      frame: CGRect(x: 676, y: 30, width: 671, height: 633), displayID: 1),
        DesktopWindow(id: "three", pid: 3, bundleID: "com.apple.TextEdit", appName: "TextEdit", title: "Draft",
                      frame: CGRect(x: -1480, y: 70, width: 870, height: 670), displayID: 2)
    ]
    var accessRequests = 0
    func requestAccess() { accessRequests += 1 }
    func setEdgeSnapping(_ enabled: Bool) { edgeSnapping = enabled }
    func displays() -> [DisplayInfo] { screens }
    func windows() -> [DesktopWindow] { live }
    func focusedWindow() -> DesktopWindow? { live.first }
    func perform(_ action: TileAction, windowID: String?) { snaps.append((action, windowID)) }
    func move(windowID: String, to frame: CGRect) throws {
        guard windowID != refused, let index = live.firstIndex(where: { $0.id == windowID }) else {
            throw WindowError.rejected
        }
        let w = live[index]
        live[index] = DesktopWindow(id: w.id, pid: w.pid, bundleID: w.bundleID, appName: w.appName, title: w.title,
                                    frame: frame, displayID: w.displayID)
    }
    func raise(windowID: String) { raised = windowID }
}

final class OrganizerTests: XCTestCase {
    private var output: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: ".build")
    }

    @MainActor
    private func withModel(_ body: (SampleDesktop, Organizer) throws -> Void) rethrows {
        let url = output.appending(path: "organizer-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let service = SampleDesktop()
        let cleanup = AppCleanup {
            [SampleApp(-1, "Calendar"), SampleApp(-2, "Finder", bundleID: "com.apple.finder"),
             SampleApp(-3, "Notes"), SampleApp(-4, "Safari"), SampleApp(-5, "TextEdit")]
        }
        cleanup.keep = -4
        let model = Organizer(service: service, store: ProfileStore(fileURL: url),
                              defaults: TestDefaults(), cleanup: cleanup)
        model.checkAccess()
        try body(service, model)
    }

    @MainActor
    func testMenuBarInstallsOneVisibleTemplateIcon() throws {
        guard ProcessInfo.processInfo.environment["MULLION_RENDER"] == "1" else {
            throw XCTSkip("Requires the optional macOS interface check.")
        }
        _ = NSApplication.shared
        try withModel { _, model in
            let controller = MenuBar(model: model)
            controller.install()
            let item = try XCTUnwrap(controller.item)
            defer { NSStatusBar.system.removeStatusItem(item) }
            controller.install()
            XCTAssertTrue(controller.item === item)
            XCTAssertTrue(item.isVisible)
            XCTAssertTrue(item.button?.image?.isTemplate == true)
            XCTAssertEqual(item.button?.image?.size, NSSize(width: 18, height: 18))
            XCTAssertEqual(item.button?.accessibilityLabel(), "Mullion")
            let menu = try XCTUnwrap(item.menu)
            // update() only validates existing items. AppKit calls this delegate
            // to populate the menu just before the status item opens.
            let delegate = try XCTUnwrap(menu.delegate)
            delegate.menuNeedsUpdate?(menu)
            XCTAssertNotNil(menu.item(withTitle: "Show Mullion"))
            XCTAssertNotNil(menu.item(withTitle: "Quit Mullion"))
        }
    }

    @MainActor
    func testMenuHasEveryTileAndDispatchesToFocusedWindow() throws {
        _ = NSApplication.shared
        try withModel { service, model in
            let controller = MenuBar(model: model)
            let menu = NSMenu()
            controller.menuNeedsUpdate(menu)
            let positions = try XCTUnwrap(menu.item(withTitle: "More Positions")?.submenu)
            let tiles = (menu.items + positions.items).compactMap { item -> TileAction? in
                guard case .shortcut(.tile(let action)) = item.representedObject as? MenuBar.Action else { return nil }
                return action
            }
            XCTAssertEqual(Set(tiles), Set(TileAction.allCases))
            XCTAssertEqual(tiles.count, TileAction.allCases.count)
            let left = try XCTUnwrap(menu.item(withTitle: "Left Half"))
            XCTAssertEqual(left.keyEquivalentModifierMask, [.control, .option])
            XCTAssertEqual(left.keyEquivalent, "\u{F702}")
            model.selection = "two"
            menu.performActionForItem(at: menu.index(of: left))
            XCTAssertEqual(service.snaps.last?.0, .left)
            XCTAssertNil(service.snaps.last?.1)
            service.isTrusted = false
            service.screens.removeLast()
            controller.menuNeedsUpdate(menu)
            XCTAssertNotNil(menu.item(withTitle: "Allow Window Control…"))
            let updated = try XCTUnwrap(menu.item(withTitle: "More Positions")?.submenu)
            XCTAssertEqual(updated.item(withTitle: "Next display")?.isEnabled, false)
        }
    }

    @MainActor
    func testMenuUpdatesWhenProfilesOrUndoChange() throws {
        _ = NSApplication.shared
        try withModel { service, model in
            let controller = MenuBar(model: model)
            let menu = NSMenu()
            controller.menuNeedsUpdate(menu)
            XCTAssertNil(menu.item(withTitle: "Undo Arrangement"))
            let profile = try model.store.save(name: "Reading", windows: service.live, displays: service.screens)
            model.arrange(.grid)
            controller.menuNeedsUpdate(menu)
            let profiles = try XCTUnwrap(menu.item(withTitle: "Profiles")?.submenu)
            XCTAssertEqual(profiles.item(withTitle: "Reading")?.representedObject as? MenuBar.Action,
                           .shortcut(.profile(profile.id)))
            XCTAssertNotNil(menu.item(withTitle: "Undo Arrangement"))
            let layouts = try XCTUnwrap(menu.item(withTitle: "Arrange All")?.submenu)
            XCTAssertEqual(layouts.items.map(\.title), ["Grid", "Columns", "Rows"])
            model.undoArrangement()
            try model.store.delete(id: profile.id)
            controller.menuNeedsUpdate(menu)
            XCTAssertNil(menu.item(withTitle: "Undo Arrangement"))
            XCTAssertNil(menu.item(withTitle: "Profiles")?.submenu?.item(withTitle: "Reading"))
        }
    }

    func testAutomaticLayoutsStayInBoundsAndRespectGaps() {
        for layout in Arrangement.allCases {
            for count in 1...20 {
                for area in [CGRect(x: -1677, y: -203, width: 1677, height: 887),
                             CGRect(x: 20, y: -45, width: 999, height: 1701)] {
                    let frames = layout.frames(count: count, in: area, gap: 7)
                    XCTAssertEqual(frames.count, count)
                    for (index, frame) in frames.enumerated() {
                        XCTAssertTrue(area.insetBy(dx: 7, dy: 7).contains(frame))
                        XCTAssertFalse(frame.isEmpty)
                        for next in frames.dropFirst(index + 1) {
                            XCTAssertFalse(frame.insetBy(dx: -6, dy: -6).intersects(next))
                        }
                    }
                    XCTAssertEqual(frames.first?.minX, area.minX + 7)
                    XCTAssertEqual(frames.last?.maxY, area.maxY - 7)
                }
            }
        }
    }

    @MainActor
    func testGridAndUndoAcrossDisplays() {
        withModel { service, model in
            let initial = service.live
            model.run(.arrangeAll)
            XCTAssertEqual(service.live[0].frame, CGRect(x: 0, y: 30, width: 720, height: 810))
            XCTAssertEqual(service.live[1].frame, CGRect(x: 720, y: 30, width: 720, height: 810))
            XCTAssertEqual(service.live[2].frame, service.screens[1].visibleFrame)
            XCTAssertEqual(model.undo.count, 3)
            model.run(.undoArrangement)
            XCTAssertEqual(service.live, initial)
            XCTAssertTrue(model.undo.isEmpty)
        }
    }

    @MainActor
    func testUndoCanRetryWhenADisplayReturns() {
        withModel { service, model in
            let initial = service.live
            model.arrange(.rows)
            let display = service.screens.removeLast()
            model.undoArrangement()
            XCTAssertEqual(model.undo.map(\.windowID), ["three"])
            XCTAssertTrue(model.notice?.warning == true)
            service.screens.append(display)
            model.undoArrangement()
            XCTAssertEqual(service.live, initial)
        }
    }

    @MainActor
    func testProfileShortcutOnlyTouchesSelectedWindowsAndHandlesRefusal() throws {
        try withModel { service, model in
            let initial = service.live
            let profile = try model.store.save(name: "Reading", windows: Array(initial.prefix(2)), displays: service.screens)
            model.arrange(.columns)
            let arranged = service.live
            service.refused = "two"
            model.run(.profile(profile.id))
            XCTAssertEqual(service.live, [initial[0], arranged[1], arranged[2]])
            XCTAssertEqual(model.undo.map(\.windowID), ["one"])
            XCTAssertTrue(model.notice?.warning == true)
            model.undoArrangement()
            XCTAssertEqual(service.live, arranged)
        }
    }

    @MainActor
    func testPickerAndGlobalHotkeyUseDifferentTargets() {
        withModel { service, model in
            model.selection = "two"
            model.tile(.left)
            XCTAssertEqual(service.snaps.last?.1, "two")
            XCTAssertEqual(service.raised, "two")
            model.run(.tile(.right))
            XCTAssertEqual(service.snaps.last?.0, .right)
            XCTAssertNil(service.snaps.last?.1)
        }
    }

    @MainActor
    func testFirstLaunchAsksOnceAndOnlyForInstalledApp() {
        withModel { service, model in
            service.isTrusted = false
            model.checkAccess()
            model.requestInitialAccess(for: output.appending(path: "debug/Mullion"))
            XCTAssertEqual(service.accessRequests, 0)
            let bundle = output.appending(path: "Mullion.app")
            model.requestInitialAccess(for: bundle)
            model.requestInitialAccess(for: bundle)
            model.checkAccess()
            XCTAssertEqual(service.accessRequests, 1)
            XCTAssertFalse(model.trusted)
            service.isTrusted = true
            model.checkAccess()
            XCTAssertTrue(model.trusted)
            model.requestInitialAccess(for: output.appending(path: "another/Mullion.app"))
            XCTAssertEqual(service.accessRequests, 1)
        }
    }

    @MainActor
    func testPermissionRevocationStopsAllWindowActions() {
        withModel { service, model in
            let initial = service.live
            service.isTrusted = false
            model.run(.arrangeAll)
            model.run(.tile(.right))
            XCTAssertNotNil(model.editor)
            XCTAssertTrue(model.windows.isEmpty)
            XCTAssertEqual(service.live, initial)
            XCTAssertTrue(service.snaps.isEmpty)
            service.isTrusted = true
            model.checkAccess()
            XCTAssertNil(model.editor)
            XCTAssertEqual(model.windows, initial)
        }
    }

    // Opt in when generating documentation or checking the macOS rendering locally.
    @MainActor
    func testRenderOrganizer() throws {
        guard ProcessInfo.processInfo.environment["MULLION_RENDER"] == "1" else { return }
        _ = NSApplication.shared
        try withModel { service, model in
            @MainActor func render(_ name: String, dark: Bool = false, small: Bool = false) throws {
                let bounds = CGRect(x: 0, y: 0, width: small ? 905 : 984, height: small ? 608 : 683)
                let window = NSWindow(contentRect: bounds, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let view = NSHostingView(rootView: OrganizerView(model: model))
                view.sizingOptions = []
                window.contentView = view
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.18))
                view.layoutSubtreeIfNeeded()
                let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: bitmap)
                let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                try data.write(to: output.appending(path: "\(name).png"))
            }
            service.isTrusted = false
            model.checkAccess()
            try render("Setup")
            let help = NSHostingView(rootView: AccessSheet(model: model).background(Color.canvas))
            let panel = NSWindow(contentRect: NSRect(origin: .zero, size: help.fittingSize),
                                 styleMask: .borderless, backing: .buffered, defer: false)
            panel.appearance = NSAppearance(named: .aqua)
            panel.contentView = help
            help.layoutSubtreeIfNeeded()
            XCTAssertLessThan(help.bounds.height, 605)
            let bitmap = try XCTUnwrap(help.bitmapImageRepForCachingDisplay(in: help.bounds))
            help.cacheDisplay(in: help.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: output.appending(path: "AccessHelp.png"))
            service.isTrusted = true
            model.checkAccess()
            try model.store.save(name: "Writing", windows: Array(service.live.prefix(2)), displays: service.screens)
            try model.store.save(name: "Research", windows: service.live, displays: service.screens)
            try render("Snap")
            try render("Dark", dark: true)
            try render("Small", small: true)
            model.page = .profiles
            try render("Profiles")
            model.page = .cleanup
            try render("Cleanup")
            model.page = .shortcuts
            try render("Shortcuts")
            model.page = .settings
            try render("Settings")
        }
    }
}
