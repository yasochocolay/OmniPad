import AppKit

/// Visibility of everything drawn over the game: controls, window buttons and pointer.
final class Chrome: ObservableObject {
    @Published private(set) var isVisible = true
    @Published var isSettingsOpen = false { didSet { wake() } }
    @Published var isFullScreen = false
    var isPointerOverControls = false

    /// Tells whether a game picture is on screen; controls only fade in that case.
    var canHide: () -> Bool = { false }
    var visibilityChanged: (Bool) -> Void = { _ in }

    private var timer: Timer?

    func wake() {
        if !isVisible {
            isVisible = true
            visibilityChanged(true)
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in self?.hideIfIdle() }
    }

    private func hideIfIdle() {
        guard isVisible, canHide(), !isSettingsOpen, !isPointerOverControls else { return }
        timer?.invalidate()
        isVisible = false
        visibilityChanged(false)
    }
}
