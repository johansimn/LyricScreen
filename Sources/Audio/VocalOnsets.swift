import Accelerate
import Foundation

/// Turns the player's sound into a "a sung word starts here" curve, 100 values per second.
///
/// Every 10 ms: a 2048-point spectrum mapped onto 28 overlapping Mel-spaced critical bands (180 Hz
/// to 4 kHz so no band has zero bins at low frequencies); a compact harmonic / percussive
/// separation (median across 110 ms of time keeps sustained pitched sound such as voice, median
/// across frequency keeps drum hits; a soft mask keeps the harmonic part); then positive SuperFlux
/// in log energy. Singing onsets show up as sharp peaks while drums are suppressed.
final class VocalOnsets {
    struct Frame: Sendable { let host: Double; let value: Float }

    private let n = 2048
    private let log2n: vDSP_Length = 11
    private let span = 11                        // median window across time (110 ms)
    private let sampleRate: Double
    private let hop: Int
    private let window: [Float]
    private let setup: FFTSetup
    private let kMax: Int                        // bins analysed (to ~4.6 kHz)
    private let bands = 28
    private let filterBins: [[(bin: Int, weight: Float)]]

    private var pending: [Float] = []
    private var pendingHost = 0.0                // host time of pending[0]
    private var history: [[Float]] = []          // band magnitudes, last `span` frames
    private var historyHost: [Double] = []
    private var previous: [[Float]] = []         // the last three log spectra (30 ms SuperFlux reference)
    private var column: [Float]
    private var harmonic: [Float]
    private var logs: [Float]
    // Reused scratch buffers: one FFT per 10 ms allocates nothing after init.
    private var frameBuf = [Float](repeating: 0, count: 2048)
    private var realBuf = [Float](repeating: 0, count: 1024)
    private var imagBuf = [Float](repeating: 0, count: 1024)
    private var magBuf = [Float](repeating: 0, count: 1024)
    private var acrossBuf = [Float](repeating: 0, count: 9)
    /// Running loudness of the vocal band (~1.2 s): sets the log floor relative to playback volume.
    private var level: Float = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        hop = max(Int((sampleRate * 0.01).rounded()), 64)
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 2048, isHalfWindow: false)
        setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
        let binHz = sampleRate / 2048
        let fMax = min(4000.0, sampleRate * 0.45)
        kMax = min(Int((fMax * 1.15) / binHz) + 2, 1023)

        func hzToMel(_ f: Double) -> Double { 2595 * log10(1 + f / 700) }
        func melToHz(_ m: Double) -> Double { 700 * (pow(10, m / 2595) - 1) }

        let bandCount = 28
        let melLo = hzToMel(180.0), melHi = hzToMel(fMax)
        let pts = (0...(bandCount + 1)).map { i in melToHz(melLo + (melHi - melLo) * Double(i) / Double(bandCount + 1)) }
        var bank: [[(bin: Int, weight: Float)]] = []
        bank.reserveCapacity(bandCount)
        for b in 0..<bandCount {
            let center = pts[b + 1]
            let lo = min(pts[b], center - 1.35 * binHz)
            let hi = max(pts[b + 2], center + 1.35 * binHz)
            let k0 = max(1, Int(floor(lo / binHz)))
            let k1 = min(kMax - 1, Int(ceil(hi / binHz)))
            var pairs: [(Int, Float)] = []
            var wSum: Float = 0
            if k0 <= k1 {
                for k in k0...k1 {
                    let f = Double(k) * binHz
                    let w: Double
                    if f <= center {
                        w = max(0, (f - lo) / max(center - lo, 1e-6))
                    } else {
                        w = max(0, (hi - f) / max(hi - center, 1e-6))
                    }
                    if w > 0.001 {
                        pairs.append((k, Float(w)))
                        wSum += Float(w)
                    }
                }
            }
            if wSum > 0 {
                pairs = pairs.map { ($0.0, $0.1 / wSum) }
            } else {
                let kc = max(1, min(kMax - 1, Int((center / binHz).rounded())))
                pairs = [(kc, 1.0)]
            }
            bank.append(pairs)
        }
        filterBins = bank
        column = [Float](repeating: 0, count: span)
        harmonic = [Float](repeating: 0, count: bands)
        logs = [Float](repeating: 0, count: bands)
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
        // A real discontinuity in the stream (device change, dropped buffers): start over cleanly.
        let expected = pendingHost + Double(pending.count) / sampleRate
        if !pending.isEmpty || !history.isEmpty, abs(host - expected) > 0.35 { reset() }
        if pending.isEmpty { pendingHost = host }
        pending.append(contentsOf: samples)

        var out: [Frame] = []
        var start = 0
        while pending.count - start >= n {
            magnitudes(start)
            history.append(toBands())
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

    /// Windowed FFT of the frame at `start`; leaves its magnitudes in magBuf.
    private func magnitudes(_ start: Int) {
        pending.withUnsafeBufferPointer { p in
            vDSP_vmul(p.baseAddress! + start, 1, window, 1, &frameBuf, 1, vDSP_Length(n))
        }
        realBuf.withUnsafeMutableBufferPointer { rp in
            imagBuf.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                frameBuf.withUnsafeBufferPointer { fp in
                    fp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &magBuf, 1, vDSP_Length(n / 2))
            }
        }
    }

    /// Overlapping Mel-band energies of the frame in magBuf (vocal range).
    private func toBands() -> [Float] {
        var energy = [Float](repeating: 0, count: bands)
        for b in 0..<bands {
            var sum: Float = 0
            for (k, w) in filterBins[b] { sum += magBuf[k] * w }
            energy[b] = sum
        }
        return energy
    }

    /// Harmonic part of the centre frame (per Mel band: steady over time vs. spread across
    /// frequency), then its positive SuperFlux log-energy changes.
    private func separateAndFlux() -> Frame? {
        let c = span / 2
        let centre = history[c]
        var mean: Float = 0
        for b in 0..<bands {
            for j in 0..<span { column[j] = history[j][b] }
            column.sort()
            let h = column[c]
            // Percussive estimate: median across neighbouring bands (±4) of the centre frame.
            let lo = max(b - 4, 0), hi = min(b + 4, bands - 1)
            let count = hi - lo + 1
            for k in 0..<count { acrossBuf[k] = centre[lo + k] }
            for k in 1..<count {
                let x = acrossBuf[k]
                var j = k
                while j > 0, acrossBuf[j - 1] > x { acrossBuf[j] = acrossBuf[j - 1]; j -= 1 }
                acrossBuf[j] = x
            }
            let p = acrossBuf[count / 2]
            harmonic[b] = centre[b] * h * h / (h * h + p * p + 1e-12)
            mean += centre[b]
        }
        mean /= Float(bands)
        level = level == 0 ? mean : 0.992 * level + 0.008 * mean
        let floor = 0.05 * level + 1e-7
        for b in 0..<bands { logs[b] = log10(harmonic[b] + floor) }
        // SuperFlux: compare with the frame 30 ms earlier, max-filtered ±1 band, so vibrato and
        // pitch glides don't count as onsets while 60-90 ms vocal attacks integrate cleanly.
        var flux: Float = 0
        if previous.count == 3 {
            let ref = previous[0]
            for b in 0..<bands {
                var m = ref[b]
                if b > 0 { m = max(m, ref[b - 1]) }
                if b + 1 < bands { m = max(m, ref[b + 1]) }
                let diff = logs[b] - m - 0.06
                if diff > 0 { flux += diff }
            }
        }
        previous.append(logs)
        if previous.count > 3 { previous.removeFirst() }
        flux /= Float(bands)
        return Frame(host: historyHost[c], value: flux)
    }
}
