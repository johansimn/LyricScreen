import AppKit

/// The menu bar icon and its menu: only what you reach for mid-song. Everything else is in the window.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let openWindow: () -> Void

    init(openWindow: @escaping () -> Void) {
        self.openWindow = openWindow
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        updateIcon()
    }

    func updateIcon() {
        let on = AppSettings.shared.enabled
        let image = NSImage(systemSymbolName: on ? "quote.bubble.fill" : "quote.bubble", accessibilityDescription: "LyricScreen")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = on ? "LyricScreen: lyrics on" : "LyricScreen: lyrics off"
    }

    func menuNeedsUpdate(_ menu: NSMenu) { rebuild() }

    private func rebuild() {
        menu.removeAllItems()
        let s = AppSettings.shared
        let np = NowPlaying.shared

        if let t = np.track {
            let title = NSMenuItem(title: "\(t.title) — \(t.artist)", action: nil, keyEquivalent: "")
            title.isEnabled = false
            menu.addItem(title)
            menu.addItem(.separator())
        }

        menu.addItem(action("Open LyricScreen…", key: ",") { [weak self] in self?.openWindow() })
        let full = action(FullScreenController.shared.isOpen ? "Exit Full Screen Lyrics" : "Full Screen Lyrics", key: "f") {
            FullScreenController.shared.toggle()
        }
        full.keyEquivalentModifierMask = [.control, .command]
        menu.addItem(full)
        menu.addItem(.separator())

        if !s.pinned.isEmpty {
            let header = NSMenuItem(title: "Pinned Styles", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for style in s.pinned {
                menu.addItem(toggle(style.title, s.style == style) { AppSettings.shared.style = style })
            }
            menu.addItem(.separator())
        }

        menu.addItem(toggle("Lyrics On", s.enabled) { AppSettings.shared.enabled.toggle() })
        menu.addItem(toggle("Generate Missing Lyrics", s.generateLyrics) { AppSettings.shared.generateLyrics.toggle() })
        if LyricsGenerator.shared.isListeningToOtherApp {
            menu.addItem(action("Stop Listening to App") { LyricsGenerator.shared.stop() })
        } else {
            let sources = NSMenu()
            sources.autoenablesItems = false
            let apps = GenAudioApps.producingAudio().filter { source in
                !PlayerKind.allCases.contains { $0.bundleID == source.bundleID }
            }
            for source in apps {
                sources.addItem(action(source.name) { LyricsGenerator.shared.listen(to: source) })
            }
            if apps.isEmpty {
                let empty = NSMenuItem(title: "Play audio in an app first", action: nil, keyEquivalent: "")
                empty.isEnabled = false
                sources.addItem(empty)
            }
            menu.addItem(submenu("Listen to Another App", sources))
        }
        menu.addItem(toggle("Keep Screen Awake", s.keepAwake) { AppSettings.shared.keepAwake.toggle() })
        menu.addItem(toggle("Show on Lock Screen", s.showOnLockScreen) { AppSettings.shared.showOnLockScreen.toggle() })
        menu.addItem(toggle("Show Lyrics While Unlocked", s.showWhileUnlocked) { AppSettings.shared.showWhileUnlocked.toggle() })
        menu.addItem(toggle("Use Whole Lock Screen", s.lockFillScreen) { AppSettings.shared.lockFillScreen.toggle() })

        let size = NSMenu()
        for pct in [70, 85, 100, 115, 130, 150] {
            let scale = Double(pct) / 100
            size.addItem(toggle("\(pct)%", abs(s.textScale - scale) < 0.01) { AppSettings.shared.textScale = scale })
        }
        menu.addItem(submenu("Text Size", size))

        let displays = NSMenu()
        for screen in NSScreen.screens {
            let id = screen.displayUUID
            displays.addItem(toggle(screen.localizedName, !s.hiddenDisplays.contains(id)) {
                let settings = AppSettings.shared
                if let i = settings.hiddenDisplays.firstIndex(of: id) { settings.hiddenDisplays.remove(at: i) }
                else { settings.hiddenDisplays.append(id) }
            })
        }
        menu.addItem(submenu("Display", displays))
        menu.addItem(.separator())
        menu.addItem(action("Check for Updates…") { Updater.shared.checkForUpdates() })
        menu.addItem(toggle("Automatically Check for Updates", Updater.shared.autoCheckEnabled) {
            Updater.shared.autoCheckEnabled.toggle()
        })
        menu.addItem(toggle("Install Updates Automatically", Updater.shared.autoInstallEnabled) {
            Updater.shared.autoInstallEnabled.toggle()
        })
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit LyricScreen", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    // MARK: Builders

    private final class Closure: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    @objc private func runClosure(_ sender: NSMenuItem) { (sender.representedObject as? Closure)?.run() }

    private func action(_ title: String, key: String = "", _ run: @escaping () -> Void) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: #selector(runClosure(_:)), keyEquivalent: key)
        it.target = self
        it.representedObject = Closure(run)
        return it
    }

    private func toggle(_ title: String, _ on: Bool, _ run: @escaping () -> Void) -> NSMenuItem {
        let it = action(title, run)
        it.state = on ? .on : .off
        return it
    }

    private func submenu(_ title: String, _ sub: NSMenu) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        it.submenu = sub
        return it
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// Stable across reconnects, unlike the display ID or the array index.
    var displayUUID: String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return "\(displayID)" }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
