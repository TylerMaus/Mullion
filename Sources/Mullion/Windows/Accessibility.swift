import AppKit
import ApplicationServices

enum WindowError: LocalizedError {
    case access, noWindow, unavailable, unsupported, noHistory, noDisplay, onlyDisplay, rejected

    var errorDescription: String? {
        switch self {
        case .access: "Allow Mullion in System Settings → Privacy & Security → Accessibility."
        case .noWindow: "Select an open window to arrange."
        case .unavailable: "This window is no longer visible. Select another window."
        case .unsupported: "Choose a regular window outside full screen."
        case .noHistory: "This window has no earlier position to restore."
        case .noDisplay: "No usable display was found."
        case .onlyDisplay: "Connect another display to move this window."
        case .rejected: "The app wouldn’t let Mullion move or resize this window."
        }
    }
}

/// Layer-zero bounds identify windows on this Space without requesting pixel data
/// or depending on window titles, which Quartz redacts without Screen Recording.
struct VisibleWindows {
    private let frames: [(pid: pid_t, frame: CGRect)]

    init() {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        self.init(metadata: CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? [])
    }

    init(metadata: [[String: Any]]) {
        frames = metadata.compactMap { row in
            guard row[kCGWindowLayer as String] as? Int == 0,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let pid = row[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), !frame.isEmpty else { return nil }
            return (pid, frame)
        }
    }

    var processIDs: [pid_t] { frames.map(\.pid) }

    func hit(at point: CGPoint) -> (pid: pid_t, frame: CGRect)? {
        frames.first { $0.frame.contains(point) }
    }

    func order(of rect: CGRect, for pid: pid_t) -> Int? {
        // Some apps report a small extra border to Quartz.
        frames.firstIndex { owner, frame in
            owner == pid && abs(frame.minX - rect.minX) <= 8 && abs(frame.minY - rect.minY) <= 8 &&
            abs(frame.maxX - rect.maxX) <= 8 && abs(frame.maxY - rect.maxY) <= 8
        }
    }
}

struct WindowSnapshot {
    let frame: CGRect
    let title: String
}

extension AXUIElement {
    func withTimeout() -> AXUIElement {
        AXUIElementSetMessagingTimeout(self, 0.35)
        return self
    }

    func attribute(_ name: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }

    func element(_ name: String) -> AXUIElement? {
        guard let value = attribute(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement).withTimeout()
    }

    /// Fetch in one round trip. Missing individual attributes are AXError values.
    func snapshot() throws -> WindowSnapshot {
        let keys = [kAXPositionAttribute, kAXSizeAttribute, kAXRoleAttribute, kAXSubroleAttribute,
                    kAXMinimizedAttribute, "AXFullScreen", kAXTitleAttribute]
        var array: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(self, keys as CFArray, [], &array) == .success,
              let values = array as? [AnyObject], values.count == keys.count else { throw WindowError.unavailable }
        guard values[2] as? String == kAXWindowRole,
              values[4] as? Bool != true, values[5] as? Bool != true else { throw WindowError.unsupported }
        if let role = values[3] as? String, role != kAXStandardWindowSubrole && role != kAXUnknownSubrole {
            throw WindowError.unsupported
        }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard CFGetTypeID(values[0]) == AXValueGetTypeID(), CFGetTypeID(values[1]) == AXValueGetTypeID(),
              AXValueGetValue(values[0] as! AXValue, .cgPoint, &position),
              AXValueGetValue(values[1] as! AXValue, .cgSize, &size),
              position.x.isFinite, position.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { throw WindowError.unavailable }
        return WindowSnapshot(frame: CGRect(origin: position, size: size), title: values[6] as? String ?? "")
    }

    private func canSet(_ attribute: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(self, attribute as CFString, &settable) == .success && settable.boolValue
    }

    func place(from original: CGRect, to target: CGRect, action: TileAction?) throws {
        var size = target.size
        var origin = target.origin
        let resize = size != original.size
        guard target.size.width > 0, target.size.height > 0,
              [target.minX, target.minY, target.width, target.height].allSatisfy(\.isFinite),
              canSet(kAXPositionAttribute), !resize || canSet(kAXSizeAttribute),
              let newSize = AXValueCreate(.cgSize, &size) else { throw WindowError.rejected }

        func position() -> Bool {
            guard let point = AXValueCreate(.cgPoint, &origin) else { return false }
            return AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, point) == .success
        }

        // Move first to cross screens, resize there, then anchor again. The system can
        // constrain the first move while the old, larger dimensions are still in effect.
        if resize {
            if origin != original.origin { _ = position() }
            guard AXUIElementSetAttributeValue(self, kAXSizeAttribute as CFString, newSize) == .success else {
                throw WindowError.rejected
            }
            // Respect apps that use size increments or minimum sizes, such as Terminal.
            if let actual = try? snapshot().frame {
                switch action {
                case .right, .topRight, .bottomRight, .rightThird, .rightTwoThirds:
                    origin.x = target.maxX - actual.width
                case .centerThird: origin.x = (target.midX - actual.width / 2).rounded()
                default: break
                }
                if action == .bottom || action == .bottomLeft || action == .bottomRight {
                    origin.y = target.maxY - actual.height
                }
            }
        }
        guard position() else { throw WindowError.rejected }
    }
}
