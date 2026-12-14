import Accelerate
import Foundation

/// Turns the player's sound into a "a sung word starts here" curve, 100 values per second.
///
/// Every 10 ms: a 2048-point spectrum; a light harmonic / percussive separation (median across time
/// keeps sustained pitched sound such as voice, median across frequency keeps drum hits; a soft mask
/// keeps the harmonic part); then the positive change of log energy in the vocal range (200 Hz to
/// 3.5 kHz) of that harmonic part. Singing onsets show up as peaks; drums are mostly removed. The
/// separation looks 8 frames ahead, so values come out ~90 ms after the sound, timestamped with
/// the host time the sound itself had.
final class VocalOnsets {
    struct Frame: Sendable { let host: Double; let value: Float }

    private let n = 2048
    private let log2n: vDSP_Length = 11
    private let span = 17                        // median window, frames and bins
    private let sampleRate: Double
    private let hop: Int
    private let window: [Float]
    private let setup: FFTSetup
    private let kMax: Int                        // bins analysed (to ~4.6 kHz)
    private let bandLo: Int, bandHi: Int         // vocal band bins
    private let semitone: [Int]                  // bin -> semitone band (bins bandLo...bandHi)
    private let bands: Int

    private var pending: [Float] = []
    private var pendingHost = 0.0                // host time of pending[0]
    private var history: [[Float]] = []          // magnitude frames, bins 0..<kMax
    private var historyHost: [Double] = []
    private var previous: [[Float]] = []         // the last two log spectra (SuperFlux reference)
    /// Running loudness of the vocal band (~2 s): sets the log floor, so near-silent bins flickering
    /// in the noise don't read as onsets and the curve doesn't depend on the volume.
    private var level: Float = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        hop = max(Int((sampleRate * 0.01).rounded()), 64)
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 2048, isHalfWindow: false)
        setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
        let binHz = sampleRate / 2048
        kMax = min(Int(4600 / binHz), 1023)
        bandLo = max(Int(200 / binHz), 1)
        bandHi = min(Int(3500 / binHz), kMax - 1)
        // Semitone bands from 200 Hz: vibrato (±0.2 semitone) stays inside one band.
        semitone = (0..<kMax).map { k in k < 1 ? 0 : max(Int((12 * log2(Double(k) * binHz / 200)).rounded(.down)), 0) }
        bands = (semitone[min(Int(3500 / binHz), kMax - 1)]) + 1
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    func reset() {
        pending.removeAll(keepingCapacity: true)
        history.removeAll(keepingCapacity: true)
        historyHost.removeAll(keepingCapacity: true)
        previous.removeAll()
        level = 0
    }

    /// Feed consecutive mono samples; returns the onset frames that became ready.
    func push(_ samples: [Float], host: Double) -> [Frame] {
        // A gap or overlap in the stream (device change, dropped buffers): start over.
        let expected = pendingHost + Double(pending.count) / sampleRate
        if !pending.isEmpty || !history.isEmpty, abs(host - expected) > 0.05 { reset() }
        if pending.isEmpty { pendingHost = host }
        pending.append(contentsOf: samples)

        var out: [Frame] = []
        var start = 0
        while pending.count - start >= n {
            history.append(toBands(magnitudes(start)))
            historyHost.append(pendingHost + Double(start + n / 2) / sampleRate)
            if history.count == span, let f = separateAndFlux() { out.append(f) }
            if history.count == span { history.removeFirst(); historyHost.removeFirst() }
            start += hop
        }
        if start > 0 {
            pending.removeFirst(start)
            pendingHost += Double(start) / sampleRate
        }
        return out
    }

    private func magnitudes(_ start: Int) -> [Float] {
        var frame = [Float](repeating: 0, count: n)
        pending.withUnsafeBufferPointer { p in
            vDSP_vmul(p.baseAddress! + start, 1, window, 1, &frame, 1, vDSP_Length(n))
        }
        var real = [Float](repeating: 0, count: n / 2)
        var imag = [Float](repeating: 0, count: n / 2)
        var mags = [Float](repeating: 0, count: n / 2)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                frame.withUnsafeBufferPointer { fp in
                    fp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(n / 2))
            }
        }
        return Array(mags[0..<kMax])
    }

    /// Semitone-band energies of one frame (vocal range).
    private func toBands(_ mags: [Float]) -> [Float] {
        var energy = [Float](repeating: 0, count: bands)
        for k in bandLo...bandHi { energy[semitone[k]] += mags[k] }
        return energy
    }

    /// Harmonic part of the centre frame (per semitone band: steady over time vs. spread across
    /// frequency), then its clear positive log-energy changes.
    private func separateAndFlux() -> Frame? {
        let c = span / 2
        let centre = history[c]
        var column = [Float](repeating: 0, count: span)
        var harmonic = [Float](repeating: 0, count: bands)
        var mean: Float = 0
        for b in 0..<bands {
            for j in 0..<span { column[j] = history[j][b] }
            column.sort()
            let h = column[c]
            // Percussive estimate: median across neighbouring bands (±4) of the centre frame.
            let lo = max(b - 4, 0), hi = min(b + 4, bands - 1)
            var across = Array(centre[lo...hi])
            across.sort()
            let p = across[across.count / 2]
            harmonic[b] = centre[b] * h * h / (h * h + p * p + 1e-12)
            mean += centre[b]
        }
        mean /= Float(bands)
        level = level == 0 ? mean : 0.995 * level + 0.005 * mean
        let floor = 0.3 * level + 1e-7
        var logs = [Float](repeating: 0, count: bands)
        for b in 0..<bands { logs[b] = log10(harmonic[b] + floor) }
        // SuperFlux: compare with the frame 20 ms earlier, max-filtered ±1 semitone, so vibrato and
        // pitch glides don't count as onsets; only sound that is genuinely new does.
        var flux: Float = 0
        if previous.count == 2 {
            let ref = previous[0]
            for b in 0..<bands {
                var m = ref[b]
                if b > 0 { m = max(m, ref[b - 1]) }
                if b + 1 < bands { m = max(m, ref[b + 1]) }
                // Only clear rises count (more than ~1.8x): tremolo and band-edge flicker stay below.
                let diff = logs[b] - m - 0.25
                if diff > 0 { flux += diff }
            }
        }
        previous.append(logs)
        if previous.count > 2 { previous.removeFirst() }
        flux /= Float(bands)
        return Frame(host: historyHost[c], value: flux)
    }
}
