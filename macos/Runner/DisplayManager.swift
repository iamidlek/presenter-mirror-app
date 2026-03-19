import Cocoa

class DisplayManager {
    private var bWindow: NSWindow?

    struct DisplayData {
        let id: UInt32
        let bounds: CGRect
        let scaleFactor: CGFloat
        let isPrimary: Bool
    }

    func getAllDisplays() -> [[String: Any]] {
        var result: [[String: Any]] = []

        let screens = NSScreen.screens
        for (index, screen) in screens.enumerated() {
            let displayId = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 ?? 0
            let frame = screen.frame
            let isPrimary = index == 0

            let label = "Display \(index + 1) (\(Int(frame.width))x\(Int(frame.height)))"

            result.append([
                "id": Int(displayId),
                "label": label,
                "bounds": [
                    "x": frame.origin.x,
                    "y": frame.origin.y,
                    "width": frame.size.width,
                    "height": frame.size.height,
                ],
                "scaleFactor": screen.backingScaleFactor,
                "isPrimary": isPrimary,
            ])
        }
        return result
    }

    func getDisplay(id: UInt32) -> DisplayData? {
        for (index, screen) in NSScreen.screens.enumerated() {
            let screenId = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 ?? 0
            if screenId == id {
                return DisplayData(
                    id: screenId,
                    bounds: screen.frame,
                    scaleFactor: screen.backingScaleFactor,
                    isPrimary: index == 0
                )
            }
        }
        return nil
    }

    func createBWindow(displayId: UInt32) {
        destroyBWindow()

        guard let displayData = getDisplay(id: displayId) else { return }

        DispatchQueue.main.async { [weak self] in
            let window = NSWindow(
                contentRect: displayData.bounds,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )

            window.backgroundColor = NSColor.clear
            window.isOpaque = false
            window.hasShadow = false
            window.level = .screenSaver
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .stationary]

            // Create a view that hides cursor
            let view = CursorHidingView(frame: displayData.bounds)
            window.contentView = view

            window.setFrame(displayData.bounds, display: true)
            window.orderFrontRegardless()

            self?.bWindow = window
        }
    }

    func destroyBWindow() {
        DispatchQueue.main.async { [weak self] in
            self?.bWindow?.orderOut(nil)
            self?.bWindow = nil
        }
    }
}

// NSView that hides cursor when mouse enters
class CursorHidingView: NSView {
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: NSCursor(image: NSImage(size: NSSize(width: 1, height: 1)), hotSpot: .zero))
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()
    }
}
