import AppKit
import QuartzCore
import SwiftUI

/// Frame-by-frame recording of Full Screen, used by tools/capture4k.sh for the README's clips and
/// stills. Off unless the app is launched with LYRICSCREEN_CAPTURE=1, and then the app does nothing
/// else: no player polling, audio sync, menu-bar item, main window or update checks.
///
/// Full Screen opens on the display LYRICSCREEN_CAPTURE_DISPLAY names (a CGDirectDisplayID) and
/// plays the style preview's demo lyrics with the user's font, size and colours. Its display link
/// is held. The recorder posts `frameRequest` with a style and a demo time; the app renders exactly
/// that frame, waits until the window server has it on the glass, and answers `frameShown`. However
/// long a frame takes to render or to record, none is dropped or shown twice.
@MainActor
enum CaptureMode {
    nonisolated static let isOn = ProcessInfo.processInfo.environment["LYRICSCREEN_CAPTURE"] == "1"

    /// Recorder → app. userInfo: "id" (Int), "style" (StyleID raw value), "t" (demo time, seconds).
    static let frameRequest = Notification.Name("local.lyricscreen.capture.frame")
    /// App → recorder, once that frame is on screen. userInfo: "id", "window" (window number).
    static let frameShown = Notification.Name("local.lyricscreen.capture.shown")

    private static let timeline = LyricsTimeline(songID: "style-preview", lines: StyleSample.lyrics.lines,
                                                 duration: StyleSample.length)
    private static var shownStyle: StyleID?
    private static var pending: [[AnyHashable: Any]] = []
    private static var working = false

    static func start() {
        let id = ProcessInfo.processInfo.environment["LYRICSCREEN_CAPTURE_DISPLAY"].flatMap(UInt32.init)
        let screen = NSScreen.screens.first { $0.displayID == id } ?? NSScreen.main
        FullScreenController.shared.open(style: AppSettings.shared.style, on: screen)
        DistributedNotificationCenter.default().addObserver(forName: frameRequest, object: nil, queue: .main) { note in
            let info = note.userInfo ?? [:]
            MainActor.assumeIsolated {
                pending.append(info)
                drain()
            }
        }
        let window = FullScreenController.shared.window
        print("[capture] ready: window \(window?.windowNumber ?? 0), display \(screen?.displayID ?? 0), "
              + "\(Int(window?.frame.width ?? 0))x\(Int(window?.frame.height ?? 0)) pt @\(window?.backingScaleFactor ?? 0)x")
        fflush(stdout)
    }

    /// One request at a time, in order.
    private static func drain() {
        guard !working, !pending.isEmpty else { return }
        working = true
        let info = pending.removeFirst()
        Task { @MainActor in
            await show(info)
            working = false
            drain()
        }
    }

    private static func show(_ info: [AnyHashable: Any]) async {
        guard let id = info["id"] as? Int, let raw = info["style"] as? String, let style = StyleID(rawValue: raw),
              let t = info["t"] as? Double, t.isFinite else { return }
        let full = FullScreenController.shared
        guard let window = full.window, let driver = full.driver, let view = window.contentView else { return }
        // The demo time first: a new style's stage view draws this time when it joins the window.
        driver.time.publishOverview(t)
        if shownStyle != style || full.model.scene == nil {
            let env = environment(canvas: full.canvas, style: style)
            let stage = await PreparedCache.shared.get(style, timeline, env)
            full.model.style = style
            full.model.albumBackground = manualPalette?.background
            full.show(stage: stage, env: env, key: PreparedCache.Key(timeline, style, env))
            shownStyle = style
            // Let SwiftUI swap in the new stage view (animations are off in capture mode).
            try? await Task.sleep(for: .milliseconds(250))
            driver.time.publishOverview(t)
        }
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        CATransaction.flush()
        await PresentationWaiter().wait(on: view, ticks: 3)
        DistributedNotificationCenter.default().postNotificationName(
            frameShown, object: nil, userInfo: ["id": id, "window": window.windowNumber], deliverImmediately: true)
    }

    /// The Full Screen environment for the demo lyrics: the user's font, size and colours, the
    /// preview's seed, every pixel at the display's backing scale.
    private static func environment(canvas: CGSize, style: StyleID) -> StyleEnvironment {
        let settings = AppSettings.shared
        var env = StyleEnvironment(canvas: canvas, surface: .fullScreen)
        env.font = settings.font.choice
        env.sizeScale = settings.textScale
        env.colors = manualPalette?.lyrics ?? LyricColors(text: RGBA(settings.textColor),
                                                          highlight: RGBA(settings.highlightColor),
                                                          secondary: RGBA(settings.secondaryColor))
        if !style.isMap { env.albumBackground = manualPalette?.background }
        env.seed = stableHash(timeline.songID)
        return env
    }

    /// Manual colour match builds a palette from the chosen colours; with no song there is no album.
    private static var manualPalette: AlbumColors.Palette? {
        let settings = AppSettings.shared
        guard settings.matchAlbum, settings.colorMatch == .manual else { return nil }
        return AlbumColors.manual(text: RGBA(settings.textColor), highlight: RGBA(settings.highlightColor),
                                  secondary: RGBA(settings.secondaryColor))
    }
}

/// Resumes after a number of the view's display-link ticks: by then a committed frame is on screen.
@MainActor
private final class PresentationWaiter: NSObject {
    private var link: CADisplayLink?
    private var remaining = 0
    private var continuation: CheckedContinuation<Void, Never>?

    func wait(on view: NSView, ticks: Int) async {
        remaining = ticks
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            continuation = c
            let l = view.displayLink(target: self, selector: #selector(tick(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        remaining -= 1
        guard remaining <= 0 else { return }
        link.invalidate()
        self.link = nil
        continuation?.resume()
        continuation = nil
    }
}
