import AppKit
import SwiftUI

/// A fixed column of type. New words appear in place as the whole block scales to fit.
struct TypesetStyle: LyricStyle {
    var inverted = false

    struct Word: Sendable {
        let text: Text
        let start: Double
        let x: SettledSteps
        let y: SettledSteps
        let size: SettledSteps
    }

    struct Phrase: Sendable {
        let words: [Word]
        let start: Double
        let leave: Double
        let fadeOut: Bool
    }

    struct Prepared: Sendable {
        let phrases: [Phrase]
        let starts: [Double]
        let schedule: PhoneKit.Schedule
        let ink: RGBA
        let font: Font
    }

    static let squeeze = 0.81
    static let fontReference: CGFloat = 100
    private static let nextWordScale = 0.94
    private static let reflow = 0.107
    private static let inkTime = 0.058
    private static let lead = 0.018

    static func colors(album: AlbumBackground?, inverted: Bool) -> (paper: RGBA, ink: RGBA) {
        let dark = RGBA(0.045, 0.046, 0.053)
        let light = RGBA(0.982, 0.979, 0.974)
        guard let album else { return inverted ? (dark, light) : (light, dark) }
        if inverted {
            return (dark.mix(album.shadow, 0.56), light.mix(album.light, 0.32))
        }
        return (light.mix(album.light, 0.095), dark.mix(album.surface, 0.71))
    }

    func prepare(_ timeline: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let height = env.canvas.height
        let width = env.canvas.width
        let block = max(12, min(width * 0.75, height * 0.382) * env.sizeScale.clamped(0.75, 1.24))
        let left = (width - block) * 0.5
        let face = NSFont(name: "ArialMT", size: Self.fontReference)
            ?? NSFont(name: "HelveticaNeue", size: Self.fontReference) ?? .systemFont(ofSize: Self.fontReference)
        let capHeight = face.capHeight / Self.fontReference
        let headroom = (face.ascender - face.capHeight) / Self.fontReference
        let maxSize = max(5, height * 0.194 * env.sizeScale.clamped(0.75, 1.24))
        let measureUnit = Self.squeeze / Self.fontReference
        let gap = max(0.09, measure(" ", face).width * measureUnit * 0.79)
        let chunks = timeline.lines.flatMap { line in
            stride(from: 0, to: line.words.count, by: 10).map {
                Array(line.words[$0..<min($0 + 10, line.words.count)])
            }
        }
        var phrases: [Phrase] = []
        var windows: [(Double, Double, Float)] = []
        let easing: @Sendable (Double) -> Double = { smoothstep(0, 1, $0) }

        for (index, chunk) in chunks.enumerated() {
            let widths = chunk.map { measure($0.text, face).width * measureUnit }
            let starts = chunk.map { $0.start - Self.lead }
            var layouts: [(positions: [CGPoint], size: Double)] = []
            var sizeLimit = maxSize
            for count in 1...chunk.count {
                let prefix = Array(widths.prefix(count))
                let fit = Self.fit(prefix, width: block, height: height * 0.36,
                                   maxSize: sizeLimit, space: gap, capHeight: capHeight)
                sizeLimit = fit.size * Self.nextWordScale
                let top = height * 0.31 + (fit.size - maxSize) * 0.095
                var points: [CGPoint] = []
                for (rowIndex, row) in fit.rows.enumerated() {
                    let used = widths[row].reduce(0, +) * fit.size
                    let space = row.count > 1 ? max(gap * fit.size, (block - used) / Double(row.count - 1)) : 0
                    let y = top - fit.size * headroom + fit.size * 0.96 * Double(rowIndex)
                    var x = left
                    for i in row {
                        points.append(CGPoint(x: x, y: y))
                        x += widths[i] * fit.size + space
                    }
                }
                layouts.append((points, fit.size))
            }

            let words = chunk.indices.map { i -> Word in
                let tail = layouts[i...]
                let times = Array(starts[i...])
                func curve(_ values: [Double]) -> SettledSteps {
                    SettledSteps(times: times, values: values, initial: values[0], duration: Self.reflow, ease: easing)
                }
                return Word(text: Text(verbatim: chunk[i].text), start: times[0],
                            x: curve(tail.map { $0.positions[i].x }),
                            y: curve(tail.map { $0.positions[i].y }),
                            size: curve(tail.map(\.size)))
            }
            let start = starts[0]
            let next = index + 1 < chunks.count ? chunks[index + 1][0].start - Self.lead : timeline.duration
            let softLeave = max(chunk.last!.end + 0.80, starts.last! + Self.reflow)
            let fade = softLeave + Self.inkTime < next
            let leave = fade ? softLeave : next
            phrases.append(Phrase(words: words, start: start, leave: leave, fadeOut: fade))
            windows.append((start - 0.001, min(leave, starts.last! + Self.reflow + 0.03), 120))
            windows.append((leave - 0.001, leave + (fade ? Self.inkTime : 0.016), 120))
        }
        return Prepared(phrases: phrases, starts: phrases.map(\.start), schedule: PhoneKit.Schedule(windows),
                        ink: Self.colors(album: env.albumBackground, inverted: inverted).ink, font: Font(face as CTFont))
    }

    /// Fit the revealed prefix inside the same narrow frame, growing rows downward.
    static func fit(_ widths: [Double], width: Double, height: Double,
                    maxSize: Double, space: Double, capHeight: Double) -> (rows: [Range<Int>], size: Double) {
        func rows(at size: Double) -> [Range<Int>] {
            let limit = width / max(size, 0.001)
            var rows: [Range<Int>] = []
            var start = 0
            var used = 0.0
            for (i, word) in widths.enumerated() {
                if i > start && used + space + word > limit {
                    rows.append(start..<i)
                    start = i
                    used = 0
                }
                used += word + (i == start ? 0 : space)
            }
            rows.append(start..<widths.count)
            return rows
        }
        let longest = widths.max() ?? 0
        var lower = 0.0
        var upper = min(maxSize, width / max(longest, 0.01))
        for _ in 0..<19 {
            let size = (lower + upper) / 2
            let rows = rows(at: size)
            let necessary = (capHeight + Double(rows.count - 1) * 0.96) * size
            if necessary <= height { lower = size } else { upper = size }
        }
        return (rows(at: lower), lower)
    }

    @MainActor
    func view(_ prepared: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { context, _ in
            let current = PhoneKit.lastIndex(prepared.starts, atOrBefore: t)
            guard current >= 0 else { return }
            let phrase = prepared.phrases[current]
            let exit = phrase.fadeOut ? smoothstep(phrase.leave, phrase.leave + Self.inkTime, t)
                                      : (t < phrase.leave ? 0 : 1)
            guard exit < 1 else { return }
            for word in phrase.words {
                guard t >= word.start else { break }
                let reveal = smoothstep(word.start, word.start + Self.inkTime, t)
                let x: Double, y: Double, size: Double
                if env.reduceMotion {
                    let step = max(0, PhoneKit.lastIndex(word.x.times, atOrBefore: t))
                    x = word.x.values[step]
                    y = word.y.values[step]
                    size = word.size.values[step]
                } else {
                    x = word.x.value(at: t)
                    y = word.y.value(at: t)
                    size = word.size.value(at: t)
                }
                var ink = context
                ink.translateBy(x: x, y: y)
                ink.scaleBy(x: size / Self.fontReference * Self.squeeze, y: size / Self.fontReference)
                ink.opacity *= reveal * (1 - exit)
                ink.draw(word.text.font(prepared.font).foregroundStyle(prepared.ink.color), at: .zero, anchor: .topLeading)
            }
        }
    }

    func demand(_ prepared: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        prepared.schedule.demand(at: t)
    }
}
