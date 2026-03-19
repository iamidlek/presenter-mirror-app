import Cocoa
import FlutterMacOS
import ScreenCaptureKit

class PresenterMirrorPlugin: NSObject, FlutterPlugin {
    private var channel: FlutterMethodChannel!
    private var registrar: FlutterPluginRegistrar!

    private let displayManager = DisplayManager()
    private let clickForwarder = ClickForwarder()
    private let cursorMonitor = CursorMonitor()
    private var screenCapture: ScreenCaptureHandler?

    // Currently selected B display ID
    private var currentBDisplayId: UInt32 = 0

    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "com.presenter.mirror/native",
            binaryMessenger: registrar.messenger
        )
        let instance = PresenterMirrorPlugin()
        instance.channel = channel
        instance.registrar = registrar
        instance.screenCapture = ScreenCaptureHandler(textureRegistry: registrar.textures)
        instance.setupCursorMonitorCallback()
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    private func setupCursorMonitorCallback() {
        cursorMonitor.onEscape = { [weak self] screenX, screenY in
            // Warp cursor to escape position directly from native side
            CGWarpMouseCursorPosition(CGPoint(x: screenX, y: screenY))
            // Notify Flutter to update sync state
            DispatchQueue.main.async {
                self?.channel.invokeMethod("cursorEscaped", arguments: ["x": screenX, "y": screenY])
            }
        }
    }

    /// Convert NSScreen.frame (Cocoa bottom-left origin) to CG coordinates (top-left origin)
    private func cocoaToCGRect(_ cocoaRect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(
            x: cocoaRect.origin.x,
            y: primaryHeight - cocoaRect.origin.y - cocoaRect.height,
            width: cocoaRect.width,
            height: cocoaRect.height
        )
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {

        // ── Display management ──
        case "getDisplays":
            result(displayManager.getAllDisplays())

        case "setBDisplay":
            guard let args = call.arguments as? [String: Any],
                  let displayId = args["displayId"] as? Int else {
                result(FlutterError(code: "ARGS", message: "Missing displayId", details: nil))
                return
            }
            currentBDisplayId = UInt32(displayId)
            clickForwarder.setBDisplay(displayId: currentBDisplayId, displays: displayManager)
            result(nil)

        // ── Screen capture ──
        case "startCapture":
            guard let args = call.arguments as? [String: Any],
                  let displayId = args["displayId"] as? Int else {
                result(FlutterError(code: "ARGS", message: "Missing displayId", details: nil))
                return
            }
            let fps = args["fps"] as? Int ?? 30
            screenCapture?.startCapture(displayId: UInt32(displayId), fps: fps) { textureId in
                result(textureId)
            }

        case "stopCapture":
            screenCapture?.stopCapture()
            result(nil)

        // ── Mouse forwarding (Forward mode) ──
        case "forwardMouseDown":
            guard let args = call.arguments as? [String: Any] else {
                result(FlutterError(code: "ARGS", message: "Missing args", details: nil))
                return
            }
            clickForwarder.forwardMouseDown(payload: args)
            result(nil)

        case "forwardMouseMove":
            guard let args = call.arguments as? [String: Any] else {
                result(FlutterError(code: "ARGS", message: "Missing args", details: nil))
                return
            }
            clickForwarder.forwardMouseMove(payload: args)
            result(nil)

        case "forwardMouseUp":
            guard let args = call.arguments as? [String: Any] else {
                result(FlutterError(code: "ARGS", message: "Missing args", details: nil))
                return
            }
            clickForwarder.forwardMouseUp(payload: args)
            result(nil)

        case "forwardScroll":
            guard let args = call.arguments as? [String: Any] else {
                result(FlutterError(code: "ARGS", message: "Missing args", details: nil))
                return
            }
            clickForwarder.forwardScroll(payload: args)
            result(nil)

        // ── Sync mode ──
        case "syncEnter":
            clickForwarder.syncEnter()
            result(nil)

        case "syncMove":
            guard let args = call.arguments as? [String: Any] else {
                result(FlutterError(code: "ARGS", message: "Missing args", details: nil))
                return
            }
            clickForwarder.syncMove(payload: args)
            result(nil)

        case "syncLeave":
            clickForwarder.syncLeave()
            result(nil)

        case "syncLeaveAtWindowPosition":
            guard let args = call.arguments as? [String: Any],
                  let x = args["x"] as? Double,
                  let y = args["y"] as? Double else {
                result(FlutterError(code: "ARGS", message: "Missing x,y", details: nil))
                return
            }
            DispatchQueue.main.async { [weak self] in
                if let window = NSApplication.shared.mainWindow {
                    let frame = window.frame
                    let screenHeight = NSScreen.screens.first?.frame.height ?? 0
                    // Flutter coords: top-left origin, relative to window content
                    // Convert to CG screen coords (top-left origin)
                    let screenX = frame.origin.x + x
                    let screenY = screenHeight - frame.origin.y - frame.size.height + y
                    self?.clickForwarder.syncLeaveAt(CGPoint(x: screenX, y: screenY))
                }
            }
            result(nil)

        case "syncStartMonitor":
            DispatchQueue.main.async { [weak self] in
                guard let self = self,
                      let display = self.displayManager.getDisplay(id: self.currentBDisplayId),
                      let window = NSApplication.shared.mainWindow else { return }

                let headerH = MainFlutterWindow.headerHeight

                // Convert B display bounds from Cocoa to CG coordinates
                let cgBDisplayBounds = self.cocoaToCGRect(display.bounds)

                // Window frame in CG coordinates
                let cgWindowBounds = self.cocoaToCGRect(window.frame)

                // Mirror panel = window minus header (header is at top in CG = lower y values)
                let cgPanelBounds = CGRect(
                    x: cgWindowBounds.origin.x,
                    y: cgWindowBounds.origin.y + headerH,
                    width: cgWindowBounds.width,
                    height: cgWindowBounds.height - headerH
                )

                self.cursorMonitor.start(bDisplayBounds: cgBDisplayBounds, panelBounds: cgPanelBounds)
            }
            result(nil)

        case "syncStopMonitor":
            cursorMonitor.stop()
            result(nil)

        // ── Cursor control ──
        case "warpCursor":
            guard let args = call.arguments as? [String: Any],
                  let x = args["x"] as? Double,
                  let y = args["y"] as? Double else {
                result(FlutterError(code: "ARGS", message: "Missing x,y", details: nil))
                return
            }
            CGWarpMouseCursorPosition(CGPoint(x: x, y: y))
            result(nil)

        case "resetForwarder":
            clickForwarder.reset()
            result(nil)

        // ── B overlay window ──
        case "startMirror":
            guard let args = call.arguments as? [String: Any],
                  let displayId = args["displayId"] as? Int else {
                result(FlutterError(code: "ARGS", message: "Missing displayId", details: nil))
                return
            }
            displayManager.createBWindow(displayId: UInt32(displayId))
            result(nil)

        case "stopMirror":
            displayManager.destroyBWindow()
            result(nil)

        // ── Config (via UserDefaults) ──
        case "getConfig":
            result(ConfigStore.shared.getConfig())

        case "setConfig":
            guard let args = call.arguments as? [String: Any] else {
                result(FlutterError(code: "ARGS", message: "Missing config", details: nil))
                return
            }
            ConfigStore.shared.setConfig(args)
            result(nil)

        // ── Window ──
        case "setWindowAspectRatio":
            guard let args = call.arguments as? [String: Any],
                  let ratio = args["ratio"] as? Double else {
                result(FlutterError(code: "ARGS", message: "Missing ratio", details: nil))
                return
            }
            DispatchQueue.main.async {
                let headerH = MainFlutterWindow.headerHeight

                // Clear aspect ratio constraint if ratio is invalid
                guard ratio > 0 else {
                    MainFlutterWindow.targetAspectRatio = nil
                    return
                }

                // Store ratio for windowWillResize delegate enforcement
                MainFlutterWindow.targetAspectRatio = CGFloat(ratio)

                if let window = NSApplication.shared.mainWindow {
                    // Clear contentAspectRatio — we handle it ourselves in windowWillResize
                    // (contentAspectRatio doesn't account for the header offset)
                    window.contentAspectRatio = NSSize(width: 0, height: 0)

                    // Update minSize: mirror area at minWidth must respect ratio + header
                    let minWidth: CGFloat = 640
                    let minMirrorHeight = minWidth / CGFloat(ratio)
                    window.minSize = NSSize(width: minWidth, height: minMirrorHeight + headerH)

                    // Adjust current window to match the new ratio immediately
                    let currentFrame = window.frame
                    let contentRect = window.contentRect(forFrameRect: currentFrame)
                    let mirrorHeight = contentRect.width / CGFloat(ratio)
                    let newContentHeight = mirrorHeight + headerH

                    let adjustedContentRect = NSRect(
                        x: 0, y: 0,
                        width: contentRect.width,
                        height: newContentHeight
                    )
                    let adjustedFrameSize = window.frameRect(forContentRect: adjustedContentRect).size
                    let clampedHeight = max(adjustedFrameSize.height, window.minSize.height)

                    var newFrame = currentFrame
                    newFrame.size.height = clampedHeight
                    // Keep top edge fixed (Cocoa origin is bottom-left)
                    newFrame.origin.y += currentFrame.size.height - clampedHeight
                    window.setFrame(newFrame, display: true, animate: true)
                }
            }
            result(nil)

        // ── Permissions ──
        case "checkPermissions":
            checkAccessibilityPermission()
            result(nil)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func checkAccessibilityPermission() {
        let trusted = AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        )
        if !trusted {
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Accessibility Permission Required"
                alert.informativeText = "Presenter Mirror needs Accessibility permission to control the mouse cursor. Please grant access in System Settings > Privacy & Security > Accessibility."
                alert.alertStyle = .warning
                alert.addButton(withTitle: "Open System Settings")
                alert.addButton(withTitle: "Later")
                if alert.runModal() == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
            }
        }
    }
}
