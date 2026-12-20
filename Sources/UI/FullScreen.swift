import AppKit
import Combine
import QuartzCore
import SwiftUI

/// The current song or playback status.
@MainActor
final class FullScreenModel: ObservableObject {
    enum Content: Equatable {
        case waitingForPlayback
        case loading
        case status(String)
        case plainLyrics([String])
        case lyrics
    }

    struct Scene {
        struct Identity: Hashable {
            let song: String
            let style: StyleID
        }
        let id: Identity
        let stage: PreparedStage
        let environment: StyleEnvironment
    }

    @Published var style: StyleID = AppSettings.shared.style
    @Published var content: Content = .waitingForPlayback
    @Published var scene: Scene?
    @Published var title = ""
    @Published var artist = ""
    @Published var controlInsets = EdgeInsets()
    @Published var albumBackground: AlbumBackground?
}

/// Unlike a standard full-screen Space, this window can draw beside the camera housing.
private final class EdgeToEdgeWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Full Screen Lyrics. Esc leaves, ← → change the style, Space plays / pauses.
@MainActor
final class FullScreenController: NSObject, NSWindowDelegate {
    static let shared = FullScreenController()

    let model = FullScreenModel()
    /// Asks LiveStage to lay out the stage again (opened, closed, style or size changed).
    var onChange: (() -> Void)?

    private(set) var window: NSWindow?
    private(set) var driver: FrameDriver?
    private var keyMonitor: Any?
    private var lastCanvas: CGSize = .zero
    private var openingScreenID: String?
    private var previousPresentation: NSApplication.PresentationOptions?

    var isOpen: Bool { window != nil }
    var screenID: String? { window?.screen?.displayUUID ?? openingScreenID }
    var canvas: CGSize { window?.contentView?.bounds.size ?? .zero }

    func toggle(style: StyleID? = nil) { isOpen ? close() : open(style: style) }

    /// `target`: the display to open on; by default the one the pointer is on.
    func open(style: StyleID? = nil, on target: NSScreen? = nil) {
        model.style = style ?? AppSettings.shared.style
        if let window {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            onChange?()
            return
        }
        // The display the pointer is on, so it opens where you are looking.
        let mouse = NSEvent.mouseLocation
        guard let screen = target ?? NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        openingScreenID = screen.displayUUID

        let hasCameraHousing = screen.auxiliaryTopLeftArea != nil || screen.auxiliaryTopRightArea != nil
        // Capture mode records a plain borderless window that never takes focus or hides.
        let capturing = CaptureMode.isOn
        let w: NSWindow
        if hasCameraHousing || capturing {
            w = EdgeToEdgeWindow(contentRect: screen.frame, styleMask: .borderless,
                                 backing: .buffered, defer: false, screen: screen)
            w.hidesOnDeactivate = !capturing
            w.collectionBehavior = [.fullScreenNone]
            updateControlInsets(for: screen)
        } else {
            w = NSWindow(contentRect: screen.frame, styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false, screen: screen)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                w.standardWindowButton(button)?.isHidden = true
            }
            w.collectionBehavior = [.fullScreenPrimary]
        }
        w.title = "LyricScreen"
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = .black
        w.isReleasedWhenClosed = false
        w.animationBehavior = .none
        w.delegate = self
        w.setFrame(screen.frame, display: false)

        // Capture mode never touches the players: its frames come from the recorder.
        let driver = FrameDriver(clock: capturing ? LyricsClock() : NowPlaying.shared.clock, maximumRefresh: true)
        driver.held = capturing
        let host = NSHostingView(rootView: FullScreenView(model: model, frame: driver.time, controller: self))
        host.sizingOptions = []
        let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        host.frame = root.bounds
        host.autoresizingMask = [.width, .height]
        root.addSubview(host)
        root.addSubview(driver)
        w.contentView = root

        window = w
        self.driver = driver
        lastCanvas = root.bounds.size

        if capturing {
            w.orderFrontRegardless()
            return
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        if hasCameraHousing {
            previousPresentation = NSApp.presentationOptions
            NSApp.presentationOptions = [.hideDock, .hideMenuBar]
            NotificationCenter.default.addObserver(self, selector: #selector(screenParametersChanged(_:)),
                                                   name: NSApplication.didChangeScreenParametersNotification, object: nil)
        }
        w.makeKeyAndOrderFront(nil)
        if !hasCameraHousing { w.toggleFullScreen(nil) }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode, mods = event.modifierFlags, number = event.windowNumber
            let handled = MainActor.assumeIsolated { self?.handle(keyCode: code, modifiers: mods, windowNumber: number) ?? false }
            return handled ? nil : event
        }
        updateVisibility()
        onChange?()
    }

    func close() {
        guard let window else { return }
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)       // windowDidExitFullScreen closes it
        } else {
            window.close()
        }
    }

    func step(_ d: Int) {
        let all = StyleID.allCases
        let i = all.firstIndex(of: model.style) ?? 0
        model.style = all[(i + d + all.count) % all.count]
        onChange?()
    }

    /// Makes the style on screen the one the lock screen uses.
    func useOnLockScreen() { AppSettings.shared.style = model.style }

    private var shownKey: PreparedCache.Key?

    /// Clears the previous lyric stage while the new track is loading or has no timed lyrics.
    func show(_ content: FullScreenModel.Content) {
        guard model.content != content || model.scene != nil else { return }
        shownKey = nil
        model.scene = nil
        model.content = content
        driver?.overviewDuration = nil
        if case .plainLyrics(let lines) = content {
            SyncLog.shared?.write("full screen: \(lines.count) lines without timing")
        } else {
            SyncLog.shared?.write("full screen: \(content)")
        }
        updateVisibility()
    }

    func show(stage: PreparedStage, env: StyleEnvironment, key: PreparedCache.Key,
              content: FullScreenModel.Content = .lyrics) {
        guard key != shownKey || model.content != content else { return }
        if content == .lyrics, let driver {
            driver.time.publish(driver.clock, atHost: CACurrentMediaTime())
        }
        shownKey = key
        model.scene = FullScreenModel.Scene(id: .init(song: key.song, style: key.style),
                                            stage: stage, environment: env)
        model.content = content
        driver?.reduceMotion = env.reduceMotion
        driver?.demand = { t in stage.demand(at: t, env: env) }
        driver?.overviewDuration = content != .lyrics && key.style.drawsWithoutLyrics ? DistrictMapStyle.ambientDuration : nil
        if content == .lyrics { SyncLog.shared?.write("full screen: lyrics for \(key.song)") }
        updateVisibility()
    }

    // MARK: Keys

    /// True when the key was ours.
    private func handle(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, windowNumber: Int) -> Bool {
        guard let window, windowNumber == window.windowNumber,
              modifiers.intersection([.command, .control, .option]).isEmpty else { return false }
        switch keyCode {
        case 53: close()                                  // Esc
        case 123: step(-1)                                // ←
        case 124: step(1)                                 // →
        case 49: NowPlaying.shared.playPause()            // Space
        default: return false
        }
        return true
    }

    // MARK: Window

    /// Live lyrics and the map overview share the same display refresh path.
    private func updateVisibility() {
        guard let window else { return }
        let visible = window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
        let movingOverview = driver?.overviewDuration != nil && driver?.reduceMotion == false
        driver?.visible = visible && (model.content == .lyrics || movingOverview)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { updateVisibility() }

    func windowDidChangeScreen(_ notification: Notification) {
        openingScreenID = window?.screen?.displayUUID ?? openingScreenID
        updateEdgeToEdgeFrame()
        onChange?()
    }

    @objc private func screenParametersChanged(_ notification: Notification) { updateEdgeToEdgeFrame() }

    private func updateEdgeToEdgeFrame() {
        guard let window = window as? EdgeToEdgeWindow, let screen = window.screen ?? NSScreen.main else { return }
        updateControlInsets(for: screen)
        if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
    }

    private func updateControlInsets(for screen: NSScreen) {
        let safe = screen.safeAreaInsets
        let insets = EdgeInsets(top: safe.top, leading: safe.left, bottom: safe.bottom, trailing: safe.right)
        if model.controlInsets != insets { model.controlInsets = insets }
    }

    func windowDidResize(_ notification: Notification) {
        let size = canvas
        guard abs(size.width - lastCanvas.width) > 1 || abs(size.height - lastCanvas.height) > 1 else { return }
        lastCanvas = size
        onChange?()
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        lastCanvas = .zero
        windowDidResize(notification)
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = window else { return }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        driver?.visible = false
        closing.contentView = nil
        window = nil
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        if let previousPresentation { NSApp.presentationOptions = previousPresentation }
        previousPresentation = nil
        openingScreenID = nil
        driver = nil
        model.content = .waitingForPlayback
        model.scene = nil
        model.controlInsets = EdgeInsets()
        shownKey = nil
        // Back to a menu-bar app unless the settings window is still open.
        let others = NSApp.windows.contains { $0 !== closing && $0.isVisible && $0.styleMask.contains(.titled) }
        if !others { NSApp.setActivationPolicy(.accessory) }
        onChange?()
    }
}

// MARK: - View

struct FullScreenView: View {
    @ObservedObject var model: FullScreenModel
    let frame: FrameTime
    unowned let controller: FullScreenController
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chrome = true
    @State private var hideTask: Task<Void, Never>?
    @State private var hideDeadline = ContinuousClock.now

    private var animation: Animation? { reduceMotion || CaptureMode.isOn ? nil : InterfaceMotion.change }
    private var statusInk: Color { model.style == .typeset ? Color(white: 0.12) : .white }
    private var hasOverview: Bool {
        guard let style = model.scene?.id.style, style == model.style else { return false }
        return style.drawsWithoutLyrics
    }

    var body: some View {
        ZStack {
            let backdropStyle = model.scene?.id.style ?? model.style
            ZStack {
                FullScreenBackdrop(style: backdropStyle, album: model.albumBackground)
                    .id(backdropStyle)
                    .transition(.opacity)
            }
            .animation(animation, value: backdropStyle)
            .ignoresSafeArea()
            ZStack {
                if let scene = model.scene, model.content == .lyrics || hasOverview {
                    StageView(stage: scene.stage, env: scene.environment, frame: frame)
                        .id(scene.id)
                        .transition(.opacity)
                }
                switch model.content {
                case .lyrics, .loading: EmptyView()
                case .waitingForPlayback:
                    playbackStatus("Play a song in Spotify or Apple Music.").transition(.opacity)
                case .status(let message):
                    playbackStatus(message).transition(.opacity)
                case .plainLyrics(let lines):
                    plainLyrics(lines).id(model.title).transition(.opacity)
                }
            }
            .animation(animation, value: model.scene?.id)
            .animation(animation, value: model.content)
            .ignoresSafeArea()
            if !CaptureMode.isOn {
                controls
                    .padding(model.controlInsets)
                    .opacity(chrome ? 1 : 0)
                    .allowsHitTesting(chrome)
            }
        }
        .preferredColorScheme(.dark)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active = phase, !CaptureMode.isOn { poke() }
        }
        .onAppear { if !CaptureMode.isOn { poke() } }
        .onChange(of: model.style) { if !CaptureMode.isOn { poke() } }
        .onDisappear { hideTask?.cancel(); hideTask = nil }
    }

    private func playbackStatus(_ message: String) -> some View {
        Group {
            if hasOverview {
                Text(message)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(.black.opacity(0.65), in: Capsule())
                    .padding(.leading, model.controlInsets.leading + 24)
                    .padding(.top, model.controlInsets.top + 22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                VStack(spacing: 8) {
                    Text(model.title.isEmpty ? "Full Screen Lyrics" : model.title)
                        .font(.system(size: 24, weight: .semibold))
                    Text(message).font(.system(size: 14)).foregroundStyle(statusInk.opacity(0.72))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(statusInk)
    }

    private func plainLyrics(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.title).font(.system(size: 25, weight: .semibold))
            Text("Lyrics without timing").font(.subheadline).foregroundStyle(statusInk.opacity(0.72))
            ScrollView {
                Text(lines.joined(separator: "\n"))
                    .font(.system(size: 20, weight: .medium))
                    .lineSpacing(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
        .foregroundStyle(statusInk)
        .frame(maxWidth: 680)
        .padding(.horizontal, 48)
        .padding(.vertical, 105)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Show the controls, then fade them (and the pointer) out after a moment of stillness.
    private func poke() {
        if !chrome { withAnimation(animation) { chrome = true } }
        hideDeadline = ContinuousClock.now.advanced(by: .seconds(2.8))
        guard hideTask == nil else { return }
        hideTask = Task { @MainActor in
            while !Task.isCancelled && ContinuousClock.now < hideDeadline {
                try? await ContinuousClock().sleep(until: hideDeadline, tolerance: .milliseconds(20))
            }
            guard !Task.isCancelled else { return }
            hideTask = nil
            withAnimation(animation) { chrome = false }
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    private var controls: some View {
        VStack {
            HStack(alignment: .top) {
                if model.content == .lyrics {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.title).font(.system(size: 16, weight: .semibold))
                        Text(model.artist).font(.system(size: 12)).foregroundStyle(.white.opacity(0.72))
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                }
                Spacer()
                Button { controller.close() } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Exit Full Screen (Esc)")
            }
            Spacer()
            HStack(spacing: 9) {
                Button { controller.step(-1) } label: { Image(systemName: "chevron.left").frame(width: 28, height: 30) }
                    .buttonStyle(.plain).help("Previous style (←)")
                VStack(spacing: 2) {
                    Text(model.style.family.uppercased()).font(.system(size: 8, weight: .semibold)).tracking(1)
                        .foregroundStyle(.white.opacity(0.6))
                    Text(model.style.title).font(.system(size: 14, weight: .semibold))
                }
                .frame(minWidth: 110)
                Button { controller.step(1) } label: { Image(systemName: "chevron.right").frame(width: 28, height: 30) }
                    .buttonStyle(.plain).help("Next style (→)")
                Divider().frame(height: 21)
                Button { controller.useOnLockScreen() } label: {
                    Text(settings.style == model.style ? "On Lock Screen" : "Use on Lock Screen")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(settings.style == model.style ? .white.opacity(0.6) : .black)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(settings.style == model.style ? Color.white.opacity(0.12) : .white, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(settings.style == model.style)
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 23)
    }
}

/// The style's own backdrop, lit by the album cover's colours when there are any, with a vignette
/// so the edges of the screen fall away.
struct FullScreenBackdrop: View {
    let style: StyleID
    let album: AlbumBackground?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let r = max(geo.size.width, geo.size.height)
            let typeset = style == .typeset || style == .typesetInverted
            ZStack {
                Group {
                    if typeset {
                        TypesetStyle.colors(album: album, inverted: style == .typesetInverted).paper.color
                    } else if style.isMap {
                        StyleBackdrop(style: style, grain: false)
                    } else if let album {
                        LinearGradient(colors: [album.surface.color, album.shadow.color],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        RadialGradient(colors: [album.light.color.opacity(0.50), .clear], center: .bottomTrailing,
                                       startRadius: 0, endRadius: r * 0.85)
                    } else {
                        StyleBackdrop(style: style, grain: false)
                    }
                }
                .transition(.opacity)
                .id(album)
                if !typeset && !style.isMap {
                    RadialGradient(colors: [.clear, .black.opacity(0.5)],
                                   center: .center, startRadius: r * 0.2, endRadius: r * 0.75)
                }
                if !style.isMap {
                    FilmGrainView()
                        .blendMode(.softLight)
                        .opacity(typeset ? 0.10 : 0.16)
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.38), value: album)
        .drawingGroup(colorMode: .extendedLinear)
        .allowsHitTesting(false)
    }
}
