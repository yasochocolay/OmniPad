import OmniViewCore
import SwiftUI

enum Theme {
    static let cyan = Color(red: 0x22 / 255, green: 0xE1 / 255, blue: 0xFF / 255)
    static let violet = Color(red: 0x7B / 255, green: 0x6C / 255, blue: 0xFF / 255)
    static let pink = Color(red: 0xFF / 255, green: 0x4F / 255, blue: 0xD8 / 255)
    static let night = Color(red: 0x0A / 255, green: 0x09 / 255, blue: 0x20 / 255)
    static let indigo = Color(red: 0x2A / 255, green: 0x20 / 255, blue: 0x78 / 255)
    static let accent = LinearGradient(colors: [cyan, violet, pink], startPoint: .leading, endPoint: .trailing)
}

struct RootView: View {
    @ObservedObject var engine: CaptureEngine
    @ObservedObject var chrome: Chrome

    var body: some View {
        ZStack {
            picture
            if engine.phase != .live {
                StatusScreen(engine: engine).transition(.opacity)
            }
            if hasControls {
                VStack {
                    Spacer()
                    ControlBar(engine: engine, chrome: chrome)
                        .padding(.bottom, 22)
                }
                .opacity(chrome.isVisible ? 1 : 0)
                .allowsHitTesting(chrome.isVisible)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: engine.phase)
        .animation(.easeInOut(duration: 0.25), value: chrome.isVisible)
        .frame(minWidth: 640, maxWidth: .infinity, minHeight: 360, maxHeight: .infinity)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    private var hasControls: Bool { engine.phase == .live || engine.phase == .noSignal }

    @ViewBuilder private var picture: some View {
        #if DEBUG
        if engine.isPreview {
            LinearGradient(colors: [.orange, .purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            VideoView(session: engine.session)
        }
        #else
        VideoView(session: engine.session)
        #endif
    }
}

// MARK: - Controls

struct ControlBar: View {
    @ObservedObject var engine: CaptureEngine
    @ObservedObject var chrome: Chrome

    var body: some View {
        HStack(spacing: 14) {
            signal
            separator
            sound
            separator
            iconButton("gearshape.fill", help: "Réglages") { chrome.isSettingsOpen.toggle() }
                .popover(isPresented: $chrome.isSettingsOpen, arrowEdge: .top) { SettingsPanel(engine: engine) }
            iconButton(chrome.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                       help: "Plein écran (F)") { NSApp.mainWindow?.toggleFullScreen(nil) }
        }
        .padding(.horizontal, 18)
        .frame(height: 46)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 6)
        .onHover { chrome.isPointerOverControls = $0 }
    }

    private var signal: some View {
        HStack(spacing: 8) {
            Circle().fill(signalColor).frame(width: 8, height: 8).shadow(color: signalColor, radius: 4)
            Text(engine.phase == .live ? "\(engine.activeMode?.height ?? 0)p" : "Pas de signal")
                .fontWeight(.semibold)
            if engine.phase == .live {
                Text("\(engine.measuredFPS) fps").foregroundColor(.white.opacity(0.7)).monospacedDigit()
            }
        }
        .font(.system(size: 13))
        .fixedSize()
        .help("Définition reçue et images par seconde mesurées")
    }

    /// Green when 60 frames per second really arrive in Full HD.
    private var signalColor: Color {
        guard engine.phase == .live, let mode = engine.activeMode else { return .orange }
        return mode.isTarget && engine.measuredFPS >= 58 ? .green : .orange
    }

    private var sound: some View {
        HStack(spacing: 8) {
            iconButton(isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill", help: "Couper le son (M)") {
                engine.isMuted.toggle()
            }
            Slider(value: Binding(get: { engine.isMuted ? 0 : engine.volume },
                                  set: { engine.isMuted = false; engine.volume = $0 }))
                .controlSize(.small)
                .tint(Theme.cyan)
                .frame(width: 96)
        }
        .disabled(engine.activeAudio == nil)
        .opacity(engine.activeAudio == nil ? 0.4 : 1)
        .help(engine.activeAudio == nil ? "Aucune entrée son : choisis-la dans les réglages" : "Volume")
    }

    private var isSilent: Bool { engine.activeAudio == nil || engine.isMuted || engine.volume == 0 }

    private var separator: some View {
        Rectangle().fill(Color.white.opacity(0.16)).frame(width: 1, height: 18)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundColor(.white)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct SettingsPanel: View {
    @ObservedObject var engine: CaptureEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("Source") {
                Picker("Source", selection: Binding(get: { engine.activeSource?.id }, set: { engine.sourceID = $0 })) {
                    ForEach(engine.sources, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            row("Qualité") {
                Picker("Qualité", selection: $engine.modeKey) {
                    Text(automaticLabel).tag(String?.none)
                    Divider()
                    ForEach(modes, id: \.key) { Text($0.label).tag(Optional($0.key)) }
                }
            }
            row("Son") {
                Picker("Son", selection: $engine.audioChoice) {
                    Text("Automatique").tag(CaptureEngine.AudioChoice.automatic)
                    Text("Désactivé").tag(CaptureEngine.AudioChoice.off)
                    Divider()
                    ForEach(engine.audioSources, id: \.id) { Text($0.name).tag(CaptureEngine.AudioChoice.device($0.id)) }
                }
            }
            Divider()
            if !modes.contains(where: \.isTarget) {
                note("Cette carte n'annonce pas le 1080p à 60 fps. Vérifie qu'elle est sur un port USB 3, sans hub.")
            }
            if engine.activeAudio == nil && engine.audioChoice != .off {
                note("Son de la carte introuvable : choisis-le dans la liste ci-dessus.")
            }
            note("Écran noir ? Sur la PS5 : Paramètres › Système › HDMI, puis désactive HDCP.")
        }
        .padding(18)
        .frame(width: 340)
    }

    private var modes: [VideoMode] { ModePicker.menu(for: engine.activeSource?.modes ?? []) }

    private var automaticLabel: String {
        guard let best = ModePicker.best(in: engine.activeSource?.modes ?? []) else { return "Automatique" }
        return "Automatique (\(best.label))"
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary).frame(width: 62, alignment: .leading)
            content().labelsHidden().frame(maxWidth: .infinity)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - When there is no picture

struct StatusScreen: View {
    @ObservedObject var engine: CaptureEngine

    var body: some View {
        ZStack {
            RadialGradient(colors: [Theme.indigo, Theme.night], center: .top, startRadius: 0, endRadius: 760)
                .allowsHitTesting(false)
            VStack(spacing: 18) {
                Image(systemName: symbol)
                    .font(.system(size: 46, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(height: 56)
                Text(title).font(.system(size: 26, weight: .bold))
                content
            }
            .foregroundColor(.white)
            .padding(32)
        }
    }

    private var symbol: String {
        switch engine.phase {
        case .permissionDenied: return "lock.fill"
        case .noSignal: return "tv"
        case .failed: return "exclamationmark.triangle.fill"
        default: return "gamecontroller.fill"
        }
    }

    private var title: String {
        switch engine.phase {
        case .askingPermission: return "Autorise l'accès à la caméra et au micro"
        case .permissionDenied: return "Accès à la caméra refusé"
        case .noSource: return "Branche ta PS5"
        case .starting, .live: return "Connexion…"
        case .noSignal: return "Pas de signal"
        case .failed: return "La capture ne démarre pas"
        }
    }

    @ViewBuilder private var content: some View {
        switch engine.phase {
        case .askingPermission:
            message("macOS voit ta carte de capture comme une caméra, et son entrée audio comme un micro.")
        case .permissionDenied:
            message("macOS voit ta carte de capture comme une caméra. Autorise OmniView, puis relance l'app.")
            button("Ouvrir les réglages de confidentialité") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                    NSWorkspace.shared.open(url)
                }
            }
        case .noSource:
            VStack(alignment: .leading, spacing: 12) {
                step(1, "Relie la sortie HDMI de la PS5 à l'entrée de la carte de capture.")
                step(2, "Branche la carte sur un port USB 3 du Mac.")
                step(3, "Désactive HDCP sur la PS5 : Paramètres › Système › HDMI.")
            }
            if engine.sources.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("En attente de la carte…").foregroundColor(.white.opacity(0.6))
                }
                .padding(.top, 6)
            } else {
                message("Ces appareils ne ressemblent pas à une carte de capture. Ouvre-en un si c'est la tienne :")
                sourceButtons
            }
        case .starting, .live:
            ProgressView().controlSize(.small)
        case .noSignal:
            message("Allume la PS5 et vérifie le câble HDMI. L'image revient toute seule.")
            button("Relancer") { engine.restart() }
        case .failed(let reason):
            message(reason)
            message("Nouvel essai automatique…")
            if engine.sources.count > 1 { sourceButtons }
        }
    }

    private var sourceButtons: some View {
        ForEach(engine.sources, id: \.id) { source in button(source.name) { engine.sourceID = source.id } }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundColor(.white.opacity(0.7))
            .multilineTextAlignment(.center)
            .frame(maxWidth: 440)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.system(size: 12, weight: .bold))
                .frame(width: 24, height: 24)
                .background(Color.white.opacity(0.12), in: Circle())
            Text(text).font(.system(size: 14)).foregroundColor(.white.opacity(0.85))
        }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 18)
                .frame(height: 34)
                .background(Color.white.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
