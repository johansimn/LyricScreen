import QuartzCore
import SwiftUI

/// Live words are scheduled against the audio capture clock. SwiftUI drives this layer directly,
/// so entering fullscreen or refreshing the player clock never skips a word's entrance.
struct LiveCaptionClockView: View {
    let captions: LiveCaptions
    let env: StyleEnvironment

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 120)) { _ in
            LiveCaptionView(captions: captions, env: env, time: CACurrentMediaTime())
        }
    }
}

/// A fixed canvas keeps the left edge, line spacing and current words in place as more arrive.
struct LiveCaptionView: View {
    let captions: LiveCaptions
    let env: StyleEnvironment
    let time: Double

    var body: some View {
        let lines = captions.lines
        Canvas { canvas, bounds in
            guard let active = lines.lastIndex(where: { $0.start <= time }) else { return }
            let lastEnd = lines[active].words.map(\.end).max() ?? time
            let visibility = 1 - smoothstep(3.6, 4.8, time - lastEnd)
            guard visibility > 0 else { return }
            let fontSize = min(bounds.width * 0.057, bounds.height * 0.14, 72) * env.sizeScale
            let font = Font(env.font.nsFont(size: fontSize))
            let lineAdvance = fontSize * 1.17
            let transition = env.reduceMotion ? 1 : smoothstep(0, 0.28, time - lines[active].start)
            for i in max(0, active - 2)...active {
                let depth = active - i
                let opacity = visibility * (depth == 0 ? 1.0 : depth == 1 ? lerp(1, 0.40, transition) : lerp(0.40, 0, transition))
                let tint = depth == 0 ? 1.0 : depth == 1 ? 1 - transition : 0
                let glide = (1 - transition) * (depth == 0 ? fontSize * 0.24 : lineAdvance)
                let startX = bounds.width * 0.13
                let y = bounds.height * 0.54 - CGFloat(depth) * lineAdvance + glide
                var x: CGFloat = 0
                let measured = lines[i].words.map { word in
                    canvas.resolve(Text(word.text).font(font)).measure(in: CGSize(width: 4096, height: 1024)).width
                }
                let space = fontSize * 0.23
                let width = measured.reduce(0, +) + CGFloat(max(measured.count - 1, 0)) * space
                let scale = min(1, bounds.width * 0.74 / max(width, 1))
                var row = canvas
                row.translateBy(x: startX, y: y)
                row.scaleBy(x: scale, y: scale)
                var glows: [(Text, CGPoint)] = []
                var draws: [(Text, CGPoint)] = []
                for (word, width) in zip(lines[i].words, measured) {
                    let age = time - word.start
                    let enter = age < 0 ? 0 : env.reduceMotion ? 1 : lerp(0.24, 1, smoothstep(0, 0.095, age))
                    let recency = 1 - 0.50 * smoothstep(word.end, word.end + 0.36, time)
                    let lit = tint * recency * smoothstep(word.start, min(word.end, word.start + 0.085), time)
                    let color = env.colors.text.mix(env.colors.highlight, lit * 0.92).alpha(opacity * enter)
                    let yOff = env.reduceMotion ? 0 : (1 - enter) * fontSize * 0.13
                    if lit > 0.06, opacity * enter > 0.08 {
                        let glowCol = env.colors.highlight.alpha(0.34 * lit * opacity * enter).color
                        glows.append((Text(word.text).font(font).foregroundStyle(glowCol), CGPoint(x: x, y: yOff)))
                    }
                    draws.append((Text(word.text).font(font).foregroundStyle(color.color), CGPoint(x: x, y: yOff)))
                    x += width + space
                }
                if !glows.isEmpty {
                    row.drawLayer { layer in
                        layer.addFilter(.blur(radius: fontSize * 0.18))
                        for (text, pt) in glows { layer.draw(text, at: pt, anchor: .leading) }
                    }
                }
                for (text, pt) in draws {
                    row.draw(text, at: pt, anchor: .leading)
                }
            }
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }
}
