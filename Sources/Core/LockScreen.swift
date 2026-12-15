// LyricScreen: lock-screen presence via a private SkyLight space. Our own implementation; signatures
// checked against SkyLight's arm64e disassembly on macOS 27.0.1 (26A434).
import AppKit
import Darwin
import IOKit.pwr_mgt

/// A window-server space at absolute level "NotificationCenterAtScreenLock" (400), above the lock
/// screen space (300) and the SecurityAgent space (200). Windows moved into it are composited over
/// the lock screen on every display while they are ordered in.
@MainActor
final class LockScreenSpace {
    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceDestroy = @convention(c) (Int32, UInt64) -> Int32
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias ShowHideSpaces = @convention(c) (Int32, CFArray) -> Void          // void on macOS 27
    private typealias AddWindowsAndRemove = @convention(c) (Int32, UInt64, CFArray, Int32) -> Void // void on macOS 27
    private typealias RemoveWindows = @convention(c) (Int32, CFArray, CFArray) -> Void    // void on macOS 27
    private typealias CopySpacesForWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private let handle: UnsafeMutableRawPointer
    private let cid: Int32
    private let sid: UInt64
    private let destroy: SpaceDestroy
    private let hide: ShowHideSpaces
    private let add: AddWindowsAndRemove
    private let remove: RemoveWindows
    private let copySpaces: CopySpacesForWindows?
    private var members = Set<Int>()

    init?() {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW)
        else { return nil }
        func sym<T>(_ n: String, _: T.Type) -> T? { dlsym(h, n).map { unsafeBitCast($0, to: T.self) } }
        guard let main = sym("SLSMainConnectionID", MainConnectionID.self),
              let create = sym("SLSSpaceCreate", SpaceCreate.self),
              let destroy = sym("SLSSpaceDestroy", SpaceDestroy.self),
              let setLevel = sym("SLSSpaceSetAbsoluteLevel", SpaceSetAbsoluteLevel.self),
              let show = sym("SLSShowSpaces", ShowHideSpaces.self),
              let hide = sym("SLSHideSpaces", ShowHideSpaces.self),
              let add = sym("SLSSpaceAddWindowsAndRemoveFromSpaces", AddWindowsAndRemove.self),
              let remove = sym("SLSRemoveWindowsFromSpaces", RemoveWindows.self)
        else { dlclose(h); return nil }
        let level = dlsym(h, "kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock")
            .map { $0.assumingMemoryBound(to: Int32.self).pointee } ?? 400

        _ = NSApplication.shared                       // make sure we have a window-server connection
        let cid = main()
        let sid = create(cid, 1, nil)                  // flags must be 1 (0 makes a desktop-like space)
        guard sid != 0, setLevel(cid, sid, level) == 0 else { dlclose(h); return nil }
        show(cid, [NSNumber(value: sid)] as CFArray)   // an empty shown space draws nothing

        self.handle = h; self.cid = cid; self.sid = sid; self.destroy = destroy
        self.hide = hide; self.add = add; self.remove = remove
        self.copySpaces = sym("SLSCopySpacesForWindows", CopySpacesForWindows.self)
    }

    /// Moves the window out of the user spaces into the lock-screen space. Works before or after the
    /// window's first orderFront and survives orderOut/orderFront.
    func attach(_ window: NSWindow) {
        let wid = window.windowNumber
        guard wid > 0, !members.contains(wid) else { return }
        add(cid, sid, [NSNumber(value: wid)] as CFArray, 7)   // 7: remove from all other spaces
        members.insert(wid)
    }

    /// Returns the window to the normal spaces (with .canJoinAllSpaces it rejoins all of them).
    func detach(_ window: NSWindow) {
        let wid = window.windowNumber
        guard wid > 0, members.remove(wid) != nil else { return }
        remove(cid, [NSNumber(value: wid)] as CFArray, [NSNumber(value: sid)] as CFArray)
    }

    /// Ground truth (the mutators return nothing): is the window in our space?
    func contains(_ window: NSWindow) -> Bool {
        guard let copySpaces, window.windowNumber > 0,
              let list = copySpaces(cid, 0xF, [NSNumber(value: window.windowNumber)] as CFArray)?
                .takeRetainedValue() as? [NSNumber] else { return false }
        return list.contains { $0.uint64Value == sid }
    }

    /// Call from applicationWillTerminate.
    func invalidate() {
        if !members.isEmpty {
            remove(cid, members.map { NSNumber(value: $0) } as CFArray, [NSNumber(value: sid)] as CFArray)
            members.removeAll()
        }
        hide(cid, [NSNumber(value: sid)] as CFArray)
        _ = destroy(cid, sid)
        dlclose(handle)
    }
}

/// A click-through, never-key panel for lyrics on the lock screen.
final class LockLyricsPanel: NSPanel {
    init(screen: NSScreen, frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true                  // never intercept clicks meant for the unlock UI
        canBecomeVisibleWithoutLogin = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))  // only orders within our space
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
    }
    override var canBecomeKey: Bool { false }      // never take keyboard focus from the password field
    override var canBecomeMain: Bool { false }
}

/// Lock state from the undocumented distributed notifications, with CGSession as ground truth.
@MainActor
final class LockMonitor {
    private(set) var isLocked = LockMonitor.sessionIsLocked()
    var onChange: ((Bool) -> Void)?
    private var poll: Timer?
    private var tokens: [NSObjectProtocol] = []
    private let testControl = ProcessInfo.processInfo.environment["LYRICSCREEN_TEST_CONTROL"] == "1"
    private var testLocked: Bool?

    nonisolated static func sessionIsLocked() -> Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    func start() {
        let dnc = DistributedNotificationCenter.default()
        tokens.append(dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if self.testControl { self.testLocked = true }
                self.set(true)
            } })
        tokens.append(dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if self.testControl { self.testLocked = false }
                self.set(false)
            } })
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.didWakeNotification] {
            tokens.append(ws.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { self.set(self.currentLocked) } })
        }
        if isLocked { startPolling() }
    }

    private func set(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        locked ? startPolling() : stopPolling()
        onChange?(locked)
    }

    // The unlock notification can arrive late; poll while locked.
    private func startPolling() {
        poll?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { if !self.currentLocked { self.set(false) } }
        }
        RunLoop.main.add(t, forMode: .common)
        poll = t
    }
    private func stopPolling() { poll?.invalidate(); poll = nil }

    private var currentLocked: Bool {
        testControl ? (testLocked ?? Self.sessionIsLocked()) : Self.sessionIsLocked()
    }
}

/// Keeps the display on while lyrics play (released when paused or unlocked, per settings).
final class DisplayAwake {
    private var id = IOPMAssertionID(0)
    private(set) var held = false
    func set(_ on: Bool) {
        if on, !held {
            held = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                               IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                               "LyricScreen is showing lyrics" as CFString, &id) == kIOReturnSuccess
        } else if !on, held {
            IOPMAssertionRelease(id); held = false
        }
    }
    deinit { if held { IOPMAssertionRelease(id) } }
}
