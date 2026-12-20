import AppKit
import SwiftUI

/// Prepared data for whichever style is showing. Computed off the main thread, cached by
/// (song, style, environment) and swapped in whole, so a style change or a resize never stalls a
/// frame. The stage switches over concrete types (no AnyView), keeping SwiftUI identity stable.
enum PreparedStage: Sendable {
    case ship(ShipStyle.Prepared)
    case fisheye(FisheyeStyle.Prepared)
    case visual(VisualStyle.Prepared)
    case fisheyeVisual(FisheyeVisualStyle.Prepared)
    case codestyle(CodestyleStyle.Prepared)
    case codestyleVisual(CodestyleVisualStyle.Prepared)
    case branches(BranchesStyle.Prepared)
    case web(WebStyle.Prepared)
    case constellation(ConstellationStyle.Prepared)
    case typeset(TypesetStyle.Prepared)
    case messages(MessagesStyle.Prepared)
    case money(MoneyStyle.Prepared)
    case map(MapStyle.Prepared)
    case districtMap(DistrictMapStyle.Prepared)
    case notifications(NotificationsStyle.Prepared)
    case effect(EffectLayout)
    case construction(ConstructionStyle.Prepared)
    case cables(CablesStyle.Prepared)
    case hyperspace(HyperspaceStyle.Prepared)
    case flame(FlameStyle.Prepared)
    case origami(OrigamiStyle.Prepared)
    case mosaic(MosaicStyle.Prepared)
    case djBooth(DJBoothStyle.Prepared)
    case darts(DartsStyle.Prepared)
    case slime(SlimeStyle.Prepared)
    case cereal(CerealStyle.Prepared)
    case fireworks(FireworksStyle.Prepared)
    case stainedGlass(StainedGlassStyle.Prepared)
    case liveCaptions(LiveCaptions)
    case empty

    static func make(_ id: StyleID, _ tl: LyricsTimeline, _ env: StyleEnvironment) -> PreparedStage {
        if tl.lines.isEmpty && !id.drawsWithoutLyrics { return .empty }
        switch id {
        case .ship: return .ship(ShipStyle().prepare(tl, env: env))
        case .fisheye: return .fisheye(FisheyeStyle().prepare(tl, env: env))
        case .visual: return .visual(VisualStyle().prepare(tl, env: env))
        case .fisheyeVisual: return .fisheyeVisual(FisheyeVisualStyle().prepare(tl, env: env))
        case .codestyle: return .codestyle(CodestyleStyle().prepare(tl, env: env))
        case .codestyleVisual: return .codestyleVisual(CodestyleVisualStyle().prepare(tl, env: env))
        case .branches: return .branches(BranchesStyle().prepare(tl, env: env))
        case .web: return .web(WebStyle().prepare(tl, env: env))
        case .constellation: return .constellation(ConstellationStyle().prepare(tl, env: env))
        case .messages: return .messages(MessagesStyle().prepare(tl, env: env))
        case .typeset, .typesetInverted: return .typeset(TypesetStyle(inverted: id == .typesetInverted).prepare(tl, env: env))
        case .money: return .money(MoneyStyle().prepare(tl, env: env))
        case .map: return .map(MapStyle().prepare(tl, env: env))
        case .japanMap: return .districtMap(DistrictMapStyle().prepare(tl, env: env))
        case .notifications: return .notifications(NotificationsStyle().prepare(tl, env: env))
        case .aurora, .ink, .neon, .matrix, .vinyl, .stardust, .prism, .rain, .orbit, .scope,
             .liquidGlass, .halo, .spatial:
            return .effect(EffectsStyle(kind: EffectKind(rawValue: id.rawValue)!).prepare(tl, env: env))
        case .construction: return .construction(ConstructionStyle().prepare(tl, env: env))
        case .cables: return .cables(CablesStyle().prepare(tl, env: env))
        case .hyperspace: return .hyperspace(HyperspaceStyle().prepare(tl, env: env))
        case .flame: return .flame(FlameStyle().prepare(tl, env: env))
        case .origami: return .origami(OrigamiStyle().prepare(tl, env: env))
        case .mosaic: return .mosaic(MosaicStyle().prepare(tl, env: env))
        case .djBooth: return .djBooth(DJBoothStyle().prepare(tl, env: env))
        case .darts: return .darts(DartsStyle().prepare(tl, env: env))
        case .slime: return .slime(SlimeStyle().prepare(tl, env: env))
        case .cereal: return .cereal(CerealStyle().prepare(tl, env: env))
        case .fireworks: return .fireworks(FireworksStyle().prepare(tl, env: env))
        case .stainedGlass: return .stainedGlass(StainedGlassStyle().prepare(tl, env: env))
        }
    }

    @MainActor func demand(at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let range = env.lyricPlaybackRange else { return styleDemand(at: t, env: env) }
        if t < range.lowerBound { return .idle(until: range.lowerBound) }
        if t >= range.upperBound { return .idle(until: nil) }
        let demand = styleDemand(at: t, env: env)
        if case .idle(let until) = demand {
            return .idle(until: min(until ?? range.upperBound, range.upperBound))
        }
        return demand
    }

    @MainActor private func styleDemand(at t: Double, env: StyleEnvironment) -> FrameDemand {
        switch self {
        case .ship(let p): return ShipStyle().demand(p, at: t, env: env)
        case .fisheye(let p): return FisheyeStyle().demand(p, at: t, env: env)
        case .visual(let p): return VisualStyle().demand(p, at: t, env: env)
        case .fisheyeVisual(let p): return FisheyeVisualStyle().demand(p, at: t, env: env)
        case .codestyle(let p): return CodestyleStyle().demand(p, at: t, env: env)
        case .codestyleVisual(let p): return CodestyleVisualStyle().demand(p, at: t, env: env)
        case .branches(let p): return BranchesStyle().demand(p, at: t, env: env)
        case .web(let p): return WebStyle().demand(p, at: t, env: env)
        case .constellation(let p): return ConstellationStyle().demand(p, at: t, env: env)
        case .typeset(let p): return TypesetStyle().demand(p, at: t, env: env)
        case .messages(let p): return MessagesStyle().demand(p, at: t, env: env)
        case .money(let p): return MoneyStyle().demand(p, at: t, env: env)
        case .map(let p): return MapStyle().demand(p, at: t, env: env)
        case .districtMap(let p): return DistrictMapStyle().demand(p, at: t, env: env)
        case .notifications(let p): return NotificationsStyle().demand(p, at: t, env: env)
        case .effect(let p): return EffectsStyle(kind: p.kind).demand(p, at: t, env: env)
        case .construction(let p): return ConstructionStyle().demand(p, at: t, env: env)
        case .cables(let p): return CablesStyle().demand(p, at: t, env: env)
        case .hyperspace(let p): return HyperspaceStyle().demand(p, at: t, env: env)
        case .flame(let p): return FlameStyle().demand(p, at: t, env: env)
        case .origami(let p): return OrigamiStyle().demand(p, at: t, env: env)
        case .mosaic(let p): return MosaicStyle().demand(p, at: t, env: env)
        case .djBooth(let p): return DJBoothStyle().demand(p, at: t, env: env)
        case .darts(let p): return DartsStyle().demand(p, at: t, env: env)
        case .slime(let p): return SlimeStyle().demand(p, at: t, env: env)
        case .cereal(let p): return CerealStyle().demand(p, at: t, env: env)
        case .fireworks(let p): return FireworksStyle().demand(p, at: t, env: env)
        case .stainedGlass(let p): return StainedGlassStyle().demand(p, at: t, env: env)
        case .liveCaptions: return .idle(until: nil)
        case .empty: return .idle(until: nil)
        }
    }
}

/// Lays out lyrics for a style off the main thread and keeps the last few results.
actor PreparedCache {
    static let shared = PreparedCache()

    struct Key: Hashable {
        let song: String
        let revision: UInt64
        let style: StyleID
        let env: StyleEnvironment

        init(_ timeline: LyricsTimeline, _ style: StyleID, _ env: StyleEnvironment) {
            song = timeline.songID
            revision = timeline.revision
            self.style = style
            self.env = env
        }
    }
    private var entries: [Key: PreparedStage] = [:]
    private var preparing: [Key: Task<PreparedStage, Never>] = [:]
    private var order: [Key] = []

    func get(_ style: StyleID, _ tl: LyricsTimeline, _ env: StyleEnvironment, transient: Bool = false) async -> PreparedStage {
        let key = Key(tl, style, env)
        if let hit = entries[key] { return hit }
        if let job = preparing[key] { return await job.value }
        // A settings grid can queue many layouts. Keep that work off the path of a live style switch.
        let priority: TaskPriority = env.surface == .preview ? .utility : .userInitiated
        let job = Task.detached(priority: priority) { PreparedStage.make(style, tl, env) }
        preparing[key] = job
        let made = await job.value
        preparing[key] = nil
        // Interim transcripts change every few words. Never evict a full song for one.
        if transient { return made }
        entries[key] = made
        order.append(key)
        if order.count > 40 { entries[order.removeFirst()] = nil }   // songs × styles × screens, plus the 13 window tiles
        return made
    }
}

/// Draws one prepared style at its display's current frame time.
///
/// Uses an AppKit `CALayer`-backed host via `ImageRenderer` for every 2D style so full-screen and
/// window stages hold full display cadence (up to 120 Hz) without SwiftUI `Canvas` invalidation drops,
/// while `.districtMap` keeps its native Metal `MTKView`.
struct StageView: View {
    let stage: PreparedStage
    let env: StyleEnvironment
    let frame: FrameTime

    var body: some View {
        if case .districtMap = stage {
            DistrictMapStageView(stage: stage, env: env, frame: frame)
        } else {
            StageLayerHost(stage: stage, env: env, frame: frame)
                .frame(width: env.canvas.width, height: env.canvas.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct DistrictMapStageView: View {
    let stage: PreparedStage
    let env: StyleEnvironment
    let frame: FrameTime

    var body: some View {
        let t = frame.t                  // the only per-frame dependency
        ZStack {
            StageFrame(stage: stage, env: env, t: t)
            if env.surface == .fullScreen, let range = env.lyricPlaybackRange, t < range.lowerBound {
                StageStartBadge(lowerBound: range.lowerBound)
            }
        }
    }
}

private struct StageStartBadge: View {
    let lowerBound: Double

    var body: some View {
        let seconds = Int(lowerBound.rounded())
        let time = String(format: "%d:%02d", seconds / 60, seconds % 60)
        Text("Saved lyrics start at \(time)")
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(.black.opacity(0.72), in: Capsule())
            .allowsHitTesting(false)
    }
}

private struct StageRenderContent: View {
    let stage: PreparedStage
    let env: StyleEnvironment
    let t: Double
    let captionTime: Double

    var body: some View {
        ZStack {
            switch stage {
            case .liveCaptions(let captions):
                if env.lyricPlaybackRange?.contains(t) ?? true {
                    LiveCaptionView(captions: captions, env: env, time: captionTime)
                }
            default:
                StageFrame(stage: stage, env: env, t: t)
            }
            if env.surface == .fullScreen, let range = env.lyricPlaybackRange, t < range.lowerBound {
                StageStartBadge(lowerBound: range.lowerBound)
            }
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
        .transaction { $0.disablesAnimations = true }
    }
}

private struct StageLayerHost: NSViewRepresentable {
    let stage: PreparedStage
    let env: StyleEnvironment
    let frame: FrameTime

    func makeNSView(context: Context) -> StageLayerNSView {
        StageLayerNSView(stage: stage, env: env, frameTime: frame)
    }

    func updateNSView(_ nsView: StageLayerNSView, context: Context) {
        nsView.configure(stage: stage, env: env, frameTime: frame)
    }
}

private final class StaticContentsLayer: CALayer {
    override func action(forKey event: String) -> CAAction? { nil }
}

@MainActor
private final class StageLayerNSView: NSView {
    private var stage: PreparedStage
    private var env: StyleEnvironment
    private var frameTime: FrameTime
    private var timeToken: UUID?
    private var lastScale: CGFloat = 0
    private var captionLink: CADisplayLink?
    private var captionPacer = FramePacer()

    init(stage: PreparedStage, env: StyleEnvironment, frameTime: FrameTime) {
        self.stage = stage
        self.env = env
        self.frameTime = frameTime
        super.init(frame: NSRect(origin: .zero, size: env.canvas))
        wantsLayer = true
        // First paint when the view has a display and a known backing scale.
        observeTime()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func makeBackingLayer() -> CALayer {
        let l = StaticContentsLayer()
        l.contentsGravity = .resizeAspect
        l.isOpaque = false
        return l
    }

    private func observeTime() {
        if let timeToken { frameTime.removeObserver(timeToken) }
        timeToken = frameTime.observe { [weak self] _ in
            guard let self, self.window != nil else { return }
            self.renderNow(atCaptionTime: CACurrentMediaTime())
        }
    }

    func configure(stage: PreparedStage, env: StyleEnvironment, frameTime: FrameTime) {
        self.stage = stage
        self.env = env
        if self.frameTime !== frameTime {
            if let timeToken { self.frameTime.removeObserver(timeToken) }
            timeToken = nil
            self.frameTime = frameTime
            observeTime()
        }
        renderNow(atCaptionTime: CACurrentMediaTime())
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            if let timeToken { frameTime.removeObserver(timeToken) }
            timeToken = nil
            captionLink?.invalidate()
            captionLink = nil
            return
        }
        if timeToken == nil { observeTime() }
        renderNow(atCaptionTime: CACurrentMediaTime())
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = currentScale()
        if scale != lastScale { renderNow(atCaptionTime: CACurrentMediaTime()) }
    }

    private func backingScale() -> CGFloat {
        max(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0, 1.0)
    }

    private func currentScale() -> CGFloat {
        env.renderScale > 0 ? env.renderScale : backingScale()
    }

    private func renderNow(atCaptionTime captionTime: Double) {
        guard window != nil else { return }
        let t = frameTime.layerTime
        var captionLines: [LiveCaptions.Line]?
        if case .liveCaptions(let captions) = stage { captionLines = captions.lines }

        updateCaptionLink(lines: captionLines, now: captionTime)

        guard env.canvas.width > 0, env.canvas.height > 0 else {
            layer?.contents = nil
            return
        }
        let backing = backingScale()
        let scale = env.renderScale > 0 ? env.renderScale : backing
        lastScale = scale
        if layer?.contentsScale != backing { layer?.contentsScale = backing }

        autoreleasepool {
            var live = env
            if !env.reduceMotion, env.surface != .preview, !CaptureMode.isOn {
                switch stage {
                case .djBooth, .flame, .hyperspace: live.dynamics = AudioSync.shared.visualDynamics
                case .effect(let effect) where effect.kind == .aurora: live.dynamics = AudioSync.shared.visualDynamics
                default: break
                }
            }
            let content = StageRenderContent(stage: stage, env: live, t: t, captionTime: captionTime)
            let renderer = ImageRenderer(content: content)
            renderer.proposedSize = .init(env.canvas)
            renderer.scale = scale
            let cgImage = renderer.cgImage
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contents = cgImage
            CATransaction.commit()
        }
    }

    private func updateCaptionLink(lines: [LiveCaptions.Line]?, now: Double) {
        guard case .liveCaptions = stage, let window, window.isVisible, !window.isMiniaturized,
              let last = lines?.last else {
            captionLink?.isPaused = true
            return
        }
        let lastEnd = last.words.map(\.end).max() ?? last.start
        guard now <= lastEnd + 4.95 else {
            captionLink?.isPaused = true
            return
        }
        if captionLink == nil {
            let l = displayLink(target: self, selector: #selector(captionTick(_:)))
            l.add(to: .main, forMode: .common)
            captionLink = l
        }
        let panel = Float(window.screen?.maximumFramesPerSecond ?? 60)
        let panelRate = panel > 0 ? panel : 60
        let base = FrameRatePolicy.ceiling(panel: panelRate, lowPowerCap: true)
        let ceiling = env.reduceMotion ? min(base, 60) : base
        let plan = DisplayCadence.plan(panel: panelRate, ceiling: ceiling)
        captionPacer.ceiling = plan.cap
        let range = CAFrameRateRange(minimum: plan.linkRate, maximum: plan.linkRate, preferred: plan.linkRate)
        if captionLink?.preferredFrameRateRange != range {
            captionLink?.preferredFrameRateRange = range
        }
        captionLink?.isPaused = false
    }

    @objc private func captionTick(_ link: CADisplayLink) {
        guard captionPacer.shouldPublish(at: link.targetTimestamp) else { return }
        renderNow(atCaptionTime: link.targetTimestamp)
    }
}

/// One frame of a prepared style at song time `t` (used directly by previews and tests).
struct StageFrame: View {
    let stage: PreparedStage
    let env: StyleEnvironment
    let t: Double

    var body: some View {
        Group {
            if env.lyricPlaybackRange?.contains(t) ?? true {
                scene
            }
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
        .transaction { $0.disablesAnimations = true }   // no inherited implicit animations, ever
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var scene: some View {
        switch stage {
        case .ship(let p): ShipStyle().view(p, at: t, env: env)
        case .fisheye(let p): FisheyeStyle().view(p, at: t, env: env)
        case .visual(let p): VisualStyle().view(p, at: t, env: env)
        case .fisheyeVisual(let p): FisheyeVisualStyle().view(p, at: t, env: env)
        case .codestyle(let p): CodestyleStyle().view(p, at: t, env: env)
        case .codestyleVisual(let p): CodestyleVisualStyle().view(p, at: t, env: env)
        case .branches(let p): BranchesStyle().view(p, at: t, env: env)
        case .web(let p): WebStyle().view(p, at: t, env: env)
        case .constellation(let p): ConstellationStyle().view(p, at: t, env: env)
        case .typeset(let p): TypesetStyle().view(p, at: t, env: env)
        case .messages(let p): MessagesStyle().view(p, at: t, env: env)
        case .money(let p): MoneyStyle().view(p, at: t, env: env)
        case .map(let p): MapStyle().view(p, at: t, env: env)
        case .districtMap(let p): DistrictMapStyle().view(p, at: t, env: env)
        case .notifications(let p): NotificationsStyle().view(p, at: t, env: env)
        case .effect(let p): EffectsStyle(kind: p.kind).view(p, at: t, env: env)
        case .construction(let p): ConstructionStyle().view(p, at: t, env: env)
        case .cables(let p): CablesStyle().view(p, at: t, env: env)
        case .hyperspace(let p): HyperspaceStyle().view(p, at: t, env: env)
        case .flame(let p): FlameStyle().view(p, at: t, env: env)
        case .origami(let p): OrigamiStyle().view(p, at: t, env: env)
        case .mosaic(let p): MosaicStyle().view(p, at: t, env: env)
        case .djBooth(let p): DJBoothStyle().view(p, at: t, env: env)
        case .darts(let p): DartsStyle().view(p, at: t, env: env)
        case .slime(let p): SlimeStyle().view(p, at: t, env: env)
        case .cereal(let p): CerealStyle().view(p, at: t, env: env)
        case .fireworks(let p): FireworksStyle().view(p, at: t, env: env)
        case .stainedGlass(let p): StainedGlassStyle().view(p, at: t, env: env)
        case .liveCaptions(let captions): LiveCaptionClockView(captions: captions, env: env)
        case .empty: Color.clear
        }
    }
}

extension LyricFont {
    var choice: FontChoice {
        switch self {
        case .sfPro: return .sfPro
        case .sfRounded: return .sfRounded
        case .newYork: return .newYork
        case .helvetica: return .helveticaNeue
        case .avenir: return .avenirNext
        case .futura: return .futura
        case .didot: return .didot
        }
    }
}
