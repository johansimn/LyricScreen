import Foundation

/// A snapshot is passed to a frame only, never to the layout cache.
struct VisualDynamics: Hashable, Sendable {
    var bass = 0.0
    var hit = 0.0
    var level = 0.0
}

/// Runs on the existing analyzer queue. Only the envelope survives a buffer.
struct MusicEnvelope {
    private var low = 0.0
    private var reference = 0.02
    private var bassReference = 0.015
    private var previous = VisualDynamics()

    mutating func consume(_ samples: [Float], rate: Double) -> VisualDynamics {
        guard !samples.isEmpty, rate.isFinite, rate > 0 else { return previous }
        let dt = Double(samples.count) / rate
        let k = 1 - exp(-2 * Double.pi * 140 / rate)
        var power = 0.0, bass = 0.0
        for sample in samples {
            let x = sample.isFinite ? Double(sample) : 0
            low += k * (x - low)
            bass += low * low
            power += x * x
        }
        let rms = sqrt(power / Double(samples.count))
        let sub = sqrt(bass / Double(samples.count))
        let drift = 1 - exp(-dt / 0.85)
        reference += drift * (rms - reference)
        bassReference += drift * (sub - bassReference)
        let kick = max(0, sub / max(0.006, bassReference) - 1.15)
        let attack = max(0, rms / max(0.008, reference) - 1.25)
        let target = min(1, kick * 0.62 + attack * 0.34)
        func follow(_ x: Double, _ last: Double, _ release: Double) -> Double {
            last + (x - last) * (1 - exp(-dt / (x > last ? 0.021 : release)))
        }
        previous = VisualDynamics(
            bass: follow(min(1, sub / max(0.012, 2.2 * bassReference)), previous.bass, 0.135),
            hit: follow(target, previous.hit, 0.155),
            level: follow(min(1, rms / max(0.018, 2 * reference)), previous.level, 0.2))
        return previous
    }
}
