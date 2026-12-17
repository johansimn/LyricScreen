import Foundation
func tone(_ hz: Double) -> [Float] {
    (0..<960).map { Float(0.09*sin(2 * Double.pi * hz * Double($0)/48000)) }
}
let quiet = [Float](repeating:0,count:960)
var bass = MusicEnvelope(), treble = MusicEnvelope()
precondition(bass.consume(quiet,rate:48000) == VisualDynamics())
let a = bass.consume(tone(60),rate:48000), b = treble.consume(tone(3000),rate:48000)
precondition(a.bass > b.bass*3 && a.hit > 0.45 && a.level > 0.4)
let low = tone(60)
var out = a
for _ in 0..<180 { out = bass.consume(low,rate:48000) }
precondition(out.hit < 0.05 && out.level > 0.3)
for _ in 0..<95 { out = bass.consume(quiet,rate:48000) }
precondition(out.bass < 0.001 && out.hit < 0.001 && out.level < 0.001)
for rate in [44100.0,48000.0,96000.0] {
    for samples: [Float] in [[],[.nan,.infinity],low,quiet] {
        let x = bass.consume(samples,rate:rate)
        precondition([x.bass,x.hit,x.level].allSatisfy { $0.isFinite && (0...1).contains($0) })
    }
}
print("Audio dynamics passed silence, low/high separation, attack, adaptation, release and range checks")
