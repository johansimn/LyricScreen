import AppKit
import Combine
import QuartzCore
import SwiftUI

/// A window that shows the lyric stage in the band between the lock-screen clock and the password
/// field. On the lock screen it lives in the private lock-screen space; on the desktop it is an
/// ordinary click-through window that is never moved there.
@MainActor
final class StageWindow {
    let window: NSPanel
    let driver: FrameDriver
    private let host: NSHostingView<StageView>
    let onLockScreen: Bool
    private let lockSpace: LockScreenSpace?
    private(set) var screenID: String
    private static let testControl = ProcessInfo.processInfo.environment["LYRICSCREEN_TEST_CONTROL"] == "1"

    init(screen: NSScreen, lockScreen: Bool, clock: LyricsClock, lockSpace: LockScreenSpace? = nil) {
        onLockScreen = lockScreen
        self.lockSpace = lockSpace
        screenID = screen.displayUUID
        let frame = StageWindow.frame(on: screen, lockScreen: lockScreen)
        if lockScreen {
            window = LockLyricsPanel(screen: screen, frame: frame)
        } else {
            let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.isReleasedWhenClosed = false
            p.hidesOnDeactivate = false
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            window = p
        }
        window.animationBehavior = .none
        driver = FrameDriver(clock: clock)
        let env = StyleEnvironment(canvas: frame.size)
        host = NSHostingView(rootView: StageView(stage: .empty, env: env, frame: driver.time))
        host.sizingOptions = []
        let root = NSView(frame: NSRect(origin: .zero, size: frame.size))
        host.frame = root.bounds
        host.autoresizingMask = [.width, .height]
        root.addSubview(host)
        root.addSubview(driver)
        window.contentView = root
    }

    /// The lyrics band: between the clock (top ~25%) and the user / password area (bottom ~22%).
    /// About 1512 x 510 on a 14" MacBook Pro, close to the 1512 x 560 the styles are drawn for.
    static func band(on screen: NSScreen) -> NSRect {
        let f = screen.frame
        return NSRect(x: f.minX, y: f.minY + f.height * 0.22, width: f.width, height: f.height * 0.52)
    }

    /// Where a stage window goes: the band, or the whole screen on the lock screen when the
    /// "Use the whole screen" option is on.
    @MainActor static func frame(on screen: NSScreen, lockScreen: Bool) -> NSRect {
        lockScreen && AppSettings.shared.lockFillScreen ? screen.frame : band(on: screen)
    }

    private var shown: PreparedCache.Key?

    /// Swaps in a prepared stage. A no-op when the same song, style and environment already show,
    /// so unrelated settings changes never rebuild the hosting view while it animates.
    func update(screen: NSScreen, stage: PreparedStage, env: StyleEnvironment, key: PreparedCache.Key) {
        let frame = StageWindow.frame(on: screen, lockScreen: onLockScreen)
        if window.frame != frame { window.setFrame(frame, display: false) }
        guard key != shown else { return }
        shown = key
        host.rootView = StageView(stage: stage, env: env, frame: driver.time)
        driver.reduceMotion = env.reduceMotion
        driver.demand = { t in stage.demand(at: t, env: env) }   // re-evaluates the driver
    }

    func show() {
        driver.visible = true
        if let lockSpace { lockSpace.attach(window) }
        window.orderFrontRegardless()
        if Self.testControl {
            SyncLog.shared?.write("test control: show \(onLockScreen ? "lock" : "desk") window \(window.windowNumber) attached=\(lockSpace?.contains(window) ?? false) visible=\(window.isVisible)")
        }
    }

    func hide() {
        let wid = window.windowNumber
        let attached = lockSpace?.contains(window) ?? false
        driver.visible = false
        window.orderOut(nil)
        if let lockSpace { lockSpace.detach(window) }   // truly leave the lock-screen space
        if Self.testControl {
            SyncLog.shared?.write("test control: hide \(onLockScreen ? "lock" : "desk") window \(wid) attachedBefore=\(attached) attachedAfter=\(lockSpace?.contains(window) ?? false) visible=\(window.isVisible)")
        }
    }
}

/// Decides what shows where: lock-screen windows while locked, desktop windows while unlocked
/// (if enabled), nothing when lyrics are off, the display is switched off, or there are no lyrics.
@MainActor
final class LiveStage: ObservableObject {
    /// One instance for the app; the window previews read its album palette so they match live colors.
    static let shared = LiveStage()
    private let np = NowPlaying.shared
    private let settings = AppSettings.shared
    private let lockSpace = LockScreenSpace()
    private let lockMonitor = LockMonitor()
    private let awake = DisplayAwake()
    private var lockWindows: [String: StageWindow] = [:]
    private var deskWindows: [String: StageWindow] = [:]
    private var timeline: LyricsTimeline?
    private static let sceneOverview = LyricsTimeline(songID: "scene-overview", lines: [], duration: DistrictMapStyle.ambientDuration)
    private var timelineRevision: UInt64 = 0
    @Published private var albumPalettes: AlbumColors.Palettes?
    private enum Artwork: Equatable { case remote(URL), appleMusic(String) }
    private var artwork: Artwork?
    private var artworkTask: Task<Void, Never>?
    private var lastTrackDuration: Double = 0
    private var bag = Set<AnyCancellable>()
    private var prepareTask: Task<Void, Never>?
    private let fullScreen = FullScreenController.shared

    var lockScreenAvailable: Bool { lockSpace != nil }

    init() {
        fullScreen.onChange = { [weak self] in self?.refresh() }
        lockMonitor.onChange = { [weak self] _ in self?.refresh() }
        lockMonitor.start()

        np.$lyricsState.sink { [weak self] _ in
            DispatchQueue.main.async { self?.lyricsChanged() }
        }.store(in: &bag)
        np.$status.sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.fullScreen.isOpen, self.np.track == nil else { return }
                self.refresh()
            }
        }.store(in: &bag)
        np.$track.sink { [weak self] track in
            DispatchQueue.main.async {
                guard let self else { return }
                self.loadArtwork()
                let dur = track?.duration ?? 0
                if dur != self.lastTrackDuration {
                    self.lastTrackDuration = dur
                    if self.np.lyricsState == .plain { self.lyricsChanged() }
                }
            }
        }.store(in: &bag)
        np.$trackStartedAt.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }.store(in: &bag)
        np.$playing.sink { [weak self] _ in DispatchQueue.main.async { self?.updateAwake() } }.store(in: &bag)
        settings.$audioSync.dropFirst().removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { self?.lyricsChanged() }
        }.store(in: &bag)
        settings.$frameRateLimit.dropFirst().removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.allWindows.forEach { $0.driver.reevaluate() }
                self.fullScreen.driver?.reevaluate()
            }
        }.store(in: &bag)
        settings.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }.store(in: &bag)

        let nc = NotificationCenter.default
        nc.addObserver(forName: NowPlaying.captionsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.np.lyrics.source == LyricsGenerator.liveSource else { return }
                self.lyricsChanged()
            }
        }
        nc.addObserver(forName: NowPlaying.clockDidJump, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.allWindows.forEach { $0.driver.reevaluate() }
                self?.fullScreen.driver?.reevaluate()
            }
        }
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    private var allWindows: [StageWindow] { Array(lockWindows.values) + Array(deskWindows.values) }

    func shutdown() {
        awake.set(false)
        for w in lockWindows.values { w.hide() }
        for w in deskWindows.values { w.hide() }
        lockSpace?.invalidate()
    }

    private func lyricsChanged() {
        let lyrics = np.lyrics
        if let track = np.track, lyrics.source == LyricsGenerator.liveSource {
            let host = CACurrentMediaTime()
            let lines = LyricsGenerator.shared.captions.styleLines(host: host, songTime: np.clock.songTime(atHost: host))
            timelineRevision &+= 1
            timeline = LyricsTimeline(songID: track.id, lines: lines, duration: max(track.duration, lines.last?.end ?? 1),
                                      revision: timelineRevision)
        } else if let track = np.track, np.showsEstimatedLyrics, let duration = np.estimatedLyricsDuration {
            let lines: [LyricLine]
            if let reference = GenReference(lines: lyrics.lines.map(\.text)) {
                lines = reference.estimatedLines(duration: duration)
            } else {
                lines = Self.fallbackEstimatedLines(from: lyrics.lines.map(\.text), duration: duration)
            }
            timelineRevision &+= 1
            let updated = LyricsTimeline(songID: track.id, lines: lines, duration: duration, revision: timelineRevision)
            timeline = updated.lines.isEmpty ? nil : updated
        } else if let track = np.track, lyrics.timing != .none {
            // Per-line / per-word corrections audio sync learned on earlier plays of this song.
            let lines = AudioSync.shared.adjusted(lyrics).lines
            timelineRevision += 1
            let updated = LyricsTimeline(songID: track.id, lines: lines, duration: max(track.duration, lines.last?.end ?? 0, 1),
                                         revision: timelineRevision)
            timeline = updated.lines.isEmpty ? nil : updated
        } else {
            timeline = nil
        }
        refresh()
    }

    private static func fallbackEstimatedLines(from rawLines: [String], duration: Double) -> [LyricLine] {
        let texts = rawLines
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .filter { !$0.isEmpty }
        guard duration.isFinite, duration > 0, !texts.isEmpty else { return [] }
        let intro = min(5.0, duration * 0.035)
        let finish = duration - min(3.0, duration * 0.02)
        let span = max(1.0, finish - intro)
        let step = span / Double(texts.count)
        let estimator = WordTimingEstimator()
        return texts.enumerated().map { idx, lineText in
            let start = intro + step * Double(idx)
            let end = idx + 1 < texts.count ? intro + step * Double(idx + 1) : finish
            let rawTokens = WordTimingEstimator.tokenize(lineText)
            let tokens = rawTokens.isEmpty ? [WordTimingEstimator.Token(text: lineText, weight: 1, pause: 0)] : rawTokens
            let words = estimator.distribute(tokens, from: start, to: end, cap: .infinity, fraction: 0.97, lastBonus: 1.5)
            return LyricLine(start: start, end: end, text: lineText, words: words, timing: .estimated)
        }
    }

    private func loadArtwork() {
        let track = np.track
        let requested = track?.artworkURL.map(Artwork.remote) ?? (np.active == .appleMusic ? track.map { .appleMusic($0.id) } : nil)
        guard requested != artwork else { return }
        artworkTask?.cancel()
        artwork = requested
        albumPalettes = nil
        refresh()
        guard let requested, let track else { return }
        artworkTask = Task { [weak self] in
            let data: Data?
            switch requested {
            case .remote(let url): data = try? await URLSession.shared.data(from: url).0
            case .appleMusic: data = await self?.np.appleMusicArtwork(for: track)
            }
            guard !Task.isCancelled, let data, let palettes = await Self.loadPalettes(from: data),
                  let self, self.artwork == requested else { return }
            self.albumPalettes = palettes
            self.refresh()
        }
    }

    /// Download, decode and colour extraction, all off the main thread (the cover used to be decoded
    /// on the main actor, mid-animation, right when a new song starts).
    nonisolated private static func loadPalettes(from data: Data) async -> AlbumColors.Palettes? {
        return AlbumColors.palettes(from: data)
    }

    /// The palette selected by the Colors panel, or nil when colours are manual. The live stage
    /// and the main window previews both call this, so their colors match 1:1. Manual Color match
    /// builds a palette from the chosen colors and uses it in every style instead of album art.
    func palette(matchAlbum: Bool, match: ColorMatch) -> AlbumColors.Palette? {
        guard matchAlbum else { return nil }
        if match == .manual {
            return AlbumColors.manual(text: RGBA(settings.textColor),
                                      highlight: RGBA(settings.highlightColor),
                                      secondary: RGBA(settings.secondaryColor))
        }
        guard let albumPalettes else { return nil }
        return albumPalettes[match]
    }

    /// The album palette selected by the Colors panel, or nil when colours are manual.
    private var activeAlbumPalette: AlbumColors.Palette? {
        palette(matchAlbum: settings.matchAlbum, match: settings.colorMatch)
    }

    /// The colours the styles draw with right now.
    var colors: LyricColors {
        if let palette = activeAlbumPalette { return palette.lyrics }
        return LyricColors(text: RGBA(settings.textColor), highlight: RGBA(settings.highlightColor), secondary: RGBA(settings.secondaryColor))
    }

    private func environment(for screen: NSScreen, surface: Surface, style: StyleID) -> StyleEnvironment {
        environment(canvas: StageWindow.frame(on: screen, lockScreen: surface == .lockScreen).size, surface: surface, style: style)
    }

    private func environment(canvas: CGSize, surface: Surface, style: StyleID) -> StyleEnvironment {
        var env = StyleEnvironment(canvas: canvas)
        env.font = settings.font.choice
        env.sizeScale = settings.textScale
        env.colors = colors
        env.renderScale = settings.resolution.scale(forLongEdge: max(canvas.width, canvas.height))
        env.surface = surface
        if !style.isMap { env.albumBackground = activeAlbumPalette?.background }
        if style == .messages { env.trackStartedAt = np.trackStartedAt }
        env.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        env.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        if np.lyrics.source == LyricsGenerator.liveSource, let end = timeline?.lines.last?.end {
            env.lyricPlaybackRange = 0..<end
        } else {
            env.lyricPlaybackRange = timeline == nil ? nil : np.lyrics.playbackRange
        }
        env.seed = stableHash(timeline?.songID ?? "")
        return env
    }

    func refresh() {
        np.setActive(settings.enabled || fullScreen.isOpen)
        let locked = lockMonitor.isLocked
        let haveLyrics = timeline != nil
        let screens = NSScreen.screens.filter { !settings.hiddenDisplays.contains($0.displayUUID) }
        let wantLock = settings.enabled && settings.showOnLockScreen && locked && haveLyrics && lockSpace != nil
        let wantDesk = settings.enabled && !locked && settings.showWhileUnlocked && haveLyrics
        // The full-screen view already shows the lyrics on its display; no band on top of it.
        let deskScreens = screens.filter { $0.displayUUID != fullScreen.screenID }

        sync(&lockWindows, screens: wantLock ? screens : [], lockScreen: true)
        sync(&deskWindows, screens: wantDesk ? deskScreens : [], lockScreen: false)
        prepareStages()
        updateAwake()
    }

    private func sync(_ windows: inout [String: StageWindow], screens: [NSScreen], lockScreen: Bool) {
        let wanted = Set(screens.map(\.displayUUID))
        for (id, w) in windows where !wanted.contains(id) {
            w.hide()   // lock windows stay attached to the space; only ordered out
        }
        for screen in screens where windows[screen.displayUUID] == nil {
            let w = StageWindow(screen: screen, lockScreen: lockScreen, clock: np.clock,
                                lockSpace: lockScreen ? lockSpace : nil)
            windows[screen.displayUUID] = w
        }
    }

    /// Lays out the current song for each visible window off the main thread, then shows it.
    private func prepareStages() {
        prepareTask?.cancel()
        updateFullScreenInfo()
        guard let tl = timeline else {
            allWindows.forEach { $0.hide() }
            if fullScreen.isOpen {
                let content = fullScreenContent()
                let style = fullScreen.model.style
                if fullScreen.canvas.width > 0, style.drawsWithoutLyrics {
                    var env = environment(canvas: fullScreen.canvas, surface: .fullScreen, style: style)
                    env.topInset = fullScreen.model.controlInsets.top
                    prepareTask = Task { [weak self] in
                        let overview = Self.sceneOverview
                        let stage = await PreparedCache.shared.get(style, overview, env)
                        guard !Task.isCancelled else { return }
                        self?.fullScreen.show(stage: stage, env: env, key: PreparedCache.Key(overview, style, env),
                                              content: content)
                    }
                } else if np.lyricsState == .loading {
                    // Wait briefly before showing "Looking for lyrics…" so cached lookups crossfade into lyrics cleanly.
                    fullScreen.show(.loading)
                    prepareTask = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled, let self, self.timeline == nil else { return }
                        self.fullScreen.show(self.fullScreenContent())
                    }
                } else {
                    fullScreen.show(content)
                }
            }
            return
        }
        let style = settings.style
        let lockLocked = lockMonitor.isLocked
        var jobs: [(StageWindow, NSScreen, StyleEnvironment)] = []
        for screen in NSScreen.screens {
            let id = screen.displayUUID
            if lockLocked, let w = lockWindows[id], wantsVisible(id, lock: true) {
                jobs.append((w, screen, environment(for: screen, surface: .lockScreen, style: style)))
            }
            if !lockLocked, let w = deskWindows[id], wantsVisible(id, lock: false) {
                jobs.append((w, screen, environment(for: screen, surface: .desktop, style: style)))
            }
        }
        var full: (StyleID, StyleEnvironment)?
        if fullScreen.isOpen, fullScreen.canvas.width > 0 {
            let style = fullScreen.model.style
            var env = environment(canvas: fullScreen.canvas, surface: .fullScreen, style: style)
            env.topInset = fullScreen.model.controlInsets.top
            full = (style, env)
        }
        let streaming = np.lyrics.source == LyricsGenerator.liveSource
        if streaming && tl.lines.isEmpty {
            let stage = PreparedStage.liveCaptions(LyricsGenerator.shared.captions)
            if let (style, env) = full {
                fullScreen.show(stage: stage, env: env, key: PreparedCache.Key(tl, style, env))
            }
            for (window, screen, env) in jobs {
                window.update(screen: screen, stage: stage, env: env, key: PreparedCache.Key(tl, style, env))
                window.show()
            }
            return
        }
        prepareTask = Task { [weak self] in
            // The full-screen view first: it is what the user is looking at when it is open.
            if let (style, env) = full {
                let stage = await PreparedCache.shared.get(style, tl, env, transient: streaming)
                guard !Task.isCancelled else { return }
                self?.fullScreen.show(stage: stage, env: env, key: PreparedCache.Key(tl, style, env))
            }
            for (w, screen, env) in jobs {
                let stage = await PreparedCache.shared.get(style, tl, env, transient: streaming)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self != nil else { return }
                    w.update(screen: screen, stage: stage, env: env, key: PreparedCache.Key(tl, style, env))
                    w.show()
                }
            }
        }
    }

    private func fullScreenContent() -> FullScreenModel.Content {
        if np.track == nil {
            guard let denied = PlayerKind.allCases.first(where: { np.status[$0]?.accessDenied == true }) else {
                return .waitingForPlayback
            }
            return .status("Allow LyricScreen to read \(denied.title) in System Settings.")
        }
        switch np.lyricsState {
        case .idle, .loading: return .status("Looking for lyrics…")
        case .unavailable: return .status("Couldn’t reach the lyrics service.")
        case .generating(let status): return .status(status)
        case .plain: return .plainLyrics(np.lyrics.lines.map(\.text))
        case .found(.none) where np.lyrics.source == "Instrumental": return .status("Instrumental track")
        default: return .status("Lyrics unavailable for this track.")
        }
    }

    private func wantsVisible(_ id: String, lock: Bool) -> Bool {
        guard settings.enabled, timeline != nil, !settings.hiddenDisplays.contains(id) else { return false }
        if !lock, id == fullScreen.screenID { return false }
        return lock ? (settings.showOnLockScreen && lockMonitor.isLocked)
                    : (!lockMonitor.isLocked && settings.showWhileUnlocked)
    }

    /// Song title and album colours for the full-screen view.
    private func updateFullScreenInfo() {
        guard fullScreen.isOpen else { return }
        let m = fullScreen.model
        let title = np.track?.title ?? "", artist = np.track?.artist ?? ""
        if m.title != title { m.title = title }
        if m.artist != artist { m.artist = artist }
        let palette = activeAlbumPalette?.background
        if m.albumBackground != palette { m.albumBackground = palette }
    }

    /// Keep the display lit while the full-screen song or a lyric overlay is visible and playing.
    private func updateAwake() {
        let showing = (fullScreen.isOpen && np.track != nil)
            || (timeline != nil && settings.enabled
                && ((lockMonitor.isLocked && settings.showOnLockScreen) || (!lockMonitor.isLocked && settings.showWhileUnlocked)))
        awake.set(settings.keepAwake && showing && np.playing)
    }
}

extension RGBA {
    init(_ color: Color) {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent)
    }
}
