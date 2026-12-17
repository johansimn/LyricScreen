import AppKit
import Combine
import QuartzCore

/// Follows Spotify and Apple Music, keeps a precise song clock, and loads lyrics for the current track.
@MainActor
final class NowPlaying: ObservableObject {
    static let shared = NowPlaying()

    enum LyricsState: Equatable {
        case idle, loading, found(LyricTiming), plain, notFound, unavailable
        case generating(String)

        var isGenerating: Bool {
            if case .generating = self { return true }
            return false
        }
    }

    /// Everything the window's status checklist shows for one player.
    struct PlayerStatus: Equatable {
        var running = false
        var accessDenied = false
        var track: TrackInfo?
        var playing = false
    }

    @Published private(set) var status: [PlayerKind: PlayerStatus] = [.spotify: .init(), .appleMusic: .init()]
    @Published private(set) var active: PlayerKind?
    @Published private(set) var track: TrackInfo?
    @Published private(set) var trackStartedAt: Date?
    @Published private(set) var playing = false
    @Published private(set) var lyrics: Lyrics = .empty
    @Published private(set) var lyricsState: LyricsState = .idle
    /// Per-song timing nudge in seconds (positive shows lyrics later). Resets when the song changes.
    @Published var offset: Double = 0 {
        didSet {
            clock.userOffset = -offset
            NotificationCenter.default.post(name: Self.clockDidJump, object: nil)   // re-time sleeping stages
        }
    }

    /// The song clock every style draws from.
    let clock = LyricsClock()
    static let clockDidJump = Notification.Name("LyricScreenClockDidJump")
    /// A reading that looks like a seek is confirmed by a second poll this much later.
    static let confirmDelay = 0.08

    private let players: [PlayerKind: AppleEventPlayer] = [
        .spotify: AppleEventPlayer(kind: .spotify),
        .appleMusic: AppleEventPlayer(kind: .appleMusic),
    ]
    private var timer: Timer?
    private var pollOthers = false
    private var inFlight: Set<PlayerKind> = []
    private var followUp = Set<PlayerKind>()
    private var snapshots: [PlayerKind: PlayerSnapshot] = [:]
    private var lyricsTask: Task<Void, Never>?
    private var followingOtherApp = false

    var isFollowingPlayers: Bool { timer != nil }


    private init() {
        for kind in PlayerKind.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(kind.changeNotification), object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll(kind, promptly: true) }
            }
        }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                guard let kind = PlayerKind.allCases.first(where: { $0.bundleID == id }) else { return }
                MainActor.assumeIsolated { self?.poll(kind, promptly: true) }
            }
        }
    }

    /// Start or stop following the players (stopped means no Apple Events at all).
    func setActive(_ on: Bool) {
        if on, timer == nil {
            let t = Timer(timeInterval: 0.45, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.pollOthers.toggle()
                    if self.pollOthers { self.pollAll() }
                    else if self.playing, let active = self.active { self.poll(active) }
                }
            }
            t.tolerance = 0.06
            RunLoop.main.add(t, forMode: .common)
            timer = t
            pollAll()
        } else if !on {
            timer?.invalidate()
            timer = nil
            followUp.removeAll()
            LyricsGenerator.shared.reconcile()
        }
    }

    /// Track time now, including the per-song nudge.
    func time() -> Double { clock.songTime(atHost: CACurrentMediaTime()) }

    func pollAll() { PlayerKind.allCases.forEach { poll($0) } }

    func appleMusicArtwork(for track: TrackInfo) async -> Data? {
        guard let player = players[.appleMusic], active == .appleMusic, self.track?.id == track.id else { return nil }
        return await withCheckedContinuation { continuation in
            player.artwork(for: track) { continuation.resume(returning: $0) }
        }
    }

    func poll(_ kind: PlayerKind, promptly: Bool = false) {
        guard timer != nil, let player = players[kind] else { return }
        guard !inFlight.contains(kind) else {
            if promptly { followUp.insert(kind) }
            return
        }
        inFlight.insert(kind)
        player.read { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.apply(kind, result) }
            }
        }
    }

    func playPause() { command("PlPs") }
    func next() { command("Next") }
    func previous() { command("Prev") }

    private func command(_ code: StaticString) {
        guard let kind = active, let player = players[kind] else { return }
        player.send(fourCC(code)) { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.poll(kind, promptly: true) } }
        }
    }

    /// Re-asks macOS for permission to read a player (after clearing a refusal, see AppDelegate).
    func requestPermission(_ kind: PlayerKind) {
        players[kind]?.requestPermission { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.poll(kind) } }
        }
    }

    // MARK: Applying readings

    private func apply(_ kind: PlayerKind, _ result: Result<PlayerSnapshot?, PlayerFailure>) {
        inFlight.remove(kind)
        defer { if followUp.remove(kind) != nil { poll(kind) } }
        var s = status[kind] ?? PlayerStatus()
        switch result {
        case .success(nil):
            s = PlayerStatus()
            snapshots[kind] = nil
        case .success(let snap?):
            s.running = true
            s.accessDenied = false
            s.track = snap.track
            s.playing = snap.playing
            snapshots[kind] = snap
        case .failure(.denied):
            s = PlayerStatus(running: true, accessDenied: true)
            snapshots[kind] = nil
        case .failure(.notRunning):
            s = PlayerStatus()
            snapshots[kind] = nil
        case .failure(let f):
            if kind == .spotify || s.running { SyncLog.shared?.write("read \(kind.title) failed: \(f)") }
            break   // timeouts while a permission prompt is up: keep what we had
        }
        if status[kind] != s {
            SyncLog.shared?.write("\(kind.title): running \(s.running) denied \(s.accessDenied) playing \(s.playing) track \(s.track?.title ?? "-")")
            status[kind] = s
        }
        choosePlayer()
    }

    /// The playing player wins; if none plays, stay with the last one that has a track.
    private func choosePlayer() {
        guard !followingOtherApp else { return }
        defer { LyricsGenerator.shared.reconcile() }
        let playingNow = snapshots.values.filter { $0.playing && $0.track != nil }
        let pick: PlayerSnapshot?
        if let current = active, let snap = snapshots[current], snap.playing || playingNow.isEmpty, snap.track != nil {
            pick = snap
        } else {
            pick = playingNow.first ?? snapshots.values.first { $0.track != nil }
        }
        guard let snap = pick, let newTrack = snap.track else {
            if active != nil || track != nil {
                lyricsTask?.cancel()
                active = nil
                trackStartedAt = nil
                track = nil
                lastIngested = nil
                let now = CACurrentMediaTime()
                clock.ingest(position: max(0, clock.rawSongTime(atHost: now)), playing: false, atHost: now, forceSnap: true)
                playing = false
                setLyrics(.empty, .idle)
            }
            return
        }
        let switched = active != snap.kind
        if switched { active = snap.kind }
        let trackChanged = newTrack.id != track?.id
        let elapsed = snap.position.isFinite ? max(0, snap.position) : 0
        if trackChanged || switched { trackStartedAt = snap.playing || elapsed > 0.2 ? Date().addingTimeInterval(-elapsed) : nil }
        else if trackStartedAt == nil && snap.playing { trackStartedAt = Date().addingTimeInterval(-elapsed) }
        let metadataRecovered = track.map { ($0.duration <= 0 && newTrack.duration > 0) ||
            ($0.artist.isEmpty && !newTrack.artist.isEmpty) } ?? false
        if track != newTrack { track = newTrack }
        if trackChanged { offset = 0 }
        if trackChanged || metadataRecovered { loadLyrics(newTrack) }
        // Each reading goes into the clock once. (Another player's poll finishing re-runs this with
        // the same stored snapshot; feeding that copy again would "confirm" its own outlier.)
        let fresh = lastIngested.map { $0.kind != snap.kind || $0.readAt != snap.readAt } ?? true
        if fresh || trackChanged || switched {
            lastIngested = (snap.kind, snap.readAt)
            syncClock(snap, trackChanged: trackChanged || switched)
        }
    }
    private var lastIngested: (kind: PlayerKind, readAt: Double)?

    /// Jitter is ignored, small drift slewed away by the clock; a seek, pause or resume re-anchors it and
    /// wakes the stages. A reading that looks like a seek is confirmed by a quick second poll first.
    private func syncClock(_ snap: PlayerSnapshot, trackChanged: Bool) {
        let update = clock.ingest(position: snap.position, playing: snap.playing, atHost: snap.readAt,
                                  uncertainty: snap.uncertainty, now: CACurrentMediaTime(), forceSnap: trackChanged)
        if playing != snap.playing { playing = snap.playing }
        switch update {
        case .unchanged, .pending: break
        case .needsConfirmation:
            let kind = snap.kind
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.confirmDelay) { [weak self] in
                MainActor.assumeIsolated { self?.poll(kind, promptly: true) }
            }
        case .slewing, .started, .stopped, .snapped:
            NotificationCenter.default.post(name: Self.clockDidJump, object: nil)
        }
    }

    /// Looks the current song's lyrics up again, ignoring a remembered miss.
    func retryLyrics() {
        if let track { loadLyrics(track, retry: true) }
    }

    private func loadLyrics(_ track: TrackInfo, retry: Bool = false) {
        lyricsTask?.cancel()
        setLyrics(.empty, .loading)
        LyricsGenerator.shared.reconcile()
        lyricsTask = Task { [weak self] in
            guard let self else { return }
            let saved = PersonalLyrics.lyrics(for: track) == nil ? await GenStore.shared.load(track) : nil
            guard !Task.isCancelled, self.track?.id == track.id else { return }
            if let saved { self.setLyrics(saved, .found(saved.timing)) }
            do {
                let found = try await LyricsProvider.shared.lyrics(for: track, retry: retry)
                guard !Task.isCancelled, self.track?.id == track.id else { return }
                let state: LyricsState
                if found.timing != .none || found.source == "Instrumental" {
                    state = .found(found.timing)
                } else {
                    state = found.lines.isEmpty ? .notFound : .plain
                }
                let hasLiveOrReplay = self.lyrics.source == GenStore.source
                    || self.lyrics.source == LyricsGenerator.liveSource
                    || self.lyricsState.isGenerating
                if case .found = state {
                    self.setLyrics(found, state)
                } else if !hasLiveOrReplay {
                    self.setLyrics(found, state)
                }
                LyricsGenerator.shared.reconcile()
            } catch {
                guard !Task.isCancelled, self.track?.id == track.id else { return }
                SyncLog.shared?.write("lyrics lookup failed: \(error)")
                if self.lyrics.source != GenStore.source { self.setLyrics(.empty, .unavailable) }
                LyricsGenerator.shared.reconcile()
            }
        }
    }

    func beginOtherApp(name: String) {
        followingOtherApp = true
        lyricsTask?.cancel()
        active = nil
        lastIngested = nil
        track = TrackInfo(id: "app-capture:" + UUID().uuidString, title: name, artist: "", album: "", duration: 0)
        trackStartedAt = Date()
        offset = 0
        clock.ingest(position: 0, playing: true, atHost: CACurrentMediaTime(), forceSnap: true)
        playing = true
    }

    func endOtherApp() {
        followingOtherApp = false
        choosePlayer()
    }

    var estimatedLyricsDuration: Double? {
        if let duration = track?.duration, duration.isFinite, duration > 0 { return duration }
        if let stored = lyrics.estimatedDuration, stored.isFinite, stored > 0 { return stored }
        guard !lyrics.lines.isEmpty else { return nil }
        return max(24.0, Double(lyrics.lines.count) * 3.6)
    }

    // Keep the complete reference visible while recognition learns real cues for replay.
    var showsEstimatedLyrics: Bool {
        guard !followingOtherApp, lyricsState == .plain else { return false }
        return estimatedLyricsDuration != nil && !lyrics.lines.isEmpty
    }

    func showGenerationStatus(_ status: String) {
        guard !showsEstimatedLyrics else { return }
        setLyrics(.empty, .generating(status))
    }

    func resetGenerationStatus() {
        guard lyricsState.isGenerating || lyrics.source == LyricsGenerator.liveSource else { return }
        setLyrics(.empty, .notFound)
    }

    static let captionsChanged = Notification.Name("LyricScreenCaptionsChanged")

    func showLiveCaptionStage() {
        guard !showsEstimatedLyrics else { return }
        if lyrics.source == LyricsGenerator.liveSource {
            NotificationCenter.default.post(name: Self.captionsChanged, object: nil)
            return
        }
        setLyrics(Lyrics(lines: [], source: LyricsGenerator.liveSource), .found(.word))
    }

    func applyGeneratedReplay(_ lyrics: Lyrics, for id: String) {
        guard !followingOtherApp, track?.id == id,
              self.lyrics.timing == .none || self.lyrics.source == LyricsGenerator.liveSource else { return }
        setLyrics(lyrics, .found(lyrics.timing))
        LyricsGenerator.shared.reconcile()
    }

    /// A generated take that could not be aligned/saved must not leave the live caption stage
    /// showing a half transcript: put the unsynced reference back, or show not-found.
    func restoreFallbackAfterGeneration(_ reference: [String]?, for id: String) {
        guard !followingOtherApp, track?.id == id, lyrics.source == LyricsGenerator.liveSource else { return }
        if let reference, !reference.isEmpty {
            let lines = reference.map {
                LyricLine(start: 0, end: 0, text: $0, words: [], timing: .source)
            }
            setLyrics(Lyrics(lines: lines, source: "LRCLIB (unsynced)"), .plain)
        } else {
            setLyrics(.empty, .notFound)
        }
    }

    private func setLyrics(_ l: Lyrics, _ state: LyricsState) {
        SyncLog.shared?.write("lyrics: \(state) for \(track?.title ?? "-"), \(l.lines.count) lines, timing \(l.timing)")
        lyrics = l
        lyricsState = state
    }
}
