import AudioToolbox
import CoreAudio
import Foundation

/// Listens to one app's sound (Spotify or Music) through a Core Audio process tap. The tap is
/// private and unmuted: playback is untouched and no other app can see it. Nothing is recorded or
/// kept; samples go straight into the onset analysis. macOS asks once for "System Audio Recording"
/// permission; without it the tap delivers silence.
///
/// `onSamples` is called on a background queue with mono samples and the host time
/// (CACurrentMediaTime base) of the first one, which is when the player's audio reached the mixer.
final class PlayerTap: @unchecked Sendable {
    enum Failure: Error, Equatable { case noProcess, tap(OSStatus), format, aggregate(OSStatus), ioProc(OSStatus), start(OSStatus) }

    /// The player's bundle ID; its helper processes (com.spotify.client.helper, ...) count too.
    let bundleID: String
    private let selectedProcesses: [AudioObjectID]?
    private(set) var sampleRate = 48_000.0
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "lyricscreen.audio-tap", qos: .userInitiated)
    private var running = false

    init(bundleID: String, processes: [AudioObjectID]? = nil) {
        self.bundleID = bundleID
        selectedProcesses = processes
    }

    deinit { stop() }

    func start(clockWithOutputDevice: Bool = false,
               onSamples: @escaping @Sendable (_ mono: [Float], _ hostTime: Double, _ sampleRate: Double) -> Void) throws {
        SyncLog.shared?.write("audio tap: requested for \(bundleID)")
        stop()
        let processes = selectedProcesses ?? Self.processObjects(bundleID: bundleID)
        guard !processes.isEmpty else { throw Failure.noProcess }

        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.name = "LyricScreen lyrics audio"
        description.muteBehavior = .unmuted
        description.isPrivate = true
        description.isProcessRestoreEnabled = true
        var tap = AudioObjectID(kAudioObjectUnknown)
        var err = AudioHardwareCreateProcessTap(description, &tap)
        guard err == noErr, tap != kAudioObjectUnknown else { throw Failure.tap(err) }
        tapID = tap

        guard let format = OutputLatency.scalar(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription.self),
              format.mFormatID == kAudioFormatLinearPCM, format.mSampleRate > 0,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 else {
            stop(); throw Failure.format
        }
        sampleRate = format.mSampleRate
        let channels = Int(max(format.mChannelsPerFrame, 1))
        let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0

        var aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "LyricScreen Sync",
            kAudioAggregateDeviceUIDKey: "local.lyricscreen.sync.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        // Clock the aggregate from the real output device, so tap timestamps are that device's.
        if clockWithOutputDevice, let output = OutputLatency.defaultOutputDevice(), let uid = OutputLatency.deviceUID(output) {
            aggregate[kAudioAggregateDeviceMainSubDeviceKey] = uid
            aggregate[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: uid]]
        }
        var device = AudioObjectID(kAudioObjectUnknown)
        err = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
        guard err == noErr, device != kAudioObjectUnknown else { stop(); throw Failure.aggregate(err) }
        aggregateID = device

        let rate = sampleRate
        var proc: AudioDeviceIOProcID?
        err = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { now, input, inputTime, _, _ in
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let first = list.first, let data = first.mData, first.mDataByteSize > 0 else { return }
            let stamp = inputTime.pointee.mFlags.contains(.hostTimeValid) ? inputTime.pointee : now.pointee
            let host = stamp.mFlags.contains(.hostTimeValid) && stamp.mHostTime != 0
                ? Double(AudioConvertHostTimeToNanos(stamp.mHostTime)) / 1e9
                : Double(AudioConvertHostTimeToNanos(AudioGetCurrentHostTime())) / 1e9
            var mono: [Float]
            if interleaved {
                let n = Int(first.mDataByteSize) / (4 * channels)
                let p = data.assumingMemoryBound(to: Float.self)
                mono = [Float](repeating: 0, count: n)
                if channels == 1 {
                    for i in 0..<n { mono[i] = p[i] }
                } else {
                    for i in 0..<n { mono[i] = 0.5 * (p[i * channels] + p[i * channels + 1]) }
                }
            } else {
                let n = Int(first.mDataByteSize) / 4
                let a = data.assumingMemoryBound(to: Float.self)
                mono = [Float](repeating: 0, count: n)
                if list.count > 1, let d2 = list[1].mData {
                    let b = d2.assumingMemoryBound(to: Float.self)
                    for i in 0..<n { mono[i] = 0.5 * (a[i] + b[i]) }
                } else {
                    for i in 0..<n { mono[i] = a[i] }
                }
            }
            onSamples(mono, host, rate)
        }
        guard err == noErr, let proc else { stop(); throw Failure.ioProc(err) }
        procID = proc
        err = AudioDeviceStart(device, proc)
        guard err == noErr else { stop(); throw Failure.start(err) }
        running = true
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown, let procID {
            if running { AudioDeviceStop(aggregateID, procID) }
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        running = false
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    /// Core Audio's process objects (processes that have opened audio) belonging to the player.
    static func processObjects(bundleID: String) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &all) == noErr else { return [] }
        return all.filter { object in
            guard let id = bundleIdentifier(of: object) else { return false }
            return id == bundleID || id.hasPrefix(bundleID + ".")
        }
    }

    private static func bundleIdentifier(of process: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
