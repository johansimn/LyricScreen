import Accelerate
import AVFoundation
import CoreMedia
import Foundation
import Speech

/// Apple's on-device recognizer (SpeechAnalyzer + SpeechTranscriber, macOS 26) fed with a live mono
/// stream. Nothing leaves the Mac. Audio is timed on a "capture timeline": seconds of audio pushed
/// since `start` (gaps must be filled with silence by the caller, so capture time stays continuous).
///
/// Only finalized results carry per-word times (`audioTimeRange` per run), and the recognizer
/// finalizes on its own only at pauses: ~1 s after a phrase ends, never inside dense singing.
/// So once `segment` seconds are unfinalized, the session cuts at the quietest 10 ms in the last
/// `holdback` seconds (most likely between two words) and finalizes through it.
/// `SpeechAnalyzer.finalize(through:)` finalizes everything the analyzer has already been given,
/// not just through the time asked (gentest: words cut in half, then garbage), so the analyzer is
/// kept `holdback` seconds behind the newest audio and is fed exactly up to the cut first.
/// Words come out ~`segment` + `holdback` seconds after they were sung, which bounds the delay.
let genDebug = ProcessInfo.processInfo.environment["GEN_DEBUG"] != nil
private let genDebugT0 = CFAbsoluteTimeGetCurrent()
func gdbg(_ s: @autoclosure () -> String) {
    if genDebug { FileHandle.standardError.write(Data((String(format: "[gen %7.2f] ", CFAbsoluteTimeGetCurrent() - genDebugT0) + s() + "\n").utf8)) }
}

final class GenTranscriber: @unchecked Sendable {
    struct Config: Sendable {
        var locale: Locale
        /// Force a cut once this many seconds are unfinalized (nil: only the recognizer's own finals).
        var segment: Double? = 2.0
        /// The analyzer runs this far behind the newest audio: the room to pick a cut point in.
        var holdback = 0.6
        /// Cuts are never placed closer than this to the newest audio.
        var cutMargin = 0.1
        var fastResults = true
        var volatileResults = false
    }

    enum Failure: Error, Equatable {
        case unavailable                 // no on-device recognizer on this Mac
        case unsupportedLocale(String)
        case noAudioFormat
    }

    /// Words of one finalized result (capture seconds), and how far the audio is final now.
    typealias Output = @Sendable (_ words: [GenWord], _ finalThrough: Double) -> Void

    let config: Config
    private let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var ticks: AsyncStream<Void>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var pumpTask: Task<Void, Never>?
    private var output: Output?
    // Producer side (push, one queue): conversion to the analyzer's format + vocal conditioning.
    private var converter: AVAudioConverter?
    private var inFormat: AVAudioFormat?
    private var outFormat: AVAudioFormat?
    private var vocalFilter: VocalConditioner?
    private var bytesPerFrame = 2
    private var outRate = 16_000.0

    // Shared between push and the pump, under `lock`.
    private let lock = NSLock()
    private var held = Data()                         // converted audio not yet given to the analyzer
    private var heldStart: Int64 = 0                  // analyzer frame index of held[0]
    private var converted: Int64 = 0                  // analyzer frames converted so far (newest)
    private var energy: [Float] = []                  // 10 ms mean square of recent audio, for cut points
    private var energyStart = 0.0                     // capture time of energy[0]
    private var energyAccum: (sum: Float, count: Int) = (0, 0)
    private var _finalThrough = 0.0
    private var lastCut = 0.0
    private var finishing = false
    private var volatileTracker = VolatileTracker()
    private var lastEmittedFinalEnd = -0.5

    /// Capture seconds through which every word has been delivered.
    var finalThrough: Double { lock.withLock { _finalThrough } }
    /// Seconds of audio pushed so far (capture timeline).
    var fedSeconds: Double { lock.withLock { Double(converted) / outRate } }

    // MARK: Model

    /// The supported recognizer locale closest to `preferred` (then the system language, then English).
    static func resolveLocale(_ preferred: Locale?) async -> Locale? {
        for candidate in [preferred, Locale.current, Locale(identifier: "en-US")].compactMap({ $0 }) {
            if let l = await SpeechTranscriber.supportedLocale(equivalentTo: candidate) { return l }
        }
        return nil
    }

    static func makeModule(_ config: Config) -> SpeechTranscriber {
        var reporting: Set<SpeechTranscriber.ReportingOption> = []
        if config.fastResults { reporting.insert(.fastResults) }
        if config.volatileResults { reporting.insert(.volatileResults) }
        return SpeechTranscriber(locale: config.locale, transcriptionOptions: [], reportingOptions: reporting,
                                 attributeOptions: [.audioTimeRange, .transcriptionConfidence])
    }

    /// Makes sure the recognizer's model for `locale` is on this Mac, downloading it through
    /// AssetInventory if needed (`progress` 0...1 on an arbitrary queue). Throws when unavailable.
    static func prepare(locale: Locale, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard SpeechTranscriber.isAvailable else { throw Failure.unavailable }
        let module = makeModule(Config(locale: locale))
        switch await AssetInventory.status(forModules: [module]) {
        case .unsupported: throw Failure.unsupportedLocale(locale.identifier)
        case .installed: progress(1); return
        case .supported, .downloading: break
        @unknown default: break
        }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            let observation = request.progress.observe(\.fractionCompleted, options: [.initial, .new]) { p, _ in
                progress(p.fractionCompleted)
            }
            defer { observation.invalidate() }
            try await request.downloadAndInstall()
        }
        progress(1)
    }

    // MARK: Session

    init(config: Config) {
        self.config = config
        transcriber = Self.makeModule(config)
        analyzer = SpeechAnalyzer(modules: [transcriber],
                                  options: .init(priority: .userInitiated, modelRetention: .processLifetime))
    }

    /// Loads the model and starts the analysis. `inputRate` is the rate of the mono floats `push` gets.
    func start(inputRate: Double, preview: (@Sendable ([GenWord], Bool) -> Void)? = nil,
               output: @escaping Output) async throws {
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]),
              target.channelCount == 1,
              let source = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: inputRate, channels: 1, interleaved: false),
              let conv = AVAudioConverter(from: source, to: target) else { throw Failure.noAudioFormat }
        conv.sampleRateConverterQuality = AVAudioQuality.high.rawValue
        conv.primeMethod = .none     // no priming delay: capture time 0 is the first sample
        inFormat = source
        outFormat = target
        converter = conv
        vocalFilter = VocalConditioner(sampleRate: inputRate)
        outRate = target.sampleRate
        bytesPerFrame = Int(target.streamDescription.pointee.mBytesPerFrame)
        lock.withLock { self.output = output }
        gdbg("format \(target)")
        try await analyzer.prepareToAnalyze(in: target)

        let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .unbounded)
        lock.withLock { input = cont }
        let module = transcriber
        resultsTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                for try await result in module.results {
                    guard let self else { return }
                    guard result.isFinal || preview != nil else { continue }
                    if result.isFinal {
                        let rawWords = Self.words(of: result)
                        let words = Self.filterFinalWords(rawWords, after: &self.lastEmittedFinalEnd, lock: self.lock)
                        let end = result.range.end.seconds
                        self.lock.withLock {
                            if end.isFinite {
                                self._finalThrough = max(self._finalThrough, end)
                                self.volatileTracker.reset(through: self._finalThrough)
                            } else {
                                self.volatileTracker.reset(through: self.volatileTracker.lastFinalEnd)
                            }
                        }
                        if !words.isEmpty { preview?(words, true) }
                        gdbg("final \(result.range.start.seconds)-\(end): \(words.map(\.text).joined(separator: " "))")
                        let (through, publish) = self.lock.withLock { (self._finalThrough, self.output) }
                        publish?(words, through)
                    } else if let preview {
                        let fed = self.fedSeconds
                        let words = self.lock.withLock {
                            self.volatileTracker.update(text: String(result.text.characters),
                                                        rangeStart: result.range.start.seconds,
                                                        fedSeconds: fed)
                        }
                        if !words.isEmpty { preview(words, false) }
                    }
                }
            } catch {
                // Cancellation or a recognizer error ends the stream; the owner notices via finish().
            }
        }
        try await analyzer.start(inputSequence: stream)

        guard config.segment != nil else { return }
        let (tickStream, tickCont) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        lock.withLock { ticks = tickCont }
        pumpTask = Task.detached(priority: .userInitiated) { [weak self] in
            for await _ in tickStream {
                guard !Task.isCancelled, let self else { return }
                await self.pump(final: false)
            }
            if !Task.isCancelled { await self?.pump(final: true) }
        }
    }

    /// Feed the next mono samples (capture timeline, contiguous). Call from one queue at a time.
    func push(_ samples: UnsafeBufferPointer<Float>) {
        guard let converter, let inFormat, let outFormat, samples.count > 0 else { return }
        guard let inBuf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        inBuf.frameLength = AVAudioFrameCount(samples.count)
        let dst = inBuf.floatChannelData![0]
        if let vocalFilter {
            vocalFilter.process(samples, into: dst)
        } else {
            dst.update(from: samples.baseAddress!, count: samples.count)
        }

        let capacity = AVAudioFrameCount(Double(samples.count) * outFormat.sampleRate / inFormat.sampleRate + 64)
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
        var given = false
        var error: NSError?
        let status = converter.convert(to: outBuf, error: &error) { _, inputStatus in
            if given { inputStatus.pointee = .noDataNow; return nil }
            given = true
            inputStatus.pointee = .haveData
            return inBuf
        }
        guard status != .error else { return }
        let n = Int(outBuf.frameLength)
        if config.segment == nil {
            guard n > 0 else { return }
            let (start, continuation) = lock.withLock {
                let start = converted
                converted += Int64(n)
                return (start, input)
            }
            continuation?.yield(AnalyzerInput(buffer: outBuf, bufferStartTime: CMTime(value: start, timescale: CMTimeScale(outRate))))
            return
        }
        let bytes = outBuf.audioBufferList.pointee.mBuffers
        lock.withLock {
            trackEnergy(samples, rate: inFormat.sampleRate)
            if n > 0, let data = bytes.mData { held.append(data.assumingMemoryBound(to: UInt8.self), count: n * bytesPerFrame) }
            converted += Int64(n)
        }
        _ = lock.withLock { ticks?.yield() }
    }

    func push(_ samples: [Float]) { samples.withUnsafeBufferPointer { push($0) } }

    /// Finalizes everything fed and ends the session; returns when the last words were delivered.
    func finish() async {
        gdbg("transcriber finish, fed \(fedSeconds) s, final through \(finalThrough)")
        lock.withLock {
            finishing = true
            ticks?.finish()
            ticks = nil
        }
        await pumpTask?.value                  // gives the analyzer the rest
        lock.withLock {
            input?.finish()
            input = nil
        }
        do {
            if lock.withLock({ converted > 0 }) { try await analyzer.finalizeAndFinishThroughEndOfInput() }
            else { await analyzer.cancelAndFinishNow() }
        } catch {
            await analyzer.cancelAndFinishNow()
        }
        await resultsTask?.value
        gdbg("transcriber finished")
    }

    /// Stops at once, dropping what is not final.
    func cancel() {
        pumpTask?.cancel()
        resultsTask?.cancel()
        lock.withLock {
            ticks?.finish()
            ticks = nil
            input?.finish()
            input = nil
            output = nil
        }
        let analyzer = self.analyzer
        Task.detached { await analyzer.cancelAndFinishNow() }
    }

    // MARK: Pump: feeding the analyzer, cuts

    /// Gives the analyzer what it may have and, when a cut is due, cuts. Runs on one task only.
    private func pump(final: Bool) async {
        while !Task.isCancelled {
            let step: (buffer: AVAudioPCMBuffer?, start: Int64, cut: Double?) = lock.withLock {
                let newest = Double(converted) / outRate
                let fed = Double(heldStart) / outRate
                var limit = final || finishing || config.segment == nil ? converted : max(converted - Int64(config.holdback * outRate), heldStart)
                var cut: Double?
                if let segment = config.segment, !final, !finishing {
                    let done = max(_finalThrough, lastCut)
                    let hi = newest - config.cutMargin, lo = max(fed, newest - config.holdback)
                    if hi - done >= segment, hi > lo {
                        let t = quietest(lo, hi)
                        cut = t
                        lastCut = t
                        limit = max(Int64((t * outRate).rounded()), heldStart)
                    }
                }
                let n = Int(limit - heldStart)
                let start = heldStart
                guard n > 0, let fmt = outFormat, let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)) else {
                    return (nil, start, cut)
                }
                buf.frameLength = AVAudioFrameCount(n)
                held.withUnsafeBytes { raw in
                    buf.audioBufferList.pointee.mBuffers.mData!.copyMemory(from: raw.baseAddress!, byteCount: n * bytesPerFrame)
                }
                held.removeFirst(n * bytesPerFrame)
                heldStart += Int64(n)
                return (buf, start, cut)
            }
            if let buffer = step.buffer {
                let continuation = lock.withLock { input }
                continuation?.yield(AnalyzerInput(buffer: buffer, bufferStartTime: CMTime(value: step.start, timescale: CMTimeScale(outRate))))
            }
            guard let cut = step.cut else { return }
            gdbg("cut at \(String(format: "%.2f", cut)) (newest \(String(format: "%.2f", Double(step.start + Int64(step.buffer?.frameLength ?? 0)) / outRate)))")
            do {
                try await analyzer.finalize(through: CMTime(value: Int64((cut * outRate).rounded()), timescale: CMTimeScale(outRate)))
            } catch {
                return
            }
            let (through, publish) = lock.withLock {
                _finalThrough = max(_finalThrough, cut)
                return (_finalThrough, output)
            }
            publish?([], through)
            // Loop: feed what arrived meanwhile.
        }
    }

    /// Under lock. 10 ms mean square of the input, ~6 s kept.
    private func trackEnergy(_ s: UnsafeBufferPointer<Float>, rate: Double) {
        let frame = max(Int(rate * 0.01), 1)
        for x in s {
            energyAccum.sum += x * x
            energyAccum.count += 1
            if energyAccum.count == frame {
                energy.append(energyAccum.sum / Float(frame))
                energyAccum = (0, 0)
            }
        }
        if energy.count > 600 {
            let drop = energy.count - 400
            energy.removeFirst(drop)
            energyStart += Double(drop) * 0.01
        }
    }

    /// Under lock. The middle of the quietest 30 ms in [lo, hi]: most likely between two words.
    private func quietest(_ lo: Double, _ hi: Double) -> Double {
        var bestT = hi, bestE = Float.infinity
        var i = max(Int(((lo - energyStart) / 0.01).rounded(.up)), 1)
        let end = min(Int(((hi - energyStart) / 0.01).rounded(.down)), energy.count - 2)
        while i <= end {
            let e = energy[i - 1] + energy[i] + energy[i + 1]
            if e < bestE { bestE = e; bestT = energyStart + (Double(i) + 0.5) * 0.01 }
            i += 1
        }
        return min(max(bestT, lo), hi)
    }

    // MARK: Results

    /// The words of a final result with their times. A run can hold several words (then they share
    /// its time range by length) or a bare punctuation mark (then it joins the previous word).
    static func words(of result: SpeechTranscriber.Result) -> [GenWord] {
        let start = result.range.start.seconds
        let end = result.range.end.seconds
        guard start.isFinite, end.isFinite, end >= start else { return [] }
        let text = result.text
        let fragments = text.runs.map { run in
            let piece = String(text[run.range].characters)
            let range = run.audioTimeRange.flatMap { time -> Range<Double>? in
                let lower = time.start.seconds, upper = time.end.seconds
                guard lower.isFinite, upper.isFinite, upper > lower else { return nil }
                return lower..<upper
            }
            let confidence = run.transcriptionConfidence ?? 1
            return TranscriptTiming.Fragment(text: piece, range: range, confidence: confidence)
        }
        return TranscriptTiming.words(fragments, in: start..<end)
    }

    private static func filterFinalWords(_ words: [GenWord], after lastEnd: inout Double, lock: NSLock) -> [GenWord] {
        guard !words.isEmpty else { return [] }
        // Drop ultra-low-confidence isolated hallucinations and long low-confidence filler repeats (e.g. "like, like, like...").
        var kept: [GenWord] = []
        kept.reserveCapacity(words.count)
        var i = 0
        while i < words.count {
            let norm = VolatileTracker.cleanNorm(words[i].text)
            var j = i + 1
            while j < words.count && !norm.isEmpty && VolatileTracker.cleanNorm(words[j].text) == norm {
                j += 1
            }
            let runLen = j - i
            let runMaxConf = words[i..<j].map(\.confidence).max() ?? 1
            if runLen >= 4 && runMaxConf < 0.34 {
                i = j
                continue
            }
            for k in i..<j {
                let w = words[k]
                if w.confidence < 0.08 { continue }
                kept.append(w)
            }
            i = j
        }
        return lock.withLock {
            var out: [GenWord] = []
            out.reserveCapacity(kept.count)
            for w in kept {
                if w.start < lastEnd - 0.12 { continue }
                let clampedStart = max(w.start, lastEnd)
                let clampedEnd = max(clampedStart + 0.035, w.end)
                let adjusted = GenWord(text: w.text, start: clampedStart, end: clampedEnd, confidence: w.confidence)
                out.append(adjusted)
                lastEnd = adjusted.start + 0.01
            }
            return out
        }
    }
}

/// 2nd-order 125 Hz Butterworth high-pass filter + smooth RMS normalization for singing/speech over
/// bass-heavy music. Removes 808 kicks and sub-bass masking without altering higher vocal formants.
private final class VocalConditioner {
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
    private let b0: Float, b1: Float, b2: Float, a1: Float, a2: Float
    private var agcGain: Float = 1.0

    init(sampleRate: Double, highPassHz: Double = 125) {
        let w0 = 2 * Double.pi * highPassHz / max(sampleRate, 8000)
        let cosW = cos(w0)
        let alpha = sin(w0) / sqrt(2.0)
        let a0 = 1 + alpha
        b0 = Float(((1 + cosW) / 2) / a0)
        b1 = Float((-(1 + cosW)) / a0)
        b2 = b0
        a1 = Float((-2 * cosW) / a0)
        a2 = Float((1 - alpha) / a0)
    }

    func process(_ input: UnsafeBufferPointer<Float>, into dst: UnsafeMutablePointer<Float>) {
        let n = input.count
        var sumSq: Float = 0
        for i in 0..<n {
            let x = input[i]
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            dst[i] = y
            sumSq += y * y
        }
        let rms = sqrt(sumSq / Float(max(n, 1)))
        let desired = rms > 0.004 ? min(max(0.11 / rms, 0.7), 3.2) : 1.0
        let coeff: Float = desired < agcGain ? 0.25 : 0.08
        agcGain += coeff * (desired - agcGain)
        for i in 0..<n {
            dst[i] = tanh(dst[i] * agcGain) * 0.92
        }
    }
}

/// Aligns volatile recognizer text against the active utterance and stamps newly revealed words
/// into the immediate decoder window (`[prevBurstAnchor .. fedSeconds]`) instead of smearing them
/// across `[0 .. now]`.
private struct VolatileTracker {
    var lastFinalEnd = 0.0
    private var prevBurstFed = 0.0
    private var burstFed = 0.0
    private var burstAnchor = 0.0
    private var burstStartIndex = 0
    private var tracked: [GenWord] = []

    mutating func reset(through end: Double) {
        lastFinalEnd = max(lastFinalEnd, end)
        prevBurstFed = lastFinalEnd
        burstFed = lastFinalEnd
        burstAnchor = lastFinalEnd
        burstStartIndex = 0
        tracked.removeAll(keepingCapacity: true)
    }

    static func cleanNorm(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    mutating func update(text: String, rangeStart: Double, fedSeconds: Double) -> [GenWord] {
        let tokens = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty else { return [] }
        let finiteStart = rangeStart.isFinite ? rangeStart : lastFinalEnd
        let anchor = max(lastFinalEnd, finiteStart)

        let recentFloor = tracked.isEmpty ? max(anchor, fedSeconds - 1.05) : anchor
        if fedSeconds - burstFed >= 0.12 {
            prevBurstFed = burstFed > anchor ? burstFed : recentFloor
            burstFed = fedSeconds
            burstAnchor = max(tracked.last?.end ?? recentFloor, prevBurstFed - 0.35, recentFloor)
            burstStartIndex = tracked.count
        }

        // Longest matching/revising prefix against tracked tokens.
        var matchCount = 0
        while matchCount < tracked.count && matchCount < tokens.count {
            let oldTok = tracked[matchCount].text
            let newTok = tokens[matchCount]
            let a = Self.cleanNorm(oldTok), b = Self.cleanNorm(newTok)
            if a == b || (!a.isEmpty && !b.isEmpty && (a.hasPrefix(b) || b.hasPrefix(a))) {
                // Ignore spurious intermediate beam shortening like "lullaby" -> "l"
                if !(a.hasPrefix(b) && b.count < a.count && oldTok.count >= 3 && matchCount + 1 == tokens.count) {
                    tracked[matchCount] = GenWord(text: newTok, start: tracked[matchCount].start,
                                                  end: tracked[matchCount].end, confidence: 0.72)
                }
                matchCount += 1
            } else {
                break
            }
        }
        if matchCount < tracked.count {
            tracked.removeSubrange(matchCount..<tracked.count)
        }
        if matchCount < burstStartIndex {
            burstStartIndex = matchCount
            burstAnchor = tracked.last?.end ?? max(anchor, prevBurstFed - 0.35)
        }

        // Append newly revealed words monotonically forward without ever shifting earlier
        // already-emitted words backwards (which would cause LiveCaptions overlap drops).
        if tracked.count < tokens.count {
            let newCount = tokens.count - tracked.count
            let startBase = max(tracked.last?.end ?? recentFloor, recentFloor)
            let headroom = max(0.14 * Double(newCount), (fedSeconds - 0.20) - startBase)
            let step = max(0.11, min(0.24, headroom / Double(newCount)))
            var cursor = startBase
            for k in tracked.count..<tokens.count {
                let dur = max(0.085, step * 0.86)
                tracked.append(GenWord(text: tokens[k], start: cursor, end: cursor + dur, confidence: 0.72))
                cursor += step
            }
        }
        return tracked
    }
}
