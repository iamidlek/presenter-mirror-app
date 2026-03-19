import Cocoa
import FlutterMacOS
import ScreenCaptureKit
import CoreMedia
import CoreVideo

@available(macOS 12.3, *)
class ScreenCaptureHandler: NSObject, FlutterTexture, SCStreamOutput {
    private let textureRegistry: FlutterTextureRegistry
    private var textureId: Int64 = -1
    private var stream: SCStream?
    private var latestBuffer: CVPixelBuffer?
    private let bufferLock = NSLock()

    init(textureRegistry: FlutterTextureRegistry) {
        self.textureRegistry = textureRegistry
        super.init()
    }

    // FlutterTexture protocol
    func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
        bufferLock.lock()
        defer { bufferLock.unlock() }
        guard let buffer = latestBuffer else { return nil }
        return Unmanaged.passRetained(buffer)
    }

    func startCapture(displayId: UInt32, fps: Int, completion: @escaping (Int64?) -> Void) {
        stopCapture()

        // Register texture
        textureId = textureRegistry.register(self)

        Task {
            do {
                let content = try await SCShareableContent.current
                guard let display = content.displays.first(where: { $0.displayID == displayId }) else {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }

                let filter = SCContentFilter(display: display, excludingWindows: [])

                let config = SCStreamConfiguration()
                config.width = Int(display.width)
                config.height = Int(display.height)
                config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = true

                let stream = SCStream(filter: filter, configuration: config, delegate: nil)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .global(qos: .userInteractive))
                try await stream.startCapture()

                self.stream = stream

                DispatchQueue.main.async { [weak self] in
                    completion(self?.textureId)
                }
            } catch {
                debugPrint("Screen capture error: \(error)")
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    func stopCapture() {
        if let stream = stream {
            Task {
                try? await stream.stopCapture()
            }
            self.stream = nil
        }

        if textureId >= 0 {
            textureRegistry.unregisterTexture(textureId)
            textureId = -1
        }

        bufferLock.lock()
        latestBuffer = nil
        bufferLock.unlock()
    }

    // SCStreamOutput delegate
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        guard let pixelBuffer = sampleBuffer.imageBuffer else { return }

        bufferLock.lock()
        latestBuffer = pixelBuffer
        bufferLock.unlock()

        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.textureId >= 0 else { return }
            self.textureRegistry.textureFrameAvailable(self.textureId)
        }
    }
}

// Fallback for older macOS (should not happen on modern systems)
class ScreenCaptureHandlerLegacy: NSObject, FlutterTexture {
    private let textureRegistry: FlutterTextureRegistry

    init(textureRegistry: FlutterTextureRegistry) {
        self.textureRegistry = textureRegistry
    }

    func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? { nil }

    func startCapture(displayId: UInt32, fps: Int, completion: @escaping (Int64?) -> Void) {
        completion(nil)
    }

    func stopCapture() {}
}
