import AppKit
import Combine
import CoreAudio
import NaturalLanguage
import QuartzCore
import Synchronization

/// Uses an unmuted process tap so recognition can never silence the player. While writing, late
/// phrases stay onscreen briefly. The saved lyric timings always use the original audio positions.
@MainActor
final class LyricsGenerator: ObservableObject {
    static let shared = LyricsGenerator()
    static let liveSource = "Writing lyrics"
    let captions = LiveCaptions()

    private struct Source: Equatable {
        let bundle: String
        let title: String
        let track: TrackInfo?
        let epoch: Int
        let position: Double
        let host: Double
        let reference: [String]?
    }

    private final class Capture: Sendable {
        private struct Progress {
            var first: Double?
            var end = 0.0
            var lastPacket: Double?
            var lastSound: Double?
            var words: [GenWord] = []
            var gap = false
            var sealed = false
        }

        let pipeline: GenPipeline
        private let progress = Mutex(Progress())

        init(_ pipeline: GenPipeline) { self.pipeline = pipeline }

        func push(_ samples: [Float], at host: Double, rate: Double) {
            guard rate == pipeline.inputRate, !samples.isEmpty else { return }
            let received = CACurrentMediaTime()
            let loud = samples.contains { abs($0) > 0.005 }
            progress.withLock { state in
                guard !state.sealed else { return }
                let duration = Double(samples.count) / rate
                let start = host.isFinite && abs(host - received) < 6 ? host : received - duration
                let gap = state.first == nil ? 0 : start - state.end
                if state.first == nil { state.first = start }
                state.end = max(state.end, start + duration)
                state.lastPacket = received
                if loud { state.lastSound = received }
                if gap > 0.03 {
                    // Keep capture time continuous across short dropouts so later words stay on
                    // the song timeline; only a huge hole invalidates the take.
                    if gap <= 30 { pipeline.pushSilence(seconds: gap) }
                    else { state.gap = true }
                }
                pipeline.push(samples)
            }
        }

        func span() -> (first: Double?, end: Double, lastPacket: Double?, lastSound: Double?, gap: Bool) {
            progress.withLock { ($0.first, $0.end, $0.lastPacket, $0.lastSound, $0.gap) }
        }

        func seal() { progress.withLock { $0.sealed = true } }

        func append(_ words: [GenWord]) {
            progress.withLock { state in
                for word in words where word.start > (state.words.last?.start ?? -.infinity) + 0.02 {
                    state.words.append(word)
                }
            }
        }

        func recognized() -> [GenWord] { progress.withLock { $0.words } }
    }

    /// Holds a small amount of audio while SpeechAnalyzer opens its input format.
    private struct StartupAudio {
        var capture: Capture?
        var packets: [(samples: [Float], host: Double, rate: Double)] = []
        var sampleCount = 0

        mutating func push(_ samples: [Float], at host: Double, rate: Double) {
            if let capture {
                capture.push(samples, at: host, rate: rate)
            } else {
                packets.append((samples, host, rate))
                sampleCount += samples.count
                if Double(sampleCount) > rate * 4 {
                    var drop = 0
                    while drop < packets.count, Double(sampleCount) > rate * 3 {
                        sampleCount -= packets[drop].samples.count
                        drop += 1
                    }
                    packets.removeFirst(drop)
                }
            }
        }

        mutating func attach(_ capture: Capture) {
            for packet in packets { capture.push(packet.samples, at: packet.host, rate: packet.rate) }
            packets.removeAll()
            sampleCount = 0
            self.capture = capture
        }
    }

    private final class TapOpenState: Sendable {
        let sources = Mutex(Set<String>())
    }

    private let np = NowPlaying.shared
    private let settings = AppSettings.shared
    private var session: Source?
    private var runID = UUID()
    private var startup: Task<Void, Never>?
    private var openingDeadline: Task<Void, Never>?
    private var tap: (device: PlayerTap, worker: DispatchQueue)?
    private var capture: Capture?
    private var check: Timer?
    private var startedAt = 0.0
    private let opening = TapOpenState()
    private var tapWorkers: [String: DispatchQueue] = [:]
    @Published private(set) var otherApp: GenAudioApps.App?
    private var browserAttempted = false
    private var browserRetry: Task<Void, Never>?
    private var browserRetries = 0
    private var browserProcesses: [AudioObjectID] = []
    private var captionTiming: (lastWord: Double, measuredAt: Double, samples: [Double]) = (-.infinity, 0, [])
    private var attempted: (id: String, epoch: Int)?
    private var lastTrackID: String?
    private var partialTakes: [String: (duration: Double, intervals: [(Double, Double)], words: [GenWord])] = [:]
    private var referenceCache: (id: String, lines: [String])?
    private var failureRetries = 0
    private var failureKey: String?
    private var retryAfterFailure: Task<Void, Never>?
    private var subscriptions = Set<AnyCancellable>()

    var isListeningToOtherApp: Bool { otherApp != nil }

    func start() {
        settings.$generateLyrics.dropFirst().removeDuplicates().sink { [weak self] enabled in
            DispatchQueue.main.async {
                guard let self else { return }
                if !enabled, self.otherApp == nil, self.session != nil {
                    self.finish(keep: false)
                    self.np.resetGenerationStatus()
                }
                self.reconcile(force: enabled)
            }
        }.store(in: &subscriptions)
        settings.$systemAudioConsent.dropFirst().removeDuplicates().sink { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self else { return }
                if !allowed {
                    if self.otherApp != nil {
                        self.stop()
                    } else if self.session != nil {
                        self.finish(keep: false)
                        self.np.resetGenerationStatus()
                    }
                    return
                }
                self.failureRetries = 0
                self.attempted = nil
                self.reconcile(force: true)
            }
        }.store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        OutputLatency.observe { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.session != nil else { return }
                self.finish(keep: false)
                self.browserRetries = 0
                self.reconcile(force: true)
            }
        }
    }

    /// Called after the player clock or lyric lookup changed.
    func reconcile(force: Bool = false) {
        // Never create a system-audio tap without the user's explicit choice.
        guard settings.systemAudioConsent else { return }
        if let browser = otherApp {
            guard session == nil, browserRetry == nil, !browserAttempted || force else { return }
            browserAttempted = true
            begin(Source(bundle: browser.bundleID, title: browser.name, track: nil, epoch: np.clock.captureEpoch,
                         position: 0, host: CACurrentMediaTime(), reference: nil))
            return
        }
        if let track = np.track, let reference = Self.referenceLines(from: np.lyrics), !reference.isEmpty {
            referenceCache = (track.id, reference)
        }
        if let track = np.track, failureKey != track.id {
            failureKey = track.id
            failureRetries = 0
        }

        if let session, session.track?.id != np.track?.id || session.epoch != np.clock.captureEpoch
            || !np.playing || !settings.generateLyrics || !np.isFollowingPlayers
            || np.lyricsState == .loading
            || (np.lyrics.timing != .none && np.lyrics.source != Self.liveSource) {
            finish(keep: settings.generateLyrics && (session.track?.id != np.track?.id || !np.playing
                || session.epoch != np.clock.captureEpoch))
        }
        // Pausing does not necessarily change the player's clock epoch. Resume must get a new
        // decoder even on the same track and epoch; repeated playing polls still use the guard below.
        if !np.playing { attempted = nil }
        guard session == nil, np.isFollowingPlayers, settings.generateLyrics, np.playing,
              let track = np.track, let player = np.active else { return }
        switch np.lyricsState {
        case .notFound, .plain, .unavailable, .generating: break
        case .found where np.lyrics.source == Self.liveSource: break
        default: return
        }
        let epoch = np.clock.captureEpoch
        guard force || attempted?.id != track.id || attempted?.epoch != epoch else { return }
        attempted = (track.id, epoch)
        let now = CACurrentMediaTime()
        let reference = Self.referenceLines(from: np.lyrics)
            ?? (referenceCache?.id == track.id ? referenceCache?.lines : nil)
        begin(Source(bundle: player.bundleID, title: track.title, track: track, epoch: epoch,
                     position: np.clock.rawSongTime(atHost: now), host: now, reference: reference))
    }

    /// Unsynced plain lyrics from LRCLIB make ideal text for the recognizer's timing.
    private static func referenceLines(from lyrics: Lyrics) -> [String]? {
        guard !lyrics.lines.isEmpty, lyrics.source != Self.liveSource,
              lyrics.source != GenStore.source,
              !lyrics.lines.contains(where: { !$0.words.isEmpty }) else { return nil }
        let lines = lyrics.lines.map(\.text)
        return lines.isEmpty ? nil : lines
    }

    /// The reference's language is a better recognizer locale than the system language, when the
    /// recognizer supports it (resolveLocale falls back to the system language otherwise).
    private static func preferredLocale(for source: Source) -> Locale? {
        guard let reference = source.reference, reference.count >= 3 else { return nil }
        let text = reference.joined(separator: " ")
        guard text.count >= 40, let language = NLLanguageRecognizer.dominantLanguage(for: text),
              language.rawValue != "und" else { return nil }
        return Locale(identifier: language.rawValue)
    }

    func listen(to app: GenAudioApps.App) {
        cancelBrowserRetry()
        finish(keep: false)
        settings.systemAudioConsent = true   // clicking an app is an explicit request to listen
        otherApp = app
        browserAttempted = false
        np.beginOtherApp(name: app.name)
        reconcile()
    }

    func stop() {
        cancelBrowserRetry()
        retryAfterFailure?.cancel()
        retryAfterFailure = nil
        failureRetries = 0
        failureKey = nil
        referenceCache = nil
        finish(keep: false)
        if otherApp != nil {
            otherApp = nil
            np.endOtherApp()
        } else {
            np.resetGenerationStatus()
        }
    }

    private func begin(_ source: Source) {
        let id = UUID()
        runID = id
        let sameTrack = source.track != nil && source.track?.id == lastTrackID
        lastTrackID = source.track?.id
        session = source
        captionTiming = (-.infinity, CACurrentMediaTime(), [])
        if !sameTrack { captions.reset() }
        np.showGenerationStatus("Preparing on-device lyrics…")
        let downloadProgress: @Sendable (Double) -> Void = { [weak self] fraction in
            guard fraction.isFinite, fraction >= 0, fraction < 1 else { return }
            Task { @MainActor [weak self] in
                guard let self, self.runID == id, self.tap == nil else { return }
                self.np.showGenerationStatus("Downloading speech model \(Int(fraction * 100))%…")
            }
        }
        startup = Task { [weak self] in
            guard let locale = await GenTranscriber.resolveLocale(Self.preferredLocale(for: source)) else {
                self?.fail(id, "On-device lyric recognition is unavailable.")
                return
            }
            do {
                try await GenTranscriber.prepare(locale: locale, progress: downloadProgress)
                try Task.checkCancellation()
                try await self?.connect(id, source: source, locale: locale)
            } catch is CancellationError {
                return
            } catch {
                SyncLog.shared?.write("lyric generator failed: \(error)")
                if let self, self.runID == id, let app = self.otherApp {
                    self.retryBrowser(app)
                } else {
                    self?.fail(id, "Couldn’t hear \(source.title).")
                }
            }
        }
    }

    private func connect(_ id: UUID, source: Source, locale: Locale) async throws {
        let isBrowser = source.track == nil
        let active = isBrowser ? GenAudioApps.processObjects(bundleID: source.bundle, activeOnly: true) : []
        let allProcs = isBrowser ? GenAudioApps.processObjects(bundleID: source.bundle) : []
        let selected = isBrowser ? (allProcs.isEmpty ? active : allProcs) : nil
        browserProcesses = selected ?? []
        if isBrowser, (selected ?? []).isEmpty, let app = otherApp {
            waitForBrowserAudio(app)
            return
        }
        guard opening.sources.withLock({ $0.insert(source.bundle).inserted }) else {
            fail(id, "macOS is still connecting to \(isBrowser ? source.title : "the player"). Try again when the connection clears.")
            return
        }
        let tap = PlayerTap(bundleID: source.bundle, processes: selected)
        let worker = tapWorkers[source.bundle] ?? DispatchQueue(label: "lyricscreen.generate.tap-control", qos: .userInitiated)
        tapWorkers[source.bundle] = worker
        let receiver = Mutex(StartupAudio())
        let consume: @Sendable ([Float], Double, Double) -> Void = { samples, host, rate in
            receiver.withLock { $0.push(samples, at: host, rate: rate) }
        }
        // Keep the tap off the output device clock so Core Audio never stalls waiting on HAL stream negotiation.
        let useOutputClock = false
        np.showGenerationStatus("Connecting to \(isBrowser ? source.title : "player audio")…")
        openingDeadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self, self.runID == id else { return }
            self.np.showGenerationStatus("Waiting for macOS to open \(isBrowser ? source.title : "player") audio…")
        }
        SyncLog.shared?.write("lyric audio: opening capture for \(source.bundle)")
        let rate: Double = try await withCheckedThrowingContinuation { continuation in
            worker.async { [opening] in
                defer { _ = opening.sources.withLock { $0.remove(source.bundle) } }
                do {
                    do {
                        try tap.start(clockWithOutputDevice: useOutputClock, onSamples: consume)
                    } catch where isBrowser {
                        try tap.start(clockWithOutputDevice: !useOutputClock, onSamples: consume)
                    }
                    continuation.resume(returning: tap.sampleRate)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        guard !Task.isCancelled, runID == id else { worker.async { tap.stop() }; return }
        openingDeadline?.cancel()
        openingDeadline = nil
        SyncLog.shared?.write("lyric audio: receiving at \(rate) Hz")
        self.tap = (tap, worker)
        let track = source.track
        let hints = GenText.biasTerms(title: track?.title ?? source.title, artist: track?.artist ?? "",
                                      album: track?.album ?? "", reference: source.reference ?? [])
        // Ten-second forced finals at the quietest point keep words flowing all through dense
        // singing without cutting mid-word every two seconds.
        let config = GenTranscriber.Config(locale: locale, segment: 10.0, holdback: 1.0, cutMargin: 0.12,
                                          volatileResults: true, contextualStrings: hints)
        let pipeline = GenPipeline(config: config, inputRate: rate)
        let capture = Capture(pipeline)
        do {
            try await pipeline.start(preview: { [weak self] words, final in
                guard !words.isEmpty else { return }
                DispatchQueue.main.async { [weak self] in self?.receive(id: id, words: words, final: final) }
            }) { [weak capture] words, _ in
                capture?.append(words)
            }
        } catch {
            pipeline.cancel()
            throw error
        }
        guard !Task.isCancelled, runID == id else { pipeline.cancel(); return }
        self.capture = capture
        receiver.withLock { $0.attach(capture) }
        np.showGenerationStatus("Listening for lyrics…")
        startedAt = CACurrentMediaTime()
        let check = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkAudio(id) }
        }
        RunLoop.main.add(check, forMode: .common)
        self.check = check
    }

    private func checkAudio(_ id: UUID) {
        guard runID == id, let capture else { return }
        let span = capture.span()
        let now = CACurrentMediaTime()
        let stalled = span.gap || now - (span.lastPacket ?? startedAt) > 5
        if let app = otherApp {
            let quietFor = now - (span.lastSound ?? startedAt)
            if quietFor < 1.5, now - startedAt > 5 { browserRetries = 0 }
            let active = GenAudioApps.processObjects(bundleID: app.bundleID, activeOnly: true)
            let newActiveProcess = active.contains(where: { !browserProcesses.contains($0) })
            if span.lastPacket != nil, newActiveProcess, quietFor > 2 {
                retryBrowser(app)
            } else if stalled {
                if active.isEmpty {
                    waitForBrowserAudio(app)
                } else {
                    retryBrowser(app)
                }
            } else if span.lastPacket != nil, quietFor > 16, !active.isEmpty, newActiveProcess {
                retryBrowser(app)
            }
        } else if stalled {
            fail(id, "Audio capture stopped. Try playing the song again.")
        } else if span.lastSound == nil && now - startedAt > 16 {
            fail(id, "No audio heard. Check Screen & System Audio Recording permission.", retry: false)
        }
    }

    private func retryBrowser(_ app: GenAudioApps.App) {
        finish(keep: false)
        guard browserRetries < 3 else {
            np.showGenerationStatus("Couldn’t hear \(app.name). Check that media is playing and system audio access is enabled.")
            return
        }
        browserRetries += 1
        np.showGenerationStatus("Reconnecting to \(app.name)…")
        browserRetry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self, self.otherApp == app else { return }
            self.browserRetry = nil
            self.reconcile(force: true)
        }
    }

    private func waitForBrowserAudio(_ app: GenAudioApps.App) {
        finish(keep: false)
        browserRetries = 0
        np.showGenerationStatus("Waiting for audio from \(app.name)…")
        browserRetry = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.otherApp == app else { return }
                if !GenAudioApps.processObjects(bundleID: app.bundleID, activeOnly: true).isEmpty {
                    self.browserRetry = nil
                    self.reconcile(force: true)
                    return
                }
            }
        }
    }

    private func cancelBrowserRetry() {
        browserRetry?.cancel()
        browserRetry = nil
        browserRetries = 0
    }

    private func receive(id: UUID, words: [GenWord], final: Bool) {
        guard runID == id, let capture, let host = capture.span().first else { return }
        let now = CACurrentMediaTime()
        // Use the same monotonic time as the audio tap and the drawing pass. A player seek,
        // polling correction or a browser with no media clock cannot move a word already on screen.
        let heardAt = host + np.clock.outputLatency - np.clock.perceptualLead
        let words = Self.place(words, at: heardAt, duration: 0)
        let first = captions.lines.isEmpty
        guard captions.append(words, at: now, final: final) else { return }
        if let last = words.last, last.end > captionTiming.lastWord + 0.05, let log = SyncLog.shared {
            captionTiming.lastWord = last.end
            captionTiming.samples.append(max(0, now - last.end))
            if now - captionTiming.measuredAt >= 10 {
                let delays = captionTiming.samples.sorted()
                log.write(String(format: "live captions: newest-word arrival median %.2f s, max %.2f s (%d updates)",
                                 delays[delays.count / 2], delays.last ?? 0, delays.count))
                captionTiming.measuredAt = now
                captionTiming.samples.removeAll(keepingCapacity: true)
            }
        }
        if first {
            let turn = words.last.map { String(format: "%.2f s after latest word end", now - $0.end) } ?? "unknown delay"
            SyncLog.shared?.write("live captions: first frame scheduled (\(turn))")
        }
        np.showLiveCaptionStage()
    }

    private static func place(_ words: some Sequence<GenWord>, at origin: Double, duration: Double) -> [GenWord] {
        words.compactMap { word in
            let onset = origin + word.start
            guard onset.isFinite, onset >= 0, duration <= 0 || onset < duration else { return nil }
            let end = onset + max(0.035, word.end - word.start)
            return GenWord(text: word.text, start: onset, end: duration > 0 ? min(end, duration) : end,
                           confidence: word.confidence)
        }
    }

    private func fail(_ id: UUID, _ message: String, retry: Bool = true) {
        guard runID == id else { return }
        let failedTrack = session?.track
        finish(keep: false)
        np.showGenerationStatus(message)
        // Retry a couple of times on the same track after a capture hiccup; permanent failures
        // and missing audio permission keep their error message instead of looping.
        guard retry, settings.generateLyrics, settings.systemAudioConsent, np.playing,
              let track = np.track, track.id == failedTrack?.id, failureRetries < 2 else { return }
        failureRetries += 1
        attempted = nil
        retryAfterFailure?.cancel()
        retryAfterFailure = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self, self.settings.generateLyrics, self.np.playing,
                  self.session == nil else { return }
            self.reconcile(force: true)
        }
    }

    private func finish(keep: Bool) {
        let old = session
        let captured = capture
        captured?.seal()
        let span = captured?.span()
        runID = UUID()
        session = nil
        startup?.cancel()
        startup = nil
        openingDeadline?.cancel()
        openingDeadline = nil
        check?.invalidate()
        check = nil
        if let tap { tap.worker.async { tap.device.stop() } }
        tap = nil
        capture = nil
        guard let old, keep, let track = old.track, let captured, let span, let first = span.first,
              !span.gap else {
            captured?.pipeline.cancel()
            return
        }
        let from = old.position + first - old.host
        let through = old.position + span.end - old.host
        guard through > from + 1 else {
            captured.pipeline.cancel()
            return
        }
        let reference = old.reference
        Task {
            await captured.pipeline.finish()
            let finishedWords = Self.place(captured.recognized(), at: from, duration: track.duration)
            captured.pipeline.cancel()
            await mergeAndMaybeSave(words: finishedWords, for: track, from: from, through: through, reference: reference)
        }
    }

    private func mergeAndMaybeSave(words: [GenWord], for track: TrackInfo, from: Double, through: Double,
                                   reference: [String]?) async {
        var entry = partialTakes[track.id] ?? (track.duration, [], [])
        if abs(entry.duration - track.duration) > 1.5 { entry = (track.duration, [], []) }
        entry.intervals.append((max(0, from), min(track.duration, through)))
        entry.intervals.sort { $0.0 < $1.0 }
        var merged: [(Double, Double)] = []
        for iv in entry.intervals {
            if let last = merged.last, iv.0 <= last.1 + 1.2 {
                merged[merged.count - 1].1 = max(last.1, iv.1)
            } else {
                merged.append(iv)
            }
        }
        entry.intervals = merged
        var combined = entry.words.filter { $0.start < from - 0.1 || $0.start > through + 0.1 }
        combined.append(contentsOf: words)
        combined.sort { $0.start < $1.start }
        var deduped: [GenWord] = []
        deduped.reserveCapacity(combined.count)
        for w in combined {
            if let prev = deduped.last, w.start < prev.start + 0.04 { continue }
            deduped.append(w)
        }
        entry.words = deduped
        partialTakes[track.id] = entry
        let intervals = GenStore.mergedIntervals(entry.intervals, duration: track.duration)
        guard GenStore.hasUsableCoverage(track, intervals: intervals) else { return }

        var lines: [LyricLine]?
        if let reference, !reference.isEmpty {
            let recognized = entry.words
            let duration = track.duration
            let aligned = await Task.detached(priority: .userInitiated) {
                ReferenceAligner.timed(reference: reference, recognized: recognized, duration: duration)
            }.value
            guard let aligned else {
                SyncLog.shared?.write("generated lyrics: reference alignment had too few audio anchors (\(entry.words.count) words); keeping plain lyrics")
                partialTakes.removeValue(forKey: track.id)
                np.restoreFallbackAfterGeneration(reference, for: track.id)
                return
            }
            lines = aligned.lines
            SyncLog.shared?.write("generated lyrics: aligned \(aligned.anchors)/\(aligned.tokenCount) reference words to \(entry.words.count) recognized words")
        }
        do {
            let saved = try await GenStore.shared.save(entry.words, lines: lines, for: track, intervals: intervals)
            if saved {
                partialTakes.removeValue(forKey: track.id)
                if let lyrics = await GenStore.shared.load(track) { np.applyGeneratedReplay(lyrics, for: track.id) }
            } else {
                partialTakes.removeValue(forKey: track.id)
                SyncLog.shared?.write("generated lyrics: not saved (too few valid words)")
                np.restoreFallbackAfterGeneration(reference, for: track.id)
            }
        } catch {
            SyncLog.shared?.write("generated lyrics not saved: \(error)")
        }
    }
}
