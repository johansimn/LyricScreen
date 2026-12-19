import SwiftUI

/// Fireworks: placeholder while the style is built. Draws the current line as plain text.
struct FireworksStyle: LyricStyle {
    struct Prepared: Sendable { let layout: EffectLayout }

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        Prepared(layout: EffectBuilder.build(.aurora, tl, env: env, options: .init(baseSize: 60), spans: { _ in [] }))
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand { .animating(fps: 60) }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, size in
            let l = p.layout
            let i = l.line(at: t)
            guard i >= 0 else { return }
            let line = l.lines[i]
            for (wi, w) in line.words.enumerated() {
                let o = l.origin(line, w, cx: size.width / 2, cy: size.height / 2)
                ctx.fill(l.glyphs(line, wi, at: o), with: .color(env.colors.text.color))
            }
        }
    }
}
