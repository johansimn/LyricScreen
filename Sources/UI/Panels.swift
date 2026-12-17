import SwiftUI

enum TopPanel: String, CaseIterable, Identifiable {
    case size = "Size", font = "Font", lockScreen = "Lock Screen", colors = "Colors", lyrics = "Live Lyrics", frameRate = "Performance"
    var id: String { rawValue }
}

/// A frosted rounded card that floats over the stage.
struct PanelCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(18)
            .frame(width: 320, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.12)))
            .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
    }
}

struct SizePanel: View {
    @ObservedObject var s = AppSettings.shared
    var body: some View {
        PanelCard {
            Text("Text Size").font(.headline)
            HStack(spacing: 10) {
                Text("A").font(.system(size: 12, weight: .semibold))
                Slider(value: $s.textScale, in: 0.5...1.5)
                Text("A").font(.system(size: 20, weight: .semibold))
            }
            HStack {
                Text("\(Int((s.textScale * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { s.textScale = 1 }.disabled(abs(s.textScale - 1) < 0.005)
            }
        }
    }
}

struct FontPanel: View {
    @ObservedObject var s = AppSettings.shared
    var body: some View {
        PanelCard {
            Text("Font").font(.headline)
            VStack(spacing: 2) {
                ForEach(LyricFont.allCases) { f in
                    Button { s.font = f } label: {
                        HStack {
                            Text(f.title).font(f.font(size: 15, weight: .semibold))
                            Spacer()
                            if s.font == f { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(s.font == f ? Color.white.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Phone-screen styles always use the system font.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct FrameRatePanel: View {
    @ObservedObject var s = AppSettings.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 4)

    var body: some View {
        PanelCard {
            Text("Performance").font(.headline)
            Text("Frame rate").font(.subheadline.weight(.semibold))
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(FrameRateLimit.allCases) { rate in
                    presetButton(rate.title, selected: s.frameRateLimit == rate) { s.frameRateLimit = rate }
                }
            }
            Text(s.frameRateLimit.detail).font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Resolution").font(.subheadline.weight(.semibold))
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(RenderResolution.allCases) { resolution in
                    presetButton(resolution.title, selected: s.resolution == resolution) { s.resolution = resolution }
                }
            }
            Text(s.resolution.detail).font(.caption).foregroundStyle(.secondary)
            Text("Infinite uses your display's full refresh rate. Previews stay native.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func presetButton(_ title: String, selected: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 2) {
                Text(title).lineLimit(1).minimumScaleFactor(0.5)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                }
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6).padding(.vertical, 5)
            .background(selected ? Color.white.opacity(0.14) : Color.white.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct LockScreenPanel: View {
    @ObservedObject var s = AppSettings.shared
    let lockScreenAvailable: Bool
    var body: some View {
        PanelCard {
            Text("Lock Screen").font(.headline)
            Toggle(isOn: $s.showOnLockScreen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show lyrics on the lock screen")
                    Text("Off removes the lock-screen overlay completely.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $s.showWhileUnlocked) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show lyrics while unlocked")
                    Text("Off keeps them on the lock screen only.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $s.keepAwake) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep the screen awake")
                    Text("Only while music plays.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $s.lockFillScreen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Use the whole screen")
                    Text("Lyrics fill the lock screen, around the clock and password field.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            Text("Show on").font(.subheadline.weight(.semibold))
            ForEach(NSScreen.screens, id: \.displayUUID) { screen in
                let id = screen.displayUUID
                Toggle(screen.localizedName, isOn: Binding(
                    get: { !s.hiddenDisplays.contains(id) },
                    set: { on in
                        if on { s.hiddenDisplays.removeAll { $0 == id } } else if !s.hiddenDisplays.contains(id) { s.hiddenDisplays.append(id) }
                    }))
            }
            if !lockScreenAvailable {
                Text("This version of macOS doesn't let LyricScreen draw on the lock screen; lyrics can still show while unlocked.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .toggleStyle(.switch)
    }
}

struct ColorsPanel: View {
    @ObservedObject var s = AppSettings.shared
    var body: some View {
        PanelCard {
            Text("Colors").font(.headline)
            Toggle(isOn: $s.matchAlbum) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Match the album cover")
                    Text("Use cover colors for backgrounds and lyrics, in the window and live. Pick Manual to use your own colors in every style. Color match follows BeatBorder. Maps keep their navigation palette.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            if s.matchAlbum {
                Picker("Color match", selection: $s.colorMatch) {
                    ForEach(ColorMatch.allCases) { Text($0.shortTitle).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(s.colorMatch.detail).font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            Text(s.matchAlbum && s.colorMatch == .manual ? "Manual colors (active)" : "Manual colors")
                .font(.subheadline.weight(.semibold))
            Text("Used when Color match is Manual or album matching is off.")
                .font(.caption).foregroundStyle(.secondary)
            ColorPicker("Lyric text", selection: $s.textColor, supportsOpacity: false)
            QuickColorPresets(selection: $s.textColor)
            ColorPicker("Highlight", selection: $s.highlightColor, supportsOpacity: false)
            QuickColorPresets(selection: $s.highlightColor)
            ColorPicker("Secondary text", selection: $s.secondaryColor, supportsOpacity: false)
            QuickColorPresets(selection: $s.secondaryColor)
            Button("Reset Colors") { s.resetColors() }
        }
    }
}

/// Pure white and pure black presets for a manual lyric color.
private struct QuickColorPresets: View {
    @Binding var selection: Color

    var body: some View {
        HStack(spacing: 7) {
            Text("Presets").font(.caption).foregroundStyle(.secondary)
            presetButton("Pure White", fill: .white, border: .black.opacity(0.35), hex: "#FFFFFF")
            presetButton("Pure Black", fill: .black, border: .white.opacity(0.45), hex: "#000000")
            Spacer()
        }
    }

    private func presetButton(_ title: String, fill: Color, border: Color, hex: String) -> some View {
        Button {
            if let color = Color(hex: hex) { selection = color }
        } label: {
            Circle()
                .fill(fill)
                .frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help("\(title) (\(hex))")
        .accessibilityLabel(title)
    }
}

struct LiveLyricsPanel: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var generator = LyricsGenerator.shared
    @ObservedObject private var player = NowPlaying.shared
    @State private var apps: [GenAudioApps.App] = []

    var body: some View {
        PanelCard {
            Toggle("Generate missing lyrics on this Mac", isOn: $settings.generateLyrics)
                .toggleStyle(.switch)
            Text("For Spotify and Apple Music. A first play can lag while words are recognized. Completed tracks are saved for replay.")
                .font(.caption).foregroundStyle(.secondary)
            if settings.generateLyrics && !settings.systemAudioConsent {
                Text("System audio stays off until you allow it.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Allow System Audio…") { settings.systemAudioConsent = true }
            }
            Divider()
            if let app = generator.otherApp {
                if case .generating(let status) = player.lyricsState {
                    Text(status).font(.subheadline.weight(.medium))
                } else {
                    Text("Listening to \(app.name)").font(.subheadline.weight(.medium))
                }
                Button("Stop Listening") { generator.stop() }
            } else if apps.isEmpty {
                Text("Play audio in a browser or another app, then check again.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Check Apps Again", action: refresh)
            } else {
                Text("Listen to another app").font(.subheadline.weight(.medium))
                ForEach(apps) { app in
                    Button(app.name) { generator.listen(to: app) }
                }
                Text("Lyrics from these apps are shown live and discarded when you stop.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        apps = GenAudioApps.producingAudio().filter { source in
            !PlayerKind.allCases.contains { $0.bundleID == source.bundleID }
        }
    }
}
