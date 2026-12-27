import CoreGraphics
import XCTest
@testable import Mullion

final class ProfileTests: XCTestCase {
    private let area = CGRect(x: -1200, y: 40, width: 1200, height: 800)
    private var display: DisplayInfo {
        DisplayInfo(id: 12, name: "External", frame: area, visibleFrame: area)
    }

    private func window(_ id: String, _ title: String, x: CGFloat = -1200, app: String = "com.example.editor") -> DesktopWindow {
        DesktopWindow(id: id, pid: 101, bundleID: app, appName: "Editor", title: title,
                      frame: CGRect(x: x, y: 40, width: 600, height: 800), displayID: 12)
    }

    private func capture(_ windows: [DesktopWindow]) throws -> WorkspaceProfile {
        let snapshots = try windows.map { try SavedWindow(window: $0, displays: [display]) }
        return WorkspaceProfile(id: UUID(), name: "Work", updatedAt: Date(), windows: snapshots)
    }

    func testIdentitiesWinEvenAfterTitlesChange() throws {
        let saved = try capture([window("a", "First"), window("b", "Second", x: -600)])
        let live = [window("b", "First"), window("a", "Second")]
        let matches = saved.placements(windows: live, displays: [display])
        XCTAssertEqual(matches.map(\.windowID), ["a", "b"])
        XCTAssertEqual(matches.map(\.frame.minX), [-1200, -600])
    }

    func testReserveExactDocumentsBeforeFallingBackAfterRelaunch() throws {
        let saved = try capture([window("a", "First"), window("b", "Second", x: -600)])
        let live = [window("c", "Second"), window("d", "New document")]
        XCTAssertEqual(saved.placements(windows: live, displays: [display]).map(\.windowID), ["d", "c"])
        let one = saved.placements(windows: [live[0]], displays: [display])
        XCTAssertEqual(one.count, 1)
        XCTAssertEqual(one.first?.frame.minX, -600)
    }

    func testNeverReuseALiveWindowOrMoveAnotherApp() throws {
        let saved = try capture([window("a", "Untitled"), window("b", "Untitled", x: -600)])
        let live = [window("c", "Untitled"), window("c", "Untitled"), window("d", "Untitled", app: "com.example.other")]
        XCTAssertEqual(saved.placements(windows: live, displays: [display]).map(\.windowID), ["c"])
        XCTAssertTrue(saved.placements(windows: live, displays: []).isEmpty)
    }

    func testReconnectByNameAndScaleToVisibleArea() throws {
        let saved = try capture([window("a", "First"), window("b", "Second", x: -600)])
        let resized = CGRect(x: 1210, y: -300, width: 1501, height: 990)
        let internalDisplay = DisplayInfo(id: 2, name: "Built-in", frame: area, visibleFrame: area)
        let reconnected = DisplayInfo(id: 3, name: display.name, frame: resized, visibleFrame: resized)
        let matches = saved.placements(windows: [window("c", "First"), window("d", "Second")],
                                       displays: [internalDisplay, reconnected])
        XCTAssertEqual(matches.map(\.frame), [
            CGRect(x: 1210, y: -300, width: 751, height: 990),
            CGRect(x: 1961, y: -300, width: 750, height: 990)
        ])
    }

    func testDisconnectedDisplayKeepsPartiallyOffscreenWindowReachable() throws {
        let saved = try capture([window("a", "Document", x: -50)])
        let visible = CGRect(x: 80, y: 25, width: 800, height: 600)
        let laptop = DisplayInfo(id: 2, name: "Built-in", frame: visible, visibleFrame: visible)
        let match = saved.placements(windows: [window("a", "Document")], displays: [laptop]).first
        XCTAssertEqual(match?.frame, CGRect(x: 480, y: 25, width: 400, height: 600))
    }

    func testReorderedIdenticalMonitorsReserveTheStillConnectedOne() throws {
        let rightArea = area.offsetBy(dx: 1200, dy: 0)
        let right = DisplayInfo(id: 13, name: display.name, frame: rightArea, visibleFrame: rightArea)
        let leftWindow = window("a", "Document")
        let rightWindow = DesktopWindow(id: "b", pid: 101, bundleID: leftWindow.bundleID,
                                        appName: "Editor", title: "Document", frame: rightArea, displayID: 13)
        let live = [leftWindow, rightWindow]
        let snapshots = try live.map { try SavedWindow(window: $0, displays: [display, right]) }
        let saved = WorkspaceProfile(id: UUID(), name: "Two screens", updatedAt: Date(), windows: snapshots)
        let reconnected = DisplayInfo(id: 14, name: display.name, frame: area, visibleFrame: area)
        let matches = saved.placements(windows: live, displays: [right, reconnected])
        XCTAssertEqual(matches.map(\.frame), live.map(\.frame))
    }

    // Keep test data isolated from the real user's Application Support directory.
    private func withFile(_ body: (URL) throws -> Void) throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appending(path: ".build/profile-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        try body(dir.appending(path: "profiles.json"))
    }

    @MainActor
    func testSaveRenameReplaceAndDeleteKeepIdentityAcrossLoads() throws {
        try withFile { url in
            let store = ProfileStore(fileURL: url)
            XCTAssertNil(store.loadError)
            let first = try store.save(name: "  Work ", windows: [window("a", "First")], displays: [display])
            XCTAssertEqual(first.name, "Work")
            let reloaded = ProfileStore(fileURL: url)
            XCTAssertEqual(reloaded.profiles, [first])
            try reloaded.rename(id: first.id, name: "Writing")
            XCTAssertEqual(ProfileStore(fileURL: url).profiles.first?.name, "Writing")
            let updated = try reloaded.save(id: first.id, name: "Writing", windows: [window("b", "Draft")], displays: [display])
            XCTAssertEqual(updated.id, first.id)
            XCTAssertEqual(ProfileStore(fileURL: url).profiles, [updated])
            try reloaded.delete(id: first.id)
            XCTAssertTrue(ProfileStore(fileURL: url).profiles.isEmpty)
        }
    }

    @MainActor
    func testInvalidChangesKeepSavedDataIntact() throws {
        try withFile { url in
            let store = ProfileStore(fileURL: url)
            let live = [window("a", "First")]
            let first = try store.save(name: "Work", windows: live, displays: [display])
            XCTAssertThrowsError(try store.save(name: "work", windows: live, displays: [display]))
            XCTAssertThrowsError(try store.save(name: "Play", windows: [], displays: [display]))
            XCTAssertThrowsError(try store.save(name: "Play", windows: live, displays: []))
            XCTAssertThrowsError(try store.rename(id: first.id, name: "  "))
            XCTAssertThrowsError(try store.delete(id: UUID()))
            XCTAssertEqual(store.profiles, [first])
            XCTAssertEqual(ProfileStore(fileURL: url).profiles, [first])
        }
    }

    @MainActor
    func testFailedWriteDoesNotPublishChanges() throws {
        try withFile { url in
            let store = ProfileStore(fileURL: url)
            // A directory at the output path prevents an atomic file write.
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            XCTAssertThrowsError(try store.save(name: "Work", windows: [window("a", "File")], displays: [display]))
            XCTAssertTrue(store.profiles.isEmpty)
        }
    }

    @MainActor
    func testCorruptOrNewerArchivesAreNotOverwritten() throws {
        try withFile { url in
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            for text in ["{", #"{"version":2,"profiles":[]}"#] {
                let data = Data(text.utf8)
                try data.write(to: url)
                let store = ProfileStore(fileURL: url)
                XCTAssertNotNil(store.loadError)
                XCTAssertThrowsError(try store.save(name: "Work", windows: [window("a", "File")], displays: [display]))
                XCTAssertEqual(try Data(contentsOf: url), data)
            }
        }
    }
}
