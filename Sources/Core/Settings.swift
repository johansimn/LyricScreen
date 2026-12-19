import AppKit
import SwiftUI

/// Every lyric style. The order is the order shown in the window.
enum StyleID: String, CaseIterable, Identifiable, Sendable {
    case ship, fisheye, visual, fisheyeVisual
    case codestyle, codestyleVisual, branches, web, constellation, typeset, typesetInverted
    case messages, money, map, japanMap, notifications
    case aurora, ink, neon, matrix, vinyl, stardust, prism, rain, orbit, scope
    case liquidGlass, halo, spatial
    case construction, cables, hyperspace, flame, origami, mosaic, djBooth, darts, slime, cereal, stainedGlass, fireworks

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ship: return "Ship"
        case .fisheye: return "Fisheye"
        case .visual: return "Visual"
        case .fisheyeVisual: return "Fisheye Visual"
        case .codestyle: return "Codestyle"
        case .codestyleVisual: return "Codestyle Visual"
        case .branches: return "Branches"
        case .web: return "Web"
        case .constellation: return "Constellation"
        case .messages: return "Messages"
        case .typeset: return "Typeset"
        case .typesetInverted: return "Typeset Inverted"
        case .japanMap: return "Japan 3D"
        case .money: return "Money"
        case .map: return "Map"
        case .notifications: return "Notifications"
        case .aurora: return "Aurora"
        case .ink: return "Ink"
        case .neon: return "Neon"
        case .matrix: return "Departures"
        case .vinyl: return "Vinyl"
        case .stardust: return "Stardust"
        case .prism: return "Prism"
        case .rain: return "Rain"
        case .orbit: return "Orbit"
        case .scope: return "Scope"
        case .liquidGlass: return "Liquid Glass"
        case .halo: return "Halo"
        case .spatial: return "Spatial"
        case .construction: return "Construction"
        case .cables: return "Cables"
        case .hyperspace: return "Hyperspace"
        case .flame: return "Flame"
        case .origami: return "Origami"
        case .mosaic: return "Mosaic"
        case .djBooth: return "DJ Booth"
        case .darts: return "Darts"
        case .slime: return "Slime"
        case .cereal: return "Cereal"
        case .fireworks: return "Fireworks"
        case .stainedGlass: return "Stained Glass"
        }
    }

    var family: String {
        switch self {
        case .ship, .fisheye, .visual, .fisheyeVisual: return "Kinetic Type"
        case .codestyle, .codestyleVisual, .branches, .web, .constellation, .typeset, .typesetInverted: return "Motion Scenes"
        case .messages, .money, .map, .japanMap, .notifications: return "Phone Screens"
        case .aurora, .ink, .neon, .matrix, .vinyl, .stardust, .prism, .rain, .orbit, .scope,
             .liquidGlass, .halo, .spatial: return "Visualizers"
        case .construction, .cables, .hyperspace, .flame, .origami, .mosaic, .djBooth, .darts, .slime, .cereal, .stainedGlass, .fireworks: return "Showpieces"
        }
    }

    var blurb: String {
        switch self {
        case .ship: return "Words land one by one on a wall that drifts in 3D."
        case .fisheye: return "Three words at a time, swelling through a lens."
        case .visual: return "A centred stack with an icon beside every word that has one."
        case .fisheyeVisual: return "Fisheye, with icons."
        case .codestyle: return "The lyric typed out as code under a blinking cursor."
        case .codestyleVisual: return "Codestyle, with icons."
        case .branches: return "A line grows, and each word lights a node on it."
        case .web: return "Each line spun into a web, one strand per word."
        case .constellation: return "Each sung word lights a star at the tip of a growing constellation."
        case .messages: return "The song as a message thread, a bubble per line."
        case .typeset: return "Lyrics build one word at a time in a centered block of type."
        case .typesetInverted: return "Light album-colored type on a dark canvas."
        case .japanMap: return "Follow the lyric route in a dark, three-dimensional city."
        case .money: return "The song as a run of payments, one per line."
        case .map: return "A night walk through the city, with a pin for every lyric line."
        case .notifications: return "Lines arrive as notifications, stacks and widgets."
        case .aurora: return "Northern lights fold over a mountain lake, brighten above every sung word and surge with each new line."
        case .ink: return "Each word blooms as a drop of ink that bleeds into the page."
        case .neon: return "Glass tubes bent into the words, striking on with a flicker as they're sung."
        case .matrix: return "A split-flap board reveals the lyrics beside flights to SNA, LAX, NRT and COK."
        case .vinyl: return "The lyrics ride a record's groove and light as they pass under the needle."
        case .stardust: return "Words condense out of drifting dust and blow away after."
        case .prism: return "Each word waits split into spectrum and converges into white light when sung."
        case .rain: return "Lyrics wiped onto a fogged window while the rain runs down."
        case .orbit: return "The words ride a tilted ring that turns each one to the front as it's sung."
        case .scope: return "An oscilloscope beam sweeps the line and traces every word's waveform."
        case .liquidGlass: return "A liquid-glass lens glides from word to word, magnifying each one as it lights."
        case .halo: return "Living ribbons of coloured light circle each word as it's sung."
        case .spatial: return "Glass word tiles float on a shelf and the sung word lifts into focus."
        case .construction: return "A neon-lit building site where towers rise and window lights draw each word."
        case .cables: return "Lyrics moulded in cable rubber sit in a wall of braided cables that part as each word arrives; sung words glow from inside."
        case .hyperspace: return "Stars stretch into streaks as the ship surges on every word and jumps to hyperspace on each new line."
        case .flame: return "A real fire burns beneath the words; each sung word glows white-hot and the flames flare up under it."
        case .origami: return "Folded paper facets unfold into sculptural words."
        case .mosaic: return "Words are laid in hand-cut tesserae on a gold mosaic wall; the tiles drop into place, gleam as they're sung and fall loose at the end."
        case .djBooth: return "A live DJ booth, club lights and a jumping crowd while the lyrics roll past."
        case .darts: return "A dart lands on the angled board for each word."
        case .slime: return "Words condense out of beads of slime, wobble into shape and run back down in drips."
        case .cereal: return "Letters rise through the milk, float as they’re sung and sink beneath the surface."
        case .fireworks: return "Comets climb over a harbour skyline and burst into each word; it burns like lancework as it's sung, then flares and burns out in embers."
        case .stainedGlass: return "Jewel-glass shards fly in and solder into each word, light pours through as it's sung, then the line cracks and shatters."
        }
    }

    var isMap: Bool { self == .map || self == .japanMap }
    var drawsWithoutLyrics: Bool { self == .japanMap }
}

enum LyricFont: String, CaseIterable, Identifiable, Sendable {
    case sfPro, sfRounded, newYork, helvetica, avenir, futura, didot

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sfPro: return "SF Pro"
        case .sfRounded: return "SF Rounded"
        case .newYork: return "New York"
        case .helvetica: return "Helvetica Neue"
        case .avenir: return "Avenir Next"
        case .futura: return "Futura"
        case .didot: return "Didot"
        }
    }

    func font(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        switch self {
        case .sfPro: return .system(size: size, weight: weight)
        case .sfRounded: return .system(size: size, weight: weight, design: .rounded)
        case .newYork: return .system(size: size, weight: weight, design: .serif)
        case .helvetica: return .custom("Helvetica Neue", size: size).weight(weight)
        case .avenir: return .custom("Avenir Next", size: size).weight(weight)
        case .futura: return .custom("Futura", size: size).weight(weight)
        case .didot: return .custom("Didot", size: size).weight(weight)
        }
    }

    func nsFont(size: CGFloat, weight: NSFont.Weight = .bold) -> NSFont {
        let base: NSFont
        switch self {
        case .sfPro: base = .systemFont(ofSize: size, weight: weight)
        case .sfRounded:
            let f = NSFont.systemFont(ofSize: size, weight: weight)
            base = f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? f
        case .newYork:
            let f = NSFont.systemFont(ofSize: size, weight: weight)
            base = f.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? f
        case .helvetica: base = NSFont(name: "HelveticaNeue-Bold", size: size) ?? .systemFont(ofSize: size, weight: weight)
        case .avenir: base = NSFont(name: "AvenirNext-Bold", size: size) ?? .systemFont(ofSize: size, weight: weight)
        case .futura: base = NSFont(name: "Futura-Bold", size: size) ?? .systemFont(ofSize: size, weight: weight)
        case .didot: base = NSFont(name: "Didot-Bold", size: size) ?? .systemFont(ofSize: size, weight: weight)
        }
        return base
    }
}

/// Frame-rate cap for every stage. The list follows common display refresh rates, with an
/// uncapped option last.
enum FrameRateLimit: String, CaseIterable, Identifiable, Sendable {
    case fps30 = "30"
    case fps60 = "60"
    case fps75 = "75"
    case fps90 = "90"
    case fps100 = "100"
    case fps120 = "120"
    case fps144 = "144"
    case fps165 = "165"
    case fps180 = "180"
    case fps240 = "240"
    case fps360 = "360"
    case fps480 = "480"
    case infinite = "infinite"

    var id: String { rawValue }
    var fps: Float? {
        switch self {
        case .fps30: return 30
        case .fps60: return 60
        case .fps75: return 75
        case .fps90: return 90
        case .fps100: return 100
        case .fps120: return 120
        case .fps144: return 144
        case .fps165: return 165
        case .fps180: return 180
        case .fps240: return 240
        case .fps360: return 360
        case .fps480: return 480
        case .infinite: return nil
        }
    }

    var title: String {
        if let fps { return "\(Int(fps)) fps" }
        return "Infinite"
    }

    var detail: String {
        if let fps {
            return "Cap the stage at \(Int(fps)) fps, up to your display's refresh rate."
        }
        return "Use your display's full refresh rate, with no software cap."
    }
}

/// Resolution target for the live stage and Full Screen Lyrics. Presets set a maximum long edge;
/// Native uses the display's full backing resolution. Previews stay at display resolution.
enum RenderResolution: String, CaseIterable, Identifiable, Sendable {
    case native = "native"
    case p360 = "360p"
    case p480 = "480p"
    case p720 = "720p"
    case p1080 = "1080p"
    case k2 = "2k"
    case k4 = "4k"
    case k5 = "5k"
    case k6 = "6k"
    case k8 = "8k"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .native: return "Display (Native)"
        case .p360: return "360p"
        case .p480: return "480p"
        case .p720: return "720p"
        case .p1080: return "1080p"
        case .k2: return "2K"
        case .k4: return "4K"
        case .k5: return "5K"
        case .k6: return "6K"
        case .k8: return "8K"
        }
    }

    var shortTitle: String { self == .native ? "Native" : title }

    var pixelSize: String? {
        switch self {
        case .native: return nil
        case .p360: return "640 × 360"
        case .p480: return "854 × 480"
        case .p720: return "1280 × 720"
        case .p1080: return "1920 × 1080"
        case .k2: return "2560 × 1440"
        case .k4: return "3840 × 2160"
        case .k5: return "5120 × 2880"
        case .k6: return "6016 × 3384"
        case .k8: return "7680 × 4320"
        }
    }

    /// Pixel long edge for the preset, or nil for Native.
    var longEdge: CGFloat? {
        switch self {
        case .native: return nil
        case .p360: return 640
        case .p480: return 854
        case .p720: return 1280
        case .p1080: return 1920
        case .k2: return 2560
        case .k4: return 3840
        case .k5: return 5120
        case .k6: return 6016
        case .k8: return 7680
        }
    }

    var detail: String {
        if let pixelSize {
            return "Render the live stage at up to \(pixelSize). Higher targets use more GPU memory."
        }
        return "Display (Native): use the display's full native resolution for the live stage."
    }

    /// Scale for ImageRenderer, or 0 for Native (the stage uses the window's backing scale).
    func scale(forLongEdge logicalLongEdge: CGFloat) -> CGFloat {
        guard let longEdge, logicalLongEdge > 0 else { return 0 }
        return min(max(longEdge / logicalLongEdge, 0.05), 8)
    }

    func renderScale(canvas: CGSize, backingScale: CGFloat) -> CGFloat {
        let preset = scale(forLongEdge: max(canvas.width, canvas.height))
        return preset > 0 ? preset : max(backingScale, 1)
    }
}

/// UserDefaults-backed settings, observable from SwiftUI.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    private init() {
        d.register(defaults: [
            "enabled": true,
            "style": StyleID.visual.rawValue,
            "pinned": [StyleID.visual.rawValue, StyleID.messages.rawValue],
            "frameRateLimit": FrameRateLimit.infinite.rawValue,
            "resolution": RenderResolution.native.rawValue,
            "textScale": 1.0,
            "font": LyricFont.sfPro.rawValue,
            "showWhileUnlocked": false,
            "showOnLockScreen": true,
            "keepAwake": true,
            "lockFillScreen": false,
            "audioSync": true,
            "systemAudioConsent": false,
            "generateLyrics": true,
            "hiddenDisplays": [String](),
            "matchAlbum": true,
            "colorMatch": ColorMatch.vibrant.rawValue,
            "textColor": "#FFFFFF",
            "highlightColor": "#FFD60A",
            "secondaryColor": "#8E8E93",
        ])
        load()
    }

    @Published var enabled = true { didSet { d.set(enabled, forKey: "enabled") } }
    @Published var style: StyleID = .visual { didSet { d.set(style.rawValue, forKey: "style") } }
    @Published var frameRateLimit: FrameRateLimit = .infinite { didSet { d.set(frameRateLimit.rawValue, forKey: "frameRateLimit") } }
    @Published var resolution: RenderResolution = .native { didSet { d.set(resolution.rawValue, forKey: "resolution") } }
    @Published var pinned: [StyleID] = [] { didSet { d.set(pinned.map(\.rawValue), forKey: "pinned") } }
    @Published var textScale: Double = 1 { didSet { d.set(textScale, forKey: "textScale") } }
    @Published var font: LyricFont = .sfPro { didSet { d.set(font.rawValue, forKey: "font") } }
    @Published var showWhileUnlocked = false { didSet { d.set(showWhileUnlocked, forKey: "showWhileUnlocked") } }
    /// Show lyrics on the lock screen. Off removes lock-screen windows completely.
    @Published var showOnLockScreen = true { didSet { d.set(showOnLockScreen, forKey: "showOnLockScreen") } }
    @Published var keepAwake = true { didSet { d.set(keepAwake, forKey: "keepAwake") } }
    /// Lock screen: lyrics use the whole screen instead of the band between clock and password.
    @Published var lockFillScreen = false { didSet { d.set(lockFillScreen, forKey: "lockFillScreen") } }
    /// Line the lyrics up with the singing by listening to the player (AudioSync).
    @Published var audioSync = true { didSet { d.set(audioSync, forKey: "audioSync") } }
    /// Explicit choice to let LyricScreen open a system-audio tap. No tap is created before this.
    /// Tied to the executable's fingerprint: an ad-hoc rebuilt app must ask the user again instead
    /// of opening a tap by itself and making macOS show another permission prompt.
    @Published var systemAudioConsent = false {
        didSet {
            d.set(systemAudioConsent, forKey: "systemAudioConsent")
            if systemAudioConsent { d.set(Self.executableFingerprint, forKey: "systemAudioBuild") }
        }
    }

    private static var executableFingerprint: String {
        let url = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments.first ?? "")
        let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let stamp = v?.contentModificationDate?.timeIntervalSince1970 ?? 0
        return "\(v?.fileSize ?? 0):\(stamp)"
    }
    @Published var generateLyrics = true { didSet { d.set(generateLyrics, forKey: "generateLyrics") } }
    /// Displays (by UUID string) the lyrics are switched off on. Everything else shows them.
    @Published var hiddenDisplays: [String] = [] { didSet { d.set(hiddenDisplays, forKey: "hiddenDisplays") } }
    @Published var matchAlbum = true { didSet { d.set(matchAlbum, forKey: "matchAlbum") } }
    @Published var colorMatch: ColorMatch = .vibrant { didSet { d.set(colorMatch.rawValue, forKey: "colorMatch") } }
    @Published var textColor = Color.white { didSet { d.set(textColor.hex, forKey: "textColor") } }
    @Published var highlightColor = Color.yellow { didSet { d.set(highlightColor.hex, forKey: "highlightColor") } }
    @Published var secondaryColor = Color.gray { didSet { d.set(secondaryColor.hex, forKey: "secondaryColor") } }

    private func load() {
        enabled = d.bool(forKey: "enabled")
        // Kintsugi was replaced by Cereal: carry a saved choice over instead of resetting it.
        let rawStyle = d.string(forKey: "style") ?? ""
        style = rawStyle == "kintsugi" ? .cereal : (StyleID(rawValue: rawStyle) ?? .visual)
        frameRateLimit = FrameRateLimit(rawValue: d.string(forKey: "frameRateLimit") ?? "") ?? .infinite
        resolution = RenderResolution(rawValue: d.string(forKey: "resolution") ?? "") ?? .native
        pinned = (d.stringArray(forKey: "pinned") ?? []).compactMap { $0 == "kintsugi" ? .cereal : StyleID(rawValue: $0) }
        textScale = d.double(forKey: "textScale")
        font = LyricFont(rawValue: d.string(forKey: "font") ?? "") ?? .sfPro
        showWhileUnlocked = d.bool(forKey: "showWhileUnlocked")
        showOnLockScreen = d.bool(forKey: "showOnLockScreen")
        lockFillScreen = d.bool(forKey: "lockFillScreen")
        audioSync = d.bool(forKey: "audioSync")
        let consentedBuild = d.string(forKey: "systemAudioBuild")
        systemAudioConsent = d.bool(forKey: "systemAudioConsent") && consentedBuild == Self.executableFingerprint
        generateLyrics = d.bool(forKey: "generateLyrics")
        keepAwake = d.bool(forKey: "keepAwake")
        hiddenDisplays = d.stringArray(forKey: "hiddenDisplays") ?? []
        matchAlbum = d.bool(forKey: "matchAlbum")
        colorMatch = ColorMatch(rawValue: d.string(forKey: "colorMatch") ?? "") ?? .vibrant
        textColor = Color(hex: d.string(forKey: "textColor") ?? "") ?? .white
        highlightColor = Color(hex: d.string(forKey: "highlightColor") ?? "") ?? .yellow
        secondaryColor = Color(hex: d.string(forKey: "secondaryColor") ?? "") ?? .gray
    }

    func resetColors() {
        textColor = Color(hex: "#FFFFFF")!
        highlightColor = Color(hex: "#FFD60A")!
        secondaryColor = Color(hex: "#8E8E93")!
    }

    func togglePin(_ s: StyleID) {
        if let i = pinned.firstIndex(of: s) { pinned.remove(at: i) } else { pinned.append(s) }
    }
}

extension Color {
    init?(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
