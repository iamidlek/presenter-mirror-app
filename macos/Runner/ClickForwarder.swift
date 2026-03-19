import Cocoa

class ClickForwarder {
    private var bDisplayId: UInt32 = 0
    private var bBounds: CGRect = .zero
    private var bScaleFactor: CGFloat = 1.0

    private var generation: Int = 0
    private var isDragging = false
    private var dragButtonPressed = false
    private var savedAPos: CGPoint = .zero
    private var syncEnterPos: CGPoint = .zero

    private let queue = DispatchQueue(label: "com.presenter.mirror.forwarder")

    func setBDisplay(displayId: UInt32, displays: DisplayManager) {
        self.bDisplayId = displayId
        if let display = displays.getDisplay(id: displayId) {
            self.bBounds = display.bounds
            // macOS: nut-js uses logical points (scale factor = 1)
            self.bScaleFactor = 1.0
        }
    }

    func reset() {
        generation += 1
        isDragging = false
        dragButtonPressed = false
    }

    // ── Coordinate conversion ──
    // Preview coords → B display coords (macOS uses logical points)
    private func convertCoords(payload: [String: Any]) -> CGPoint? {
        guard let x = payload["x"] as? Double,
              let y = payload["y"] as? Double,
              let previewW = payload["previewW"] as? Double,
              let previewH = payload["previewH"] as? Double,
              previewW > 0, previewH > 0 else { return nil }

        let sf = bScaleFactor
        let realX = bBounds.origin.x * sf + (x / previewW) * bBounds.size.width * sf
        let realY = bBounds.origin.y * sf + (y / previewH) * bBounds.size.height * sf

        return CGPoint(x: realX, y: realY)
    }

    // ── Forward mode ──

    func forwardMouseDown(payload: [String: Any]) {
        generation += 1
        let gen = generation

        guard let target = convertCoords(payload: payload) else { return }
        let button = payload["button"] as? String ?? "left"

        queue.async { [weak self] in
            guard let self = self, gen == self.generation else { return }

            self.savedAPos = NSEvent.mouseLocation.flippedY
            self.isDragging = true
            self.dragButtonPressed = false

            CGWarpMouseCursorPosition(target)

            let eventType: CGEventType = button == "right" ? .rightMouseDown : .leftMouseDown
            let mouseButton: CGMouseButton = button == "right" ? .right : .left

            if let event = CGEvent(mouseEventSource: nil, mouseType: eventType, mouseCursorPosition: target, mouseButton: mouseButton) {
                event.post(tap: .cghidEventTap)
            }
            self.dragButtonPressed = true
        }
    }

    func forwardMouseMove(payload: [String: Any]) {
        let gen = generation
        guard let target = convertCoords(payload: payload) else { return }

        queue.async { [weak self] in
            guard let self = self, gen == self.generation, self.isDragging else { return }

            if !self.dragButtonPressed {
                // First move - press button
                if let event = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: target, mouseButton: .left) {
                    event.post(tap: .cghidEventTap)
                }
                self.dragButtonPressed = true
            }

            if let event = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: target, mouseButton: .left) {
                event.post(tap: .cghidEventTap)
            }
        }
    }

    func forwardMouseUp(payload: [String: Any]) {
        let gen = generation
        guard let target = convertCoords(payload: payload) else { return }

        queue.async { [weak self] in
            guard let self = self, gen == self.generation else { return }

            if self.dragButtonPressed {
                if let event = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: target, mouseButton: .left) {
                    event.post(tap: .cghidEventTap)
                }
            }

            self.isDragging = false
            self.dragButtonPressed = false

            // Restore cursor to original A position
            CGWarpMouseCursorPosition(self.savedAPos)
        }
    }

    func forwardScroll(payload: [String: Any]) {
        guard let target = convertCoords(payload: payload) else { return }
        let scrollDelta = payload["scrollDelta"] as? Double ?? 0
        let lines = Int32(scrollDelta)

        let savedPos = NSEvent.mouseLocation.flippedY

        queue.async {
            CGWarpMouseCursorPosition(target)

            if let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0) {
                event.post(tap: .cghidEventTap)
            }

            // Restore cursor
            CGWarpMouseCursorPosition(savedPos)
        }
    }

    // ── Sync mode ──

    func syncEnter() {
        syncEnterPos = NSEvent.mouseLocation.flippedY
    }

    func syncMove(payload: [String: Any]) {
        guard let target = convertCoords(payload: payload) else { return }

        queue.async {
            CGWarpMouseCursorPosition(target)
        }
    }

    func syncLeave() {
        // Restore cursor to position when sync panel was entered
        CGWarpMouseCursorPosition(syncEnterPos)
    }

    func syncLeaveAt(_ screenPos: CGPoint) {
        // Restore cursor to a specific screen position (exit point)
        CGWarpMouseCursorPosition(screenPos)
    }
}

// Helper: NSEvent.mouseLocation returns bottom-left origin; CGEvent uses top-left
extension NSPoint {
    var flippedY: CGPoint {
        guard let mainScreen = NSScreen.screens.first else { return CGPoint(x: x, y: y) }
        return CGPoint(x: x, y: mainScreen.frame.height - y)
    }
}
