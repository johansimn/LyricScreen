import AppKit
import QuartzCore
import SwiftUI

/// Signature backdrop per style for the window's stage and tiles (our own palettes).
extension StyleID {
    var backdrop: [Color] {
        func c(_ hex: String) -> Color { Color(hex: hex) ?? .black }
        switch self {
        case .ship: return [c("#0B1B33"), c("#0E4A5C"), c("#E07A3A")]
        case .fisheye: return [c("#1A0B2E"), c("#4B1260"), c("#D9468F")]
        case .visual: return [c("#14141C"), c("#2B2A55"), c("#F2B54A")]
        case .fisheyeVisual: return [c("#0D0B26"), c("#3A1E73"), c("#8F7BFF")]
        case .codestyle: return [c("#07090F"), c("#121A2C"), c("#E5484D")]
        case .codestyleVisual: return [c("#07090F"), c("#0F2430"), c("#2FC7B4")]
        case .branches: return [c("#06170F"), c("#0F3B27"), c("#7BE0AE")]
        case .web: return [c("#1A1009"), c("#4A2A12"), c("#F0A33A")]
        case .constellation: return [c("#080A22"), c("#251B5A"), c("#A98BFF")]
        case .messages: return [c("#06122E"), c("#0E3B8C"), c("#3B8BFF")]
        case .typeset: return [c("#FBFAF7"), c("#EDE8DF"), c("#FDFCFA")]
        case .typesetInverted: return [c("#121318"), c("#22242B"), c("#373A47")]
        case .money: return [c("#05170D"), c("#0F3D22"), c("#B6F04A")]
        case .map: return [c("#080809"), c("#141416"), c("#242429")]
        case .japanMap: return [c("#151B25"), c("#253142"), c("#235071")]
        case .notifications: return [c("#2A0E45"), c("#B0306E"), c("#F28A3A")]
        case .aurora: return [c("#04121A"), c("#0E3B4A"), c("#5FE3B5")]
        case .ink: return [c("#0E0C12"), c("#2A2430"), c("#E8584A")]
        case .neon: return [c("#0A0710"), c("#1C1230"), c("#FF3FA4")]
        case .matrix: return [c("#0A0A08"), c("#1A1810"), c("#FFB020")]
        case .vinyl: return [c("#120E0C"), c("#2B211B"), c("#D9A066")]
        case .stardust: return [c("#05061A"), c("#191B45"), c("#9DB4FF")]
        case .prism: return [c("#07070C"), c("#16182A"), c("#7FE7FF")]
        case .rain: return [c("#0B1218"), c("#1C2A35"), c("#8FB7CF")]
        case .orbit: return [c("#0B0814"), c("#24163C"), c("#FFB86B")]
        case .scope: return [c("#020A06"), c("#0B2216"), c("#4DFF9A")]
        case .liquidGlass: return [c("#0B1020"), c("#1E2A52"), c("#78C8FF")]
        case .halo: return [c("#070617"), c("#1D1446"), c("#FF7AD9")]
        case .spatial: return [c("#07111C"), c("#14283E"), c("#7DDAFF")]
        case .construction: return [c("#0B1016"), c("#152331"), c("#FFB454")]
        case .cables: return [c("#06110B"), c("#132B1E"), c("#5CE68A")]
        case .hyperspace: return [c("#050510"), c("#17113A"), c("#7B5CFF")]
        case .flame: return [c("#100504"), c("#2A0A06"), c("#FF6A2A")]
        case .origami: return [c("#0E0D12"), c("#24202E"), c("#E8B6FF")]
        case .mosaic: return [c("#08070D"), c("#1B1730"), c("#FF8AD8")]
        case .djBooth: return [c("#080512"), c("#1B1030"), c("#FF4FD8")]
        case .darts: return [c("#0B0A08"), c("#241A12"), c("#E04B3C")]
        case .slime: return [c("#06140D"), c("#123328"), c("#7CFF9B")]
        case .cereal: return [c("#2A1A10"), c("#F3E9D8"), c("#F2A33A")]
        case .fireworks: return [c("#05060F"), c("#1B1440"), c("#FFC857")]
        case .stainedGlass: return [c("#0A0D1A"), c("#1C2448"), c("#FFB35C")]
        }
    }
}

// MARK: - Backdrop

/// Each style has its own palette, with a subtle luminance texture on the surface.
struct StyleBackdrop: View {
    let style: StyleID
    var grain = true

    var body: some View {
        let c = style.backdrop
        ZStack {
            LinearGradient(colors: [c[0], c[1]], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [c[2].opacity(0.48), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 520)
            if grain { FilmGrainView().blendMode(.softLight).opacity(0.16) }
        }
    }
}

/// The window stage and tiles use the same album-lit backdrop as Full Screen when album colors are
/// active, so the main window matches live lyrics 1:1. Manual colors keep the style backdrop.
struct WindowBackdrop: View {
    let style: StyleID
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var live = LiveStage.shared

    var body: some View {
        FullScreenBackdrop(style: style,
                           album: live.palette(matchAlbum: settings.matchAlbum, match: settings.colorMatch)?.background)
    }
}

/// Static grain sampled at one texel per backing pixel. The two noise bands wrap together,
/// so the same texture can be tiled on any display without visible edges.
struct FilmGrainView: View {
    @Environment(\.displayScale) private var displayScale

    private static let texture: CGImage? = {
        let side = 1024
        let mask = side - 1
        var rng = SeededRandom(907, 3)
        let whiteNoise = (0..<(side * side)).map { _ in UInt8(truncatingIfNeeded: rng.next()) }
        var pixels = Data(count: side * side)
        pixels.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            for y in 0..<side {
                let below = ((y + 1) & mask) * side
                let above = ((y - 1) & mask) * side
                let row = y * side
                for x in 0..<side {
                    let neighbours = Int(whiteNoise[above + x]) + Int(whiteNoise[below + x])
                        + Int(whiteNoise[row + ((x - 1) & mask)]) + Int(whiteNoise[row + ((x + 1) & mask)])
                    let fine = 5 * Int(whiteNoise[row + x])
                    buffer[row + x] = UInt8((fine + neighbours + 511) / 13)
                }
            }
        }
        guard let bytes = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: bytes, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()

    var body: some View {
        if let texture = Self.texture {
            Image(decorative: texture, scale: displayScale)
                .interpolation(.none)
                .resizable(resizingMode: .tile)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Preview

/// A style playing a timed text sample. Used by the stage, the tiles and onboarding.
///
/// Every preview in a window is driven by that window's one `PreviewClock` (a display link), so
/// they all advance in the same frame and transaction. Each preview has its own `PreviewTicker`
/// whose `t` is the only per-frame dependency: a tick re-renders exactly the previews that move.
/// The clock asks each style's `demand` and lets idle styles sleep, caps tiles at `maxFPS`
/// (staggered so they never all land on one frame), skips previews scrolled out of view and stops
/// entirely while the window is hidden, occluded or miniaturized.
struct StylePreview: View {
    let style: StyleID
    /// nil: the display's full rate (ProMotion up to 120 Hz) whenever the style moves.
    var maxFPS: Float? = nil
    /// Spreads throttled previews over the display's frames (e.g. the tile index).
    var stagger = 0
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var live = LiveStage.shared
    @Environment(\.previewClock) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var prepared: PreviewScene?
    @State private var ticker: PreviewTicker

    private struct PreviewScene {
        let style: StyleID
        let stage: PreparedStage
        let environment: StyleEnvironment
    }

    private static let timeline = LyricsTimeline(songID: "style-preview", lines: StyleSample.lyrics.lines, duration: StyleSample.length)

    init(style: StyleID, maxFPS: Float? = nil, stagger: Int = 0) {
        self.style = style
        self.maxFPS = maxFPS
        self.stagger = stagger
        _ticker = State(initialValue: PreviewTicker(label: style.rawValue, maxFPS: maxFPS, stagger: stagger))
    }

    var body: some View {
        GeometryReader { geo in
            let env = environment(geo.size)
            ZStack {
                if let prepared {
                    Group {
                        if clock != nil {
                            PreviewFrame(ticker: ticker, stage: prepared.stage, env: prepared.environment)
                        } else {
                            TimelineView(.animation(minimumInterval: 1 / Double(maxFPS ?? 60))) { ctx in
                                StageFrame(stage: prepared.stage, env: prepared.environment,
                                           t: PreviewDebug.frozenTime ?? StyleSample.time(at: ctx.date.timeIntervalSinceReferenceDate))
                            }
                        }
                    }
                    .id(prepared.style)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion || maxFPS != nil ? nil : InterfaceMotion.change, value: prepared?.style)
            .task(id: PreparedCache.Key(Self.timeline, style, env)) {
                // While the window is being resized every step changes the size: wait for it to settle
                // instead of laying out each intermediate size (the first layout is not delayed).
                if let prepared, prepared.style == style, prepared.environment.canvas != env.canvas {
                    try? await Task.sleep(for: .milliseconds(80))
                    guard !Task.isCancelled else { return }
                }
                let stage = await PreparedCache.shared.get(style, Self.timeline, env)
                guard !Task.isCancelled else { return }
                prepared = PreviewScene(style: style, stage: stage, environment: env)
                ticker.demand = { t in stage.demand(at: t, env: env) }
                clock?.refresh(ticker)
            }
        }
        .clipped()
        .onGeometryChange(for: Bool.self) { proxy in
            // Inside the window's scroll view: does any of this preview show?
            guard let viewport = proxy.bounds(of: .scrollView) else { return true }
            return viewport.intersects(CGRect(origin: .zero, size: proxy.size))
        } action: { visible in
            ticker.inViewport = visible
            clock?.refresh(ticker)
        }
        .onAppear { clock?.add(ticker) }
        .onDisappear { clock?.remove(ticker) }
    }

    private func environment(_ size: CGSize) -> StyleEnvironment {
        var env = StyleEnvironment(canvas: size)
        env.font = settings.font.choice
        env.sizeScale = settings.textScale
        let album = live.palette(matchAlbum: settings.matchAlbum, match: settings.colorMatch)
        env.colors = album?.lyrics ?? LyricColors(text: RGBA(settings.textColor), highlight: RGBA(settings.highlightColor),
                                                  secondary: RGBA(settings.secondaryColor))
        env.albumBackground = style.isMap ? nil : album?.background
        env.surface = .preview
        env.reduceMotion = reduceMotion
        env.seed = stableHash("style-preview")
        return env
    }
}

/// Reads `ticker.t` and nothing else that changes per frame, so a tick invalidates only this view.
private struct PreviewFrame: View {
    let ticker: PreviewTicker
    let stage: PreparedStage
    let env: StyleEnvironment

    var body: some View {
        StageFrame(stage: stage, env: env, t: ticker.t)
    }
}

// MARK: - Clock

/// The per-frame state of one preview. `t` is the demo-song time of its frame on screen.
@MainActor @Observable
final class PreviewTicker {
    fileprivate(set) var t = PreviewDebug.frozenTime ?? 0.0

    @ObservationIgnored let label: String
    @ObservationIgnored let maxFPS: Float?
    @ObservationIgnored let stagger: Int
    /// The style's frame demand at a demo time (pure).
    @ObservationIgnored var demand: (Double) -> FrameDemand = { _ in .idle(until: nil) }
    /// Any part of the preview inside the scroll view's visible rect.
    @ObservationIgnored var inViewport = true

    /// Publish at the next tick regardless of throttling (new style, back in view, woke up).
    @ObservationIgnored fileprivate var due = true
    /// While idle: host time (CACurrentMediaTime) when it next changes.
    @ObservationIgnored fileprivate var sleepUntil: Double?
    /// The style's last animating rate.
    @ObservationIgnored fileprivate var demandFPS: Float = 60

    init(label: String, maxFPS: Float?, stagger: Int) {
        self.label = label
        self.maxFPS = maxFPS
        self.stagger = stagger
    }

    /// This preview's frame rate right now, under the window's ceiling.
    fileprivate func rate(ceiling: Float) -> Float {
        guard let maxFPS else { return ceiling }                 // the stage: full display rate
        return max(min(maxFPS, demandFPS, ceiling), 1)           // tiles: capped, and no faster than asked
    }
}

private struct PreviewClockKey: EnvironmentKey {
    static let defaultValue: PreviewClock? = nil
}

extension EnvironmentValues {
    var previewClock: PreviewClock? {
        get { self[PreviewClockKey.self] }
        set { self[PreviewClockKey.self] = newValue }
    }
}

/// One display link per window drives every preview in it (see `StylePreview`). It runs at the
/// highest rate any visible, moving preview needs, sleeps (with a wake timer) while they are all
/// idle, and is paused outright while the window is not visible.
@MainActor
final class PreviewClock: NSObject {
    private var tickers: [PreviewTicker] = []
    private var link: CADisplayLink?
    private weak var view: NSView?
    /// Measurement only (LYRICSCREEN_PREVIEW_FORCE_VISIBLE): a covered window gets no display-link
    /// callbacks, so a timer stands in for it to keep the main-thread work measurable.
    private var debugTimer: DispatchSourceTimer?
    private var wakeTimer: DispatchSourceTimer?
    private var currentFPS: Float = -1
    private var pacer = FramePacer()
    private var running = false
    private var frame = 0
    private var windowVisible = false
    private let log = PreviewFrameLog.make()

    /// Creates the display link on `view` (it follows the display the window is on).
    func attach(to view: NSView) {
        link?.invalidate()
        self.view = view
        let l = view.displayLink(target: self, selector: #selector(linkFired(_:)))
        l.isPaused = true
        l.add(to: .main, forMode: .common)   // keep going while scrolling or tracking a menu
        link = l
        currentFPS = -1
        running = false
        PreviewDebug.holdActivityIfForced()
        reevaluate()
    }

    func stop() {
        log?.note("clock stopped (window closed)")
        wakeTimer?.cancel(); wakeTimer = nil
        debugTimer?.cancel(); debugTimer = nil
        link?.invalidate(); link = nil
        running = false
        tickers.removeAll()
    }

    /// Occlusion, miniaturize, hide, close: nothing animates while nobody can see it.
    private var suspended = false

    func setSuspended(_ value: Bool) {
        guard value != suspended else { return }
        suspended = value
        reevaluate()
    }

    func setWindowVisible(_ visible: Bool) {
        let visible = visible || PreviewDebug.forceVisible
        guard visible != windowVisible else { return }
        windowVisible = visible
        if visible { tickers.forEach { $0.due = true; $0.sleepUntil = nil } }
        reevaluate()
    }

    func add(_ ticker: PreviewTicker) {
        if !tickers.contains(where: { $0 === ticker }) { tickers.append(ticker) }
        refresh(ticker)
    }

    func remove(_ ticker: PreviewTicker) {
        tickers.removeAll { $0 === ticker }
        reevaluate()
    }

    /// A preview's inputs changed (prepared stage, visibility): draw it at the next frame.
    func refresh(_ ticker: PreviewTicker) {
        ticker.due = true
        ticker.sleepUntil = nil
        reevaluate()
    }

    private func reevaluate() {
        guard link != nil else { return }
        wakeTimer?.cancel(); wakeTimer = nil
        let anyActive = windowVisible && !suspended && tickers.contains { $0.inViewport && PreviewDebug.drives($0) }
        setRunning(anyActive)   // when running, the next tick works out the rate and whether to sleep again
    }

    // MARK: Driver

    private func setRunning(_ on: Bool) {
        if !on { log?.paused() }
        guard on != running else { return }
        running = on
        log?.note("clock \(on ? "running" : "paused"): \(tickers.count) previews, \(tickers.filter(\.inViewport).count) in view, window visible \(windowVisible)")
        if PreviewDebug.forceVisible {
            if on { startDebugTimer() } else { debugTimer?.cancel(); debugTimer = nil }
        } else {
            link?.isPaused = !on
        }
    }

    private var panelRate: Float {
        let screen = view?.window?.screen ?? NSScreen.main
        let refresh = screen?.maximumFramesPerSecond ?? 60
        return Float(refresh > 0 ? refresh : 60)
    }

    private var ceiling: Float {
        if let forced = PreviewDebug.ceiling { return max(min(forced, panelRate), 1) }
        return FrameRatePolicy.ceiling(panel: panelRate, lowPowerCap: true)
    }

    private func setRate(_ fps: Float) {
        let plan = DisplayCadence.plan(panel: panelRate, ceiling: fps)
        pacer.ceiling = plan.cap
        let rate = plan.linkRate
        guard rate != currentFPS else { return }
        currentFPS = rate
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        if debugTimer != nil { startDebugTimer() }
    }

    private func startDebugTimer() {
        debugTimer?.cancel()
        let interval = 1 / Double(currentFPS > 0 ? currentFPS : ceiling)
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: interval, leeway: .microseconds(500))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                let now = CACurrentMediaTime()
                self?.tick(timestamp: now, target: now + interval)
            }
        }
        timer.resume()
        debugTimer = timer
        log?.note("debug timer every \(Int(interval * 1e6)) us")
    }

    @objc private func linkFired(_ link: CADisplayLink) {
        tick(timestamp: link.timestamp, target: link.targetTimestamp)
    }

    // MARK: Tick

    /// How far ahead of a sleeping preview's wake-up the link is raised to its rate, so its first
    /// moving frame lands on time instead of up to one slow (tile-rate) frame late.
    private static let wakeLead = 0.05

    private func tick(timestamp: Double, target host: Double) {
        let interval = max(host - timestamp, 1.0 / 240)
        // Debug freeze: publish the fixed demo time once, then pause the link until a preview asks
        // for a redraw (new view, style change, back in view).
        if let frozen = PreviewDebug.frozenTime {
            frame &+= 1
            log?.tickBegan(timestamp: timestamp)
            wakeTimer?.cancel(); wakeTimer = nil
            for k in tickers where k.inViewport && windowVisible && PreviewDebug.drives(k) {
                k.sleepUntil = nil
                k.due = false
                if k.t != frozen {
                    k.t = frozen
                    log?.published(k)
                }
            }
            log?.tickEnded(timestamp: timestamp, interval: interval, stageAnimating: false)
            setRunning(false)
            return
        }
        let t = StyleSample.time(at: host)
        let ceiling = self.ceiling
        let stageTick = pacer.shouldPublish(at: host)
        frame &+= 1
        log?.tickBegan(timestamp: timestamp)

        var fps: Float = 0
        var wake = Double.infinity
        for k in tickers where k.inViewport && windowVisible && PreviewDebug.drives(k) {
            if let until = k.sleepUntil {
                if host < until - 0.001 {
                    wake = min(wake, until)
                    if until - host < Self.wakeLead { fps = max(fps, k.rate(ceiling: ceiling)) }
                    continue
                }
                k.sleepUntil = nil
                k.due = true
            }
            let rate = k.rate(ceiling: ceiling)
            // Stage previews publish every link tick that the pacer allows; only tiles are
            // throttled to a fraction of the link's ticks.
            let every = k.maxFPS == nil ? 1 : max(1, Int((1 / (Double(rate) * interval)).rounded()))
            if k.due || every == 1 || (frame + k.stagger) % every == 0 {
                if k.maxFPS == nil, !stageTick {
                    fps = max(fps, rate)
                    continue
                }
                k.due = false
                if k.t != t { k.t = t; log?.published(k) }
                switch k.demand(t) {
                case .animating(let f):
                    k.demandFPS = f
                case .idle(let until):
                    // Nothing changes until `until` (or, after the last line, until the loop wraps).
                    let ahead = until.map { $0 - t }.flatMap { $0 > 0 && $0 + t < StyleSample.length ? $0 : nil }
                        ?? (StyleSample.length - t)
                    k.sleepUntil = host + max(ahead, 0)
                    wake = min(wake, host + max(ahead, 0))
                    continue
                }
            }
            fps = max(fps, k.rate(ceiling: ceiling))
        }
        log?.tickEnded(timestamp: timestamp, interval: interval,
                       stageAnimating: tickers.contains { $0.maxFPS == nil && $0.inViewport && $0.sleepUntil == nil })

        if fps > 0 {
            setRate(fps)
        } else {
            // Raise the link's rate before waking so the first moving frame is presented on time.
            setRunning(false)
            guard wake.isFinite else { return }
            setRate(ceiling)
            let delay = max(wake - CACurrentMediaTime() - Self.wakeLead, 0)
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + delay, leeway: .milliseconds(2))
            timer.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.wakeTimer = nil
                    if self.windowVisible && !self.suspended { self.setRunning(true) }
                }
            }
            timer.resume()
            wakeTimer = timer
        }
    }
}

/// Measurement and debugging switches, read once (all off by default):
///   LYRICSCREEN_PREVIEW_CEILING=120   override the preview window's frame-rate limit
///   LYRICSCREEN_PREVIEW_FORCE_VISIBLE=1 keep animating while the window is covered
///   LYRICSCREEN_PREVIEW_T=8.108       freeze every preview at this demo-loop time (seconds)
///   LYRICSCREEN_PREVIEW_FRAME=973     freeze at this 120 fps frame (t = frame / 120); T wins if both set
enum PreviewDebug {
    static let ceiling: Float? = ProcessInfo.processInfo.environment["LYRICSCREEN_PREVIEW_CEILING"].flatMap(Float.init)
    static let forceVisible = ProcessInfo.processInfo.environment["LYRICSCREEN_PREVIEW_FORCE_VISIBLE"] == "1"
    /// The frozen demo time, or nil when previews run live. The value wraps at the 32 s loop length.
    static let frozenTime: Double? = {
        let env = ProcessInfo.processInfo.environment
        if let raw = env["LYRICSCREEN_PREVIEW_T"], let t = Double(raw), t.isFinite, t >= 0 {
            return t.truncatingRemainder(dividingBy: StyleSample.length)
        }
        if let raw = env["LYRICSCREEN_PREVIEW_FRAME"], let frame = Int(raw), frame >= 0 {
            return (Double(frame) / 120).truncatingRemainder(dividingBy: StyleSample.length)
        }
        return nil
    }()
    ///   LYRICSCREEN_TILE_FPS=N              tiles' frame-rate cap
    static let tileFPS: Float? = ProcessInfo.processInfo.environment["LYRICSCREEN_TILE_FPS"].flatMap(Float.init)
    ///   LYRICSCREEN_PREVIEW_ONLY=stage|tiles  animate only the stage, or only the throttled previews
    private static let only = ProcessInfo.processInfo.environment["LYRICSCREEN_PREVIEW_ONLY"]
    /// Keeps App Nap from throttling the stand-in timer of a covered window while measuring.
    @MainActor private static var activity: NSObjectProtocol?
    @MainActor static func holdActivityIfForced() {
        guard forceVisible, activity == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "preview measurement")
    }
    @MainActor static func drives(_ k: PreviewTicker) -> Bool {
        switch only {
        case "stage": return k.maxFPS == nil
        case "tiles": return k.maxFPS != nil
        default: return true
        }
    }
}

// MARK: - Frame log (LYRICSCREEN_FRAME_LOG=1)

/// Opt-in, once a second: the stage preview's frames and the gaps between them (a gap over 1.5x
/// the display link's frame interval is a dropped frame), frames published by the other previews,
/// and how busy the main thread was. Off by default; costs nothing then.
@MainActor
final class PreviewFrameLog {
    static func make() -> PreviewFrameLog? {
        ProcessInfo.processInfo.environment["LYRICSCREEN_FRAME_LOG"] == "1" ? PreviewFrameLog() : nil
    }

    private var windowStart = CACurrentMediaTime()
    private var lastTick: Double?            // link.timestamp of the previous tick while the stage moved
    private var stageFrames = 0, tileFrames = 0, ticks = 0
    private var maxGap = 0.0, drops = 0, expected = 0.0
    private var maxLate = 0.0
    private var busy = 0.0, awakeSince: Double?
    private var maxTickWork = 0.0, tickStart = 0.0
    private var observer: CFRunLoopObserver?

    private init() {
        // Main-thread busy time: from waking up to going back to sleep, every run-loop pass.
        let obs = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.afterWaiting.rawValue,
                                                     true, Int.max) { [weak self] _, activity in
            MainActor.assumeIsolated { self?.runLoop(activity) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), obs, .commonModes)
        observer = obs
        awakeSince = CACurrentMediaTime()
    }

    private func runLoop(_ activity: CFRunLoopActivity) {
        let now = CACurrentMediaTime()
        if activity == .afterWaiting {
            awakeSince = now
        } else if let since = awakeSince {
            busy += now - since
            awakeSince = nil
            if tickStart > 0 { maxTickWork = max(maxTickWork, now - tickStart); tickStart = 0 }
        }
        flushIfDue(now)
    }

    func tickBegan(timestamp: Double) {
        ticks += 1
        tickStart = CACurrentMediaTime()
        maxLate = max(maxLate, tickStart - timestamp)
    }

    func published(_ k: PreviewTicker) {
        if k.maxFPS == nil { stageFrames += 1 } else { tileFrames += 1 }
    }

    func tickEnded(timestamp: Double, interval: Double, stageAnimating: Bool) {
        if stageAnimating, let last = lastTick {
            let gap = timestamp - last
            maxGap = max(maxGap, gap)
            expected = interval
            if gap > interval * 1.5 { drops += 1 }
        }
        lastTick = stageAnimating ? timestamp : nil
    }

    func paused() { lastTick = nil }

    func note(_ s: String) { print("[frames] \(s)"); fflush(stdout) }

    private func flushIfDue(_ now: Double) {
        let span = now - windowStart
        guard span >= 1 else { return }
        let line = String(format: "[frames] stage %3d fr (link %.0f Hz) max gap %5.1f ms, drops %d | tiles %3d fr | ticks %3d, late max %4.1f ms, tick work max %4.1f ms | main busy %4.1f%%",
                          stageFrames, expected > 0 ? 1 / expected : 0, maxGap * 1000, drops, tileFrames, ticks,
                          maxLate * 1000, maxTickWork * 1000, 100 * busy / span)
        print(line)
        fflush(stdout)
        windowStart = now
        stageFrames = 0; tileFrames = 0; ticks = 0; maxGap = 0; drops = 0; maxLate = 0; busy = 0; maxTickWork = 0
    }
}
