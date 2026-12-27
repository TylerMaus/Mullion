import AppKit
import ApplicationServices

/// Listen without intercepting clicks. Defer Accessibility queries until a drag
/// actually reaches an edge, then verify a window moved along with the pointer.
@MainActor
final class EdgeSnapMonitor {
    private struct Drag {
        let app: NSRunningApplication
        let frame: CGRect
        let point: CGPoint
    }

    private weak var service: WindowService?
    private var monitor: Any?
    private var timer: Timer?
    private var drag: Drag?
    private var preview: NSPanel?
    private var element: AXUIElement?
    private var shown: CGRect?

    init(service: WindowService) {
        self.service = service
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            guard let self else { return }
            if event.type == .leftMouseDown {
                self.begin()
            } else {
                self.update(released: true)
            }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        reset()
    }

    private func reset() {
        timer?.invalidate()
        timer = nil
        drag = nil
        element = nil
        hide()
    }

    private func hide() {
        if shown != nil { preview?.orderOut(nil) }
        shown = nil
    }

    private var pointer: CGPoint {
        let location = NSEvent.mouseLocation
        return CGPoint(x: location.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - location.y)
    }

    private func begin() {
        reset()
        let point = pointer
        guard service?.isTrusted == true, let hit = VisibleWindows().hit(at: point),
              let app = NSRunningApplication(processIdentifier: hit.pid), WindowService.eligible(app) else { return }
        drag = Drag(app: app, frame: hit.frame, point: point)

        // WindowServer can consume drag events during a native title-bar move.
        // Poll only for the duration of a press and stop even if mouse-up is lost.
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated {
                self.update(released: NSEvent.pressedMouseButtons & 1 == 0)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func update(released: Bool) {
        guard let drag, let service else { return }
        defer { if released { reset() } }
        let point = pointer
        guard !NSEvent.modifierFlags.contains(.option),
              hypot(point.x - drag.point.x, point.y - drag.point.y) >= 12 else { hide(); return }
        let screens = service.displays()
        guard let screen = screens.first(where: { $0.frame.contains(point) }) ??
                           screens.first(where: { $0.frame.insetBy(dx: -0.5, dy: -0.5).contains(point) }),
              let action = WindowGeometry.edgeAction(at: point, in: screen.frame),
              let target = WindowGeometry.tiled(action, in: screen.visibleFrame, current: drag.frame, gap: service.gap)
        else { hide(); return }

        if element == nil {
            let root = AXUIElementCreateApplication(drag.app.processIdentifier).withTimeout()
            guard let candidate = root.element(kAXFocusedWindowAttribute),
                  let frame = try? candidate.snapshot().frame,
                  Self.isMoving(frame, from: drag.frame, start: drag.point, pointer: point)
            else { return }
            element = candidate
        }
        if released {
            if let element {
                service.snap(element, app: drag.app, from: drag.frame, to: target, action: action)
            }
        } else if shown != target, let top = NSScreen.screens.first?.frame.maxY {
            shown = target
            show(WindowGeometry.flip(target, primaryTop: top))
        }
    }

    /// Ignore selecting text, dragging files, and resizing a window by its border.
    nonisolated static func isMoving(_ frame: CGRect, from original: CGRect,
                                     start: CGPoint, pointer: CGPoint) -> Bool {
        let dx = frame.minX - original.minX
        let dy = frame.minY - original.minY
        return abs(frame.width - original.width) <= 8 && abs(frame.height - original.height) <= 8 &&
            hypot(dx, dy) > 8 && abs(pointer.x - start.x - dx) <= 40 && abs(pointer.y - start.y - dy) <= 80
    }

    private func show(_ frame: CGRect) {
        let panel: NSPanel
        if let preview {
            panel = preview
        } else {
            panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .floating
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .transient]
            panel.contentView?.wantsLayer = true
            panel.contentView?.layer?.cornerRadius = 14
            panel.contentView?.layer?.borderWidth = 2
            preview = panel
        }
        panel.contentView?.layer?.borderColor = NSColor.systemIndigo.withAlphaComponent(0.85).cgColor
        panel.contentView?.layer?.backgroundColor = NSColor.systemIndigo.withAlphaComponent(0.18).cgColor
        panel.setFrame(frame.insetBy(dx: 3, dy: 3), display: true)
        panel.orderFrontRegardless()
    }
}
