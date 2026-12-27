import AppKit
import Carbon.HIToolbox
import XCTest
@testable import Mullion

final class ShortcutTests: XCTestCase {
    func testDefaultsAreUniqueAndCoverAllTileActions() {
        let profile = UUID()
        let commands = ShortcutCommand.available(profileIDs: [profile])
        let assigned = commands.compactMap(\.defaultStroke)
        XCTAssertEqual(assigned.count, Set(assigned).count)
        XCTAssertTrue(assigned.allSatisfy(\.isValid))
        for action in TileAction.allCases {
            XCTAssertTrue(commands.contains(.tile(action)))
            XCTAssertNotNil(ShortcutCommand.tile(action).defaultStroke)
        }
        XCTAssertTrue(commands.contains(.profile(profile)))
        XCTAssertNil(ShortcutCommand.profile(profile).defaultStroke)
        XCTAssertNil(ShortcutCommand.undoArrangement.defaultStroke)
        XCTAssertEqual(ShortcutCommand.tile(.left).defaultStroke?.label, "⌃⌥←")
        XCTAssertEqual(ShortcutCommand.tile(.nextDisplay).defaultStroke?.label, "⌃⌥⌘→")
    }

    func testRecorderNormalizesIncidentalFlagsBeforeComparison() {
        let captured = ShortcutStroke(
            kVK_UpArrow, flags: [.option, .control, .capsLock, .numericPad, .function]
        )
        XCTAssertEqual(captured, ShortcutCommand.tile(.top).defaultStroke)
        XCTAssertNotEqual(captured, ShortcutStroke(kVK_UpArrow, flags: [.option, .control, .shift]))
        XCTAssertFalse(ShortcutStroke(kVK_ANSI_X, flags: []).isValid)
        XCTAssertFalse(ShortcutStroke(kVK_ANSI_X, flags: [.shift, .capsLock]).isValid)
        XCTAssertTrue(ShortcutStroke(kVK_ANSI_X, flags: [.shift, .command]).isValid)
    }

    func testChangingAndClearingBindingsSurvivesRoundTrip() throws {
        var bindings = ShortcutBindings()
        let profile = ShortcutCommand.profile(UUID())
        let custom = ShortcutStroke(kVK_ANSI_2, flags: [.control, .command])
        bindings[.tile(.top)] = nil
        bindings[.tile(.right)] = custom
        bindings[profile] = ShortcutStroke(kVK_ANSI_R)
        let data = try JSONEncoder().encode(bindings)
        var loaded = try JSONDecoder().decode(ShortcutBindings.self, from: data)
        XCTAssertNil(loaded[.tile(.top)])
        XCTAssertEqual(loaded[.tile(.right)], custom)
        XCTAssertEqual(loaded[profile], ShortcutStroke(kVK_ANSI_R))
        XCTAssertEqual(loaded[.tile(.left)], ShortcutCommand.tile(.left).defaultStroke)

        loaded[.tile(.top)] = ShortcutCommand.tile(.top).defaultStroke
        loaded[.tile(.right)] = ShortcutCommand.tile(.right).defaultStroke
        loaded[profile] = nil
        XCTAssertEqual(try JSONEncoder().encode(loaded), try JSONEncoder().encode(ShortcutBindings()))
    }

    func testConflictsIncludeOnlyOtherActiveCommands() {
        let profile = UUID()
        let active = ShortcutCommand.available(profileIDs: [profile])
        let stroke = ShortcutStroke(kVK_LeftArrow)
        var bindings = ShortcutBindings()
        XCTAssertNil(bindings.conflict(stroke, for: .tile(.left), in: active))
        XCTAssertEqual(bindings.conflict(stroke, for: .profile(profile), in: active), .tile(.left))

        bindings[.tile(.left)] = nil
        XCTAssertNil(bindings.conflict(stroke, for: .profile(profile), in: active))
        bindings[.profile(profile)] = stroke
        XCTAssertEqual(bindings.conflict(stroke, for: .tile(.right), in: active), .profile(profile))
        let remaining = ShortcutCommand.available(profileIDs: [])
        XCTAssertNil(bindings.conflict(stroke, for: .tile(.right), in: remaining))
    }
}
