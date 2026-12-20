import AuthenticationServices
import CoreText
import CryptoKit
import Flutter
import AVFoundation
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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LyricScreenAppleAssets") {
      AppleAssetsBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LyricScreenSpotify") {
      SpotifyBridge.register(with: registrar)
    }
  }
}

/// Answers lyricscreen/spotify: Spotify's sign-in sheet (PKCE) and the refresh token, kept in this
/// iPhone's Keychain. Everything else (tokens, what's playing, controls) is plain Web API calls
/// made from Dart.
final class SpotifyBridge: NSObject, ASWebAuthenticationPresentationContextProviding {
  private static var shared: SpotifyBridge?
  private var session: ASWebAuthenticationSession?
  private static let account = "spotify-refresh-token"
  private static let service = "LyricScreen"

  static func register(with registrar: FlutterPluginRegistrar) {
    let bridge = SpotifyBridge()
    shared = bridge
    let channel = FlutterMethodChannel(name: "lyricscreen/spotify", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in bridge.handle(call, result: result) }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "authorize":
      guard let args = call.arguments as? [String: Any],
        let clientId = args["clientId"] as? String,
        let redirect = args["redirectUri"] as? String,
        let scopes = args["scopes"] as? String,
        let scheme = URL(string: redirect)?.scheme
      else {
        result(FlutterError(code: "args", message: "Missing Spotify settings", details: nil))
        return
      }
      authorize(clientId: clientId, redirect: redirect, scheme: scheme, scopes: scopes, result: result)
    case "loadToken":
      result(Self.keychainRead())
    case "saveToken":
      Self.keychainWrite((call.arguments as? String) ?? "")
      result(nil)
    case "deleteToken":
      Self.keychainDelete()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func authorize(clientId: String, redirect: String, scheme: String, scopes: String, result: @escaping FlutterResult) {
    let verifier = Self.randomVerifier()
    let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL()
    var parts = URLComponents(string: "https://accounts.spotify.com/authorize")!
    parts.queryItems = [
      URLQueryItem(name: "client_id", value: clientId),
      URLQueryItem(name: "response_type", value: "code"),
      URLQueryItem(name: "redirect_uri", value: redirect),
      URLQueryItem(name: "code_challenge_method", value: "S256"),
      URLQueryItem(name: "code_challenge", value: challenge),
      URLQueryItem(name: "scope", value: scopes),
    ]
    guard let url = parts.url else {
      result(FlutterError(code: "url", message: "Bad sign-in address", details: nil))
      return
    }
    let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { [weak self] callback, error in
      self?.session = nil
      DispatchQueue.main.async {
        if let error {
          // The user closing the sheet is not a failure worth reporting.
          let cancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
          result(FlutterError(code: cancelled ? "cancelled" : "failed", message: error.localizedDescription, details: nil))
          return
        }
        let items = callback.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        if let code = items.first(where: { $0.name == "code" })?.value {
          result(["code": code, "verifier": verifier])
        } else {
          let reason = items.first(where: { $0.name == "error" })?.value ?? "no code"
          result(FlutterError(code: "denied", message: reason, details: nil))
        }
      }
    }
    session.presentationContextProvider = self
    session.prefersEphemeralWebBrowserSession = false
    self.session = session
    if !session.start() {
      self.session = nil
      result(FlutterError(code: "start", message: "Couldn't open Spotify sign-in", details: nil))
    }
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
  }

  private static func randomVerifier() -> String {
    let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    var bytes = [UInt8](repeating: 0, count: 64)
    _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    return String(bytes.map { chars[Int($0) % chars.count] })
  }

  private static var query: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
  }

  private static func keychainRead() -> String? {
    var q = query
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var out: AnyObject?
    guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private static func keychainWrite(_ value: String) {
    keychainDelete()
    var q = query
    q[kSecValueData as String] = Data(value.utf8)
    q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    SecItemAdd(q as CFDictionary, nil)
  }

  private static func keychainDelete() {
    SecItemDelete(query as CFDictionary)
  }
}

private extension Data {
  func base64URL() -> String {
    base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }
}

/// Answers lyricscreen/apple_assets: Apple's own fonts and SF Symbols, read from this iPhone while
/// the app runs. They can't ship inside the app, but every iPhone has them, so the phone draws the
/// same SF Rounded, New York, SF Mono and symbols as the Mac.
final class AppleAssetsBridge: NSObject {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "lyricscreen/apple_assets", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "systemFont":
        let design = (call.arguments as? String) ?? ""
        DispatchQueue.global(qos: .userInitiated).async {
          let data = AppleAssetsBridge.fontData(design: design)
          DispatchQueue.main.async { result(data.map { FlutterStandardTypedData(bytes: $0) }) }
        }
      case "symbol":
        guard let args = call.arguments as? [String: Any], let name = args["name"] as? String else {
          result(nil)
          return
        }
        let size = (args["size"] as? Double) ?? 64
        let weight = (args["weight"] as? Int) ?? 400
        let scale = (args["scale"] as? Double) ?? 3
        let hierarchical = (args["hierarchical"] as? Bool) ?? true
        result(AppleAssetsBridge.symbol(name, size: size, weight: weight, scale: scale, hierarchical: hierarchical))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// The system font in one of its designs (rounded, serif = New York, monospaced = SF Mono),
  /// rebuilt as a single-face font file from its own tables so Flutter can load it. Variable fonts
  /// keep their axes, so every weight still works.
  static func fontData(design: String) -> Data? {
    let systemDesign: UIFontDescriptor.SystemDesign
    switch design {
    case "rounded": systemDesign = .rounded
    case "serif": systemDesign = .serif
    case "monospaced": systemDesign = .monospaced
    default: return nil
    }
    guard let descriptor = UIFont.systemFont(ofSize: 17).fontDescriptor.withDesign(systemDesign) else { return nil }
    let font = UIFont(descriptor: descriptor, size: 17) as CTFont
    // The array holds the tags themselves, not objects, so it can't be bridged to a Swift array.
    guard let tagArray = CTFontCopyAvailableTables(font, []) else { return nil }
    var tables: [(tag: UInt32, data: Data)] = []
    for i in 0..<CFArrayGetCount(tagArray) {
      let tag = CTFontTableTag(truncatingIfNeeded: UInt(bitPattern: CFArrayGetValueAtIndex(tagArray, i)))
      if let table = CTFontCopyTable(font, tag, []) as Data? { tables.append((tag, table)) }
    }
    tables.sort { $0.tag < $1.tag }
    guard tables.contains(where: { $0.tag == 0x676C_7966 || $0.tag == 0x4346_4620 || $0.tag == 0x4346_4632 }) else {
      return nil  // no glyf, CFF or CFF2 outlines: not a font Flutter can draw
    }
    let cff = tables.contains { $0.tag == 0x4346_4620 || $0.tag == 0x4346_4632 }
    var out = Data()
    func u16(_ v: Int) { out.append(contentsOf: [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]) }
    func u32(_ v: UInt32) { out.append(contentsOf: [UInt8(v >> 24), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]) }
    let count = tables.count
    var power = 1, log2 = 0
    while power * 2 <= count { power *= 2; log2 += 1 }
    u32(cff ? 0x4F54_544F : 0x0001_0000)
    u16(count); u16(power * 16); u16(log2); u16(count * 16 - power * 16)
    var offset = 12 + 16 * count
    for t in tables {
      u32(t.tag); u32(checksum(t.data)); u32(UInt32(offset)); u32(UInt32(t.data.count))
      offset += (t.data.count + 3) & ~3
    }
    for t in tables {
      out.append(t.data)
      let pad = ((t.data.count + 3) & ~3) - t.data.count
      if pad > 0 { out.append(Data(count: pad)) }
    }
    return out
  }

  private static func checksum(_ data: Data) -> UInt32 {
    var sum: UInt32 = 0
    data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
      let bytes = raw.bindMemory(to: UInt8.self)
      var i = 0
      while i < bytes.count {
        var word: UInt32 = 0
        for k in 0..<4 { word = (word << 8) | UInt32(i + k < bytes.count ? bytes[i + k] : 0) }
        sum = sum &+ word
        i += 4
      }
    }
    return sum
  }

  /// An SF Symbol drawn white, with its hierarchical layers (secondary parts lighter) or in one flat
  /// colour, as a PNG that Flutter tints any colour. Size is in points; scale is pixels per point.
  static func symbol(_ name: String, size: Double, weight: Int, scale: Double, hierarchical: Bool) -> [String: Any]? {
    let w: UIImage.SymbolWeight
    switch weight {
    case ..<150: w = .ultraLight
    case ..<250: w = .thin
    case ..<350: w = .light
    case ..<450: w = .regular
    case ..<550: w = .medium
    case ..<650: w = .semibold
    case ..<750: w = .bold
    case ..<850: w = .heavy
    default: w = .black
    }
    let base = UIImage.SymbolConfiguration(pointSize: CGFloat(size), weight: w)
    let config = hierarchical ? base.applying(UIImage.SymbolConfiguration(hierarchicalColor: .white)) : base
    guard var image = UIImage(systemName: name, withConfiguration: config) else { return nil }
    if !hierarchical { image = image.withTintColor(.white, renderingMode: .alwaysOriginal) }
    let format = UIGraphicsImageRendererFormat()
    format.scale = CGFloat(scale)
    format.opaque = false
    let png = UIGraphicsImageRenderer(size: image.size, format: format).pngData { _ in
      image.draw(at: .zero)
    }
    return [
      "png": FlutterStandardTypedData(bytes: png),
      "width": Double(image.size.width),
      "height": Double(image.size.height),
      "baseline": Double(image.baselineOffsetFromBottom ?? 0),
    ]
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
    // The audio route's delay (AirPods ~0.15-0.25 s), so lyrics match what's heard (the Mac's
    // OutputLatency). Pushed again whenever the route changes.
    let route = FlutterMethodChannel(name: "lyricscreen/audio_route", binaryMessenger: registrar.messenger())
    route.setMethodCallHandler { call, result in
      switch call.method {
      case "outputLatency": result(NowPlayingBridge.outputLatency())
      default: result(FlutterMethodNotImplemented)
      }
    }
    NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { _ in
      route.invokeMethod("changed", arguments: NowPlayingBridge.outputLatency())
    }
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

  /// Seconds from the mixer to the listener's ears on the current route: the route's output
  /// latency plus one IO buffer. An ambient, mixing session reads it without interrupting the
  /// Music app or Spotify.
  static func outputLatency() -> Double {
    let session = AVAudioSession.sharedInstance()
    if session.category != .ambient {
      try? session.setCategory(.ambient, options: [.mixWithOthers])
    }
    try? session.setActive(true, options: [])
    let seconds = session.outputLatency + session.ioBufferDuration
    return seconds.isFinite ? min(max(seconds, 0), 0.6) : 0
  }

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
