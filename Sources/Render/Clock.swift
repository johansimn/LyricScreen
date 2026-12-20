import AppKit
import SwiftUI
import Observation
import QuartzCore

/// Song position as a piecewise-linear function of host time (CACurrentMediaTime()).
/// While slewing, the rate is slightly off 1 until `slewEnd`, then exactly 1 again. A slew rate of 0
/// is a hold: the song time stands still until `slewEnd` (used instead of ever stepping backwards).
struct PlaybackAnchor: Sendable, Equatable {
    var songTime = 0.0
    var hostTime = 0.0
    var rate = 0.0          // 0 = paused
    var slewRate = 0.0      // used instead of `rate` until slewEnd
    var slewEnd = 0.0

    func songTime(atHost h: Double) -> Double {
        guard rate != 0 else { return songTime }
        if h <= slewEnd { return songTime + (h - hostTime) * slewRate }
        let atSlewEnd = songTime + max(slewEnd - hostTime, 0) * slewRate
        return atSlewEnd + (h - max(slewEnd, hostTime)) * rate
    }

    /// Host time at which the song reaches `s` (nil when paused).
    func hostTime(forSong s: Double) -> Double? {
        guard rate > 0 else { return nil }
        if slewEnd > hostTime {
            let atSlewEnd = songTime(atHost: slewEnd)
            if s <= atSlewEnd {
                guard slewRate > 0 else { return s <= songTime ? hostTime : slewEnd }
                return hostTime + (s - songTime) / slewRate
            }
            return slewEnd + (s - atSlewEnd) / rate
        }
        return hostTime + (s - songTime) / rate
    }

    /// The line (rate 1) this anchor converges to once its slew is over, evaluated at `h`.
    func settledSongTime(atHost h: Double) -> Double {
        guard rate != 0, slewEnd > h else { return songTime(atHost: h) }
        return songTime(atHost: slewEnd) - (slewEnd - h) * rate
    }
}

/// What one player reading did to the clock.
enum ClockUpdate: Sendable, Equatable {
    case unchanged            // within the noise band: nothing changes (the common case)
    case pending              // out of band once: wait for the next reading to agree before acting
    case needsConfirmation    // looks like a seek: poll again soon and act if it agrees
    case slewing              // a small error is being corrected without jumping
    case started, stopped     // play / pause
    case snapped              // song time jumped (seek, track change): frames may step backwards once
}

/// The one source of "now" for every style. The active player is polled twice a second over Apple
/// Events: readings carry tens of ms of jitter, the odd stale value and outliers of a few hundred ms.
/// The clock therefore runs freely at rate 1 and only reacts to readings that it can't explain:
///   - a dead band (30 ms plus the reading's round-trip uncertainty) absorbs jitter. When positions
///     are floored to whole seconds, recent readings narrow the possible playback phase;
///   - an out-of-band reading must be confirmed by the next one (same sign), so single outliers and
///     stale readings never move the clock; small errors are then slewed at ≤ 4 % (≤ 12 % above
///     150 ms), never restarting a slew that already covers the error;
///   - confirmed drift is corrected by slowing down or speeding up, so a lit word never un-lights;
///     resuming from a pause also eases into the reported position;
///   - track changes snap immediately, and seeks snap after a quick re-poll.
@MainActor @Observable
final class LyricsClock {
    @ObservationIgnored private(set) var anchor = PlaybackAnchor()
    /// Per-song user nudge (± 1 s); positive shows lyrics earlier.
    var userOffset = 0.0
    /// Output latency of the current device (AirPods ~0.15-0.25 s), from Core Audio.
    var outputLatency = 0.0
    /// Light a word slightly before its sung onset; reads as "on time" to people.
    var perceptualLead = 0.025

    /// Bumped on every discontinuity (snap). Within one epoch displayed song time never decreases.
    @ObservationIgnored private(set) var epoch = 0
    /// Render snaps can be subsecond corrections. Only a transport jump invalidates captured audio.
    @ObservationIgnored private(set) var captureEpoch = 0

    /// Legacy single frame time (previews, tests). The live stage uses one FrameTime per display.
    private(set) var frameTime = 0.0

    // Filter state.
    @ObservationIgnored private var hasReading = false
    @ObservationIgnored private var suspect: (error: Double, host: Double, uncertainty: Double, seek: Bool)?
    @ObservationIgnored private var lastHost = -Double.infinity
    @ObservationIgnored private var pausedPosition = 0.0
    @ObservationIgnored private var wholeSecondRun = 0
    @ObservationIgnored private var coarseReadings: [(position: Double, host: Double, uncertainty: Double)] = []

    static let deadBand = 0.030
    static let snapForward = 0.30
    static let holdLimit = 0.70

    @discardableResult
    func ingest(position: Double, playing: Bool, atHost host: Double, uncertainty: Double = 0.01,
                now: Double = CACurrentMediaTime(), forceSnap: Bool = false) -> ClockUpdate {
        guard position.isFinite, position >= 0, host.isFinite, host > lastHost || forceSnap else { return .unchanged }
        lastHost = host
        let now = max(now, host)
        let wasPlaying = anchor.rate != 0
        if forceSnap { wholeSecondRun = 0 }
        if playing {
            wholeSecondRun = position == position.rounded() ? wholeSecondRun + 1 : 0
        }
        if playing && wholeSecondRun > 0 && !forceSnap {
            coarseReadings.append((position, host, uncertainty))
            if coarseReadings.count > 8 { coarseReadings.removeFirst() }
        } else {
            coarseReadings.removeAll(keepingCapacity: true)
        }
        let quantum = wholeSecondRun >= 2 ? 1.0 : 0.0

        func snap(_ result: ClockUpdate = .snapped) -> ClockUpdate {
            let previous = anchor.settledSongTime(atHost: host)
            // Whole-second position readings represent an interval, rather than an exact position.
            let upper = position + (wholeSecondRun > 0 ? 1 : 0)
            if forceSnap || !hasReading || max(position - previous, previous - upper) > 1.25 + uncertainty {
                captureEpoch &+= 1
            }
            // A floored whole-second position spans [position, position + 1); snap a quarter in so
            // the worst-case error is at most 0.75 s, while most phases stay slightly behind the
            // player and still converge as the next floor reading crosses the clock.
            let snapped = playing && quantum > 0 ? position + 0.25 : position
            anchor = PlaybackAnchor(songTime: snapped, hostTime: host,
                                    rate: playing ? 1 : 0, slewRate: 1, slewEnd: host)
            suspect = nil
            coarseReadings.removeAll(keepingCapacity: true)
            hasReading = true
            if !playing { pausedPosition = position }
            epoch &+= 1
            return result
        }
        guard hasReading, !forceSnap else { return snap() }

        // Freeze the visible frame on a normal pause. Keep the actual position to detect seeks
        // while paused, even when the frozen frame sits a little ahead of that position.
        if !playing {
            let shown = anchor.songTime(atHost: now)
            let ahead = shown - position                  // > 0: we ran on past the pause point
            if wasPlaying {
                suspect = nil
                coarseReadings.removeAll(keepingCapacity: true)
                pausedPosition = position
                guard ahead >= -0.05, ahead <= quantum + Self.holdLimit else { return snap(.stopped) }
                anchor = PlaybackAnchor(songTime: max(shown, position), hostTime: now, rate: 0)
                return .stopped
            }
            let delta = position - pausedPosition
            if abs(delta) <= Self.deadBand + uncertainty { suspect = nil; return .unchanged }
            // The paused playhead is stable. Confirm smaller changes so a stale read cannot
            // move the last visible lyric backwards before playback resumes.
            if let prior = suspect, host - prior.host < 3,
               (prior.error > 0) == (delta > 0),
               abs(prior.error - delta) <= max(0.06, prior.uncertainty + uncertainty) { return snap() }
            suspect = (delta, host, uncertainty, true)
            return .needsConfirmation
        }
        // Resume: start from the frozen time; if that is ahead of the player, hold until it catches up.
        if !wasPlaying {
            suspect = nil
            coarseReadings.removeAll(keepingCapacity: true)
            let frozen = anchor.songTime
            let projected = position + now - host
            let target = min(max(frozen, projected), projected + quantum)
            let ahead = frozen - target
            guard ahead >= -0.12 - uncertainty, ahead <= Self.holdLimit else { return snap(.started) }
            // Ease a small correction while moving. Keep the pause frame until playback resumes.
            anchor = Self.correcting(from: frozen, by: -ahead, host: now)
            return .started
        }

        // Playing, still playing: compare against the line the clock is already heading for.
        let settled = anchor.settledSongTime(atHost: host)
        let rawLo = position - settled, rawHi = rawLo + quantum
        var lo = rawLo, hi = rawHi                          // the player is somewhere in [lo, hi] of us
        if quantum > 0 {
            // Advance each coarse sample to the current poll's host time. Overlapping intervals
            // determine the fractional second even though the player does not report it.
            var lower = lo, upper = hi
            for reading in coarseReadings where host - reading.host < 5 {
                let estimate = reading.position + (host - reading.host) - settled
                let margin = reading.uncertainty + 0.015
                lower = max(lower, estimate - margin)
                upper = min(upper, estimate + quantum + margin)
            }
            // An old sample from before a seek or buffering gap can make the interval impossible.
            if lower <= upper { lo = lower; hi = upper }
        }
        let band = Self.deadBand + uncertainty
        if lo - band <= 0, hi + band >= 0 { suspect = nil; return .unchanged }
        // A whole-second floor reading spans a full second; only call it a seek when even that
        // uncertainty cannot explain the move. Smaller misses slew smoothly instead of snapping.
        let seekish = quantum > 0
            ? lo > Self.snapForward + 0.5 || hi < -Self.holdLimit - 0.5
            : rawLo > Self.snapForward || rawHi < -Self.holdLimit
        let nudged = lo > 0 ? lo + min(quantum, 0.1) / 2 : hi - min(quantum, 0.1) / 2
        let error = seekish ? (rawLo > 0 ? rawLo : rawHi) : nudged
        let reading = (error, host, uncertainty, seekish)
        // A whole-second reading is a floor: it can never be ahead of the player, so "we are behind
        // it" is certain and needs no second opinion (otherwise the clock would trail by up to 1 s).
        if quantum > 0, position > settled, !seekish { suspect = reading }
        guard let prior = suspect, host - prior.host < 3, (prior.error > 0) == (error > 0) else {
            suspect = reading
            return seekish ? .needsConfirmation : .pending
        }
        if seekish {
            // Confirm both the direction and the destination to ignore contradictory stale seeks.
            let tolerance = max(0.18, quantum, prior.uncertainty + uncertainty + Self.deadBand)
            if prior.seek, abs(prior.error - error) <= tolerance { return snap() }
            suspect = reading
            return .needsConfirmation
        }
        suspect = nil
        // A lone large outlier cannot confirm a smaller correction on the following read.
        if prior.seek {
            suspect = reading
            return .pending
        }
        // Act on the smaller of the two agreeing errors: never over-correct on one noisy reading.
        let act = abs(prior.error) < abs(error) ? prior.error : error
        // What the newer reading says beyond that stays suspect: the next reading can confirm it.
        if abs(error - act) > band { suspect = (error - act, host, uncertainty, false) }
        let current = anchor.songTime(atHost: now)
        let target = anchor.settledSongTime(atHost: now) + act
        let offset = target - current
        anchor = Self.correcting(from: current, by: offset, host: now)
        return .slewing
    }

    private static func correcting(from position: Double, by offset: Double, host: Double) -> PlaybackAnchor {
        let limit = abs(offset) > 0.15 ? 0.12 : 0.04
        let correction = min(max(abs(offset) / 3, 0.01), limit)
        return PlaybackAnchor(songTime: position, hostTime: host, rate: 1,
                              slewRate: offset < 0 ? 1 - correction : 1 + correction,
                              slewEnd: host + abs(offset) / correction)
    }

    // MARK: Audio sync

    /// Correction measured by listening to the song (AudioSync): how far the lyric timings sit from
    /// the singing, in seconds (a positive value advances lyrics that were late). Changes
    /// are eased in at no more than ~15 % of playback speed, so displayed time keeps moving forward
    /// smoothly (never a jump, never backwards) while it converges.
    @ObservationIgnored private var sync = (from: 0.0, to: 0.0, start: 0.0, duration: 0.0)

    /// The audio-sync correction the clock is heading for.
    var syncTarget: Double { sync.to }

    func syncOffset(atHost h: Double) -> Double {
        guard sync.duration > 0, h < sync.start + sync.duration else { return sync.to }
        guard h > sync.start else { return sync.from }
        let x = (h - sync.start) / sync.duration
        return sync.from + (sync.to - sync.from) * x * x * (3 - 2 * x)
    }

    /// `immediate` for a new song (the clock snaps anyway) or a correction learned on an earlier play.
    func setSyncOffset(_ value: Double, immediate: Bool = false, now: Double = CACurrentMediaTime()) {
        guard immediate || abs(value - sync.to) > 0.004 else { return }
        let current = syncOffset(atHost: now)
        if immediate || !isRunning {
            sync = (value, value, now, 0)
        } else {
            // Average rate 10 % (peak 15 % with the smoothstep): 0.3 s settles in 3 s.
            sync = (current, value, now, max(0.3, abs(value - current) / 0.10))
        }
    }

    /// Everything added to the player's position for display (static parts).
    var displayOffset: Double { userOffset - outputLatency + perceptualLead + sync.to }

    func songTime(atHost h: Double) -> Double {
        anchor.songTime(atHost: h) + userOffset - outputLatency + perceptualLead + syncOffset(atHost: h)
    }

    /// The host time a style time is reached; while an audio-sync correction eases in, the earlier
    /// of the two ends (a wake-up that is early just re-evaluates).
    func hostTime(forStyleTime t: Double) -> Double? {
        let base = userOffset - outputLatency + perceptualLead
        let a = anchor.hostTime(forSong: t - base - sync.to)
        guard sync.duration > 0, sync.from != sync.to else { return a }
        let b = anchor.hostTime(forSong: t - base - sync.from)
        switch (a, b) {
        case let (x?, y?): return min(x, y)
        default: return a ?? b
        }
    }

    var isRunning: Bool { anchor.rate != 0 }

    /// The player's own position at a host time (no display offsets): the timeline audio sync uses.
    func rawSongTime(atHost h: Double) -> Double { anchor.songTime(atHost: h) }

    func publish(atHost h: Double) {
        let t = songTime(atHost: h)
        if t != frameTime { frameTime = t }
    }

    /// For previews and tests: pin the clock to a song time.
    func pin(_ t: Double) {
        anchor = PlaybackAnchor(songTime: t, hostTime: CACurrentMediaTime(), rate: 0)
        hasReading = true
        epoch &+= 1
        captureEpoch &+= 1
        frameTime = t + displayOffset
    }
}

/// The song time one display shows. Each stage window owns one, written by its own display link
/// with that display's presentation timestamps, so a window re-renders only on its own vsyncs.
/// Within one clock epoch (no seek / snap / offset change) it never goes backwards.
@MainActor @Observable
final class FrameTime {
    private(set) var t = 0.0 {
        didSet {
            guard t != oldValue else { return }
            layerTime = t
            for handler in observers.values { handler(t) }
        }
    }
    /// The same time without Observation tracking. Layer-backed stages read this so SwiftUI does
    /// not subscribe its view graph to every frame tick.
    @ObservationIgnored private(set) var layerTime = 0.0
    @ObservationIgnored private var epoch = -1
    @ObservationIgnored private var offset = Double.nan
    @ObservationIgnored private var observers: [UUID: @MainActor (Double) -> Void] = [:]

    /// A direct callback for layer-backed stages. Unlike Observation, it does not make SwiftUI
    /// subscribe the stage view to every frame tick.
    func observe(_ handler: @escaping @MainActor (Double) -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        return id
    }

    func removeObserver(_ id: UUID) { observers.removeValue(forKey: id) }

    func publish(_ clock: LyricsClock, atHost h: Double) {
        var v = clock.songTime(atHost: h)
        if clock.epoch == epoch, clock.displayOffset == offset, v < t { v = t }
        epoch = clock.epoch
        offset = clock.displayOffset
        if v != t { t = v }
    }

    func publishOverview(_ time: Double) {
        epoch = -1
        if time != t { t = time }
    }
}

/// Drives one window's FrameTime from the display that shows it. Uses the frame's *target*
/// timestamp (when it hits the glass), so a word lights on the frame where it is sung, not one late.
/// Asks for an exact frame rate that divides the panel's refresh rate (even cadence on ProMotion),
/// and sleeps whenever the style says nothing moves, waking two frames early so the first moving
/// frame is on time.
@MainActor
final class FrameDriver: NSView {
    let clock: LyricsClock
    let time = FrameTime()
    var demand: (Double) -> FrameDemand = { _ in .animating(fps: 60) } { didSet { reevaluate() } }
    var visible = true { didSet { if visible != oldValue { reevaluate() } } }
    var reduceMotion = false
    /// Capture mode: the link never runs; the recorder publishes every frame's time itself.
    var held = false { didSet { reevaluate() } }
    var overviewDuration: Double? {
        didSet {
            guard overviewDuration != oldValue else { return }
            let now = CACurrentMediaTime()
            overviewStart = now
            if overviewDuration != nil { time.publishOverview(0) }
            else { time.publish(clock, atHost: now) }
            reevaluate()
        }
    }

    private let maximumRefresh: Bool
    private var overviewStart = 0.0
    private var link: CADisplayLink?
    private var wakeTimer: DispatchSourceTimer?
    private var currentRange: CAFrameRateRange?
    private var currentRate: Float = 60
    private var pacer = FramePacer()
    private var cadenceSample: (start: Double, last: Double, frames: Int)?
    private var reportedCadence = false

    init(clock: LyricsClock, maximumRefresh: Bool = false) {
        self.clock = clock
        self.maximumRefresh = maximumRefresh
        super.init(frame: .zero)
        time.publish(clock, atHost: CACurrentMediaTime())
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            link?.invalidate(); link = nil; cancelWake()
            return
        }
        guard link == nil else { return }   // the link follows the window across displays by itself
        let l = displayLink(target: self, selector: #selector(tick(_:)))
        l.isPaused = true
        l.add(to: .main, forMode: .common)   // keep going while a menu is tracking
        link = l
        currentRange = nil
        reevaluate()
    }

    /// Call after the clock was re-anchored (play, pause, seek), the style or settings changed.
    /// Runs the link for (at least) one frame, which publishes the right frame and decides again.
    func reevaluate() {
        guard let link else { return }
        cancelWake()
        if held { link.isPaused = true; return }
        if visible {
            let now = CACurrentMediaTime()
            setRate(for: demand(overviewDuration.map { overviewTime(now, duration: $0) } ?? clock.songTime(atHost: now)))
        }
        link.isPaused = !visible
    }

    @objc private func tick(_ link: CADisplayLink) {
        sampleCadence(at: link.targetTimestamp)
        if let duration = overviewDuration {
            guard pacer.shouldPublish(at: link.targetTimestamp) else { return }
            time.publishOverview(overviewTime(link.targetTimestamp, duration: duration))
            setRate(for: demand(time.t))
            return
        }
        guard pacer.shouldPublish(at: link.targetTimestamp) else { return }
        time.publish(clock, atHost: link.targetTimestamp)
        // Paused playback: the frame just published is final until the clock is re-anchored.
        guard clock.isRunning else { link.isPaused = true; return }
        apply(demand(time.t), link: link)
    }

    private func overviewTime(_ host: Double, duration: Double) -> Double {
        max(0, host - overviewStart).truncatingRemainder(dividingBy: duration)
    }

    private var maxFPS: Float {
        let m = window?.screen?.maximumFramesPerSecond ?? 60
        return Float(m > 0 ? m : 60)
    }

    private func apply(_ d: FrameDemand, link: CADisplayLink) {
        switch d {
        case .animating:
            link.isPaused = false
            setRate(for: d)
        case .idle(let until):
            // The frame just published already shows this state; sleep until `until` is near.
            guard let until, let host = clock.hostTime(forStyleTime: until) else { link.isPaused = true; return }
            // Wake on the grid of the motion that comes next, not the one that just ended (after a
            // 30 fps stretch the first lit word would otherwise land up to 33 ms late).
            switch demand(until) {
            case .animating(let fps): setRate(for: .animating(fps: fps))
            case .idle: setRate(for: .animating(fps: 60))
            }
            let period = 1 / Double(max(currentRate, 1))
            let wake = host - max(3 * period, 0.04)
            let delay = wake - CACurrentMediaTime()
            if delay <= period { link.isPaused = false; return }   // too close to sleep: keep ticking
            link.isPaused = true
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
            timer.schedule(deadline: .now() + delay, leeway: .microseconds(500))
            timer.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.wakeTimer = nil
                    if self.visible { self.link?.isPaused = false }
                }
            }
            timer.resume()
            wakeTimer = timer
        }
    }

    private func setRate(for demand: FrameDemand) {
        let ceiling = FrameRatePolicy.ceiling(panel: maxFPS, lowPowerCap: !maximumRefresh)
        let target: Float
        if reduceMotion, case .animating(let fps) = demand {
            target = min(fps, ceiling, 60)
        } else {
            target = ceiling
        }
        let plan = DisplayCadence.plan(panel: maxFPS, ceiling: target)
        pacer.ceiling = plan.cap
        currentRate = plan.cap ?? plan.linkRate
        let range = CAFrameRateRange(minimum: plan.linkRate, maximum: plan.linkRate, preferred: plan.linkRate)
        guard currentRange != range, let link else { return }
        currentRange = range
        cadenceSample = nil
        reportedCadence = false
        link.preferredFrameRateRange = range
    }

    private func sampleCadence(at host: Double) {
        guard maximumRefresh, !reportedCadence, let log = SyncLog.shared, let content = window?.contentView else { return }
        guard let sample = cadenceSample, host - sample.last < 0.10 else {
            cadenceSample = (host, host, 0)
            return
        }
        let elapsed = host - sample.start
        let frames = sample.frames + 1
        cadenceSample = (sample.start, host, frames)
        guard elapsed >= 2 else { return }
        reportedCadence = true
        let pixels = content.convertToBacking(content.bounds).size
        log.write(String(format: "fullscreen display: %.0f × %.0f px, %.0f fps target, %.1f display callbacks/s",
                         pixels.width, pixels.height, currentRate, Double(frames) / elapsed))
    }

    private func cancelWake() {
        wakeTimer?.cancel()
        wakeTimer = nil
    }
}

enum DisplayCadence {
    struct Plan {
        /// Rate given to CADisplayLink. This is either the panel rate or a clean divisor of it.
        let linkRate: Float
        /// When set, the link runs faster and frames are paced to this average rate.
        let cap: Float?
    }

    /// Pick the display link cadence for a frame-rate ceiling. A clean divisor keeps adjacent
    /// frames evenly spaced; a non-divisor ceiling runs the link at the panel rate and lets the
    /// caller pace frames so a 144 fps choice on a 165 Hz panel stays 144, not 82.5 or 165.
    static func plan(panel: Float, ceiling: Float) -> Plan {
        let panel = max(panel, 1)
        let ceiling = max(ceiling, 1)
        guard ceiling < panel else { return Plan(linkRate: panel, cap: nil) }
        let ratio = panel / ceiling
        let rounded = ratio.rounded()
        if rounded >= 1, abs(ratio - rounded) <= 0.02 {
            return Plan(linkRate: panel / rounded, cap: nil)
        }
        return Plan(linkRate: panel, cap: ceiling)
    }

}

/// Publishes a subset of display-link ticks so the average rate matches `ceiling` even when the
/// panel refresh is not a whole multiple of it.
struct FramePacer {
    var ceiling: Float? {
        didSet { if ceiling != oldValue { reset() } }
    }
    private var last = 0.0
    private var credit = 0.0

    mutating func reset() {
        last = 0
        credit = 0
    }

    mutating func shouldPublish(at host: Double) -> Bool {
        guard let ceiling, ceiling > 0 else { return true }
        let period = 1.0 / Double(ceiling)
        guard last > 0 else {
            last = host
            credit = 0
            return true
        }
        let dt = host - last
        last = host
        if dt > 0.5 || dt < 0 {
            credit = period
        } else {
            credit = min(credit + dt, period * 2)
        }
        if credit >= period - 0.0005 {
            credit -= period
            return true
        }
        return false
    }
}

/// Root of the overlay. Reads `clock.frameTime` exactly once, so one Observation dependency
/// re-renders exactly one style view per frame.
struct LyricStage<S: LyricStyle>: View {
    let style: S
    let prepared: S.Prepared
    let env: StyleEnvironment
    let clock: LyricsClock

    var body: some View {
        style.view(prepared, at: clock.frameTime, env: env)
            .frame(width: env.canvas.width, height: env.canvas.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}


/// Resolves the selected frame-rate cap against the display and Low Power Mode.
@MainActor
enum FrameRatePolicy {
    static func ceiling(panel: Float, lowPowerCap: Bool = true) -> Float {
        let panel = max(panel, 1)
        let chosen = AppSettings.shared.frameRateLimit.fps ?? panel
        var ceiling = min(panel, max(chosen, 1))
        if lowPowerCap, PowerState.shared.lowPower { ceiling = min(ceiling, 60) }
        return max(ceiling, 1)
    }
}

/// Low Power Mode status, refreshed by the power-state notification.
@MainActor
final class PowerState {
    static let shared = PowerState()
    private(set) var lowPower = false

    private init() {
        refresh()
        NotificationCenter.default.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func refresh() {
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}
