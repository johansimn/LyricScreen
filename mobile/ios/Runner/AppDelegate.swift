import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LyricScreenNowPlaying") {
      NowPlayingBridge.register(with: registrar)
    }
  }
}

/// Answers LyricScreen's platform channels on iPhone and iPad:
/// - lyricscreen/now_playing follows the Music app (iOS shares no other app's player; the Mac app
///   reads Spotify and Apple Music).
/// - lyricscreen/window keeps the screen awake while music plays.
final class NowPlayingBridge: NSObject {
  private static var shared: NowPlayingBridge?
  private let player = MPMusicPlayerController.systemMusicPlayer

  static func register(with registrar: FlutterPluginRegistrar) {
    let bridge = NowPlayingBridge()
    shared = bridge
    let channel = FlutterMethodChannel(name: "lyricscreen/now_playing", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in bridge.handle(call, result: result) }
    let window = FlutterMethodChannel(name: "lyricscreen/window", binaryMessenger: registrar.messenger())
    window.setMethodCallHandler { call, result in
      switch call.method {
      case "keepAwake":
        UIApplication.shared.isIdleTimerDisabled = (call.arguments as? Bool) ?? false
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private var authorized: Bool { MPMediaLibrary.authorizationStatus() == .authorized }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "read":
      result(read())
    case "artwork":
      result(artwork())
    case "access":
      result(authorized ? "granted" : "needed")
    case "requestAccess":
      switch MPMediaLibrary.authorizationStatus() {
      case .notDetermined:
        MPMediaLibrary.requestAuthorization { _ in DispatchQueue.main.async { result(nil) } }
      case .authorized:
        result(nil)
      default:
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
        result(nil)
      }
    case "playPause":
      if authorized {
        if player.playbackState == .playing { player.pause() } else { player.play() }
      }
      result(nil)
    case "next":
      if authorized { player.skipToNextItem() }
      result(nil)
    case "previous":
      if authorized { player.skipToPreviousItem() }
      result(nil)
    case "seek":
      if authorized { player.currentPlaybackTime = (call.arguments as? Double) ?? 0 }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func read() -> [String: Any]? {
    guard authorized, let item = player.nowPlayingItem else { return nil }
    let title = item.title ?? ""
    guard !title.isEmpty else { return nil }
    let position = player.currentPlaybackTime
    return [
      "app": "Apple Music",
      "title": title,
      "artist": item.artist ?? item.albumArtist ?? "",
      "album": item.albumTitle ?? "",
      "duration": max(0, item.playbackDuration),
      "position": position.isFinite ? max(0, position) : 0,
      "playing": player.playbackState == .playing,
    ]
  }

  private func artwork() -> FlutterStandardTypedData? {
    guard authorized, let art = player.nowPlayingItem?.artwork,
      let image = art.image(at: CGSize(width: 512, height: 512)),
      let data = image.jpegData(compressionQuality: 0.9)
    else { return nil }
    return FlutterStandardTypedData(bytes: data)
  }
}
