import Foundation
import XCTest
@testable import MullionInstaller

final class InstallationTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    private var directory: URL!

    override func setUpWithError() throws {
        directory = root.appendingPathComponent(".build/install-test-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func fixture() throws -> Installation {
        let app = root.appendingPathComponent("Mullion.app")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: app.path), "Build Mullion.app first to test the signed bundle.")
        return Installation(source: app, applications: directory.appendingPathComponent("Applications"))
    }

    func testAbsentPayloadDoesNotCreateDestination() throws {
        let install = Installation(source: directory.appendingPathComponent("absent.app"),
                                   applications: directory.appendingPathComponent("Applications"))
        XCTAssertThrowsError(try install.install(expected: .new) { false })
        XCTAssertFalse(FileManager.default.fileExists(atPath: install.applications.path))
    }

    func testFirstInstallAndReopeningInstaller() throws {
        let install = try fixture()
        XCTAssertEqual(try install.state(), .new)
        try install.install(expected: .new) { false }
        XCTAssertEqual(try install.state(), .installed)
        try install.install(expected: .installed) { false }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: install.applications.path), ["Mullion.app"])
    }

    func testNeverOverwriteUnrelatedFoldersOrLinks() throws {
        let install = try fixture()
        let files = FileManager.default
        try files.createDirectory(at: install.destination, withIntermediateDirectories: true)
        try Data("unrelated".utf8).write(to: install.destination.appendingPathComponent("file"))
        XCTAssertThrowsError(try install.install(expected: .update) { false })
        XCTAssertEqual(try files.contentsOfDirectory(atPath: install.destination.path), ["file"])
        try files.moveItem(at: install.destination, to: directory.appendingPathComponent("unchanged"))
        try files.createSymbolicLink(at: install.destination, withDestinationURL: install.source)
        XCTAssertThrowsError(try install.state())
    }

    func testUpdateRequiresConfirmationAndClosedApp() throws {
        let install = try fixture()
        try install.install(expected: .new) { false }
        let marker = install.destination.appendingPathComponent("previous-version")
        try Data().write(to: marker)
        XCTAssertEqual(try install.state(), .update)
        XCTAssertThrowsError(try install.install(expected: .new) { false })
        XCTAssertThrowsError(try install.install(expected: .update) { true })
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        try install.install(expected: .update) { false }
        XCTAssertEqual(try install.state(), .installed)
    }

    func testDamagedBundleIsRejectedBeforeCopying() throws {
        let sample = try fixture()
        let source = directory.appendingPathComponent("Damaged.app")
        try FileManager.default.copyItem(at: sample.source, to: source)
        try Data("modified".utf8).write(to: source.appendingPathComponent("Contents/Resources/LICENSE.txt"))
        let install = Installation(source: source, applications: sample.applications)
        XCTAssertThrowsError(try install.install(expected: .new) { false })
        XCTAssertFalse(FileManager.default.fileExists(atPath: install.destination.path))
    }
}
