import Foundation

/// Audio in, timed words out, all on the capture timeline (seconds of audio since the session
/// started): the recognizer for the words, VocalOnsets for where each sung word really starts.
/// Thread-safe: `push` copies and returns; everything runs on one private serial queue.
final class GenPipeline: @unchecked Sendable {
    /// Snapped words of one finalized result (capture seconds) and how far the audio is final.
    typealias Output = @Sendable (_ words: [GenWord], _ finalThrough: Double) -> Void

    let inputRate: Double
    let transcriber: GenTranscriber
    /// Added to recognizer word starts before snapping (measured by tools/gentest).
    var bias = GenPipeline.defaultBias
    /// Snap window: a start moves to a vocal onset at most this far away.
    var snapWindow = 0.25
    /// The recognizer's starts sit this much late on average (gentest: median raw error).
    static let defaultBias = 0.0

    private let queue = DispatchQueue(label: "lyricscreen.generate.pipeline", qos: .userInitiated)
    private let onsetDetector: VocalOnsets
    private var onsets = OnsetCurve()
    private var captured = 0                  // input samples pushed
    private var pending: [(words: [GenWord], through: Double, arrived: Double)] = []
    private var output: Output?
    private var lastWordStart = -Double.infinity
    private var cancelled = false

    init(config: GenTranscriber.Config, inputRate: Double) {
        self.inputRate = inputRate
        transcriber = GenTranscriber(config: config)
        onsetDetector = VocalOnsets(sampleRate: inputRate)
    }

    func start(preview: (@Sendable ([GenWord], Bool) -> Void)? = nil, output: @escaping Output) async throws {
        queue.sync { self.output = output }
        let snappedPreview: (@Sendable ([GenWord], Bool) -> Void)? = preview.map { cb in
            { @Sendable [weak self] words, isFinal in
                guard let self, !words.isEmpty else { return }
                if !isFinal {
                    cb(words, false)
                    return
                }
                self.queue.async {
                    guard !self.cancelled else { return }
                    let snapped = OnsetSnapper.snap(words, onsets: self.onsets, window: min(self.snapWindow, 0.26),
                                                    bias: self.bias, after: -.infinity)
                    cb(snapped, true)
                }
            }
        }
        try await transcriber.start(inputRate: inputRate, preview: snappedPreview) { [weak self] words, through in
            guard let self else { return }
            self.queue.async { self.received(words, through) }
        }
    }

    /// Seconds of audio pushed so far.
    var capturedSeconds: Double { queue.sync { Double(captured) / inputRate } }

    func push(_ samples: UnsafeBufferPointer<Float>) {
        guard samples.count > 0 else { return }
        let copy = Array(samples)
        queue.async { self.consume(copy) }
    }

    func push(_ samples: [Float]) { queue.async { self.consume(samples) } }

    /// Silence for a gap in the capture (keeps the timeline continuous).
    func pushSilence(seconds: Double) {
        let n = Int(seconds * inputRate)
        guard n > 0 else { return }
        push([Float](repeating: 0, count: n))
    }

    /// Finalizes the rest and delivers the last words.
    func finish() async {
        queue.sync {}
        gdbg("pipeline queue drained")
        await transcriber.finish()
        queue.sync { flush(force: true) }
    }

    func cancel() {
        queue.async {
            self.cancelled = true
            self.output = nil
            self.pending.removeAll()
            self.transcriber.cancel()
        }
    }

    // MARK: Private (queue)

    private func consume(_ samples: [Float]) {
        guard !cancelled else { return }
        let c0 = genDebug ? CFAbsoluteTimeGetCurrent() : 0
        defer { if genDebug, CFAbsoluteTimeGetCurrent() - c0 > 0.05 { gdbg("consume took \(CFAbsoluteTimeGetCurrent() - c0) s") } }
        let host = Double(captured) / inputRate
        captured += samples.count
        samples.withUnsafeBufferPointer { transcriber.push($0) }
        for f in onsetDetector.push(samples, host: host) { onsets.append(time: f.host, value: f.value) }
        onsets.trim(before: host - 30)
        if !pending.isEmpty { flush(force: false) }
    }

    private func received(_ words: [GenWord], _ through: Double) {
        guard !cancelled else { return }
        pending.append((words, through, Double(captured) / inputRate))
        flush(force: false)
    }

    /// Snaps and delivers results whose onsets are in (the detector runs ~0.1 s behind the audio).
    private func flush(force: Bool) {
        let now = Double(captured) / inputRate
        while let first = pending.first {
            let need = (first.words.last?.start ?? 0) + bias + snapWindow + 0.03
            guard force || onsets.end >= need || now - first.arrived > 0.6 else { return }
            pending.removeFirst()
            let words = first.words.filter { $0.start + bias > lastWordStart - 0.1 }   // never run backwards
            let snapped = OnsetSnapper.snap(words, onsets: onsets, window: snapWindow, bias: bias, after: lastWordStart)
            if let last = snapped.last { lastWordStart = last.start }
            output?(snapped, first.through)
        }
    }
}
