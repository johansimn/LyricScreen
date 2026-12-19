import 'package:flutter/foundation.dart';

/// The 40 LyricScreen styles, their families, descriptions and signature backdrops.
/// Kept in the same order and wording as the macOS `StyleID` and `StagePreview.backdrop`.
enum StyleFamily {
  kineticType('Kinetic Type'),
  motionScenes('Motion Scenes'),
  phoneScreens('Phone Screens'),
  visualizers('Visualizers'),
  showpieces('Showpieces');

  const StyleFamily(this.title);
  final String title;
}

enum StyleID {
  ship('Ship', StyleFamily.kineticType, "Words land one by one on a wall that drifts in 3D.", ['#0B1B33', '#0E4A5C', '#E07A3A']),
  fisheye('Fisheye', StyleFamily.kineticType, "Three words at a time, swelling through a lens.", ['#1A0B2E', '#4B1260', '#D9468F']),
  visual('Visual', StyleFamily.kineticType, "A centred stack with an icon beside every word that has one.", ['#14141C', '#2B2A55', '#F2B54A']),
  fisheyeVisual('Fisheye Visual', StyleFamily.kineticType, "Fisheye, with icons.", ['#0D0B26', '#3A1E73', '#8F7BFF']),
  codestyle('Codestyle', StyleFamily.motionScenes, "The lyric typed out as code under a blinking cursor.", ['#07090F', '#121A2C', '#E5484D']),
  codestyleVisual('Codestyle Visual', StyleFamily.motionScenes, "Codestyle, with icons.", ['#07090F', '#0F2430', '#2FC7B4']),
  branches('Branches', StyleFamily.motionScenes, "A line grows, and each word lights a node on it.", ['#06170F', '#0F3B27', '#7BE0AE']),
  web('Web', StyleFamily.motionScenes, "Each line spun into a web, one strand per word.", ['#1A1009', '#4A2A12', '#F0A33A']),
  constellation('Constellation', StyleFamily.motionScenes, "Each sung word lights a star at the tip of a growing constellation.", ['#080A22', '#251B5A', '#A98BFF']),
  typeset('Typeset', StyleFamily.motionScenes, "Lyrics build one word at a time in a centered block of type.", ['#FBFAF7', '#EDE8DF', '#FDFCFA']),
  typesetInverted('Typeset Inverted', StyleFamily.motionScenes, "Light album-colored type on a dark canvas.", ['#121318', '#22242B', '#373A47']),
  messages('Messages', StyleFamily.phoneScreens, "The song as a message thread, a bubble per line.", ['#06122E', '#0E3B8C', '#3B8BFF']),
  money('Money', StyleFamily.phoneScreens, "The song as a run of payments, one per line.", ['#05170D', '#0F3D22', '#B6F04A']),
  map('Map', StyleFamily.phoneScreens, "A night walk through the city, with a pin for every lyric line.", ['#080809', '#141416', '#242429']),
  japanMap('Japan 3D', StyleFamily.phoneScreens, "Follow the lyric route in a dark, three-dimensional city.", ['#151B25', '#253142', '#235071']),
  notifications('Notifications', StyleFamily.phoneScreens, "Lines arrive as notifications, stacks and widgets.", ['#2A0E45', '#B0306E', '#F28A3A']),
  aurora('Aurora', StyleFamily.visualizers, "Northern lights fold over a mountain lake, brighten above every sung word and surge with each new line.", ['#04121A', '#0E3B4A', '#5FE3B5']),
  ink('Ink', StyleFamily.visualizers, "Each word blooms as a drop of ink that bleeds into the page.", ['#0E0C12', '#2A2430', '#E8584A']),
  neon('Neon', StyleFamily.visualizers, "Glass tubes bent into the words, striking on with a flicker as they're sung.", ['#0A0710', '#1C1230', '#FF3FA4']),
  matrix('Departures', StyleFamily.visualizers, "A split-flap board reveals the lyrics beside flights to SNA, LAX, NRT and COK.", ['#0A0A08', '#1A1810', '#FFB020']),
  vinyl('Vinyl', StyleFamily.visualizers, "The lyrics ride a record's groove and light as they pass under the needle.", ['#120E0C', '#2B211B', '#D9A066']),
  stardust('Stardust', StyleFamily.visualizers, "Words condense out of drifting dust and blow away after.", ['#05061A', '#191B45', '#9DB4FF']),
  prism('Prism', StyleFamily.visualizers, "Each word waits split into spectrum and converges into white light when sung.", ['#07070C', '#16182A', '#7FE7FF']),
  rain('Rain', StyleFamily.visualizers, "Lyrics wiped onto a fogged window while the rain runs down.", ['#0B1218', '#1C2A35', '#8FB7CF']),
  orbit('Orbit', StyleFamily.visualizers, "The words ride a tilted ring that turns each one to the front as it's sung.", ['#0B0814', '#24163C', '#FFB86B']),
  scope('Scope', StyleFamily.visualizers, "An oscilloscope beam sweeps the line and traces every word's waveform.", ['#020A06', '#0B2216', '#4DFF9A']),
  liquidGlass('Liquid Glass', StyleFamily.visualizers, "A liquid-glass lens glides from word to word, magnifying each one as it lights.", ['#0B1020', '#1E2A52', '#78C8FF']),
  halo('Halo', StyleFamily.visualizers, "Living ribbons of coloured light circle each word as it's sung.", ['#070617', '#1D1446', '#FF7AD9']),
  spatial('Spatial', StyleFamily.visualizers, "Glass word tiles float on a shelf and the sung word lifts into focus.", ['#07111C', '#14283E', '#7DDAFF']),
  construction('Construction', StyleFamily.showpieces, "A neon-lit building site where towers rise and window lights draw each word.", ['#0B1016', '#152331', '#FFB454']),
  cables('Cables', StyleFamily.showpieces, "Lyrics moulded in cable rubber sit in a wall of braided cables that part as each word arrives; sung words glow from inside.", ['#06110B', '#132B1E', '#5CE68A']),
  hyperspace('Hyperspace', StyleFamily.showpieces, "Stars stretch into streaks as the ship surges on every word and jumps to hyperspace on each new line.", ['#050510', '#17113A', '#7B5CFF']),
  flame('Flame', StyleFamily.showpieces, "A real fire burns beneath the words; each sung word glows white-hot and the flames flare up under it.", ['#100504', '#2A0A06', '#FF6A2A']),
  origami('Origami', StyleFamily.showpieces, "Folded paper facets unfold into sculptural words.", ['#0E0D12', '#24202E', '#E8B6FF']),
  mosaic('Mosaic', StyleFamily.showpieces, "Words are laid in hand-cut tesserae on a gold mosaic wall; the tiles drop into place, gleam as they're sung and fall loose at the end.", ['#08070D', '#1B1730', '#FF8AD8']),
  djBooth('DJ Booth', StyleFamily.showpieces, "A live DJ booth, club lights and a jumping crowd while the lyrics roll past.", ['#080512', '#1B1030', '#FF4FD8']),
  darts('Darts', StyleFamily.showpieces, "A dart lands on the angled board for each word.", ['#0B0A08', '#241A12', '#E04B3C']),
  slime('Slime', StyleFamily.showpieces, "Words condense out of beads of slime, wobble into shape and run back down in drips.", ['#06140D', '#123328', '#7CFF9B']),
  cereal('Cereal', StyleFamily.showpieces, "Letters rise through the milk, float as they’re sung and sink beneath the surface.", ['#2A1A10', '#F3E9D8', '#F2A33A']),
  stainedGlass('Stained Glass', StyleFamily.showpieces, "Jewel-glass shards fly in and solder into each word, light pours through as it's sung, then the line cracks and shatters.", ['#0A0D1A', '#1C2448', '#FFB35C']),
  fireworks('Fireworks', StyleFamily.showpieces, "Comets climb over a harbour skyline and burst into each word; it burns like lancework as it's sung, then flares and burns out in embers.", ['#05060F', '#1B1440', '#FFC857']);

  const StyleID(this.title, this.family, this.blurb, this.backdropHex);
  final String title;
  final StyleFamily family;
  final String blurb;
  final List<String> backdropHex;

  bool get isMap => this == StyleID.map || this == StyleID.japanMap;
  bool get drawsWithoutLyrics => this == StyleID.japanMap;

  /// Kintsugi was replaced by Cereal: a saved choice carries over instead of resetting.
  static StyleID fromName(String name) => name == 'kintsugi'
      ? StyleID.cereal
      : StyleID.values.firstWhere((s) => s.name == name, orElse: () => StyleID.visual);
}

enum LyricFontChoice {
  sfPro('SF Pro'),
  sfRounded('SF Rounded'),
  newYork('New York'),
  helvetica('Helvetica Neue'),
  avenir('Avenir Next'),
  futura('Futura'),
  didot('Didot');

  const LyricFontChoice(this.title);
  final String title;

  /// Flutter font family for this platform. Apple's fonts cannot ship with the app, so Windows,
  /// Linux and Android use the closest face their default installs have; a missing family falls
  /// back to the platform's own UI font.
  String? get family => switch (defaultTargetPlatform) {
        TargetPlatform.windows => windowsFamily,
        TargetPlatform.linux => linuxFamily,
        TargetPlatform.android => androidFamily,
        _ => appleFamily,
      };

  String? get appleFamily => switch (this) {
        LyricFontChoice.sfPro => null,
        LyricFontChoice.sfRounded => 'SF Pro Rounded',
        LyricFontChoice.newYork => 'New York',
        LyricFontChoice.helvetica => 'Helvetica Neue',
        LyricFontChoice.avenir => 'Avenir Next',
        LyricFontChoice.futura => 'Futura',
        LyricFontChoice.didot => 'Didot',
      };

  /// Fonts every Windows 10 and 11 install has (Segoe UI Variable is Windows 11's; Windows 10
  /// falls back to Segoe UI).
  String? get windowsFamily => switch (this) {
        LyricFontChoice.sfPro => 'Segoe UI Variable Display',
        LyricFontChoice.sfRounded => 'Segoe UI Variable Display',
        LyricFontChoice.newYork => 'Georgia',
        LyricFontChoice.helvetica => 'Arial',
        LyricFontChoice.avenir => 'Corbel',
        LyricFontChoice.futura => 'Bahnschrift',
        LyricFontChoice.didot => 'Constantia',
      };

  /// Common desktop Linux faces (the URW and Liberation sets come with Ghostscript and most
  /// distributions); fontconfig substitutes when one is missing.
  String? get linuxFamily => switch (this) {
        LyricFontChoice.sfPro => null,
        LyricFontChoice.sfRounded => null,
        LyricFontChoice.newYork => 'Noto Serif',
        LyricFontChoice.helvetica => 'Nimbus Sans',
        LyricFontChoice.avenir => 'Noto Sans',
        LyricFontChoice.futura => 'URW Gothic',
        LyricFontChoice.didot => 'Noto Serif Display',
      };

  /// Android's generic families.
  String? get androidFamily => switch (this) {
        LyricFontChoice.sfPro => null,
        LyricFontChoice.sfRounded => null,
        LyricFontChoice.newYork => 'serif',
        LyricFontChoice.helvetica => 'sans-serif',
        LyricFontChoice.avenir => 'sans-serif',
        LyricFontChoice.futura => 'sans-serif-medium',
        LyricFontChoice.didot => 'serif',
      };

  static LyricFontChoice fromName(String name) =>
      LyricFontChoice.values.firstWhere((f) => f.name == name, orElse: () => LyricFontChoice.sfPro);
}

int colorFromHex(String hex) {
  final s = hex.replaceFirst('#', '');
  return int.parse('FF$s', radix: 16);
}
