import CoreGraphics
import Foundation

enum TileAction: String, CaseIterable, Codable, Hashable, Identifiable {
    case left, right, top, bottom
    case topLeft, topRight, bottomLeft, bottomRight
    case leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds
    case maximize, center, nextDisplay, previousDisplay, restore

    var id: Self { self }

    var title: String {
        switch self {
        case .left: "Left half"
        case .right: "Right half"
        case .top: "Top half"
        case .bottom: "Bottom half"
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        case .leftThird: "Left third"
        case .centerThird: "Center third"
        case .rightThird: "Right third"
        case .leftTwoThirds: "Left two thirds"
        case .rightTwoThirds: "Right two thirds"
        case .maximize: "Maximize"
        case .center: "Center"
        case .nextDisplay: "Next display"
        case .previousDisplay: "Previous display"
        case .restore: "Restore"
        }
    }
}

enum ShortcutCommand: Hashable {
    case tile(TileAction)
    case showOrganizer, hideOthers, arrangeAll, undoArrangement
    case profile(UUID)
}

/// Quartz and Accessibility use a common global coordinate space, with y increasing down.
struct DisplayInfo: Identifiable, Equatable {
    let id: UInt32
    let name: String
    let frame: CGRect
    let visibleFrame: CGRect
}

struct DesktopWindow: Identifiable, Equatable {
    let id: String
    let pid: pid_t
    let bundleID: String
    let appName: String
    let title: String
    let frame: CGRect
    let displayID: UInt32
}
