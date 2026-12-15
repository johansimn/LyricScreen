import AppKit
import CoreAudio
import Foundation

/// Core Audio process objects: which apps are producing sound right now (for the "other apps"
/// picker: YouTube in a browser, any app), and the process objects to tap for one of them.
enum GenAudioApps {
    struct App: Equatable, Sendable, Identifiable {
        /// The bundle ID to tap (all processes whose bundle ID is this or starts with it + ".").
        var bundleID: String
        var name: String
        var pid: pid_t
        var id: String { bundleID }
    }

    /// Every Core Audio process object (processes that have opened audio).
    static func processObjects() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &all) == noErr else { return [] }
        return all
    }

    /// Process objects of `bundleID` and its helpers (com.google.Chrome.helper, ...).
    static func processObjects(bundleID: String, activeOnly: Bool = false) -> [AudioObjectID] {
        processObjects().filter { object in
            guard let id = bundleIdentifier(of: object), id == bundleID || id.hasPrefix(bundleID + ".") else { return false }
            return !activeOnly || isOutputting(object)
        }
    }

    /// Apps producing sound now (kAudioProcessPropertyIsRunningOutput), LyricScreen excluded, helper
    /// processes folded into their app. Safari's (and every WebKit app's) sound comes from the
    /// shared WebKit GPU process: listed as "Safari" when Safari runs, else "Web content".
    static func producingAudio() -> [App] {
        let me = ProcessInfo.processInfo.processIdentifier
        var out: [App] = []
        for object in processObjects() {
            guard isOutputting(object),
                  let pid = scalar(object, kAudioProcessPropertyPID, pid_t.self), pid != me,
                  let bundle = bundleIdentifier(of: object) else { continue }
            guard let app = owner(bundleID: bundle, pid: pid), !out.contains(where: { $0.bundleID == app.bundleID }) else { continue }
            out.append(app)
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func isOutputting(_ object: AudioObjectID) -> Bool {
        (scalar(object, kAudioProcessPropertyIsRunningOutput, UInt32.self) ?? 0) != 0
    }

    /// The app a sound-producing process belongs to.
    static func owner(bundleID: String, pid: pid_t) -> App? {
        if bundleID.hasPrefix("com.apple.WebKit") {
            let safari = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").first
            return App(bundleID: "com.apple.WebKit", name: safari == nil ? "WebKit audio" : "Safari / WebKit audio", pid: pid)
        }
        if let app = NSRunningApplication(processIdentifier: pid), let id = app.bundleIdentifier,
           !id.contains(".helper"), !id.contains(".Helper") {
            return App(bundleID: id, name: app.localizedName ?? id, pid: pid)
        }
        // A helper: the longest running app whose bundle ID prefixes this one.
        var parts = bundleID.split(separator: ".").map(String.init)
        while parts.count > 1 {
            parts.removeLast()
            let candidate = parts.joined(separator: ".")
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: candidate).first {
                return App(bundleID: candidate, name: app.localizedName ?? candidate, pid: app.processIdentifier)
            }
        }
        return App(bundleID: bundleID, name: bundleID, pid: pid)
    }

    static func bundleIdentifier(of process: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        let s = value.takeRetainedValue() as String
        return s.isEmpty ? nil : s
    }

    private static func scalar<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ type: T.Type) -> T? {
        OutputLatency.scalar(object, selector, type)
    }
}
