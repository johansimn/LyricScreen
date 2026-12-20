import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var stage: LiveStage!
    private var menu: StatusMenu!
    private var windowController: MainWindowController!
    private var bag = Set<AnyCancellable>()
    private var sigterm: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CaptureMode.isOn {
            // Recording Full Screen frame by frame (tools/capture4k.sh): nothing else runs.
            signal(SIGTERM, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            sigterm = source
            CaptureMode.start()
            return
        }
        stage = LiveStage.shared
        AudioSync.shared.start()
        LyricsGenerator.shared.start()
        windowController = MainWindowController(lockScreenAvailable: stage.lockScreenAvailable)
        menu = StatusMenu(openWindow: { [weak self] in self?.windowController.show() })
        AppSettings.shared.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.menu.updateIcon() }
        }.store(in: &bag)

        if let t = PreviewDebug.frozenTime {
            print(String(format: "[preview] frozen at t = %.4f s (frame %.1f at 120 fps)", t, t * 120))
            fflush(stdout)
        }
        // Open the window on first launch, and when a preview debug freeze is set so the frozen frame is visible.
        if !UserDefaults.standard.bool(forKey: "onboarded") || PreviewDebug.frozenTime != nil { windowController.show() }

        if ProcessInfo.processInfo.environment["LYRICSCREEN_TEST_CONTROL"] == "1" {
            let dnc = DistributedNotificationCenter.default()
            for (name, value) in [("local.lyricscreen.test.showOnLockScreen.off", false),
                                  ("local.lyricscreen.test.showOnLockScreen.on", true)] {
                dnc.addObserver(forName: .init(name), object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { AppSettings.shared.showOnLockScreen = value }
                }
            }
        }

        // Take our windows out of the lock-screen space on `kill` as well as on Quit.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        sigterm = source

        // Silent update checks from GitHub Releases on launch and every few hours, installing on
        // their own when automatic installs are on.
        Updater.shared.startSchedule()
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard !CaptureMode.isOn else { return }
        LyricsGenerator.shared.stop()
        AudioSync.shared.saveNow()
        stage.shutdown()
    }

    /// Opening the app again (Finder, Spotlight) shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController?.show()
        return false
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    let mainMenu = NSMenu()
    let appItem = NSMenuItem()
    let appMenu = NSMenu(title: "LyricScreen")
    appMenu.addItem(withTitle: "Quit LyricScreen", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    mainMenu.addItem(appItem)
    app.mainMenu = mainMenu
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
