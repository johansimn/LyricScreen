import SwiftUI

/// Codestyle Visual: Codestyle with an inline SF Symbol "chip" after every word the matcher maps,
/// set like an inline-code glyph: two columns wide, so it lives in the monospaced grid, wraps with
/// its word, and pops in as the word finishes typing. All layout and drawing is shared with
/// Codestyle (CodestyleEngine); only `symbols: true` differs.
struct CodestyleVisualStyle: LyricStyle {
    typealias Prepared = CodestyleEngine.Prepared

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        CodestyleEngine.prepare(tl, env: env, symbols: true)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        CodestyleEngine.view(p, at: t, env: env)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        CodestyleEngine.demand(p, at: t, env: env)
    }
}
