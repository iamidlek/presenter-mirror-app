import Cocoa

class CursorMonitor {
    var onEscape: ((Double, Double) -> Void)?

    private var timer: DispatchSourceTimer?
    private var bDisplayBounds: CGRect = .zero
    private var panelBounds: CGRect = .zero
    private var edgeFrameCount = 0

    private static let edgeThresholdPx: CGFloat = 2
    private static let edgeFramesToEscape = 12    // ~200ms at 16ms tick
    private static let monitorGraceMs = 400
    private static let pollIntervalMs = 16

    func start(bDisplayBounds: CGRect, panelBounds: CGRect) {
        stop()

        self.bDisplayBounds = bDisplayBounds
        self.panelBounds = panelBounds
        self.edgeFrameCount = 0

        // Grace period before starting monitor
        DispatchQueue.global(qos: .userInteractive).asyncAfter(
            deadline: .now() + .milliseconds(CursorMonitor.monitorGraceMs)
        ) { [weak self] in
            self?.startPolling()
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
        edgeFrameCount = 0
    }

    private func startPolling() {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        timer.schedule(
            deadline: .now(),
            repeating: .milliseconds(CursorMonitor.pollIntervalMs)
        )
        timer.setEventHandler { [weak self] in
            self?.checkCursorPosition()
        }
        timer.resume()
        self.timer = timer
    }

    private func checkCursorPosition() {
        // Get cursor position (top-left origin in CG coordinates)
        let cursorPos = NSEvent.mouseLocation.flippedY

        let bounds = bDisplayBounds
        let threshold = CursorMonitor.edgeThresholdPx

        let isOutside = cursorPos.x < bounds.minX ||
                        cursorPos.x > bounds.maxX ||
                        cursorPos.y < bounds.minY ||
                        cursorPos.y > bounds.maxY

        let isAtEdge = cursorPos.x <= bounds.minX + threshold ||
                       cursorPos.x >= bounds.maxX - threshold ||
                       cursorPos.y <= bounds.minY + threshold ||
                       cursorPos.y >= bounds.maxY - threshold

        if isOutside {
            triggerEscape(cursorPos: cursorPos)
            return
        }

        if isAtEdge {
            edgeFrameCount += 1
            if edgeFrameCount >= CursorMonitor.edgeFramesToEscape {
                triggerEscape(cursorPos: cursorPos)
            }
        } else {
            edgeFrameCount = 0
        }
    }

    private func triggerEscape(cursorPos: CGPoint) {
        stop()

        // Map B display cursor position back to panel coordinates
        let bounds = bDisplayBounds
        let panel = panelBounds

        let ratioX = (cursorPos.x - bounds.minX) / bounds.width
        let ratioY = (cursorPos.y - bounds.minY) / bounds.height

        let panelX = panel.origin.x + ratioX * panel.width
        let panelY = panel.origin.y + ratioY * panel.height

        onEscape?(panelX, panelY)
    }
}
