import AppKit
import CoreServices
import QuartzCore

/// Which app is playing.
enum PlayerKind: String, CaseIterable, Sendable {
    case spotify, appleMusic

    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    var title: String { self == .spotify ? "Spotify" : "Apple Music" }
    /// Distributed notification the player posts on play, pause and track change.
    var changeNotification: String {
        self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo"
    }
}

struct TrackInfo: Equatable, Sendable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double        // seconds
    var artworkURL: URL?        // Spotify only
}

/// One reading of a player.
struct PlayerSnapshot: Sendable {
    var kind: PlayerKind
    var playing: Bool
    var position: Double        // seconds into the track at `readAt`
    var readAt: Double          // CACurrentMediaTime() halfway through the position request
    var uncertainty = 0.01      // half that request's round trip: how far off `readAt` can be
    var track: TrackInfo?
}

enum PlayerFailure: Error, Sendable, Equatable {
    case notRunning, denied, timeout, invalidPosition, trackChanged, other(Int)
}

/// Reads a player with raw Apple Events on a private queue: addressed by PID (so a poll can never
/// launch the app), with a 1 s timeout (so a busy app or a permission prompt can't stall anything).
/// Spotify and Music share the iTunes-era four-character codes; only units and ids differ.
final class AppleEventPlayer: @unchecked Sendable {
    let kind: PlayerKind
    private let queue: DispatchQueue
    private var cached: TrackInfo?
    private var cachedKey: String?
    private var metadataRetryAt = 0.0

    init(kind: PlayerKind) {
        self.kind = kind
        queue = DispatchQueue(label: "local.lyricscreen.player.\(kind.rawValue)", qos: .userInitiated)
    }

    private static let options = NSAppleEventDescriptor.SendOptions([.waitForReply])

    var pid: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: kind.bundleID)
            .first { !$0.isTerminated }?.processIdentifier
    }

    var isRunning: Bool { pid != nil }

    func artwork(for track: TrackInfo, reply: @escaping @Sendable (Data?) -> Void) {
        queue.async { [self] in
            guard kind == .appleMusic, let pid else { reply(nil); return }
            let target = NSAppleEventDescriptor(processIdentifier: pid)
            let current = property(fourCC("pTrk"), of: .null())
            func isCurrentTrack() -> Bool {
                let identifier = (try? get(target, property(fourCC("pPIS"), of: current)).stringValue) ?? ""
                if !identifier.isEmpty { return identifier == track.id }
                let title = try? get(target, property(fourCC("pnam"), of: current)).stringValue
                let artist = try? get(target, property(fourCC("pArt"), of: current)).stringValue
                return title == track.title && artist == track.artist
            }
            guard isCurrentTrack() else { reply(nil); return }
            let spec = NSAppleEventDescriptor.record().coerce(toDescriptorType: DescType(typeObjectSpecifier))!
            spec.setDescriptor(NSAppleEventDescriptor(typeCode: fourCC("cArt")), forKeyword: AEKeyword(keyAEDesiredClass))
            spec.setDescriptor(current, forKeyword: AEKeyword(keyAEContainer))
            spec.setDescriptor(NSAppleEventDescriptor(enumCode: DescType(formAbsolutePosition)), forKeyword: AEKeyword(keyAEKeyForm))
            spec.setDescriptor(NSAppleEventDescriptor(int32: 1), forKeyword: AEKeyword(keyAEKeyData))
            let data = try? get(target, property(fourCC("pRaw"), of: spec)).data
            reply(isCurrentTrack() ? data : nil)
        }
    }

    /// `nil` snapshot: the player isn't running.
    func read(_ done: @escaping @Sendable (Result<PlayerSnapshot?, PlayerFailure>) -> Void) {
        queue.async { [self] in
            guard let pid else { done(.success(nil)); return }
            do { done(.success(try snapshot(pid: pid))) }
            catch let f as PlayerFailure { done(.failure(f)) }
            catch { done(.failure(.other(0))) }
        }
    }

    /// Sends a playback command ("PlPs", "Next", "Prev", "Play", "Paus").
    func send(_ command: FourCharCode, then: @escaping @Sendable () -> Void = {}) {
        queue.async { [self] in
            if let pid {
                let eventClass = kind == .spotify ? fourCC("spfy") : fourCC("hook")
                let ev = NSAppleEventDescriptor(eventClass: eventClass, eventID: command,
                                                targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
                                                returnID: AEReturnID(kAutoGenerateReturnID),
                                                transactionID: AETransactionID(kAnyTransactionID))
                _ = try? Self.checked { try ev.sendEvent(options: Self.options, timeout: 2) }
            }
            then()
        }
    }

    /// Asks macOS for permission to control the player (shows the prompt if it hasn't been answered).
    /// Blocks while the prompt is up, so it runs on the player's queue.
    func requestPermission(_ done: @escaping @Sendable (OSStatus) -> Void) {
        queue.async { [self] in
            guard let pid else { done(OSStatus(procNotFound)); return }
            let target = NSAppleEventDescriptor(processIdentifier: pid)
            let status = withExtendedLifetime(target) {
                AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true)
            }
            done(status)
        }
    }

    private func snapshot(pid: pid_t) throws -> PlayerSnapshot {
        let target = NSAppleEventDescriptor(processIdentifier: pid)
        let app = NSAppleEventDescriptor.null()
        let stateProperty = property(fourCC("pPlS"), of: app)
        let positionProperty = property(fourCC("pPos"), of: app)
        let current = property(fourCC("pTrk"), of: app)
        let idProperty = property(kind == .spotify ? fourCC("ID  ") : fourCC("pPIS"), of: current)
        func trackKey() throws -> String {
            do { return try get(target, idProperty).stringValue ?? "" }
            catch PlayerFailure.other(-1728) { return "" }
        }
        func readPosition() throws -> (value: Double, host: Double, uncertainty: Double) {
            let sent = CACurrentMediaTime()
            let value = try get(target, positionProperty).coerce(toDescriptorType: DescType(typeIEEE64BitFloatingPoint))?.doubleValue
            let received = CACurrentMediaTime()
            guard let value, value.isFinite, value >= 0 else { throw PlayerFailure.invalidPosition }
            return (value, (sent + received) / 2, (received - sent) / 2)
        }
        func stopped() -> PlayerSnapshot {
            PlayerSnapshot(kind: kind, playing: false, position: 0, readAt: CACurrentMediaTime(), track: nil)
        }

        func text(_ code: StaticString) -> String { (try? get(target, property(fourCC(code), of: current)).stringValue) ?? "" }

        // Spotify: "spotify:track:…" id, duration in ms. Music: persistent id, duration in seconds.
        var state = try get(target, stateProperty).enumCodeValue
        guard state != fourCC("kPSS") else { return stopped() }
        var position = try readPosition()
        let key = try trackKey()
        guard !key.isEmpty || kind == .appleMusic else { return stopped() }
        let newTrack = cachedKey != key || key.isEmpty
        let metadataIncomplete = cached.map { $0.duration <= 0 || $0.artist.isEmpty } ?? true
        if newTrack || (metadataIncomplete && position.host >= metadataRetryAt) {
            let title = text("pnam")
            guard !title.isEmpty else { throw PlayerFailure.trackChanged }
            let durationRaw = (try? get(target, property(fourCC("pDur"), of: current)).doubleValue) ?? 0
            var artwork: URL?
            if kind == .spotify {
                var art = text("aUrl")
                if art.hasPrefix("http://") { art = "https://" + art.dropFirst(7) }
                artwork = URL(string: art).flatMap { $0.scheme == "https" ? $0 : nil }
            }
            let artist = text("pArt")
            let metadata = TrackInfo(id: key.isEmpty ? "\(title)|\(artist)" : key, title: title, artist: artist,
                                     album: text("pAlb"), duration: kind == .spotify ? durationRaw / 1000 : durationRaw,
                                     artworkURL: artwork)
            // A song can change between the position request and the track request.
            state = try get(target, stateProperty).enumCodeValue
            guard state != fourCC("kPSS") else { return stopped() }
            position = try readPosition()
            guard try trackKey() == key else { throw PlayerFailure.trackChanged }
            cached = metadata
            cachedKey = key
            metadataRetryAt = position.host + 3
        }
        return PlayerSnapshot(kind: kind, playing: state == fourCC("kPSP"), position: position.value, readAt: position.host,
                              uncertainty: position.uncertainty, track: cached)
    }

    // MARK: Apple Event plumbing

    private func property(_ code: FourCharCode, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let spec = NSAppleEventDescriptor.record().coerce(toDescriptorType: DescType(typeObjectSpecifier))!
        spec.setDescriptor(NSAppleEventDescriptor(typeCode: DescType(cProperty)), forKeyword: AEKeyword(keyAEDesiredClass))
        spec.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        spec.setDescriptor(NSAppleEventDescriptor(enumCode: DescType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        spec.setDescriptor(NSAppleEventDescriptor(typeCode: code), forKeyword: AEKeyword(keyAEKeyData))
        return spec
    }

    private func get(_ target: NSAppleEventDescriptor, _ spec: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        let ev = NSAppleEventDescriptor(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
                                        targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID),
                                        transactionID: AETransactionID(kAnyTransactionID))
        ev.setParam(spec, forKeyword: AEKeyword(keyDirectObject))
        let reply = try Self.checked { try ev.sendEvent(options: Self.options, timeout: 1) }
        guard let value = reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) else { throw PlayerFailure.other(-1728) }
        return value
    }

    /// `sendEvent` can either throw or return a reply carrying an error number.
    private static func checked(_ send: () throws -> NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        let reply: NSAppleEventDescriptor
        do { reply = try send() } catch let e as NSError { throw failure(e.code) }
        if let n = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value, n != 0 { throw failure(Int(n)) }
        return reply
    }

    private static func failure(_ code: Int) -> PlayerFailure {
        switch code {
        case -600, -609: return .notRunning
        case -1743, -1744: return .denied
        case -1712: return .timeout
        default: return .other(code)
        }
    }
}

func fourCC(_ s: StaticString) -> FourCharCode {
    s.withUTF8Buffer { $0.reduce(0) { ($0 << 8) | FourCharCode($1) } }
}
