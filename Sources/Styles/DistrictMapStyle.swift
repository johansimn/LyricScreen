import AppKit
import SwiftUI

enum JapanDistrict: String, CaseIterable, Sendable {
    case osaka
}

struct DistrictMapStyle: LyricStyle {
    static let ambientDuration: Double = 150
    private static let walkingSpeed = 11.0

    private static let worlds = Dictionary(uniqueKeysWithValues: DistrictGeography.areasByCity.map { place, geography in
        (place, DistrictRelief(city: geography, place: place))
    })

    struct Prepared: Sendable {
        struct Line: Sendable {
            let start: Double, end: Double
            let layout: PhoneKit.Para
            let above: Bool
        }
        let lines: [Line]
        let starts: [Double]
        let stops: [Double]
        let scale: Double
        let cameraX: SettledSteps
        let cameraY: SettledSteps
        let cameraZoom: SettledSteps
        let cameraHeading: SettledSteps
        let cameraPitch: SettledSteps
        let cities: [JapanDistrict: DistrictGeography]
        let reliefs: [JapanDistrict: DistrictRelief]
    }

    func prepare(_ timeline: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let immersive = env.surface == .fullScreen
        let u = PhoneKit.unit(env)
        let scale = u * env.sizeScale * (immersive ? 0.85 : 1)
        let city = DistrictGeography.areasByCity[.osaka]
        let length = max(1, city?.routeDistance.last ?? 1)
        let block = Double(MapBackdrop.streetPitch) * MapStyle.metersPerUnit
        var stops = [0.0]
        for line in timeline.lines {
            let leg = Double(MapStyle.blocks(forWordCount: line.words.count)) * block
            stops.append(stops[stops.count - 1] + leg / length)
        }

        let zBase = (immersive ? 0.57 : 0.66) * u / MapStyle.metersPerUnit
        let zMin = 0.24 * u / MapStyle.metersPerUnit
        let fit = CGSize(width: env.canvas.width - 36 * scale,
                         height: env.canvas.height - 36 * scale - env.topInset)
        let lyricMax = min(440 * scale, env.canvas.width * 0.62)
        let initial = city?.position(at: 0) ?? .zero
        var lines: [Prepared.Line] = [], times: [Double] = []
        var x: [Double] = [], y: [Double] = [], zoom: [Double] = [], headings: [Double] = [], pitches: [Double] = []
        let initialHeading = 0.34
        var heading = initialHeading
        func cameraKey(_ time: Double, center: CGPoint, zoom level: Double, pitch: Double) {
            times.append(time)
            x.append(center.x)
            y.append(center.y)
            zoom.append(log(level))
            headings.append(heading)
            pitches.append(pitch)
        }

        for (i, line) in timeline.lines.enumerated() {
            let start = line.words.first?.start ?? line.start
            let next = i + 1 < timeline.lines.count ? timeline.lines[i + 1].words.first?.start ?? timeline.lines[i + 1].start : line.end
            let layout = PhoneKit.layout(line.words, size: 32 * scale, weight: .semibold,
                                         maxWidth: max(1, lyricMax - 32 * scale),
                                         maxRows: 3, minScale: 0.7, leading: 1.16)
            let callout = CGSize(width: max(layout.width + 32 * scale, 170 * scale), height: layout.height + 46 * scale)
            let leg = (0...20).map { sample in
                city?.position(at: lerp(stops[i], stops[i + 1], Double(sample) / 20)) ?? .zero
            }
            let forward = leg[14] - leg[0]
            let initialDirection = leg[6] - leg[0]
            let finalDirection = leg[20] - leg[14]
            let bend = atan2(initialDirection.x * finalDirection.y - initialDirection.y * finalDirection.x,
                             initialDirection.x * finalDirection.x + initialDirection.y * finalDirection.y)
            let pitch = 0.81 + 0.14 * smoothstep(0.40, 1.85, abs(bend))
            if !env.reduceMotion, hypot(forward.x, forward.y) > 6 {
                // Face the path diagonally up-screen. Unwrap each swing so it takes the shortest arc.
                let desired = -0.48 - atan2(forward.y, forward.x)
                heading += atan2(sin(desired - heading), cos(desired - heading))
            }
            let projection = CGAffineTransform(rotationAngle: heading)
                .concatenating(CGAffineTransform(scaleX: 1, y: pitch))
            let frame = MapStyle.legFraming(leg, from: leg[0], callout: callout, scale: scale,
                                            projection: projection, zoom: zBase, minimumZoom: zMin, fitting: fit)
            lines.append(Prepared.Line(start: start, end: next, layout: layout, above: frame.above))
            if i == 0 { cameraKey(start - 2.3, center: leg[0], zoom: frame.zoom * 0.63, pitch: 0.91) }
            cameraKey(start - 1.15, center: frame.center, zoom: frame.zoom, pitch: pitch)
            let lastEnd = line.words.last?.end ?? line.end
            if i + 1 < timeline.lines.count, next - lastEnd > 6.5 {
                cameraKey(lastEnd + 1, center: leg[20], zoom: frame.zoom * 0.66, pitch: 0.94)
            }
        }
        return Prepared(lines: lines, starts: lines.map(\.start), stops: stops, scale: scale,
                        cameraX: SettledSteps(times: times, values: x, initial: initial.x, duration: MapStyle.camTime),
                        cameraY: SettledSteps(times: times, values: y, initial: initial.y, duration: MapStyle.camTime),
                        cameraZoom: SettledSteps(times: times, values: zoom, initial: log(zBase * 0.62), duration: MapStyle.camTime),
                        cameraHeading: SettledSteps(times: times, values: headings, initial: initialHeading, duration: 2.3),
                        cameraPitch: SettledSteps(times: times, values: pitches, initial: 0.91, duration: 1.8),
                        cities: DistrictGeography.areasByCity, reliefs: Self.worlds)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        if env.reduceMotion { return .animating(fps: 30) }
        if env.surface == .fullScreen { return .animating(fps: 120) }
        return .animating(fps: env.lowPower ? 30 : 60)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        MapFrame(prepared: p, time: t, environment: env)
    }

    static func walking(_ p: Prepared, at time: Double) -> DistrictWalkFrame {
        let distance = max(1, p.cities[.osaka]?.routeDistance.last ?? 1)
        guard !p.lines.isEmpty else {
            let distanceAlong = max(0, time * Self.walkingSpeed)
            let progress = distanceAlong / distance
            return DistrictWalkFrame(progress: progress, recentStart: max(0, progress - 110 / distance),
                                     ahead: progress + 180 / distance, nextWaypoint: (floor(distanceAlong / 90) + 1) * 90 / distance)
        }
        let active = PhoneKit.lastIndex(p.starts, atOrBefore: time)
        var progress = 0.0
        if active >= 0 {
            let line = p.lines[active]
            let end = line.layout.words.last?.end ?? line.end
            let pace = smoothstep(line.start, max(line.start + 0.05, end), time)
            progress = lerp(p.stops[active], p.stops[active + 1], pace)
        }
        let arriving = PhoneKit.lastIndex(p.starts, atOrBefore: time + 0.20)
        let nextIndex = min(p.stops.count - 1, max(1, arriving + 1))
        let ahead = p.stops[min(p.stops.count - 1, max(1, nextIndex + 1))]
        let recent = p.stops[max(0, active - 2)]
        let next = p.stops[nextIndex]
        guard arriving >= 0 else {
            return DistrictWalkFrame(progress: progress, recentStart: recent, ahead: ahead, nextWaypoint: next)
        }
        let prior = (max(0, arriving - 30)..<arriving).map { p.stops[$0] }
        let pin = DistrictWalkFrame.Pin(ordinal: arriving + 1, fraction: p.stops[arriving], line: p.lines[arriving])
        return DistrictWalkFrame(progress: progress, recentStart: recent, previous: prior, pin: pin, time: time,
                                 finish: p.stops.last, ahead: ahead, nextWaypoint: next)
    }

    private struct MapFrame: View {
        let prepared: Prepared
        let time: Double
        let environment: StyleEnvironment

        var body: some View {
            let place = JapanDistrict.osaka
            let walk = DistrictMapStyle.walking(prepared, at: time)
            let cameraTime = environment.reduceMotion ? time + 0.5 : time
            let framing = prepared.lines.isEmpty ? nil : DistrictCamera.Framing(
                center: CGPoint(x: prepared.cameraX.value(at: cameraTime), y: prepared.cameraY.value(at: cameraTime)),
                zoom: exp(prepared.cameraZoom.value(at: cameraTime)),
                heading: prepared.cameraHeading.value(at: cameraTime),
                pitch: min(0.96, max(0.76, prepared.cameraPitch.value(at: cameraTime))))
            let immersive = environment.surface == .fullScreen
            ZStack(alignment: .topTrailing) {
                Color(red: 0.071, green: 0.091, blue: 0.129)
                if let geography = prepared.cities[place] {
                    DistrictTerrainLayer(city: geography, world: prepared.reliefs[place],
                                         walk: walk, framing: framing, lyricScale: prepared.scale, size: environment.canvas, fullscreen: immersive,
                                         topInset: environment.topInset, reduceMotion: environment.reduceMotion)
                        .id(place)
                }
                if immersive {
                    Canvas { ctx, size in
                        let source = Text("© OpenStreetMap contributors · Elevation GSI Japan")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.59))
                        ctx.draw(source, at: CGPoint(x: 16, y: size.height - 12), anchor: .bottomLeading)
                    }
                }
            }
            .environment(\.colorScheme, .dark)
            .clipShape(RoundedRectangle(cornerRadius: immersive ? 0 : 20, style: .continuous))
        }
    }
}

