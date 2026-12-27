import AppKit
import XCTest
@testable import Mullion

final class SampleApp: ManagedApp {
    let processIdentifier: pid_t
    let localizedName: String?
    let bundleIdentifier: String?
    var activationPolicy: NSApplication.ActivationPolicy = .regular
    var isTerminated = false
    var isHidden = false
    var quitRequests = 0
    var identity: AnyHashable { ObjectIdentifier(self) }
    var icon: NSImage? { nil }

    init(_ pid: pid_t, _ name: String, bundleID: String? = nil) {
        processIdentifier = pid
        localizedName = name
        bundleIdentifier = bundleID
    }

    func unhide() -> Bool { isHidden = false; return true }
    func hide() -> Bool { isHidden = true; return true }
    func terminate() -> Bool { quitRequests += 1; return true }
}

final class CleanupTests: XCTestCase {
    @MainActor
    func testHideOthersAndOnlyReshowAppsHiddenByMullion() {
        let keep = SampleApp(-1, "Editor")
        let other = SampleApp(-2, "Messages")
        let previous = SampleApp(-3, "Notes")
        previous.isHidden = true
        let service = AppCleanup { [keep, other, previous] }
        _ = service.hideOthers()
        XCTAssertFalse(other.isHidden)
        service.keep = keep.processIdentifier
        _ = service.hideOthers()
        XCTAssertTrue(other.isHidden)
        XCTAssertFalse(keep.isHidden)
        XCTAssertEqual(service.hiddenByMullion.count, 1)
        service.show(service.hiddenByMullion)
        service.refresh()
        XCTAssertFalse(other.isHidden)
        XCTAssertTrue(previous.isHidden)
        XCTAssertTrue(service.hiddenByMullion.isEmpty)
        XCTAssertEqual(other.quitRequests, 0)
    }

    @MainActor
    func testQuitProtectsFinderSelfExitedProcessesAndBackgroundApps() {
        let finder = SampleApp(-1, "Finder", bundleID: "com.apple.finder")
        let exited = SampleApp(-2, "Editor")
        let helper = SampleApp(-3, "Background")
        let own = SampleApp(ProcessInfo.processInfo.processIdentifier, "Self")
        let app = SampleApp(-4, "Notes")
        helper.activationPolicy = .accessory
        let all = [finder, exited, helper, own, app]
        let service = AppCleanup { all }
        service.refresh()
        XCTAssertEqual(service.apps.map(\.name), ["Editor", "Finder", "Notes"])
        let pending = all.map(AppEntry.init)
        exited.isTerminated = true
        _ = service.requestQuit(pending)
        XCTAssertEqual(all.map(\.quitRequests), [0, 0, 0, 0, 1])
    }

    @MainActor
    func testConfirmationDoesNotTargetAnotherAppThatReusedPID() {
        let first = SampleApp(-1, "Original")
        let replacement = SampleApp(-1, "Replacement")
        var active = [first]
        let service = AppCleanup { active }
        service.refresh()
        let pending = service.apps
        first.isTerminated = true
        active = [replacement]
        service.refresh()
        _ = service.requestQuit(pending)
        XCTAssertEqual(replacement.quitRequests, 0)
    }
}
