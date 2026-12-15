import AppKit
import SwiftUI

/// First launch: what LyricScreen does, connect a player, then pick a style in the window.
struct Onboarding: View {
    let done: () -> Void
    @State private var step = 0
    @ObservedObject private var np = NowPlaying.shared

    var body: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            VStack(spacing: 22) {
                switch step {
                case 0: intro
                case 1: connect
                default: finish
                }
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(.white.opacity(i == step ? 1 : 0.3)).frame(width: i == step ? 18 : 6, height: 6)
                    }
                }
            }
            .padding(34)
            .frame(width: 620)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .animation(.spring(duration: 0.35), value: step)
        }
    }

    private var intro: some View {
        VStack(spacing: 16) {
            ZStack {
                WindowBackdrop(style: .visual)
                StylePreview(style: .visual)
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text("Lyrics across your screen").font(.system(size: 28, weight: .semibold, design: .serif))
            Text("LyricScreen shows the words of whatever plays in Spotify or Apple Music in full-screen mode or over your lock screen, lighting each word as it's sung.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Continue") { step = 1 }.buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private var connect: some View {
        VStack(spacing: 16) {
            Text("Connect your player").font(.system(size: 28, weight: .semibold, design: .serif))
            Text("LyricScreen reads the song and its playback position. macOS will ask once for each player; nothing else is read.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            HStack(spacing: 14) {
                ForEach(PlayerKind.allCases) { kind in connectButton(kind) }
            }
            Button("Continue") { step = 2 }.buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private func connectButton(_ kind: PlayerKind) -> some View {
        let s = np.status[kind] ?? .init()
        let installed = playerInstalled(kind)
        return Button {
            if s.running { np.requestPermission(kind) } else { openPlayer(kind) }
        } label: {
            VStack(spacing: 8) {
                if let icon = playerIcon(kind) { Image(nsImage: icon).resizable().frame(width: 48, height: 48) }
                Text(kind.title).font(.headline)
                Text(!installed ? "Not installed" : s.accessDenied ? "Access turned down" : !s.running ? "Open \(kind.title)" : s.track != nil ? "Connected" : "Connect")
                    .font(.caption).foregroundStyle(s.track != nil ? .green : .secondary)
            }
            .frame(width: 180, height: 130)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(!installed)
    }

    private var finish: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill").font(.system(size: 40, weight: .semibold))
            Text("Press play, and enjoy the show").font(.system(size: 28, weight: .semibold, design: .serif))
            Text("Pick a style below, start a song, and click Full Screen — or press Control-Command-Q for lock screen mode. LyricScreen stays in the menu bar after you close this window.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Pick a Style") { done() }.buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private func openPlayer(_ kind: PlayerKind) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: kind.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
