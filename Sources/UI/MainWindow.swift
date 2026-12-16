import AppKit
import SwiftUI

/// Opens and closes the settings window. The Dock icon shows only while it is open.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var clock: PreviewClock?
    private let lockScreenAvailable: Bool

    init(lockScreenAvailable: Bool) {
        self.lockScreenAvailable = lockScreenAvailable
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = .black
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.fullScreenPrimary]     // the green button takes the window full screen
            w.contentMinSize = NSSize(width: 1180, height: 780)
            w.delegate = self
            // One display link drives every preview in the window (see PreviewClock).
            let clock = PreviewClock()
            let host = NSHostingView(rootView: MainView(lockScreenAvailable: lockScreenAvailable, clock: clock))
            w.contentView = host
            clock.attach(to: host)
            w.center()
            w.setFrameAutosaveName("LyricScreenMain")
            window = w
            self.clock = clock
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        updateVisibility()
    }

    /// Previews animate only while some of the window can be seen: not when it is covered,
    /// miniaturized, on another Space, the app is hidden or the display sleeps.
    private func updateVisibility() {
        guard let window else { return }
        clock?.setWindowVisible(window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible))
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { updateVisibility() }
    func windowDidMiniaturize(_ notification: Notification) { updateVisibility() }
    func windowDidDeminiaturize(_ notification: Notification) { updateVisibility() }

    func windowWillClose(_ notification: Notification) {
        // Stay a regular app while Full Screen Lyrics is up (Dock, Cmd-Tab, its keys).
        if !FullScreenController.shared.isOpen { NSApp.setActivationPolicy(.accessory) }
        clock?.stop()
        clock = nil
        // Drop the SwiftUI tree so the previews stop rendering entirely.
        window?.contentView = nil
        window = nil
    }
}

struct MainView: View {
    let lockScreenAvailable: Bool
    let clock: PreviewClock
    @ObservedObject private var s = AppSettings.shared
    @ObservedObject private var generator = LyricsGenerator.shared
    @State private var browsing: StyleID = AppSettings.shared.style
    @State private var panel: TopPanel?
    @AppStorage("onboarded") private var onboarded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    // Grows with the window, so a full-screen window gets a big stage.
                    stage.frame(height: max(500, (geo.size.height * 0.62).rounded()))
                    grid.padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 32)
                }
            }
            .scrollIndicators(.never)
        }
        .background(Color.black)
        .overlay { if !onboarded { Onboarding(done: { onboarded = true }) } }
        .preferredColorScheme(.dark)
        .frame(minWidth: 1180, minHeight: 780)
        .environment(\.previewClock, clock)
        .onChange(of: panel == .lyrics || generator.isListeningToOtherApp, initial: true) { _, listening in
            clock.setSuspended(listening)
        }
    }

    // MARK: Stage

    private var stage: some View {
        ZStack {
            ZStack {
                WindowBackdrop(style: browsing)
                    .id(browsing)
                    .transition(.opacity)
            }
            .animation(reduceMotion ? nil : InterfaceMotion.change, value: browsing)
            StylePreview(style: browsing)
                .padding(.top, 58).padding(.bottom, 104)
            VStack { topBar; Spacer() }
            HStack {
                chevron("chevron.left") { step(-1) }
                Spacer()
                chevron("chevron.right") { step(1) }
            }
            .padding(.horizontal, 10)
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    header
                    Spacer()
                    dots
                }
                .padding(.horizontal, 32).padding(.bottom, 24)
            }
            if let panel {
                VStack {
                    HStack {
                        Spacer()
                        panelView(panel)
                        Spacer()
                    }
                    .padding(.top, 62)
                    Spacer()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .clipped()
        .animation(reduceMotion ? nil : InterfaceMotion.change, value: panel)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(browsing.family.uppercased()).font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(.white.opacity(0.6))
            Text(browsing.title).font(.system(size: 40, weight: .semibold, design: .serif))
            Text(browsing.blurb).font(.callout).foregroundStyle(.white.opacity(0.75))
            HStack(spacing: 10) {
                Button { s.style = browsing } label: {
                    Text(s.style == browsing ? "Selected" : "Select")
                        .font(.callout.weight(.semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(s.style == browsing)
                Button { s.togglePin(browsing) } label: {
                    Image(systemName: s.pinned.contains(browsing) ? "pin.fill" : "pin")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.black)
                        .frame(width: 34, height: 34).background(.white, in: Circle())
                }
                .buttonStyle(.plain)
                .help(s.pinned.contains(browsing) ? "Unpin from the menu bar" : "Pin to the menu bar")
                Button { FullScreenController.shared.open(style: browsing) } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.black)
                        .frame(width: 34, height: 34).background(.white, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut("f", modifiers: [.control, .command])
                .help("Full Screen Lyrics (⌃⌘F)")
            }
            .padding(.top, 6)
        }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(StyleID.allCases) { id in
                Circle().fill(.white.opacity(id == browsing ? 1 : 0.3)).frame(width: 6, height: 6)
                    .onTapGesture { browsing = id }
            }
        }
    }

    private func chevron(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 26, weight: .light)).foregroundStyle(.white.opacity(0.7))
                .frame(width: 44, height: 120).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func step(_ d: Int) {
        let all = StyleID.allCases
        let i = all.firstIndex(of: browsing) ?? 0
        browsing = all[(i + d + all.count) % all.count]
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack {
            Spacer().frame(width: 80)   // traffic lights
            Spacer()
            HStack(spacing: 2) {
                ForEach(TopPanel.allCases) { p in
                    Button { panel = panel == p ? nil : p } label: {
                        Text(p.rawValue).font(.callout.weight(.medium))
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(panel == p ? Color.white.opacity(0.18) : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(.ultraThinMaterial, in: Capsule())
            Spacer()
            PlayerDots()
        }
        .padding(.horizontal, 16).padding(.top, 12)
    }

    @ViewBuilder private func panelView(_ p: TopPanel) -> some View {
        switch p {
        case .size: SizePanel()
        case .font: FontPanel()
        case .lockScreen: LockScreenPanel(lockScreenAvailable: lockScreenAvailable)
        case .colors: ColorsPanel()
        case .lyrics: LiveLyricsPanel()
        case .frameRate: FrameRatePanel()
        }
    }

    // MARK: All styles

    private var grid: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("All styles").font(.title2.weight(.semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
                ForEach(Array(StyleID.allCases.enumerated()), id: \.element) { i, id in
                    tile(id, index: i)
                }
            }
        }
    }

    private func tile(_ id: StyleID, index: Int) -> some View {
        Button { browsing = id } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    WindowBackdrop(style: id)
                    // Tiles: 30 fps at most, spread over the display's frames, only while on screen.
                    StylePreview(style: id, maxFPS: PreviewDebug.tileFPS ?? 30, stagger: index)
                    if s.pinned.contains(id) {
                        Image(systemName: "pin.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 22, height: 22).background(.white, in: Circle()).padding(8)
                    }
                }
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(id == browsing ? Color.white : (id == s.style ? Color.white.opacity(0.4) : .clear), lineWidth: 2))
                HStack(spacing: 6) {
                    Text(id.title).font(.callout.weight(.medium))
                    if id == s.style { Text("On lock screen").font(.caption2).foregroundStyle(.secondary) }
                }
            }
        }
        .buttonStyle(.plain)
    }
}
