import CoreGraphics
import Foundation

/// Global Accessibility coordinates use the upper-left corner of the primary display.
/// AppKit uses its lower-left. This transformation is its own inverse.
enum WindowGeometry {
    static func flip(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    static func display(for frame: CGRect, in displays: [DisplayInfo]) -> DisplayInfo? {
        // A straddling window belongs to the display containing most of it. Fall back
        // to the nearest display when a monitor has just been disconnected.
        func score(_ display: DisplayInfo) -> (CGFloat, CGFloat) {
            let overlap = display.frame.intersection(frame)
            let distance = hypot(display.frame.midX - frame.midX, display.frame.midY - frame.midY)
            return (overlap.isNull ? 0 : overlap.width * overlap.height, -distance)
        }
        return displays.max { score($0) < score($1) }
    }

    static func tiled(_ action: TileAction, in area: CGRect, current: CGRect, gap: CGFloat) -> CGRect? {
        let spacing = gap.isFinite ? min(max(gap.rounded(), 0), floor(min(area.width, area.height) / 8)) : 0

        // Keep each gutter exactly one gap wide by rounding shared boundaries once.
        func grid(_ column: Int, _ columns: Int, row: Int = 0, rows: Int = 1, span: Int = 1) -> CGRect {
            let dx = (area.width - spacing) / CGFloat(columns)
            let dy = (area.height - spacing) / CGFloat(rows)
            let left = (CGFloat(column) * dx).rounded() + spacing
            let top = (CGFloat(row) * dy).rounded() + spacing
            let right = (CGFloat(column + span) * dx).rounded()
            let bottom = (CGFloat(row + 1) * dy).rounded()
            return CGRect(x: area.minX + left, y: area.minY + top, width: right - left, height: bottom - top)
        }

        switch action {
        case .left: return grid(0, 2)
        case .right: return grid(1, 2)
        case .top: return grid(0, 1, rows: 2)
        case .bottom: return grid(0, 1, row: 1, rows: 2)
        case .topLeft: return grid(0, 2, rows: 2)
        case .topRight: return grid(1, 2, rows: 2)
        case .bottomLeft: return grid(0, 2, row: 1, rows: 2)
        case .bottomRight: return grid(1, 2, row: 1, rows: 2)
        case .leftThird: return grid(0, 3)
        case .centerThird: return grid(1, 3)
        case .rightThird: return grid(2, 3)
        case .leftTwoThirds: return grid(0, 3, span: 2)
        case .rightTwoThirds: return grid(1, 3, span: 2)
        case .maximize: return grid(0, 1)
        case .center:
            return CGRect(x: max(area.minX, (area.midX - current.width / 2).rounded()),
                          y: max(area.minY, (area.midY - current.height / 2).rounded()),
                          width: current.width, height: current.height)
        case .nextDisplay, .previousDisplay, .restore: return nil
        }
    }

    static func transferred(_ window: CGRect, from source: DisplayInfo,
                            in screens: [DisplayInfo], forward: Bool) -> CGRect? {
        let ordered = screens.sorted {
            ($0.frame.minX, $0.frame.minY, $0.id) < ($1.frame.minX, $1.frame.minY, $1.id)
        }
        guard ordered.count > 1, let index = ordered.firstIndex(where: { $0.id == source.id }),
              !source.visibleFrame.isEmpty else { return nil }
        let next = (index + (forward ? 1 : -1) + ordered.count) % ordered.count
        let from = source.visibleFrame
        let to = ordered[next].visibleFrame
        let sx = to.width / from.width
        let sy = to.height / from.height
        let x = ((window.minX - from.minX) * sx).rounded() + to.minX
        let y = ((window.minY - from.minY) * sy).rounded() + to.minY
        let right = ((window.maxX - from.minX) * sx).rounded() + to.minX
        let bottom = ((window.maxY - from.minY) * sy).rounded() + to.minY
        let width = min(to.width, max(1, right - x))
        let height = min(to.height, max(1, bottom - y))
        return CGRect(x: min(max(x, to.minX), to.maxX - width),
                      y: min(max(y, to.minY), to.maxY - height), width: width, height: height)
    }

    static func edgeAction(at point: CGPoint, in screen: CGRect) -> TileAction? {
        let left = point.x - screen.minX
        let right = screen.maxX - point.x
        let top = point.y - screen.minY
        let bottom = screen.maxY - point.y
        let edge = min(left, right, top, bottom)
        guard edge >= 0, edge <= 8 else { return nil }
        if min(left, right) <= 80 && min(top, bottom) <= 80 {
            if left < right { return top < bottom ? .topLeft : .bottomLeft }
            return top < bottom ? .topRight : .bottomRight
        }
        if edge == left { return .left }
        if edge == right { return .right }
        return top < bottom ? .maximize : .bottom
    }
}
