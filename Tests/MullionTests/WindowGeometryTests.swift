import CoreGraphics
import XCTest
@testable import Mullion

final class WindowGeometryTests: XCTestCase {
    private let area = CGRect(x: -1441, y: -250, width: 1441, height: 843)
    private let external = DisplayInfo(id: 2, name: "Left",
        frame: CGRect(x: -1000, y: -300, width: 1000, height: 850),
        visibleFrame: CGRect(x: -1000, y: -275, width: 1000, height: 800))
    private let main = DisplayInfo(id: 1, name: "Main",
        frame: CGRect(x: 0, y: 0, width: 1200, height: 960),
        visibleFrame: CGRect(x: 0, y: 30, width: 1200, height: 900))

    private func tile(_ action: TileAction, gap: CGFloat = 0) throws -> CGRect {
        try XCTUnwrap(WindowGeometry.tiled(action, in: area, current: area, gap: gap))
    }

    func testAppKitAndAccessibilityCoordinateConversionOnUpperMonitor() {
        let above = CGRect(x: -500, y: 960, width: 1100, height: 700)
        let flipped = WindowGeometry.flip(above, primaryTop: 960)
        XCTAssertEqual(flipped, CGRect(x: -500, y: -700, width: 1100, height: 700))
        XCTAssertEqual(WindowGeometry.flip(flipped, primaryTop: 960), above)
    }

    func testHalvesAndQuartersShareBoundariesOnOddSizeDisplay() throws {
        XCTAssertEqual(try tile(.maximize), area)
        XCTAssertEqual(try tile(.left).maxX, try tile(.right).minX)
        XCTAssertEqual(try tile(.top).maxY, try tile(.bottom).minY)
        XCTAssertEqual(try tile(.topLeft), try tile(.left).intersection(tile(.top)))
        XCTAssertEqual(try tile(.bottomLeft), try tile(.left).intersection(tile(.bottom)))
        XCTAssertEqual(try tile(.bottomRight), try tile(.right).intersection(tile(.bottom)))
        XCTAssertEqual(try tile(.topRight), try tile(.right).intersection(tile(.top)))
    }

    func testThirdsAndTwoThirdsUseOneGapPerGutter() throws {
        let left = try tile(.leftThird, gap: 7)
        let center = try tile(.centerThird, gap: 7)
        let right = try tile(.rightThird, gap: 7)
        XCTAssertEqual(left.minX - area.minX, 7)
        XCTAssertEqual(center.minX - left.maxX, 7)
        XCTAssertEqual(right.minX - center.maxX, 7)
        XCTAssertEqual(area.maxX - right.maxX, 7)
        XCTAssertEqual(left.height, area.height - 14)
        XCTAssertEqual(try tile(.leftTwoThirds, gap: 7), left.union(center))
        XCTAssertEqual(try tile(.rightTwoThirds, gap: 7), right.union(center))
        XCTAssertEqual(try tile(.maximize, gap: 7), area.insetBy(dx: 7, dy: 7))
    }

    func testAllTilesStayOnScreenEvenWithMalformedGap() throws {
        for action in TileAction.allCases where ![.restore, .nextDisplay, .previousDisplay].contains(action) {
            for gap: CGFloat in [-4, .nan, 9999] {
                let rect = try tile(action, gap: gap)
                XCTAssertFalse(rect.isEmpty)
                XCTAssertTrue(area.contains(rect))
            }
        }
    }

    func testCenterMovesWithoutResizingAndKeepsTitleBarReachable() {
        let frame = CGRect(x: -100, y: -400, width: 480, height: 300)
        let centered = WindowGeometry.tiled(.center, in: main.visibleFrame, current: frame, gap: 12)
        XCTAssertEqual(centered, CGRect(x: 360, y: 330, width: 480, height: 300))
        let large = WindowGeometry.tiled(.center, in: external.visibleFrame, current: area, gap: 0)
        XCTAssertEqual(large?.origin, external.visibleFrame.origin)
    }

    func testBestDisplayUsesLargestIntersectionThenNearestScreen() {
        let straddling = CGRect(x: -300, y: 200, width: 400, height: 200)
        XCTAssertEqual(WindowGeometry.display(for: straddling, in: [main, external]), external)
        let offScreen = CGRect(x: 1400, y: 100, width: 200, height: 100)
        XCTAssertEqual(WindowGeometry.display(for: offScreen, in: [external, main]), main)
        XCTAssertNil(WindowGeometry.display(for: straddling, in: []))
    }

    func testWindowMetadataPreservesFrontmostOrderAndExcludesOverlays() {
        func entry(_ pid: Int, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
            [kCGWindowOwnerPID as String: NSNumber(value: pid),
             kCGWindowLayer as String: NSNumber(value: layer),
             kCGWindowAlpha as String: NSNumber(value: alpha),
             kCGWindowBounds as String: area.dictionaryRepresentation]
        }
        let visible = VisibleWindows(metadata: [entry(1, layer: 3), entry(2, alpha: 0), entry(3), entry(4)])
        XCTAssertEqual(visible.processIDs, [3, 4])
        XCTAssertEqual(visible.hit(at: CGPoint(x: -50, y: 20))?.pid, 3)
        XCTAssertEqual(visible.order(of: area.insetBy(dx: 3, dy: 3), for: 4), 1)
        XCTAssertNil(visible.order(of: area.offsetBy(dx: 50, dy: 0), for: 4))
        XCTAssertNil(visible.order(of: area, for: 5))
    }

    func testDisplayTransferWrapsInSpatialOrderAndScalesVisibleFrames() {
        let upper = DisplayInfo(id: 3, name: "Above", frame: area, visibleFrame: area)
        let from = CGRect(x: 600, y: 30, width: 600, height: 450)
        let screens = [main, upper, external]
        XCTAssertEqual(WindowGeometry.transferred(from, from: main, in: screens, forward: false),
                       CGRect(x: -500, y: -275, width: 500, height: 400))
        XCTAssertEqual(WindowGeometry.transferred(main.visibleFrame, from: main, in: screens, forward: true), area)
        XCTAssertNil(WindowGeometry.transferred(from, from: main, in: [main], forward: true))
    }

    func testSnapZonesUsePhysicalEdgesAndCorners() {
        func action(_ x: CGFloat, _ y: CGFloat) -> TileAction? {
            WindowGeometry.edgeAction(at: CGPoint(x: x, y: y), in: external.frame)
        }
        XCTAssertEqual(action(-999, 0), .left)
        XCTAssertEqual(action(-3, 0), .right)
        XCTAssertEqual(action(-500, -294), .maximize)
        XCTAssertEqual(action(-500, 550), .bottom)
        XCTAssertEqual(action(-975, -300), .topLeft)
        XCTAssertEqual(action(-1, -250), .topRight)
        XCTAssertEqual(action(-999, 490), .bottomLeft)
        XCTAssertEqual(action(-60, 550), .bottomRight)
        XCTAssertNil(action(-60, 480))
        XCTAssertNil(action(1, 0))
    }

    func testEdgeMonitorRejectsMouseSelectionAndWindowResizes() {
        let original = CGRect(x: 0, y: 50, width: 640, height: 480)
        func qualifies(_ current: CGRect) -> Bool {
            EdgeSnapMonitor.isMoving(current, from: original, start: CGPoint(x: 80, y: 70),
                                     pointer: CGPoint(x: 440, y: 70))
        }
        XCTAssertTrue(qualifies(original.offsetBy(dx: 360, dy: 0)))
        XCTAssertFalse(qualifies(original))
        XCTAssertFalse(qualifies(original.offsetBy(dx: 100, dy: 0)))
        XCTAssertFalse(qualifies(CGRect(x: 360, y: 50, width: 280, height: 480)))
    }

    func testHistoryIsBoundedAndSkipsDuplicateFrames() {
        var history = WindowHistory()
        for index in 1...12 {
            let frame = area.offsetBy(dx: CGFloat(index), dy: 0)
            history.record(frame)
            history.record(frame)
        }
        for index in (3...12).reversed() {
            XCTAssertEqual(history.previous, area.offsetBy(dx: CGFloat(index), dy: 0))
            history.didRestore()
        }
        XCTAssertNil(history.previous)
    }
}
