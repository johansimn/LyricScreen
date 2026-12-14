import SwiftUI

/// Fisheye Visual: the Fisheye lens column with an SF Symbol beside every word the matcher found
/// one for. The icon sits in the same flat column as its word, so the lens bends, squashes and
/// fades it exactly like the letters next to it; it springs up when its word is sung.
struct FisheyeVisualStyle: LyricStyle {
    typealias Prepared = FisheyeStyle.Prepared
    private var core: FisheyeStyle { FisheyeStyle(showIcons: true) }

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared { core.prepare(tl, env: env) }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View { core.view(p, at: t, env: env) }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand { core.demand(p, at: t, env: env) }
}
