import CoreGraphics
import Foundation

enum Arrangement: String, CaseIterable, Identifiable {
    case grid = "Grid"
    case columns = "Columns"
    case rows = "Rows"

    var id: Self { self }
    var icon: String {
        switch self {
        case .grid: "square.grid.2x2"
        case .columns: "rectangle.split.3x1"
        case .rows: "rectangle.split.1x3"
        }
    }

    func placements(windows: [DesktopWindow], displays: [DisplayInfo], gap: CGFloat) -> [WindowPlacement] {
        let groups = Dictionary(grouping: windows, by: \.displayID)
        return displays.flatMap { display -> [WindowPlacement] in
            guard let group = groups[display.id] else { return [] }
            let cells = frames(count: group.count, in: display.visibleFrame, gap: gap)
            return zip(group, cells).map { WindowPlacement(windowID: $0.id, frame: $1) }
        }
    }

    /// Divide each row individually. A partial row expands to use the available width.
    func frames(count: Int, in area: CGRect, gap: CGFloat) -> [CGRect] {
        guard count > 0, !area.isEmpty else { return [] }
        let rows: Int
        switch self {
        case .columns: rows = 1
        case .rows: rows = count
        case .grid:
            let side = Int(ceil(sqrt(Double(count))))
            rows = area.width >= area.height ? (count + side - 1) / side : side
        }
        let largestRow = (count + rows - 1) / rows
        let maxGap = min(area.width / CGFloat(largestRow * 2 + 1), area.height / CGFloat(rows * 2 + 1))
        let inset = min(gap.isFinite ? max(0, gap.rounded()) : 0, floor(maxGap))
        func boundary(_ index: Int, of divisions: Int, length: CGFloat) -> CGFloat {
            ((length - inset) * CGFloat(index) / CGFloat(divisions)).rounded()
        }
        var frames = [CGRect]()
        for row in 0..<rows {
            let columns = count / rows + (row < count % rows ? 1 : 0)
            let y = boundary(row, of: rows, length: area.height) + inset
            let bottom = boundary(row + 1, of: rows, length: area.height)
            for column in 0..<columns {
                let x = boundary(column, of: columns, length: area.width) + inset
                let right = boundary(column + 1, of: columns, length: area.width)
                frames.append(CGRect(x: area.minX + x, y: area.minY + y,
                                     width: right - x, height: bottom - y))
            }
        }
        return frames
    }
}
