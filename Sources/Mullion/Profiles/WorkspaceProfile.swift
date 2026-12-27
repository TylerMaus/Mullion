import CoreGraphics
import Foundation

struct WindowPlacement: Equatable {
    let windowID: String
    let frame: CGRect
}

struct SavedWindow: Codable, Equatable {
    let bundleID: String
    let appName: String
    let title: String
    let normalizedFrame: CGRect
    let displayID: UInt32

    // The AX service assigns a UUID, so this is an exact match only while both
    // Mullion and the same window are still running.
    fileprivate var windowID: String?
    fileprivate var displayName: String?
    fileprivate var displayIndex: Int?

    init(bundleID: String, appName: String, title: String, normalizedFrame: CGRect, displayID: UInt32) {
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.normalizedFrame = normalizedFrame
        self.displayID = displayID
    }

    init(window: DesktopWindow, displays: [DisplayInfo]) throws {
        guard window.frame.isUsable,
              let index = displays.firstIndex(where: { $0.id == window.displayID }),
              displays[index].visibleFrame.isUsable else {
            throw ProfileError.invalidGeometry
        }
        let display = displays[index]
        let area = display.visibleFrame
        let frame = CGRect(
            x: (window.frame.minX - area.minX) / area.width,
            y: (window.frame.minY - area.minY) / area.height,
            width: window.frame.width / area.width,
            height: window.frame.height / area.height
        )
        guard frame.isUsable else { throw ProfileError.invalidGeometry }
        self.init(bundleID: window.bundleID, appName: window.appName, title: window.title,
                  normalizedFrame: frame, displayID: display.id)
        windowID = window.id
        displayName = display.name
        displayIndex = index
    }

    fileprivate func belongsToSameApp(as window: DesktopWindow) -> Bool {
        if bundleID.isEmpty {
            return window.bundleID.isEmpty && !appName.isEmpty && appName == window.appName
        }
        return bundleID.caseInsensitiveCompare(window.bundleID) == .orderedSame
    }

    fileprivate func targetFrame(in area: CGRect) -> CGRect {
        // Round both edges independently so adjacent tiles share a boundary.
        // Keep the entire window reachable after a display disconnect or a
        // change in resolution, Dock placement, or menu bar height.
        func extent(_ start: CGFloat, _ end: CGFloat, in length: CGFloat) -> (CGFloat, CGFloat) {
            let origin = (start * length).rounded()
            let size = min(length, max(1, (end * length).rounded() - origin))
            return (min(length - size, max(0, origin)), size)
        }
        let (x, width) = extent(normalizedFrame.minX, normalizedFrame.maxX, in: area.width)
        let (y, height) = extent(normalizedFrame.minY, normalizedFrame.maxY, in: area.height)
        return CGRect(x: area.minX + x, y: area.minY + y, width: width, height: height)
    }
}

struct WorkspaceProfile: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var updatedAt: Date
    let windows: [SavedWindow]

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !windows.isEmpty && windows.allSatisfy { $0.normalizedFrame.isUsable }
    }

    // A reconnected monitor may have a new ID. Reserve every still-connected
    // display before considering names or indices, especially for two monitors
    // of the same model whose order has changed.
    private func targetDisplays(_ displays: [DisplayInfo]) -> [UInt32: DisplayInfo] {
        var seen = Set<UInt32>()
        let sources = windows.filter { seen.insert($0.displayID).inserted }
        var targets = [UInt32: DisplayInfo]()
        var available = displays
        func assign(_ find: (SavedWindow) -> DisplayInfo?) {
            for source in sources where targets[source.displayID] == nil {
                if let display = find(source) {
                    targets[source.displayID] = display
                    available.removeAll { $0.id == display.id }
                }
            }
        }
        assign { source in available.first { $0.id == source.displayID } }
        assign { source in
            let byName = available.filter { $0.name == source.displayName }
            return byName.count == 1 ? byName.first : nil
        }
        assign { source in
            guard let index = source.displayIndex, displays.indices.contains(index) else { return nil }
            return available.first { $0.id == displays[index].id }
        }
        assign { _ in available.first ?? displays.first }
        return targets
    }

    func placements(windows live: [DesktopWindow], displays: [DisplayInfo]) -> [WindowPlacement] {
        let usable = displays.filter { $0.visibleFrame.isUsable }
        guard !usable.isEmpty else { return [] }
        let targets = targetDisplays(usable)

        var used = Set<String>()
        var matches = [Int: WindowPlacement]()
        // Reserve exact matches across the whole workspace before filling in
        // renamed or relaunched windows. An early fallback must never take
        // another saved document's only exact match.
        func match(_ qualifies: (SavedWindow, DesktopWindow) -> Bool) {
            for (index, saved) in windows.enumerated() where matches[index] == nil {
                guard saved.normalizedFrame.isUsable,
                      let display = targets[saved.displayID] else { continue }
                let candidates = live.filter {
                    !used.contains($0.id) && saved.belongsToSameApp(as: $0) && qualifies(saved, $0)
                }
                guard let chosen = candidates.first(where: { $0.displayID == display.id }) ?? candidates.first else {
                    continue
                }
                used.insert(chosen.id)
                matches[index] = WindowPlacement(windowID: chosen.id, frame: saved.targetFrame(in: display.visibleFrame))
            }
        }
        match { $0.windowID == $1.id }
        match { !$0.title.isEmpty && $0.title == $1.title }
        match { _, _ in true }
        return windows.indices.compactMap { matches[$0] }
    }
}

extension CGRect {
    fileprivate var isUsable: Bool {
        size.width > 0 && size.height > 0 && minX.isFinite && maxX.isFinite && minY.isFinite && maxY.isFinite
    }
}
