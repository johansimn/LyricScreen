import AppKit
import Combine
import QuartzCore

/// Lines the lyrics up with the actual singing. Lyric databases are hand-timed and often a few hundred
/// milliseconds off (two copies of the same song can disagree by half a second), so LyricScreen listens
/// to the player's own sound (on this Mac only; nothing is recorded or sent), finds where sung words
/// start, and measures how far the lyric timings sit from them:
///   - the song's offset, as soon as several sung lines agree on it, eased into the clock;
///   - each line's and each word's own offset, remembered per song, so the next time it plays the
///     timing is right from the first word.
/// It also compensates the output device's latency (Bluetooth headphones are 150-250 ms behind).
///
/// Before a song has been heard, its offset is the player's usual one (PlayerPrior: learned from the
/// songs measured so far; Spotify's reported position runs ~0.3 s ahead of what is heard), so every
/// song starts close to right. The same prior tells the aligner where to expect the song's lag.
@MainActor
final class AudioSync: ObservableObject {
    static let shared = AudioSync()

    enum State: Equatable {
        case off                                  // turned off in settings
        case needsConsent                         // waiting for the user to allow system audio
        case idle                                 // nothing to line up (no timed lyrics / not playing)
        case listening                            // hearing the song, not sure yet
        case uncertain                            // heard enough lines, but their offsets disagree
        case matched(lag: Double, lines: Int)     // lyrics were `lag` s late (negative: early)
        case remembered(lag: Double)              // using what was learned on an earlier play
        case noAudio                              // the tap hears silence: most likely no permission
        case unavailable                          // the player's audio can't be tapped
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var outputLatency = 0.0

    private let np = NowPlaying.shared
    private let settings = AppSettings.shared
    private let tapWorker = TapWorker()
    private var tapReady = false
    private var tapKind: PlayerKind?
    private var tapGeneration = 0
    private var analyzer = Analyzer()

    /// Sample the existing audio sync tap only while it is active and permitted.
    var visualDynamics: VisualDynamics? {
        guard tapReady, settings.audioSync, settings.systemAudioConsent, np.playing else { return nil }
        return analyzer.snapshot()
    }

    private var track = OnsetTrack()
    private var songKey: String?
    private var lines: [(starts: [Double], weights: [Double])] = []
    private var done = Set<Int>()                 // lines scored or skipped
    private var matches: [Int: LineMatch] = [:]
    private var analysisTask: Task<Void, Never>?
    private var clockEpoch = -1
    private var sampleFloor = 0.0
    private var held: SongLag?
    private var entry = SyncStore.Entry()
    private var timer: Timer?
    private var heardSoundAt = 0.0
    private var tapStartedAt = 0.0
    private var retryAt = 0.0
    /// Set after a silent or failed tap; only an explicit retry or a new consent starts a tap again.
    private var tapPaused: State?
    /// The player in use for this song, and what its lag usually is.
    private var songPlayer: PlayerKind?
    private var playerPrior: LagPrior?
    /// Since when the player has been playing without a pause (its state can arrive late).
    private var playingSince = 0.0
    /// A tap has delivered sound since launch, so audio recording is permitted: later silence is a
    /// quiet passage, a pause, or a stale tap (new output device / player audio process), never a
    /// missing permission.
    private var permissionSeen = false
    /// Silence while playing restarts the tap, backing off while it stays silent.
    private var silenceRestartAt = 0.0
    private var silenceBackoff = AudioSync.silenceRestart
    private static let silenceRestart = 6.0
    private var bag = Set<AnyCancellable>()
    /// `defaults write local.lyricscreen.app syncLog -bool YES` -> ~/Library/Logs/LyricScreen/sync.log
    private var log: SyncLog? { SyncLog.shared }

    private init() {
        applyOutputLatency()
        OutputLatency.observe { DispatchQueue.main.async { MainActor.assumeIsolated { AudioSync.shared.applyOutputLatency() } } }
        np.$lyrics.sink { [weak self] lyrics in DispatchQueue.main.async { self?.songChanged(lyrics) } }.store(in: &bag)
        np.$playing.sink { [weak self] playing in
            DispatchQueue.main.async {
                guard let self else { return }
                if !playing { self.playingSince = .infinity }
                else if !self.playingSince.isFinite || self.playingSince == 0 { self.playingSince = CACurrentMediaTime() }
                self.update()
            }
        }.store(in: &bag)
        settings.$audioSync.sink { [weak self] on in
            DispatchQueue.main.async {
                guard let self else { return }
                if on { self.applySyncOffset(self.held?.lag ?? self.startOffset, minimumChange: 0.004) }
                self.update()
            }
        }.store(in: &bag)
        settings.$systemAudioConsent.dropFirst().removeDuplicates().sink { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self else { return }
                if allowed {
                    self.tapPaused = nil
                    self.retryAt = 0
                    self.silenceBackoff = Self.silenceRestart
                }
                self.update()
            }
        }.store(in: &bag)
    }

    /// Call once at launch.
    func start() { update() }

    // MARK: Output latency

    private func applyOutputLatency() {
        let l = OutputLatency.current()
        outputLatency = l
        if abs(np.clock.outputLatency - l) > 0.001 {
            np.clock.outputLatency = l
            NotificationCenter.default.post(name: NowPlaying.clockDidJump, object: nil)
        }
        // The aggregate follows the old device. Reset its retry deadline even if it had failed to open.
        stopTap()
        retryAt = 0
        update()
    }

    // MARK: Song

    private func songChanged(_ lyrics: Lyrics) {
        save()
        resetAnalysisBuffer()
        matches.removeAll()
        done.removeAll()
        held = nil
        lines = lyrics.lines.map { line in
            let measured = line.timing == .source
            return (line.words.map(\.start), line.words.indices.map { $0 == 0 || measured ? 1.0 : 0.4 })
        }
        if let id = np.track?.id, eligible(lyrics) {
            songKey = SyncStore.key(trackID: id, lyrics: lyrics)
            entry = SyncStore.load(songKey!) ?? SyncStore.Entry()
            songPlayer = np.active ?? (id.hasPrefix("spotify:") ? .spotify : nil)
            playerPrior = PlayerPrior.shared.prior(for: songPlayer)
        } else {
            songKey = nil
            entry = SyncStore.Entry()
            songPlayer = nil
            playerPrior = nil
        }
        // What an earlier play learned applies from the first word; otherwise the player's usual lag.
        let start = settings.audioSync ? startOffset : 0
        if let p = playerPrior, entry.global == nil {
            log?.write(String(format: "start offset: player prior %+.3f s (sigma %.2f)", p.mean, p.sigma))
        }
        np.clock.setSyncOffset(start, immediate: true)
        NotificationCenter.default.post(name: NowPlaying.clockDidJump, object: nil)
        update()
    }

    private func eligible(_ lyrics: Lyrics) -> Bool {
        lyrics.timing != .none && lyrics.source == "LRCLIB"
    }

    /// The offset before this play has measured anything: this song's stored lag, else the
    /// player's learned one (only for lyrics that audio sync measures), else none.
    private var startOffset: Double { entry.global ?? playerPrior?.mean ?? 0 }

    /// Where the aligner expects the song's lag: around what this song measured before, else around
    /// the player's usual lag, as wide as songs spread for this player.
    private var alignPrior: LagPrior? {
        guard let p = playerPrior else { return nil }
        return LagPrior(mean: entry.global ?? p.mean, sigma: p.sigma)
    }

    /// The lyrics as they should be displayed: each line and word moved by what earlier plays of
    /// this song measured, relative to the song offset the clock applies.
    func adjusted(_ lyrics: Lyrics) -> Lyrics {
        guard settings.audioSync, let id = np.track?.id, eligible(lyrics),
              let e = SyncStore.load(SyncStore.key(trackID: id, lyrics: lyrics)), let global = e.global else { return lyrics }
        var out = lyrics
        for (li, line) in lyrics.lines.enumerated() {
            guard let lineLag = e.lines[li] else { continue }
            let lineShift = -(lineLag - global)
            var words = line.words
            for wi in words.indices {
                var shift = lineShift
                if let w = e.words["\(li):\(wi)"], abs(w - lineLag) <= 0.1 { shift = -(w - global) }
                words[wi].start += shift
                words[wi].end += shift
            }
            for wi in words.indices.dropLast() where words[wi].end > words[wi + 1].start {
                words[wi].end = max(words[wi + 1].start, words[wi].start + 0.03)
            }
            out.lines[li].words = words
            out.lines[li].start = line.start + lineShift
            out.lines[li].end = line.end + lineShift
        }
        return out
    }

    // MARK: Tap

    private func applySyncOffset(_ value: Double, minimumChange: Double = 0.02) {
        guard abs(np.clock.syncTarget - value) > minimumChange else { return }
        np.clock.setSyncOffset(value)
        NotificationCenter.default.post(name: NowPlaying.clockDidJump, object: nil)
    }

    private func update() {
        guard settings.audioSync else {
            stopTap()
            stopTimer()
            applySyncOffset(0, minimumChange: 0.004)
            state = .off
            return
        }
        guard settings.systemAudioConsent else {
            if state != .needsConsent { log?.write("audio sync: waiting for Allow; no audio tap opened") }
            stopTap()
            stopTimer()
            state = .needsConsent
            return
        }
        let want = np.playing && np.active != nil && songKey != nil
        guard want, let kind = np.active else {
            stopTap()
            stopTimer()
            if case .noAudio = state { return }
            state = held.map { .matched(lag: $0.lag, lines: $0.lines) } ?? entry.global.map { .remembered(lag: $0) } ?? .idle
            return
        }
        if let paused = tapPaused {
            stopTap()
            stopTimer()
            state = paused
            return
        }
        if tapKind != kind { startTap(kind) }
        if timer == nil {
            let t = Timer(timeInterval: 0.25, repeats: true) { _ in MainActor.assumeIsolated { AudioSync.shared.tick() } }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    private func startTap(_ kind: PlayerKind) {
        guard tapKind != kind, CACurrentMediaTime() >= retryAt else { return }
        stopTap()
        tapKind = kind
        tapGeneration += 1
        let generation = tapGeneration
        let analyzer = self.analyzer
        tapWorker.start(bundleID: kind.bundleID, analyzer: analyzer) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.tapGeneration == generation else { return }
                let now = CACurrentMediaTime()
                switch result {
                case .success(let sampleRate):
                    self.tapReady = true
                    self.tapPaused = nil
                    self.tapStartedAt = now
                    self.heardSoundAt = now
                    self.silenceRestartAt = now + self.silenceBackoff
                    self.log?.write("tap started: \(kind.title), \(Int(sampleRate)) Hz, output latency \(Int(self.outputLatency * 1000)) ms")
                    if self.held == nil { self.state = self.entry.global.map { .remembered(lag: $0) } ?? .listening }
                case .failure(let error):
                    self.tapKind = nil
                    let noProcess = (error as? PlayerTap.Failure) == .noProcess
                    self.retryAt = now + (noProcess ? 2 : 10)
                    if !noProcess {
                        // A failed tap (often a declined permission) must not ask again on a loop.
                        self.state = .unavailable
                        self.tapPaused = .unavailable
                        self.stopTimer()
                    }
                    self.log?.write("tap failed: \(error)")
                }
            }
        }
    }

    private func stopTap() {
        guard tapKind != nil else { return }
        resetAnalysisBuffer()
        tapKind = nil
        tapGeneration += 1
        tapReady = false
        analyzer = Analyzer()
        tapWorker.stop()
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    /// Called only from an explicit user action (allow system audio, or try again).
    func retryTap() {
        guard settings.audioSync else { return }
        if !settings.systemAudioConsent {
            settings.systemAudioConsent = true   // the consent subscriber clears the pause and restarts
            return
        }
        tapPaused = nil
        retryAt = 0
        silenceBackoff = Self.silenceRestart
        let now = CACurrentMediaTime()
        heardSoundAt = now
        tapStartedAt = now
        state = held.map { .matched(lag: $0.lag, lines: $0.lines) } ?? entry.global.map { .remembered(lag: $0) } ?? (songKey == nil ? .idle : .listening)
        update()
    }

    // MARK: Matching

    private func resetAnalysisBuffer() {
        analysisTask?.cancel()
        analysisTask = nil
        sampleFloor = CACurrentMediaTime()
        clockEpoch = np.clock.captureEpoch
        track.reset()
        analyzer.reset()
    }

    private func tick() {
        guard tapReady || np.playing else { return }
        if tapKind == nil, let kind = np.active { startTap(kind) }
        let now = CACurrentMediaTime()
        if clockEpoch != np.clock.captureEpoch { resetAnalysisBuffer() }
        // Onsets, placed on the song's timeline by the clock (the player's own position).
        let batch = analyzer.drain()
        if batch.loud {
            heardSoundAt = now
            permissionSeen = true
            silenceBackoff = Self.silenceRestart
        }
        if np.clock.isRunning {
            for f in batch.frames where f.host >= sampleFloor {
                track.append(songTime: np.clock.rawSongTime(atHost: f.host), value: f.value)
            }
        }
        // Digital silence from the tap while the player has been playing for a while. If no tap ever
        // delivered sound since launch, recording isn't permitted: stop the tap and wait for an
        // explicit retry, so macOS is never asked again in a loop. Once sound has been heard, the
        // same silence means a quiet intro, a late pause, or a stale tap (new output device or player
        // audio process): restart it, backing off (6, 12, 24... 60 s) while the silence lasts.
        if tapReady, np.playing, now - playingSince > 4, now - heardSoundAt > 4, now - tapStartedAt > 4 {
            if !permissionSeen {
                if now - tapStartedAt > 16, now - playingSince > 16 {
                    state = .noAudio
                    tapPaused = .noAudio
                    log?.write("no audio from the tap; check System Audio Recording permission")
                    stopTap()
                    stopTimer()
                }
                return
            }
            if now >= silenceRestartAt, let kind = tapKind {
                log?.write(String(format: "silence from the tap for %.0f s while playing: restarting the tap", now - heardSoundAt))
                silenceBackoff = min(silenceBackoff * 2, 60)
                stopTap()
                retryAt = 0
                startTap(kind)
            }
            return
        } else if state == .noAudio, now - heardSoundAt < 1 {
            state = held.map { .matched(lag: $0.lag, lines: $0.lines) } ?? .listening
        }

        // Select lines with a complete audio window here. Correlation and alignment run off the
        // main actor so new matches cannot interrupt the display link.
        guard analysisTask == nil else { return }
        var ready: [Int] = []
        for (li, line) in lines.enumerated() where !done.contains(li) {
            guard line.starts.count >= 3, let first = line.starts.first, let last = line.starts.last else { done.insert(li); continue }
            guard track.end >= last + LyricAligner.padding else { continue }
            if track.start <= max(0, first - LyricAligner.padding) + 0.05 {
                ready.append(li)
            }
        }
        guard !ready.isEmpty else { return }
        let track = self.track
        let lines = self.lines
        let previous = matches
        let epoch = clockEpoch
        let prior = alignPrior
        analysisTask = Task.detached(priority: .utility) { [weak self] in
            var matches = previous
            for li in ready {
                let line = lines[li]
                matches[li] = LyricAligner.score(line: li, starts: line.starts, weights: line.weights, track: track)
            }
            let ordered = matches.keys.sorted().compactMap { matches[$0] }
            let song = matches.count > previous.count ? LyricAligner.songLag(ordered, prior: prior) : nil
            if let song {
                for var match in ordered where match.lag == nil {
                    LyricAligner.refine(&match, starts: lines[match.line].starts, song: song.lag, track: track)
                    matches[match.line] = match
                }
            }
            guard !Task.isCancelled else { return }
            await self?.commitAnalysis(matches, ready: ready, song: song, epoch: epoch)
        }
    }

    private func commitAnalysis(_ updated: [Int: LineMatch], ready: [Int], song: SongLag?, epoch: Int) {
        // A transport jump, tap restart or track change can invalidate a batch while it is being scored.
        guard !Task.isCancelled, epoch == np.clock.captureEpoch else { return }
        analysisTask = nil
        done.formUnion(ready)
        guard updated.count > matches.count else { return }
        matches = updated
        guard let song else {
            if held == nil, entry.global == nil, matches.count >= 6 { state = .uncertain }
            log?.write("song lag not clear yet (\(matches.count) lines)")
            return
        }
        if let prior = held, abs(prior.lag - song.lag) > 0.16, song.lines <= prior.lines { return }
        log?.write(String(format: "SONG LAG %+.3f s (confidence %.1f, %d of %d lines agree, mass %.2f, prior %+.2f)", song.lag,
                          song.confidence, song.lines, song.considered, song.mass, alignPrior?.mean ?? .nan))
        held = song
        state = .matched(lag: song.lag, lines: song.lines)
        applySyncOffset(song.lag)
        // Remember: the song lag, blended with earlier plays, and each line's and word's own lag.
        let n = Double(entry.plays)
        entry.global = entry.global.map { ($0 * n + song.lag) / (n + 1) } ?? song.lag
        for (li, match) in matches {
            if let l = match.lag { entry.lines[li] = l }
            for (wi, w) in match.wordLags.enumerated() { if let w { entry.words["\(li):\(wi)"] = w } }
        }
        entry.pendingPlay = true
    }

    private func save() {
        guard let key = songKey, let global = entry.global else { return }
        if entry.pendingPlay {
            entry.plays += 1
            entry.pendingPlay = false
            entry.player = songPlayer?.rawValue ?? entry.player
            entry.aligner = SyncStore.alignerVersion
            PlayerPrior.shared.record(player: songPlayer, key: key, lag: global)
        }
        SyncStore.save(key, entry)
    }

    func saveNow() { save() }
}

// MARK: - Analysis (background)

/// Runs the onset detector on its own queue and hands finished frames to the main actor in batches.
/// Core Audio can wait for the output device during setup and teardown.
private final class TapWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "lyricscreen.audio-tap-lifecycle", qos: .utility)
    private var tap: PlayerTap?

    func start(bundleID: String, analyzer: Analyzer, completion: @escaping @Sendable (Result<Double, Error>) -> Void) {
        queue.async { [self] in
            tap?.stop()
            tap = nil
            let candidate = PlayerTap(bundleID: bundleID)
            do {
                try candidate.start { mono, host, rate in analyzer.push(mono, host: host, rate: rate) }
                tap = candidate
                completion(.success(candidate.sampleRate))
            } catch {
                completion(.failure(error))
            }
        }
    }

    func stop() {
        queue.async { [self] in
            tap?.stop()
            tap = nil
        }
    }
}

private final class Analyzer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "lyricscreen.vocal-onsets", qos: .utility)
    private let lock = NSLock()
    private var detector: VocalOnsets?
    private var rate = 0.0
    private var frames: [VocalOnsets.Frame] = []
    private var loud = false
    private var meter = MusicEnvelope()
    private var reading: VisualDynamics?
    private var updated = 0.0

    func snapshot() -> VisualDynamics? {
        lock.lock(); defer { lock.unlock() }
        return CACurrentMediaTime() - updated < 0.22 ? reading : nil
    }

    func push(_ mono: [Float], host: Double, rate: Double) {
        queue.async { [self] in
            if detector == nil || rate != self.rate {
                detector = VocalOnsets(sampleRate: rate)
                meter = MusicEnvelope()
                self.rate = rate
            }
            var peak: Float = 0
            for v in mono { peak = max(peak, abs(v)) }
            let dynamics = meter.consume(mono, rate: rate)
            let out = detector!.push(mono, host: host)
            lock.lock()
            reading = dynamics
            updated = CACurrentMediaTime()
            frames.append(contentsOf: out)
            if peak > 1e-5 { loud = true }
            if frames.count > 2_000 { frames.removeFirst(frames.count - 2_000) }
            lock.unlock()
        }
    }

    func drain() -> (frames: [VocalOnsets.Frame], loud: Bool) {
        lock.lock(); defer { lock.unlock() }
        let out = (frames, loud)
        frames.removeAll(keepingCapacity: true)
        loud = false
        return out
    }

    func reset() {
        queue.async { [self] in
            detector?.reset()
            meter = MusicEnvelope()
            lock.lock(); reading = nil; lock.unlock()
        }
        lock.lock(); reading = nil; frames.removeAll(); loud = false; lock.unlock()
    }
}

// MARK: - Player prior

/// The lag a player usually has (lyric time - heard time), learned from the songs measured on it:
/// LagPrior.learned over one sample per song (a weighted median shrunk toward 0, outliers dropped).
/// Kept in Sync/_player-prior.json; the first time, seeded from the per-song files already there.
@MainActor
final class PlayerPrior {
    static let shared = PlayerPrior()

    private struct Sample: Codable { var lag: Double; var weight: Double; var at: Double }
    private struct Stored: Codable { var version = 1; var players: [String: [String: Sample]] = [:] }
    /// Samples whose player isn't known (written before entries recorded it).
    private static let unknown = "unknown"
    private static let maximumSongs = 400
    /// Without any measured song: no offset, and a wide expectation.
    static let fallback = LagPrior(mean: LagPrior.defaultLag, sigma: 0.4)

    private var stored: Stored?
    private var cache: [String: LagPrior] = [:]
    private static var url: URL { SyncStore.directory.appendingPathComponent("_player-prior.json") }
    private var log: SyncLog? { SyncLog.shared }

    /// Learn each player's timing from its own songs. Legacy entries of uncertain origin act
    /// only as weak evidence when there are no player-specific corrections.
    func prior(for player: PlayerKind?) -> LagPrior {
        let name = player?.rawValue ?? Self.unknown
        if let p = cache[name] { return p }
        let all = load().players
        let own = (all[name] ?? [:]).values.map { ($0.lag, $0.weight) }
        let unknown = (all[Self.unknown] ?? [:]).values
        let samples = !own.isEmpty || name == Self.unknown ? own : unknown.map {
            ($0.lag, $0.weight / Double(max(unknown.count, 1)))
        }
        let learned = LagPrior.learned(from: samples)
        let p = learned?.prior ?? Self.fallback
        cache[name] = p
        log?.write(String(format: "player prior (%@): %+.3f s, sigma %.2f, from %d songs", name, p.mean, p.sigma, learned?.songs ?? 0))
        return p
    }

    /// A song's measured lag (replaces what this song measured before).
    func record(player: PlayerKind?, key: String, lag: Double) {
        guard lag.isFinite else { return }
        var s = load()
        let name = player?.rawValue ?? Self.unknown
        for other in s.players.keys where other != name { s.players[other]?[key] = nil }
        s.players[name, default: [:]][key] = Sample(lag: lag, weight: 1, at: Date().timeIntervalSince1970)
        if let songs = s.players[name], songs.count > Self.maximumSongs {
            let oldest = songs.sorted { $0.value.at < $1.value.at }.prefix(songs.count - Self.maximumSongs).map(\.key)
            for k in oldest { s.players[name]?[k] = nil }
        }
        stored = s
        cache.removeAll()
        save(s)
    }

    private func load() -> Stored {
        if let stored { return stored }
        if let data = try? Data(contentsOf: Self.url), let s = try? JSONDecoder().decode(Stored.self, from: data) {
            stored = s
            return s
        }
        let s = Self.seed()
        stored = s
        save(s)
        return s
    }

    private func save(_ s: Stored) {
        guard let data = try? JSONEncoder().encode(s) else { return }
        try? data.write(to: Self.url, options: .atomic)
    }

    /// One sample per stored song measurement. Older files are named after the Spotify track.
    private static func seed() -> Stored {
        var s = Stored()
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: SyncStore.directory.path)) ?? []
        for name in names where name.hasSuffix(".json") && !name.hasPrefix("_") {
            let url = SyncStore.directory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url), var entry = try? JSONDecoder().decode(SyncStore.Entry.self, from: data) else { continue }
            entry.upgrade()
            guard let lag = entry.global, lag.isFinite else { continue }
            let player = entry.player ?? (name.hasPrefix("spotify_") ? PlayerKind.spotify.rawValue : unknown)
            let at = ((try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            s.players[player, default: [:]][String(name.dropLast(5))] = Sample(lag: lag, weight: 1, at: at)
        }
        return s
    }
}

// MARK: - Store

/// What audio sync learned per song (and per lyric version), in ~/Library/Caches/LyricScreen/Sync.
enum SyncStore {
    struct Entry: Codable {
        var global: Double?
        var lines: [Int: Double] = [:]
        var words: [String: Double] = [:]
        var plays = 0
        var pendingPlay = false
        /// The player it was measured on (PlayerKind raw value); nil in entries written before.
        var player: String?
        /// The aligner that measured it; nil: before LyricAligner.onsetDelay (lags ~40 ms low).
        var aligner: Int?

        /// Brought to the current aligner's convention.
        mutating func upgrade() {
            guard aligner == nil else { return }
            let d = LyricAligner.onsetDelay
            global = global.map { $0 + d }
            for k in lines.keys { lines[k]! += d }
            for k in words.keys { words[k]! += d }
            aligner = SyncStore.alignerVersion
        }
    }

    /// 2: lags measured with LyricAligner.onsetDelay.
    static let alignerVersion = 2

    static let directory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("LyricScreen/Sync", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Track plus a fingerprint of the lyric version (other timings, other measurements).
    static func key(trackID: String, lyrics: Lyrics) -> String {
        let timing = lyrics.lines.map { line in
            "\(line.start):" + line.words.map { "\($0.start):\($0.text)" }.joined(separator: "|")
        }.joined(separator: "\n")
        let fingerprint = stableHash("\(trackID)\n\(timing)")
        return "v2-\(String(fingerprint, radix: 16))"
    }

    static func load(_ key: String) -> Entry? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(key + ".json")),
              var entry = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        entry.upgrade()
        return entry
    }

    static func save(_ key: String, _ entry: Entry) {
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? data.write(to: directory.appendingPathComponent(key + ".json"), options: .atomic)
    }
}

/// Opt-in diagnostics for audio sync and playback (off by default).
final class SyncLog: @unchecked Sendable {
    static let shared = SyncLog.make()
    private let handle: FileHandle
    static func make() -> SyncLog? {
        guard UserDefaults.standard.bool(forKey: "syncLog") else { return nil }
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/LyricScreen", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("sync.log")
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        // O_APPEND: every write lands at the end even when another LyricScreen process appends too.
        let fd = open(url.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else { return nil }
        return SyncLog(handle: FileHandle(fileDescriptor: fd, closeOnDealloc: true))
    }
    private init(handle: FileHandle) { self.handle = handle }
    private let lock = NSLock()
    private let pid = ProcessInfo.processInfo.processIdentifier
    func write(_ s: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        lock.lock(); defer { lock.unlock() }
        handle.write(Data("\(stamp) [\(pid)] \(s)\n".utf8))
    }
}
