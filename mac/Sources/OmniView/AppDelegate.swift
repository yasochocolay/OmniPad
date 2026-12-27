import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let engine = CaptureEngine()
    private let chrome = Chrome()
    private var window: NSWindow!
    private var monitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        makeWindow()

        chrome.canHide = { [weak self] in self?.engine.phase == .live }
        chrome.visibilityChanged = { [weak self] in self?.showWindowButtons($0) }
        chrome.wake()

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .keyDown]) { [weak self] event in
            guard let self = self, event.window === self.window else { return event }
            if event.type != .keyDown {
                self.chrome.wake()
            } else if event.keyCode == 53, self.chrome.isFullScreen {  // Esc
                self.window.toggleFullScreen(nil)
                return nil
            }
            return event
        }

        NSApp.activate(ignoringOtherApps: true)
        #if DEBUG
        if let preview = ProcessInfo.processInfo.environment["OMNIVIEW_PREVIEW"] {
            engine.startPreview(preview == "nosignal" ? .noSignal : preview == "nosource" ? .noSource : .live)
            if preview == "settings" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.chrome.isSettingsOpen = true } }
            return
        }
        #endif
        engine.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: - Window

    private func makeWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "OmniView"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.collectionBehavior = [.fullScreenPrimary]
        window.acceptsMouseMovedEvents = true
        window.delegate = self
        window.contentView = NSHostingView(rootView: RootView(engine: engine, chrome: chrome))
        window.contentAspectRatio = NSSize(width: 16, height: 9)
        window.contentMinSize = NSSize(width: 640, height: 360)
        window.center()
        window.setFrameAutosaveName("OmniView")
        window.makeKeyAndOrderFront(nil)
    }

    /// The close, minimise and zoom buttons fade with the controls, and the pointer goes with them.
    private func showWindowButtons(_ visible: Bool) {
        if !chrome.isFullScreen {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                window.standardWindowButton(.closeButton)?.superview?.animator().alphaValue = visible ? 1 : 0
            }
        }
        if !visible, window.isKeyWindow, window.frame.contains(NSEvent.mouseLocation) {
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        chrome.isFullScreen = true
        window.standardWindowButton(.closeButton)?.superview?.alphaValue = 1
    }

    func windowDidEnterFullScreen(_ notification: Notification) { chrome.wake() }

    func windowDidExitFullScreen(_ notification: Notification) {
        chrome.isFullScreen = false
        chrome.wake()
    }

    // MARK: - Menu

    private func makeMenu() -> NSMenu {
        let bar = NSMenu()

        let app = submenu("OmniView", in: bar)
        app.addItem(withTitle: "À propos d'OmniView", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Masquer OmniView", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quitter OmniView", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let view = submenu("Présentation", in: bar)
        add("Plein écran", #selector(toggleFullScreen), "f", [], to: view)
        add("Taille réelle (1080p)", #selector(actualSize), "1", .command, to: view)
        view.addItem(.separator())
        add("Relancer la capture", #selector(restartCapture), "r", .command, to: view)

        let sound = submenu("Son", in: bar)
        add("Couper le son", #selector(toggleMute), "m", [], to: sound)
        add("Augmenter le volume", #selector(volumeUp), String(UnicodeScalar(NSUpArrowFunctionKey)!), .command, to: sound)
        add("Baisser le volume", #selector(volumeDown), String(UnicodeScalar(NSDownArrowFunctionKey)!), .command, to: sound)

        let windows = submenu("Fenêtre", in: bar)
        windows.addItem(withTitle: "Placer dans le Dock", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "Fermer", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        return bar
    }

    private func submenu(_ title: String, in bar: NSMenu) -> NSMenu {
        let menu = NSMenu(title: title)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        bar.addItem(item)
        return menu
    }

    private func add(_ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        menu.addItem(item)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleMute):
            item.state = engine.isMuted ? .on : .off
            return engine.activeAudio != nil
        case #selector(volumeUp), #selector(volumeDown):
            return engine.activeAudio != nil
        case #selector(actualSize):
            return !chrome.isFullScreen
        default:
            return true
        }
    }

    @objc private func toggleFullScreen() { window.toggleFullScreen(nil) }
    @objc private func restartCapture() { engine.restart() }
    @objc private func toggleMute() { engine.isMuted.toggle(); chrome.wake() }
    @objc private func volumeUp() { changeVolume(by: 0.1) }
    @objc private func volumeDown() { changeVolume(by: -0.1) }

    private func changeVolume(by step: Double) {
        engine.isMuted = false
        engine.volume = min(1, max(0, engine.volume + step))
        chrome.wake()
    }

    /// One picture pixel per screen pixel, so nothing is rescaled.
    @objc private func actualSize() {
        let scale = window.backingScaleFactor
        window.setContentSize(NSSize(width: 1920 / scale, height: 1080 / scale))
        window.center()
    }
}
