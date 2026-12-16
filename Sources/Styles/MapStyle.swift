import SwiftUI
import AppKit

/// Map: a night walk across an invented city, in a rounded map card centred in the band. A
/// position dot walks the route in step with the words (it moves while a word is sung and rests
/// between words); each lyric line drops a pin where the dot stands, with a callout holding the
/// line, lit word by word. The camera glides and zooms to frame each leg, pulls back to an
/// overview through long instrumental breaks, and the walked route trails behind the dot.
///
/// The city (MapBackdrop) and every camera target are computed in prepare(); a frame evaluates
/// three eased camera curves, fills the few visible map tiles and draws a handful of markers.
struct MapStyle: LyricStyle {
    struct Stop: Sendable {
        let para: PhoneKit.Para
        let pin: CGPoint                 // world
        let sStart: CGFloat, sEnd: CGFloat
        let start: Double                // first word
        let next: Double                 // when the next line starts (or the song ends)
        let above: Bool                  // callout above the pin (else below)
        let callout: CGSize
        let header: String
    }
    struct Span: Sendable { let a: Double, b: Double }
    struct Prepared: Sendable {
        let city: MapBackdrop.City
        let stops: [Stop]
        let starts: [Double]
        let routePath: Path
        let total: CGFloat
        let card: CGRect
        let theta: Double
        let camX: SettledSteps, camY: SettledSteps, camZ: SettledSteps   // zoom as log
        let pulses: [Span]
        let schedule: PhoneKit.Schedule
        let s: CGFloat, hudScale: CGFloat
        let chipFont: Font, chipSubFont: Font, labelFont: Font, headerFont: Font, scaleFont: Font, compassFont: Font
    }

    // Night palette, our own.
    static let streetInk = PhoneKit.rgba(0x25262A)
    static let blockInk = PhoneKit.rgba(0x111215)
    static let buildingInk = PhoneKit.rgba(0x18191C)
    static let buildingLitInk = PhoneKit.rgba(0x202126)
    static let parkInk = PhoneKit.rgba(0x14251D)
    static let waterInk = PhoneKit.rgba(0x10232D)
    static let shoreInk = PhoneKit.rgba(0x1E3540)
    static let majorInk = PhoneKit.rgba(0x34353B)
    static let boulevardInk = PhoneKit.rgba(0x404047)
    static let route = PhoneKit.rgba(0x38C2FF)
    static let routeCasing = PhoneKit.rgba(0x0A2A40)
    static let pinInk = PhoneKit.rgba(0xFF6B6B)
    static let hot = PhoneKit.rgba(0x7EDBFF)
    static let calloutFill = PhoneKit.rgba(0x121317, 0.95)
    static let metersPerUnit = 0.42

    static let pinLift: CGFloat = 44     // pin head top above the ground point (× s)
    static let pointer: CGFloat = 10
    static let camTime = 1.4

    static func blocks(forWordCount count: Int) -> Int {
        min(max(Int((Double(count) / 2.2).rounded()), 1), 4)
    }

    static func legFraming(_ points: [CGPoint], from pin: CGPoint, callout: CGSize, scale s: Double,
                           projection: CGAffineTransform, zoom initialZoom: Double,
                           minimumZoom: Double, fitting fit: CGSize) -> (center: CGPoint, zoom: Double, above: Bool) {
        let end = ((points.last ?? pin) - pin).applying(projection)
        let above = !(end.y < -abs(end.x) * 0.6)
        var z = initialZoom
        var box = CGRect.zero
        for _ in 0..<8 {
            box = CGRect(x: -16 * s, y: -16 * s, width: 32 * s, height: 32 * s)
            for q in points {
                let v = ((q - pin) * z).applying(projection)
                box = box.union(CGRect(x: v.x - 24 * s, y: v.y - 24 * s, width: 48 * s, height: 48 * s))
            }
            let cy = above ? -(Self.pinLift + Self.pointer) * s - callout.height : 16 * s + Self.pointer * s
            box = box.union(CGRect(x: -callout.width / 2, y: cy, width: callout.width, height: callout.height))
            if (box.width <= fit.width && box.height <= fit.height) || z <= minimumZoom { break }
            z = max(z * 0.82, minimumZoom)
        }
        let offset = CGPoint(x: box.midX / z, y: box.midY / z).applying(projection.inverted())
        return (pin + offset, z, above)
    }

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let u = PhoneKit.unit(env)
        let immersive = env.surface == .fullScreen
        let s = u * env.sizeScale * (immersive ? 0.85 : 1)
        let hud = immersive ? min(u, 1) : s
        let W = env.canvas.width, H = env.canvas.height
        let m = immersive ? 0 : 14 * u
        let cardH = H - 2 * m
        let cardW = immersive ? W : min(W - 2 * m, max(cardH * 1.95, min(W - 2 * m, 900 * u)))
        let card = CGRect(x: (W - cardW) / 2, y: m, width: cardW, height: cardH)
        let center = CGPoint(x: card.midX, y: card.midY)

        var rng = SeededRandom(env.seed, 0x6D6170)
        let theta = rng.range(-0.24, 0.24)
        let steps = tl.lines.map { Self.blocks(forWordCount: $0.words.count) }
        let city = MapBackdrop.city(seed: env.seed, steps: steps, fineDetail: immersive)
        var routePath = Path()
        routePath.addLines(city.route)
        let total = city.routeLength.last ?? 1

        let rot = CGAffineTransform(rotationAngle: theta)
        let zBase = (immersive ? 0.57 : 0.66) * u, zMin = 0.24 * u
        let fitW = card.width - 36 * s, fitH = card.height - 36 * s
        let lyricMax = min(440 * s, card.width * 0.62)

        var stops: [Stop] = []
        var times: [Double] = [], xs: [Double] = [], ys: [Double] = [], zs: [Double] = []
        var windows: [(Double, Double, Float)] = []
        var pulses: [Span] = []

        func overview(_ p: CGPoint, _ z: CGFloat) -> (CGPoint, CGFloat) { (p, z) }

        for (li, line) in tl.lines.enumerated() {
            let para = PhoneKit.layout(line.words, size: 32 * s, weight: .semibold, maxWidth: lyricMax - 32 * s,
                                       maxRows: 3, minScale: 0.7, leading: 1.16)
            let a = city.stops[li], b = city.stops[li + 1]
            let pin = city.route[a]
            let seg = Array(city.route[a...b])
            let callout = CGSize(width: max(para.width + 32 * s, 170 * s), height: para.height + 24 * s + 22 * s)
            let next = li + 1 < tl.lines.count ? tl.lines[li + 1].words[0].start : line.end

            let (cam, z, above) = Self.legFraming(seg, from: pin, callout: callout, scale: s,
                                                   projection: rot, zoom: zBase, minimumZoom: zMin,
                                                   fitting: CGSize(width: fitW, height: fitH))

            let km = Double(city.routeLength[a]) * Self.metersPerUnit / 1000
            stops.append(Stop(para: para, pin: pin, sStart: city.routeLength[a], sEnd: city.routeLength[b],
                              start: line.words[0].start, next: next, above: above, callout: callout,
                              header: String(format: "STOP %d  ·  %.1f km", li + 1, km)))

            if li == 0 {
                times.append(line.words[0].start - 2.2); xs.append(Double(pin.x)); ys.append(Double(pin.y)); zs.append(log(Double(z * 0.6)))
            }
            times.append(line.words[0].start - 0.9); xs.append(Double(cam.x)); ys.append(Double(cam.y)); zs.append(log(Double(z)))
            windows.append((line.words[0].start - 0.95, line.words[0].start + Self.camTime, 60))
            for w in line.words { windows.append((w.start - 0.02, w.end + 0.5, 60)) }

            // A long break: pull back to an overview around where the walk paused.
            let lastEnd = line.words.last!.end
            if li + 1 < tl.lines.count, next - lastEnd > 6.5 {
                let rest = city.route[b]
                times.append(lastEnd + 1.0); xs.append(Double(rest.x)); ys.append(Double(rest.y)); zs.append(log(Double(z * 0.62)))
                windows.append((lastEnd + 0.98, lastEnd + 1.0 + Self.camTime, 60))
                pulses.append(Span(a: lastEnd + 0.6, b: next))
            }
        }
        // Intro: overview of the start, the dot breathing.
        let first = stops.first
        let start0 = city.route.first ?? .zero
        let z0 = log(Double(zBase * 0.55))
        if let f = first { pulses.insert(Span(a: -1e9, b: f.start), at: 0) }
        if !env.reduceMotion { for p in pulses { windows.append((max(p.a, -1), p.b, 30)) } }

        let ease: @Sendable (Double) -> Double = { Ease.inOutCubic($0) }
        _ = center
        return Prepared(city: city, stops: stops, starts: stops.map(\.start), routePath: routePath, total: total,
                        card: card, theta: theta,
                        camX: SettledSteps(times: times, values: xs, initial: Double(start0.x), duration: Self.camTime, ease: ease),
                        camY: SettledSteps(times: times, values: ys, initial: Double(start0.y), duration: Self.camTime, ease: ease),
                        camZ: SettledSteps(times: times, values: zs, initial: z0, duration: Self.camTime, ease: ease),
                        pulses: pulses, schedule: PhoneKit.Schedule(windows), s: s, hudScale: hud,
                        chipFont: PhoneKit.font(14 * hud, .semibold), chipSubFont: PhoneKit.font(13 * hud, .regular),
                        labelFont: PhoneKit.font(12 * s, .semibold), headerFont: PhoneKit.font(12.5 * s, .bold),
                        scaleFont: PhoneKit.font(11 * hud, .semibold), compassFont: PhoneKit.font(11 * hud, .bold))
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: env.surface == .fullScreen ? .extendedLinear : .nonLinear) { ctx, _ in
            Self.draw(p, t: t, env: env, ctx: &ctx)
        }
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        p.schedule.demand(at: t)
    }

    // MARK: Walk

    /// Arc length walked at t: during line i the dot covers that line's leg, one equal share per
    /// word, moving only while the word is sung.
    static func walked(_ p: Prepared, t: Double) -> CGFloat {
        let li = PhoneKit.lastIndex(p.starts, atOrBefore: t)
        guard li >= 0 else { return 0 }
        let st = p.stops[li]
        let n = Double(st.para.words.count)
        var frac = 0.0
        for (k, w) in st.para.words.enumerated() {
            if t >= w.end { frac = Double(k + 1) / n; continue }
            if t > w.start { frac = (Double(k) + smoothstep(w.start, w.end, t)) / n }
            break
        }
        return st.sStart + (st.sEnd - st.sStart) * CGFloat(frac)
    }

    // MARK: Drawing

    static func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let s = p.s
        let motion = !env.reduceMotion
        let card = p.card
        let immersive = env.surface == .fullScreen
        let cardPath = immersive ? Path(card) : Path(roundedRect: card, cornerRadius: 30 * s, style: .continuous)
        let cam = CGPoint(x: p.camX.value(at: t), y: p.camY.value(at: t))
        let z = CGFloat(exp(p.camZ.value(at: t)))
        let T = CGAffineTransform(translationX: -cam.x, y: -cam.y)
            .concatenating(CGAffineTransform(scaleX: z, y: z))
            .concatenating(CGAffineTransform(rotationAngle: p.theta))
            .concatenating(CGAffineTransform(translationX: card.midX, y: card.midY))
        let city = p.city
        var g = ctx
        g.clip(to: cardPath)
        g.fill(Path(card), with: .color(streetInk.color))

        // Visible world rectangle (the card's corners taken back into the city).
        let invT = T.inverted()
        let corners = [CGPoint(x: card.minX, y: card.minY), CGPoint(x: card.maxX, y: card.minY),
                       CGPoint(x: card.minX, y: card.maxY), CGPoint(x: card.maxX, y: card.maxY)].map { $0.applying(invT) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        let view = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)

        var w = g
        w.concatenate(T)
        let tiles = city.tiles(in: view)
        let block = blockInk.color
        let roof = buildingInk.color
        let brightRoof = buildingLitInk.color
        let park = parkInk.color
        // A subtle base wash gives the land under the grid some geographic depth.
        g.fill(Path(card), with: .linearGradient(Gradient(colors: [PhoneKit.color(0x0A0C10), PhoneKit.color(0x12161C)]),
                                                 startPoint: CGPoint(x: card.minX, y: card.minY), endPoint: CGPoint(x: card.maxX, y: card.maxY)))
        for tile in tiles { w.fill(tile.blocks, with: .color(block)) }
        for tile in tiles { w.fill(tile.buildings, with: .color(roof)) }
        for tile in tiles { w.fill(tile.buildingsLit, with: .color(brightRoof)) }
        for tile in tiles { w.fill(tile.parks, with: .color(park)) }
        let detail = smoothstep(0.2, 0.58, z)
        let fine = smoothstep(0.42, 0.86, z)
        let pixel = 1 / (z * max(w.environment.displayScale, 1))
        // Curbs and park water read at any zoom where the card shows blocks.
        let curbPaint = PhoneKit.color(0x3B3F47).opacity(0.42 + 0.20 * detail)
        let parkWaterFill = PhoneKit.color(0x1E4C63)
        let parkWaterEdge = PhoneKit.color(0x6DB7D2).opacity(0.30 + 0.26 * detail)
        for tile in tiles {
            w.stroke(tile.blockCurbs, with: .color(curbPaint), lineWidth: max(1.2, city.street * 0.075))
            w.fill(tile.parkWater, with: .color(parkWaterFill))
            w.stroke(tile.parkWater, with: .color(parkWaterEdge), lineWidth: max(0.8, pixel))
        }
        if detail > 0 {
            // Keep the thinnest edges at least one physical pixel wide on the active display.
            let roofEdge = PhoneKit.color(0xBAC0C7).opacity(detail * (immersive ? 0.30 : 0.22))
            let parkPath = PhoneKit.color(0x9CCCAC).opacity(detail * (immersive ? 0.42 : 0.32))
            let shadows = PhoneKit.color(0x07080B).opacity(detail * 0.62)
            let rooftopFixtures = PhoneKit.color(0x8A9297).opacity(detail * 0.34)
            let roofExtrasPaint = PhoneKit.color(0x587486).opacity(detail * 0.56)
            let foliageShadow = PhoneKit.color(0x0B1A12).opacity(detail * 0.46)
            let foliage = PhoneKit.color(0x4D8A5F).opacity(detail * 0.78)
            let foliageLight = PhoneKit.color(0x77B786).opacity(detail * 0.46)
            for tile in tiles {
                w.fill(tile.roofShadows, with: .color(shadows))
                w.fill(tile.roofFixtures, with: .color(rooftopFixtures))
                w.fill(tile.roofExtras, with: .color(roofExtrasPaint))
                w.stroke(tile.rooftopDetails, with: .color(roofEdge), lineWidth: max(1.05, immersive ? 1.15 : 1.0))
                w.stroke(tile.parkDetails, with: .color(parkPath), lineWidth: max(1.4, pixel))
                let shadeTrees = tile.treeCanopies.applying(CGAffineTransform(translationX: 1.5, y: 1.9))
                w.fill(shadeTrees, with: .color(foliageShadow))
                w.fill(tile.treeCanopies, with: .color(foliage))
                if fine > 0.05 {
                    // Offset highlight copies create a second, sunlit tree layer.
                    let litTrees = tile.treeCanopies.applying(CGAffineTransform(translationX: -0.9, y: -1.1))
                    w.fill(litTrees, with: .color(foliageLight))
                }
            }
        }
        // Roads: darker casing, sidewalk edge, filled asphalt and lane paint. Avenue and
        // boulevard get the full treatment in every window size.
        let avenue = majorInk.color
        let roadCasing = PhoneKit.color(0x0C0E12)
        w.stroke(city.majors, with: .color(roadCasing.opacity(0.92)), style: StrokeStyle(lineWidth: city.street * 1.52, lineCap: .butt, lineJoin: .round))
        w.stroke(city.majors, with: .color(avenue), style: StrokeStyle(lineWidth: city.street * 1.25, lineCap: .butt))
        w.stroke(city.boulevard, with: .color(roadCasing.opacity(0.95)),
                 style: StrokeStyle(lineWidth: city.street * 1.88, lineCap: .butt))
        w.stroke(city.boulevard, with: .color(boulevardInk.color),
                 style: StrokeStyle(lineWidth: city.street * 1.6, lineCap: .butt))
        let laneAlpha = 0.24 + 0.22 * detail
        let lanePaint = PhoneKit.color(0xC8D4E4).opacity(laneAlpha)
        for tile in tiles { w.fill(tile.streetMarkings, with: .color(lanePaint)) }
        w.stroke(city.boulevardDashes, with: .color(PhoneKit.color(0xE2E7EE).opacity(laneAlpha * 0.85)),
                 style: StrokeStyle(lineWidth: max(0.8, city.street * 0.045), lineCap: .butt))
        if detail > 0.15 {
            for tile in tiles { w.fill(tile.crosswalks, with: .color(PhoneKit.color(0xD8DFE8).opacity(detail * 0.52))) }
        }
        // River: layered bank, water, current lines, drifting dashes and an animated shimmer.
        w.stroke(city.river, with: .color(PhoneKit.color(0x0E1D26)), style: StrokeStyle(lineWidth: city.riverWidth + 14, lineCap: .round, lineJoin: .round))
        w.stroke(city.river, with: .color(shoreInk.color),
                 style: StrokeStyle(lineWidth: city.riverWidth + 10, lineCap: .round, lineJoin: .round))
        w.stroke(city.river, with: .color(PhoneKit.color(0x35647A, 0.55)),
                 style: StrokeStyle(lineWidth: city.riverWidth + 4, lineCap: .round, lineJoin: .round))
        w.stroke(city.river, with: .color(waterInk.color),
                 style: StrokeStyle(lineWidth: city.riverWidth, lineCap: .round, lineJoin: .round))
        w.stroke(city.river, with: .color(PhoneKit.color(0x1B4C63, 0.72)),
                 style: StrokeStyle(lineWidth: city.riverWidth * 0.78, lineCap: .round, lineJoin: .round))
        w.stroke(city.river, with: .color(PhoneKit.color(0x65B7DF, 0.08)),
                 style: StrokeStyle(lineWidth: city.riverWidth * 0.46, lineCap: .round, lineJoin: .round))
        w.stroke(city.riverCurrents, with: .color(PhoneKit.color(0x86C9E5, 0.14 + detail * 0.10)),
                 style: StrokeStyle(lineWidth: max(1.1, pixel), lineCap: .round, lineJoin: .round))
        if motion {
            w.stroke(city.riverCurrents, with: .color(PhoneKit.color(0xB8E4F4, 0.10 + detail * 0.12)),
                     style: StrokeStyle(lineWidth: max(1.0, city.street * 0.035), lineCap: .round, lineJoin: .round,
                                        dash: [city.blockSize * 0.10, city.blockSize * 0.30], dashPhase: -t * city.blockSize * 0.16))
        }
        w.stroke(city.riverGlints, with: .color(PhoneKit.color(0xCBEEFF, 0.22 + detail * 0.22)),
                 style: StrokeStyle(lineWidth: max(0.85, city.street * 0.040), lineCap: .round))
        if motion, detail > 0.08 {
            w.stroke(city.riverGlints, with: .color(.white.opacity(0.10 + 0.12 * detail)),
                     style: StrokeStyle(lineWidth: max(0.7, city.street * 0.026), lineCap: .round,
                                        dash: [city.blockSize * 0.045, city.blockSize * 0.19], dashPhase: -t * city.blockSize * 0.34))
        }
        // Bridges: shadow, deck casing, asphalt, edge rails and centre line.
        w.stroke(city.bridges, with: .color(PhoneKit.color(0x080A0D)), style: StrokeStyle(lineWidth: city.street * 1.72, lineCap: .butt))
        w.stroke(city.bridges, with: .color(PhoneKit.color(0x4A5563)), style: StrokeStyle(lineWidth: city.street * 1.46, lineCap: .butt))
        w.stroke(city.bridges, with: .color(avenue), style: StrokeStyle(lineWidth: city.street * 1.18, lineCap: .butt))
        w.stroke(city.bridges, with: .color(PhoneKit.color(0xA9B7C7).opacity(0.34)),
                 style: StrokeStyle(lineWidth: max(0.85, city.street * 0.055), lineCap: .butt,
                                    dash: [city.street * 0.55, city.street * 0.95]))
        g.fill(Path(card), with: .linearGradient(Gradient(colors: [.black.opacity(0.22), .clear, .black.opacity(0.18)]),
                                                  startPoint: CGPoint(x: card.midX, y: card.minY),
                                                  endPoint: CGPoint(x: card.midX, y: card.maxY)))

        // District names, upright, fading with zoom so the close-up stays clean.
        let labelAlpha = 0.62 * (1 - 0.44 * smoothstep(0.75, 1.1, Double(z / max(s, 0.01))))
        if labelAlpha > 0.02 {
            for l in city.labels where view.insetBy(dx: -200, dy: -200).contains(l.at) {
                let q = l.at.applying(T)
                g.draw(Text(verbatim: l.text).font(p.labelFont).tracking(1.35 * s).foregroundStyle(.white.opacity(labelAlpha)),
                       at: q, anchor: .center)
            }
        }

        // Route: walked part solid, the next legs dotted ahead of the dot.
        let li = PhoneKit.lastIndex(p.starts, atOrBefore: t)
        let sNow = walked(p, t: t)
        let screenRoute = p.routePath.applying(T)
        let fNow = Double(sNow / max(p.total, 1))
        let ahead = p.stops.indices.contains(li + 1) ? p.stops[li + 1].sEnd : (p.stops.last?.sEnd ?? p.total)
        let fAhead = Double(ahead / max(p.total, 1))
        if fAhead > fNow + 0.0001 {
            g.stroke(screenRoute.trimmedPath(from: fNow, to: fAhead), with: .color(.white.opacity(0.55)),
                     style: StrokeStyle(lineWidth: 4.5 * s, lineCap: .round, dash: [0.1, 11 * s]))
        }
        if fNow > 0.0001 {
            let walkedPath = screenRoute.trimmedPath(from: 0, to: fNow)
            g.stroke(walkedPath, with: .color(route.alpha(0.16).color), style: StrokeStyle(lineWidth: 22 * s, lineCap: .round, lineJoin: .round))
            g.stroke(walkedPath, with: .color(routeCasing.color), style: StrokeStyle(lineWidth: 11 * s, lineCap: .round, lineJoin: .round))
            g.stroke(walkedPath, with: .color(route.color), style: StrokeStyle(lineWidth: 6.5 * s, lineCap: .round, lineJoin: .round))
        }

        // Destination flag at the end of the walk.
        if let end = city.route.last {
            let q = end.applying(T)
            if card.insetBy(dx: -40 * s, dy: -40 * s).contains(q) { drawFlag(at: q, s: s, lit: li == p.stops.count - 1, ctx: &g) }
        }

        // Pins: earlier stops as small markers, the current one as a full pin that drops in.
        if li >= 1 {
            for k in max(0, li - 30)..<li {
                let q = p.stops[k].pin.applying(T)
                guard card.insetBy(dx: -20, dy: -20).contains(q) else { continue }
                drawMarker(at: q, s: s, alpha: 0.9, ctx: &g)
            }
        }
        if li >= 0 {
            let st = p.stops[li]
            let q = st.pin.applying(T)
            let landAt = st.start - 0.12
            // Ripple where it lands.
            let rk = (t - landAt) / 0.7
            if rk > 0, rk < 1, motion {
                let r = (8 + 34 * Ease.outCubic(rk)) * s
                g.stroke(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r * 0.5, width: 2 * r, height: r)),
                         with: .color(pinInk.alpha(0.7 * (1 - rk)).color), lineWidth: 2 * s)
            }
            // Once the next line starts the pin settles into a marker.
            let settle = smoothstep(st.next - 0.3, st.next, t)
            if settle > 0 { drawMarker(at: q, s: s, alpha: 0.9 * settle, ctx: &g) }
            if settle < 1 {
                let age = t - (st.start - 0.42)
                let drop = motion ? Ease.spring(age, response: 0.42, damping: 0.55) : smoothstep(0, 0.3, age)
                drawPin(at: q, lift: (1 - drop) * 70 * s, scale: 1 - 0.4 * settle, alpha: smoothstep(0, 0.12, age) * (1 - settle), s: s, ctx: &g)
            }
        }

        // The dot, with a soft heading cone and a breathing halo when the walk pauses.
        let (pos, _) = city.along(sNow)
        let ahead1 = city.along(sNow + 30).0, behind = city.along(sNow - 30).0
        var hd = CGVector(dx: ahead1.x - behind.x, dy: ahead1.y - behind.y)
        if hypot(hd.dx, hd.dy) < 0.01 { hd = city.along(sNow + 1).1 }
        let dq = pos.applying(T)
        let hv = CGPoint(x: hd.dx, y: hd.dy).applying(CGAffineTransform(rotationAngle: p.theta))
        let heading = atan2(hv.y, hv.x)
        var breathe = 0.0
        if let pulse = p.pulses.first(where: { t >= $0.a && t < $0.b }), motion {
            breathe = (0.5 + 0.5 * sin(t * 2 * .pi / 2.2)) * smoothstep(pulse.a, pulse.a + 0.6, t) * (1 - smoothstep(pulse.b - 0.4, pulse.b, t))
        }
        drawDot(at: dq, heading: heading, breathe: breathe, s: s, ctx: &g)

        // Callouts: the current line's, and the previous one fading as the next pin lands.
        if li >= 0 {
            if li >= 1 { drawCallout(p.stops[li - 1], p: p, T: T, t: t, ctx: &g) }
            drawCallout(p.stops[li], p: p, T: T, t: t, ctx: &g)
        }

        // Edge shading and chrome.
        g.fill(Path(card), with: .radialGradient(Gradient(colors: [.clear, .black.opacity(0.32)]),
                                                 center: CGPoint(x: card.midX, y: card.midY),
                                                 startRadius: card.height * 0.45, endRadius: card.width * 0.62))
        drawChrome(p, immersive: immersive, z: z, sNow: sNow, ctx: &g)
        ctx.stroke(cardPath, with: .color(.white.opacity(0.14)), lineWidth: max(1.5 * s, 0.75))
    }

    static func drawMarker(at q: CGPoint, s: CGFloat, alpha: Double, ctx: inout GraphicsContext) {
        var g = ctx
        g.opacity = alpha
        let r = 7 * s
        g.fill(Path(ellipseIn: CGRect(x: q.x - r - 2 * s, y: q.y - r - 2 * s, width: 2 * r + 4 * s, height: 2 * r + 4 * s)), with: .color(.white))
        g.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r)), with: .color(pinInk.color))
    }

    static func drawPin(at q: CGPoint, lift: CGFloat, scale: CGFloat, alpha: Double, s: CGFloat, ctx: inout GraphicsContext) {
        guard alpha > 0.01 else { return }
        var g = ctx
        g.opacity = alpha
        // Ground shadow stays put while the pin falls.
        let sh = 11 * s * (1 - min(lift / (90 * s), 0.6))
        g.fill(Path(ellipseIn: CGRect(x: q.x - sh, y: q.y - sh * 0.32, width: 2 * sh, height: sh * 0.64)), with: .color(.black.opacity(0.35)))
        g.translateBy(x: q.x, y: q.y - lift)
        g.scaleBy(x: scale, y: scale)
        let r = 13 * s, cy = -31 * s
        var pin = Path()
        pin.move(to: .zero)
        pin.addLine(to: CGPoint(x: -r * 0.62, y: cy + r * 0.62))
        pin.addArc(center: CGPoint(x: 0, y: cy), radius: r, startAngle: .degrees(135), endAngle: .degrees(45), clockwise: false)
        pin.closeSubpath()
        g.fill(pin, with: .linearGradient(Gradient(colors: [PhoneKit.color(0xFF8A7A), pinInk.color]),
                                          startPoint: CGPoint(x: 0, y: cy - r), endPoint: CGPoint(x: 0, y: 0)))
        g.stroke(pin, with: .color(.white.opacity(0.9)), lineWidth: 1.6 * s)
        g.fill(Path(ellipseIn: CGRect(x: -r * 0.38, y: cy - r * 0.38, width: r * 0.76, height: r * 0.76)), with: .color(.white))
    }

    static func drawFlag(at q: CGPoint, s: CGFloat, lit: Bool, ctx: inout GraphicsContext) {
        var g = ctx
        g.opacity = lit ? 1 : 0.6
        g.fill(Path(ellipseIn: CGRect(x: q.x - 9 * s, y: q.y - 3 * s, width: 18 * s, height: 6 * s)), with: .color(.black.opacity(0.35)))
        var pole = Path()
        pole.move(to: q); pole.addLine(to: CGPoint(x: q.x, y: q.y - 34 * s))
        g.stroke(pole, with: .color(.white), style: StrokeStyle(lineWidth: 2.4 * s, lineCap: .round))
        var flag = Path()
        flag.move(to: CGPoint(x: q.x, y: q.y - 34 * s))
        flag.addLine(to: CGPoint(x: q.x + 22 * s, y: q.y - 27 * s))
        flag.addLine(to: CGPoint(x: q.x, y: q.y - 20 * s))
        flag.closeSubpath()
        g.fill(flag, with: .color(route.color))
    }

    static func drawDot(at q: CGPoint, heading: Double, breathe: Double, s: CGFloat, ctx: inout GraphicsContext) {
        // Heading cone.
        var cone = Path()
        let r = 46 * s, half = 0.48
        cone.move(to: q)
        cone.addArc(center: q, radius: r, startAngle: .radians(heading - half), endAngle: .radians(heading + half), clockwise: false)
        cone.closeSubpath()
        ctx.fill(cone, with: .radialGradient(Gradient(colors: [route.alpha(0.5).color, route.alpha(0).color]),
                                             center: q, startRadius: 6 * s, endRadius: r))
        let hr = (20 + 10 * breathe) * s
        ctx.fill(Path(ellipseIn: CGRect(x: q.x - hr, y: q.y - hr, width: 2 * hr, height: 2 * hr)),
                 with: .color(route.alpha(0.16 + 0.1 * (1 - breathe)).color))
        let wr = 10.5 * s, cr = 7.5 * s
        ctx.fill(Path(ellipseIn: CGRect(x: q.x - wr, y: q.y - wr, width: 2 * wr, height: 2 * wr)), with: .color(.white))
        ctx.fill(Path(ellipseIn: CGRect(x: q.x - cr, y: q.y - cr, width: 2 * cr, height: 2 * cr)), with: .color(PhoneKit.color(0x1E9BFF)))
    }

    static func drawCallout(_ st: Stop, p: Prepared, T: CGAffineTransform, t: Double, ctx: inout GraphicsContext) {
        let s = p.s
        let inK = smoothstep(st.start - 0.2, st.start + 0.15, t)
        let outK = smoothstep(st.next - 0.4, st.next - 0.1, t)
        let alpha = inK * (1 - outK)
        guard alpha > 0.01 else { return }
        let q = st.pin.applying(T)
        let sz = st.callout
        let card = p.card.insetBy(dx: 12 * s, dy: 12 * s)
        let tipY = st.above ? q.y - (pinLift + 2) * s : q.y + 14 * s
        var rect = CGRect(x: q.x - sz.width / 2, y: st.above ? tipY - pointer * s - sz.height : tipY + pointer * s,
                          width: sz.width, height: sz.height)
        rect.origin.x = min(max(rect.minX, card.minX), card.maxX - rect.width)
        rect.origin.y = min(max(rect.minY, card.minY), card.maxY - rect.height)
        let tipX = min(max(q.x, rect.minX + 24 * s), rect.maxX - 24 * s)

        var g = ctx
        g.opacity = alpha
        let pop = 0.86 + 0.14 * Ease.outBack(inK, 1.4) - 0.06 * outK
        g.translateBy(x: tipX, y: tipY)
        g.scaleBy(x: pop, y: pop)
        g.translateBy(x: -tipX, y: -tipY)
        var shape = Path(roundedRect: rect, cornerRadius: 18 * s, style: .continuous)
        var tip = Path()
        let edgeY = st.above ? rect.maxY : rect.minY
        tip.move(to: CGPoint(x: tipX - 11 * s, y: edgeY))
        tip.addLine(to: CGPoint(x: tipX, y: tipY))
        tip.addLine(to: CGPoint(x: tipX + 11 * s, y: edgeY))
        tip.closeSubpath()
        shape.addPath(tip)
        g.fill(shape, with: .color(calloutFill.color))
        g.stroke(Path(roundedRect: rect, cornerRadius: 18 * s, style: .continuous), with: .color(.white.opacity(0.1)), lineWidth: max(1 * s, 0.5))
        g.draw(Text(verbatim: st.header).font(p.headerFont).tracking(1.2 * s).foregroundStyle(route.color),
               at: CGPoint(x: rect.minX + 16 * s, y: rect.minY + 12 * s + 9 * s), anchor: .leading)
        PhoneKit.paint(st.para, in: &g, at: CGPoint(x: rect.minX + 16 * s, y: rect.minY + 12 * s + 22 * s), t: t,
                       ink: PhoneKit.Ink(dim: .white.opacity(0.32), lit: .white, hot: AnyShapeStyle(hot.color)), afterglow: 0.5)
    }

    static func drawChrome(_ p: Prepared, immersive: Bool, z: CGFloat, sNow: CGFloat, ctx: inout GraphicsContext) {
        let s = p.hudScale
        let card = p.card
        // Status chip: what is left of the walk.
        let left = max(Double(p.total - sNow), 0) * metersPerUnit
        let dist = left >= 1000 ? String(format: "%.1f km left", left / 1000) : String(format: "%d m left", Int(left / 10) * 10)
        let label = immersive
            ? Text(verbatim: dist).font(p.chipSubFont).foregroundStyle(.white.opacity(0.84))
            : Text("\(Text("Walking").font(p.chipFont).foregroundStyle(.white))\(Text(verbatim: "  ·  " + dist).font(p.chipSubFont).foregroundStyle(.white.opacity(0.62)))")
        let res = ctx.resolve(label)
        let ts = res.measure(in: CGSize(width: 1000, height: 100))
        let chipY = immersive ? card.maxY - 68 * s : card.minY + 16 * s
        let chip = CGRect(x: card.minX + 16 * s, y: chipY, width: ts.width + 42 * s, height: 30 * s)
        ctx.fill(Path(roundedRect: chip, cornerRadius: 17 * s, style: .continuous), with: .color(PhoneKit.color(0x0D121B, 0.9)))
        let gc = CGPoint(x: chip.minX + 18 * s, y: chip.midY)
        ctx.fill(Path(ellipseIn: CGRect(x: gc.x - 6 * s, y: gc.y - 6 * s, width: 12 * s, height: 12 * s)), with: .color(route.alpha(0.35).color))
        ctx.fill(Path(ellipseIn: CGRect(x: gc.x - 3.5 * s, y: gc.y - 3.5 * s, width: 7 * s, height: 7 * s)), with: .color(route.color))
        ctx.draw(res, at: CGPoint(x: chip.minX + 32 * s, y: chip.midY), anchor: .leading)

        // Scale bar: a round distance between ~50 and ~120 pt at the current zoom.
        let ptPerMeter = Double(z) / metersPerUnit
        var meters = 50.0
        for c in [50.0, 100, 200, 250, 500, 1000] where c * ptPerMeter <= 120 * Double(s) { meters = c }
        let len = CGFloat(meters * ptPerMeter)
        let base = CGPoint(x: card.minX + 20 * s, y: card.maxY - 20 * s)
        var bar = Path()
        bar.move(to: CGPoint(x: base.x, y: base.y - 6 * s)); bar.addLine(to: base)
        bar.addLine(to: CGPoint(x: base.x + len, y: base.y)); bar.addLine(to: CGPoint(x: base.x + len, y: base.y - 6 * s))
        ctx.stroke(bar, with: .color(.black.opacity(0.5)), style: StrokeStyle(lineWidth: 4 * s, lineCap: .round, lineJoin: .round))
        ctx.stroke(bar, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round, lineJoin: .round))
        let ml = meters >= 1000 ? String(format: "%.0f km", meters / 1000) : String(format: "%.0f m", meters)
        ctx.draw(Text(verbatim: ml).font(p.scaleFont).foregroundStyle(.white.opacity(0.85)),
                 at: CGPoint(x: base.x + len + 7 * s, y: base.y - 3 * s), anchor: .leading)

        // Compass: north turns with the map.
        let cc = CGPoint(x: card.maxX - 34 * s, y: card.maxY - 34 * s)
        let cr = 17 * s
        ctx.fill(Path(ellipseIn: CGRect(x: cc.x - cr, y: cc.y - cr, width: 2 * cr, height: 2 * cr)), with: .color(PhoneKit.color(0x0D121B, 0.9)))
        var cg = ctx
        cg.translateBy(x: cc.x, y: cc.y)
        cg.rotate(by: .radians(p.theta))
        var north = Path()
        north.move(to: CGPoint(x: 0, y: -cr * 0.78)); north.addLine(to: CGPoint(x: cr * 0.26, y: 0)); north.addLine(to: CGPoint(x: -cr * 0.26, y: 0)); north.closeSubpath()
        var south = Path()
        south.move(to: CGPoint(x: 0, y: cr * 0.78)); south.addLine(to: CGPoint(x: cr * 0.26, y: 0)); south.addLine(to: CGPoint(x: -cr * 0.26, y: 0)); south.closeSubpath()
        cg.fill(north, with: .color(pinInk.color))
        cg.fill(south, with: .color(.white.opacity(0.55)))
    }
}
