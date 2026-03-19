import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSWindowDelegate {
    static var targetAspectRatio: CGFloat?
    /// Flutter ControlBar height (matches control_bar.dart height: 44)
    static let headerHeight: CGFloat = 44.0

    // Prevent Flutter from overriding our delegate
    override var delegate: NSWindowDelegate? {
        get { return super.delegate }
        set {
            // Always keep self as delegate for windowWillResize enforcement
            if newValue === self || newValue == nil {
                super.delegate = newValue
            } else {
                super.delegate = self
            }
        }
    }

    override func awakeFromNib() {
        let flutterViewController = FlutterViewController()
        let windowFrame = self.frame
        self.contentViewController = flutterViewController
        self.setFrame(windowFrame, display: true)

        // Register generated plugins
        RegisterGeneratedPlugins(registry: flutterViewController)

        // Register our custom plugin
        PresenterMirrorPlugin.register(
            with: flutterViewController.registrar(forPlugin: "PresenterMirrorPlugin")
        )

        // Window setup matching Electron version
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden
        self.styleMask.insert(.fullSizeContentView)
        self.backgroundColor = NSColor(red: 0.07, green: 0.07, blue: 0.07, alpha: 1.0)
        self.minSize = NSSize(width: 640, height: 400)
        self.setContentSize(NSSize(width: 1280, height: 800))

        // Enable window dragging from custom title bar area
        self.isMovableByWindowBackground = true

        super.awakeFromNib()

        // Set delegate after super.awakeFromNib to avoid Flutter overriding it
        self.delegate = self
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let ratio = MainFlutterWindow.targetAspectRatio else {
            return frameSize
        }

        let headerH = MainFlutterWindow.headerHeight

        // Calculate content size from proposed frame size
        let contentRect = contentRect(forFrameRect: NSRect(origin: .zero, size: frameSize))

        // Mirror area = content minus header; enforce aspect ratio on mirror area only
        let mirrorHeight = contentRect.width / ratio
        let totalContentHeight = mirrorHeight + headerH

        // Build new content rect with enforced aspect ratio for mirror area
        let adjustedContentRect = NSRect(
            x: 0, y: 0,
            width: contentRect.width,
            height: totalContentHeight
        )

        // Convert back to frame size
        let adjustedFrame = frameRect(forContentRect: adjustedContentRect)
        return adjustedFrame.size
    }
}
