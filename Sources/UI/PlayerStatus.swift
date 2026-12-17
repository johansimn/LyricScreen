import AppKit
import SwiftUI

/// The app's own icon for a player, if installed (Finder shows the same icon).
func playerIcon(_ kind: PlayerKind) -> NSImage? {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: kind.bundleID) else { return nil }
    return NSWorkspace.shared.icon(forFile: url.path)
}

func playerInstalled(_ kind: PlayerKind) -> Bool {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: kind.bundleID) != nil
}

/// Two small player icons with status dots; each opens its checklist.
struct PlayerDots: View {
    @ObservedObject var np = NowPlaying.shared
    @State private var open: PlayerKind?

    var body: some View {
        HStack(spacing: 10) {
            ForEach(PlayerKind.allCases, id: \.self) { kind in
                Button { open = kind } label: {
                    ZStack(alignment: .bottomTrailing) {
                        Group {
                            if let icon = playerIcon(kind) { Image(nsImage: icon).resizable() }
                            else { Image(systemName: "music.note").resizable().padding(4) }
                        }
                        .frame(width: 22, height: 22)
                        .opacity(playerInstalled(kind) ? 1 : 0.35)
                        Circle().fill(dotColor(kind)).frame(width: 8, height: 8)
                            .overlay(Circle().stroke(.black.opacity(0.6), lineWidth: 1.5))
                    }
                }
                .buttonStyle(.plain)
                .help(kind.title)
                .popover(item: Binding(get: { open == kind ? kind : nil }, set: { open = $0 }), arrowEdge: .bottom) { k in
                    PlayerStatusView(kind: k)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private func dotColor(_ kind: PlayerKind) -> Color {
        let s = np.status[kind] ?? .init()
        if s.accessDenied { return .orange }
        if np.active == kind, case .found = np.lyricsState { return .green }
        if s.running { return .yellow }
        return .gray
    }
}

extension PlayerKind: Identifiable { public var id: String { rawValue } }

/// The checklist for one player.
struct PlayerStatusView: View {
    let kind: PlayerKind
    @ObservedObject var np = NowPlaying.shared
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var sync = AudioSync.shared

    var body: some View {
        let s = np.status[kind] ?? .init()
        let isActive = np.active == kind
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                if let icon = playerIcon(kind) { Image(nsImage: icon).resizable().frame(width: 34, height: 34) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title).font(.headline)
                    HStack(spacing: 5) {
                        Circle().fill(headline(s, isActive).1).frame(width: 7, height: 7)
                        Text(headline(s, isActive).0).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                check(s.running, "\(kind.title) is open",
                      detail: playerInstalled(kind) ? "LyricScreen follows it while it runs." : "\(kind.title) isn't installed on this Mac.")
                check(s.running && !s.accessDenied, "LyricScreen can read what's playing",
                      detail: s.accessDenied ? "Access was turned down. Use “Ask for permission again” below." : nil)
                check(s.track != nil, s.track.map { "\(s.playing ? "Playing" : "Paused") “\($0.title)”" } ?? "Nothing playing",
                      detail: s.track?.artist)
                lyricsRow(isActive)
            }

            if isActive, np.track != nil {
                timingCard
            }

            Divider()
            HStack {
                if isActive, [.plain, .notFound, .unavailable].contains(np.lyricsState) || np.lyricsState.isGenerating {
                    Button("Look Again") { np.retryLyrics() }
                }
                Spacer()
                Button("Ask for Permission Again") { askAgain() }
                    .disabled(!s.running)
            }
        }
        .padding(18)
        .frame(width: 340)
    }

    private func headline(_ s: NowPlaying.PlayerStatus, _ active: Bool) -> (String, Color) {
        if !playerInstalled(kind) { return ("Not installed", .gray) }
        if s.accessDenied { return ("Needs permission", .orange) }
        if !s.running { return ("Not open", .gray) }
        if active, case .found = np.lyricsState {
            if np.lyrics.source == LyricsGenerator.liveSource { return ("Writing lyrics on this Mac", .yellow) }
            if np.lyrics.source == GenStore.source { return ("Generated lyrics", .green) }
            return ("Synced", .green)
        }
        if active, np.lyricsState == .loading { return ("Looking for lyrics…", .yellow) }
        if active, case .generating(let status) = np.lyricsState { return (status, .yellow) }
        if active, np.lyricsState == .plain { return (np.showsEstimatedLyrics ? "Estimated timing" : "Lyrics available without timing", .yellow) }
        if active, np.lyricsState == .unavailable { return ("Lyrics service unavailable", .yellow) }
        return (s.track == nil ? "Idle" : "No lyrics", .yellow)
    }

    @ViewBuilder private func lyricsRow(_ active: Bool) -> some View {
        switch (active, np.lyricsState) {
        case (true, .found(.none)):
            check(true, "Instrumental track", detail: nil)
        case (true, .found(let timing)):
            check(true, "Lyrics found", detail: timing == .word ? "Timed word by word" : "Timed line by line (word timing estimated)")
        case (true, .loading):
            check(false, "Looking for lyrics…", detail: nil)
        case (true, .plain):
            check(true, "Lyrics found", detail: np.showsEstimatedLyrics ? "Effects follow estimated timing. Use the offset to adjust." : "Read them in Full Screen Lyrics.")
        case (true, .notFound):
            check(false, "Lyrics unavailable for this track", detail: nil)
        case (true, .generating(let status)):
            check(false, status, detail: nil)
        case (true, .unavailable):
            check(false, "Couldn’t reach the lyrics service", detail: "Use “Look Again” to retry.")
        default:
            check(false, "Lyrics", detail: "Shown once this player is playing.")
        }
    }

    private func check(_ ok: Bool, _ title: String, detail: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(ok ? .green : .secondary)
                .font(.system(size: 16))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout).lineLimit(2)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    /// Shift this song's lyrics earlier or later; resets when the next song starts.
    private var timingCard: some View {
        VStack(spacing: 10) {
            syncRow
            Divider()
            nudge
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    /// Audio sync: on / off and what it is doing.
    private var syncRow: some View {
        let (title, detail, warn) = syncText
        return VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(
                get: { settings.audioSync && settings.systemAudioConsent },
                set: { on in
                    if on {
                        settings.systemAudioConsent = true   // explicit choice: ask macOS once
                        settings.audioSync = true
                    } else {
                        settings.audioSync = false
                    }
                })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Line up with the music").font(.callout.weight(.semibold))
                    Text(title).font(.caption).foregroundStyle(warn ? .orange : .secondary)
                    if let detail { Text(detail).font(.caption2).foregroundStyle(.secondary) }
                }
            }
            .toggleStyle(.switch)
            if settings.audioSync && !settings.systemAudioConsent {
                Button("Allow System Audio…") { settings.systemAudioConsent = true }
                    .controlSize(.small)
            }
            if sync.state == .noAudio || sync.state == .unavailable {
                HStack {
                    Button("Try Again") { sync.retryTap() }
                        .controlSize(.small)
                    if sync.state == .noAudio {
                        Button("Open Privacy Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!)
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var syncText: (String, String?, Bool) {
        let latency = sync.outputLatency > 0.03 ? String(format: "Speaker delay %.0f ms compensated.", sync.outputLatency * 1000) : nil
        switch sync.state {
        case .off: return ("Off: lyrics use their own timing.", latency, false)
        case .needsConsent: return ("Allow System Audio to line the lyrics up with the singing.", nil, false)
        case .idle: return ("Listens while a song with timed lyrics plays.", latency, false)
        case .listening: return ("Listening to the song to line the lyrics up…", latency, false)
        case .uncertain: return ("Using the lyric source’s timing.", "The song’s audio hasn’t yielded a consistent adjustment.", false)
        case .matched(let lag, let lines):
            let how = abs(lag) < 0.03 ? "were already on time" : String(format: "were %.2f s %@", abs(lag), lag > 0 ? "late" : "early")
            return ("Lined up: these lyrics \(how) (\(lines) lines agree).", latency, false)
        case .remembered(let lag):
            return (String(format: "Using this song's timing from last time (%+.2f s).", -lag), latency, false)
        case .noAudio:
            return ("LyricScreen can't hear the music. Allow it under Screen & System Audio Recording.", nil, true)
        case .unavailable:
            return ("This player's sound can't be heard right now.", latency, true)
        }
    }

    private var nudge: some View {
        HStack {
            Button { np.offset -= 0.05 } label: { Label("Earlier", systemImage: "gobackward") }
            Spacer()
            VStack(spacing: 2) {
                Text(String(format: "%+.2f s", np.offset)).font(.title3.monospacedDigit().weight(.semibold))
                Text(np.offset == 0 ? "lyrics on their own timing" : "for this song only").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Button { np.offset += 0.05 } label: { Label("Later", systemImage: "goforward") }
        }
        .labelStyle(.iconOnly)
    }

    /// Clears LyricScreen's Automation access (for both players: macOS stores it per app) and asks again.
    private func askAgain() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "AppleEvents", Bundle.main.bundleIdentifier ?? "local.lyricscreen.app"]
        try? p.run()
        p.waitUntilExit()
        np.requestPermission(kind)
    }
}
