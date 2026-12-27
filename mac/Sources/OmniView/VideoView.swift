import AVFoundation
import SwiftUI

/// The picture itself.
struct VideoView: NSViewRepresentable {
    let display: LiveDisplay
    let session: AVCaptureSession
    /// Falls back to the system's own preview, slower, for cards whose frames cannot be drawn directly.
    let usesSystemPreview: Bool

    func makeNSView(context: Context) -> VideoSurface { VideoSurface(picture: display.layer) }

    func updateNSView(_ view: VideoSurface, context: Context) {
        if usesSystemPreview { view.useSystemPreview(of: session) }
    }
}

final class VideoSurface: NSView {
    private var picture: CALayer
    private var isSystemPreview = false

    init(picture: CALayer) {
        self.picture = picture
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func useSystemPreview(of session: AVCaptureSession) {
        guard !isSystemPreview else { return }
        isSystemPreview = true
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspect
        picture.removeFromSuperlayer()
        picture = preview
        layer?.addSublayer(preview)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.frame = bounds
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
