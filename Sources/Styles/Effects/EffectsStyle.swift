import SwiftUI

/// The Visualizers family as one LyricStyle: `kind` picks the effect. All share the layout in
/// EffectKit and draw into a single Canvas, as a pure function of song time.
///
/// Standards every effect meets:
///   timing   light starts on the frame a word is sung (Attack.light) and words fill letter by
///            letter across their sung duration, so the picture follows the voice, not a beat late;
///   motion   anything that moves asks for 120 fps (the frame driver lowers it on battery), words are
///            vector letter outlines so they glide at sub-pixel precision, movements start and end
///            at rest, and the stage sleeps only when nothing moves;
///   finish   physical light (speculars, rims, falloff) over generic blur.
struct EffectsStyle: LyricStyle {
    let kind: EffectKind

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> EffectLayout {
        switch kind {
        case .aurora: return EffectBuilder.build(kind, tl, env: env, options: AuroraFX.options, spans: AuroraFX.spans)
        case .ink: return EffectBuilder.build(kind, tl, env: env, options: InkFX.options, spans: InkFX.spans)
        case .neon: return EffectBuilder.build(kind, tl, env: env, options: NeonFX.options, spans: NeonFX.spans)
        case .matrix: return EffectBuilder.build(kind, tl, env: env, options: MatrixFX.options, spans: MatrixFX.spans)
        case .vinyl: return EffectBuilder.build(kind, tl, env: env, options: VinylFX.options, spans: VinylFX.spans)
        case .stardust: return EffectBuilder.build(kind, tl, env: env, options: StardustFX.options, spans: StardustFX.spans)
        case .prism: return EffectBuilder.build(kind, tl, env: env, options: PrismFX.options, spans: PrismFX.spans)
        case .rain: return EffectBuilder.build(kind, tl, env: env, options: RainFX.options, spans: RainFX.spans)
        case .orbit: return EffectBuilder.build(kind, tl, env: env, options: OrbitFX.options, spans: OrbitFX.spans)
        case .scope: return EffectBuilder.build(kind, tl, env: env, options: ScopeFX.options, spans: ScopeFX.spans)
        case .liquidGlass: return EffectBuilder.build(kind, tl, env: env, options: LiquidGlassFX.options, spans: LiquidGlassFX.spans)
        case .halo: return EffectBuilder.build(kind, tl, env: env, options: HaloFX.options, spans: HaloFX.spans)
        case .spatial: return EffectBuilder.build(kind, tl, env: env, options: SpatialFX.options, spans: SpatialFX.spans)
        }
    }

    @MainActor
    func view(_ p: EffectLayout, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, _ in
            switch p.kind {
            case .aurora: AuroraFX.draw(p, t: t, env: env, ctx: &ctx)
            case .ink: InkFX.draw(p, t: t, env: env, ctx: &ctx)
            case .neon: NeonFX.draw(p, t: t, env: env, ctx: &ctx)
            case .matrix: MatrixFX.draw(p, t: t, env: env, ctx: &ctx)
            case .vinyl: VinylFX.draw(p, t: t, env: env, ctx: &ctx)
            case .stardust: StardustFX.draw(p, t: t, env: env, ctx: &ctx)
            case .prism: PrismFX.draw(p, t: t, env: env, ctx: &ctx)
            case .rain: RainFX.draw(p, t: t, env: env, ctx: &ctx)
            case .orbit: OrbitFX.draw(p, t: t, env: env, ctx: &ctx)
            case .scope: ScopeFX.draw(p, t: t, env: env, ctx: &ctx)
            case .liquidGlass: LiquidGlassFX.draw(p, t: t, env: env, ctx: &ctx)
            case .halo: HaloFX.draw(p, t: t, env: env, ctx: &ctx)
            case .spatial: SpatialFX.draw(p, t: t, env: env, ctx: &ctx)
            }
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: EffectLayout, at t: Double, env: StyleEnvironment) -> FrameDemand {
        // Aurora, Rain, Vinyl and Halo are living scenes: they keep moving between words.
        let ambient: Float? = kind == .aurora || kind == .rain || kind == .vinyl || kind == .halo ? 120 : nil
        return EffectTiming.demand(p, at: t, ambient: ambient, reduceMotion: env.reduceMotion)
    }
}

// MARK: - Shared drawing

enum FX {
    /// Fills a word's outlines, with an optional glow (a soft shadow in its own layer).
    static func fill(_ ctx: inout GraphicsContext, _ path: Path, _ color: RGBA, glow: RGBA? = nil, radius: Double = 0) {
        guard color.a > 0.002 else { return }
        if let glow, glow.a > 0.01, radius > 0 {
            ctx.drawLayer { l in
                l.addFilter(.shadow(color: glow.color, radius: radius))
                l.fill(path, with: .color(color.color))
            }
        } else {
            ctx.fill(path, with: .color(color.color))
        }
    }

    /// A path scaled by `s` about `c`.
    static func scaled(_ path: Path, about c: CGPoint, _ s: Double) -> Path {
        path.applying(CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: s, y: s).translatedBy(x: -c.x, y: -c.y))
    }

    static func circle(_ c: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }
}
