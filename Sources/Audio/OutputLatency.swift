import CoreAudio
import Foundation

/// How long sound takes from the mixer to the listener's ears on the current output device:
/// device latency + safety offset + one IO buffer + stream latency, as Core Audio reports them.
/// Built-in speakers are ~10-20 ms; Bluetooth headphones (AirPods) report ~150-250 ms. The clock
/// lights words that much later so they match what you hear, not what the player has sent.
enum OutputLatency {
    static func current() -> Double {
        guard let device = defaultOutputDevice() else { return 0 }
        let rate = scalar(device, kAudioDevicePropertyNominalSampleRate, Float64.self) ?? 0
        guard rate > 0 else { return 0 }
        var frames = Double(scalar(device, kAudioDevicePropertyLatency, UInt32.self, scope: kAudioObjectPropertyScopeOutput) ?? 0)
        frames += Double(scalar(device, kAudioDevicePropertySafetyOffset, UInt32.self, scope: kAudioObjectPropertyScopeOutput) ?? 0)
        frames += Double(scalar(device, kAudioDevicePropertyBufferFrameSize, UInt32.self, scope: kAudioObjectPropertyScopeOutput) ?? 0)
        if let stream = firstOutputStream(device) {
            frames += Double(scalar(stream, kAudioStreamPropertyLatency, UInt32.self) ?? 0)
        }
        let seconds = frames / rate
        return seconds.isFinite ? min(max(seconds, 0), 0.6) : 0
    }

    /// Calls `onChange` (on the main queue) when the default output device changes or reconfigures.
    static func observe(_ onChange: @escaping @Sendable () -> Void) {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in onChange() }
    }

    static func defaultOutputDevice() -> AudioObjectID? {
        let id = scalar(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID.self)
        return id.flatMap { $0 == kAudioObjectUnknown ? nil : $0 }
    }

    static func deviceUID(_ device: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }

    private static func firstOutputStream(_ device: AudioObjectID) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size >= UInt32(MemoryLayout<AudioObjectID>.size) else { return nil }
        var streams = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &streams) == noErr else { return nil }
        return streams.first
    }

    static func scalar<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ type: T.Type,
                          scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, value) == noErr else { return nil }
        return value.pointee
    }
}
