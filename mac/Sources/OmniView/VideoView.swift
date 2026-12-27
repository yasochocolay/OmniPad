import AVFoundation
import SwiftUI

/// The picture itself: the system's preview layer, drawn by the GPU straight from the card.
struct VideoView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> VideoSurface { VideoSurface(session: session) }
    func updateNSView(_ view: VideoSurface, context: Context) {}
}

final class VideoSurface: NSView {
    private let preview: AVCaptureVideoPreviewLayer

    init(session: AVCaptureSession) {
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        preview.videoGravity = .resizeAspect
        layer?.addSublayer(preview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview.frame = bounds
        CATransaction.commit()
    }

    /// Double-click: full screen. Drag: moves the window.
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.toggleFullScreen(nil)
        } else if let window = window, !window.styleMask.contains(.fullScreen) {
            window.performDrag(with: event)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
