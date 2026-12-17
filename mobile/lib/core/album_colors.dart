import 'dart:math' as math;
import 'dart:typed_data';

import 'models.dart';
import 'oklab.dart';

/// Matches BeatBorder's Color match setting when lyrics follow the album cover.
enum ColorMatch {
  trueMatch,
  vibrant,
  trueNeutrals,
  manual;

  String get title => switch (this) {
        ColorMatch.trueMatch => 'True Match',
        ColorMatch.vibrant => 'Vibrant',
        ColorMatch.trueNeutrals => 'True Whites & Blacks',
        ColorMatch.manual => 'Manual',
      };

  String get shortTitle => switch (this) {
        ColorMatch.trueMatch => 'True Match',
        ColorMatch.vibrant => 'Vibrant',
        ColorMatch.trueNeutrals => 'True B&W',
        ColorMatch.manual => 'Manual',
      };

  String get detail => switch (this) {
        ColorMatch.trueMatch => "Faithful album colors like BeatBorder's True Match, lifted for readable lyrics.",
        ColorMatch.vibrant => "Vivid color boost like BeatBorder's Vibrant, lifted for readable lyrics.",
        ColorMatch.trueNeutrals => 'True Whites & Blacks: keeps album whites and blacks pure while preserving vivid colors.',
        ColorMatch.manual => 'Use your own lyric, highlight and secondary colors in every style. They are remembered with this mode.',
      };
}

class LyricColors {
  const LyricColors({required this.text, required this.highlight, required this.secondary});
  final RGBA text;
  final RGBA highlight;
  final RGBA secondary;
}

class AlbumBackground {
  const AlbumBackground({required this.shadow, required this.surface, required this.light});
  final RGBA shadow;
  final RGBA surface;
  final RGBA light;
}

class AlbumPalette {
  const AlbumPalette({required this.lyrics, required this.background});
  final LyricColors lyrics;
  final AlbumBackground background;
}

class AlbumPalettes {
  const AlbumPalettes({required this.trueMatch, required this.vibrant, required this.trueNeutrals});
  final AlbumPalette trueMatch;
  final AlbumPalette vibrant;
  final AlbumPalette trueNeutrals;

  AlbumPalette operator [](ColorMatch match) => switch (match) {
        ColorMatch.trueMatch => trueMatch,
        ColorMatch.vibrant => vibrant,
        ColorMatch.trueNeutrals => trueNeutrals,
        ColorMatch.manual => vibrant,
      };
}

class _Region {
  _Region(this.lab, this.share, {this.isWhite = false});
  OKLab lab;
  double share;
  bool isWhite;
}

/// Lyric colors taken from album art. Uses BeatBorder's Display P3 OKLab analysis and True Match /
/// Vibrant shaping, with the same readability lift as LyricScreen's Swift app.
class AlbumColors {
  AlbumColors._();

  static const AlbumPalette _fallback = AlbumPalette(
    background: AlbumBackground(
      shadow: RGBA(0.05, 0.05, 0.05),
      surface: RGBA(0.395, 0.395, 0.395),
      light: RGBA(0.525, 0.525, 0.525),
    ),
    lyrics: LyricColors(
      text: RGBA(0.94, 0.95, 1.0),
      highlight: RGBA(0.72, 0.80, 1.0),
      secondary: RGBA(0.86, 0.88, 0.95, 0.55),
    ),
  );

  static AlbumPalettes fallback() => const AlbumPalettes(trueMatch: _fallback, vibrant: _fallback, trueNeutrals: _fallback);

  /// Analyses straight-alpha sRGB RGBA pixels and returns all color-match palettes.
  static AlbumPalettes palettesFromRgba(Uint8List rgba, int width, int height) {
    final regions = _analyse(rgba, width, height);
    if (regions.isEmpty) return fallback();
    final trueRegions = _accentRegions(_lights(regions, ColorMatch.trueMatch));
    return AlbumPalettes(
      trueMatch: _palette(trueRegions, ColorMatch.trueMatch),
      vibrant: _palette(_lights(regions, ColorMatch.vibrant), ColorMatch.vibrant),
      trueNeutrals: _palette(_lights(regions, ColorMatch.trueNeutrals), ColorMatch.trueNeutrals),
    );
  }

  static List<_Region> _analyse(Uint8List rgba, int width, int height) {
    final count = width * height;
    const bins = 32;
    final gridL = Float64List(bins * bins * bins);
    final gridA = Float64List(bins * bins * bins);
    final gridB = Float64List(bins * bins * bins);
    final weights = Float64List(bins * bins * bins);
    final occupied = <int>[];

    for (var idx = 0; idx < count; idx++) {
      final off = idx * 4;
      final alpha = rgba[off + 3] / 255.0;
      if (alpha <= 0.05) continue;
      final c = RGBA(rgba[off] / 255.0, rgba[off + 1] / 255.0, rgba[off + 2] / 255.0);
      final lab = OKLab.fromSrgbRgba(c);
      if (!lab.l.isFinite || !lab.a.isFinite || !lab.b.isFinite) continue;
      final qL = ((lab.l / 1.05 * bins).floor()).clamp(0, bins - 1);
      final qA = (((lab.a + 0.45) / 0.90 * bins).floor()).clamp(0, bins - 1);
      final qB = (((lab.b + 0.45) / 0.90 * bins).floor()).clamp(0, bins - 1);
      final key = (qL << 10) | (qA << 5) | qB;
      if (weights[key] == 0) occupied.add(key);
      gridL[key] += lab.l * alpha;
      gridA[key] += lab.a * alpha;
      gridB[key] += lab.b * alpha;
      weights[key] += alpha;
    }
    if (occupied.isEmpty) return const [];

    final points = <({OKLab lab, double weight})>[];
    var total = 0.0;
    var meanL = 0.0, meanA = 0.0, meanB = 0.0;
    for (final key in occupied) {
      final w = weights[key];
      if (w <= 0) continue;
      points.add((
        lab: OKLab(gridL[key] / w, gridA[key] / w, gridB[key] / w),
        weight: w,
      ));
      meanL += gridL[key];
      meanA += gridA[key];
      meanB += gridB[key];
      total += w;
    }
    if (total <= 16) return const [];
    meanL /= total;
    meanA /= total;
    meanB /= total;

    // Deterministic k-means++ seeding (k = 24) preserves small vibrant accents and subtle shades.
    final k = math.min(24, points.length);
    final centres = <OKLab>[OKLab(meanL, meanA, meanB)];
    var nearest = points.map((p) => p.lab.distance(centres[0])).toList();
    while (centres.length < k) {
      var best = 0;
      var bestScore = -1.0;
      for (var i = 0; i < points.length; i++) {
        final s = nearest[i] * nearest[i] * points[i].weight;
        if (s > bestScore) {
          bestScore = s;
          best = i;
        }
      }
      if (bestScore <= 1e-6) break;
      final chosen = points[best].lab;
      centres.add(chosen);
      for (var i = 0; i < points.length; i++) {
        nearest[i] = math.min(nearest[i], points[i].lab.distance(chosen));
      }
    }

    final assign = List<int>.filled(points.length, 0);
    for (var iter = 0; iter < 14; iter++) {
      final sumL = List<double>.filled(centres.length, 0);
      final sumA = List<double>.filled(centres.length, 0);
      final sumB = List<double>.filled(centres.length, 0);
      final wc = List<double>.filled(centres.length, 0);
      for (var i = 0; i < points.length; i++) {
        final p = points[i].lab;
        final w = points[i].weight;
        var bi = 0;
        var bd = double.infinity;
        for (var j = 0; j < centres.length; j++) {
          final d = p.distance(centres[j]);
          if (d < bd) {
            bd = d;
            bi = j;
          }
        }
        assign[i] = bi;
        sumL[bi] += p.l * w;
        sumA[bi] += p.a * w;
        sumB[bi] += p.b * w;
        wc[bi] += w;
      }
      for (var j = 0; j < centres.length; j++) {
        if (wc[j] > 0) {
          centres[j] = OKLab(sumL[j] / wc[j], sumA[j] / wc[j], sumB[j] / wc[j]);
        }
      }
    }

    final shares = List<double>.filled(centres.length, 0);
    for (var i = 0; i < points.length; i++) {
      shares[assign[i]] += points[i].weight;
    }
    final indexed = <(int, _Region)>[];
    for (var i = 0; i < centres.length; i++) {
      if (shares[i] > 0) indexed.add((i, _Region(centres[i], shares[i] / total)));
    }
    indexed.sort((a, b) {
      final byShare = b.$2.share.compareTo(a.$2.share);
      return byShare != 0 ? byShare : a.$1.compareTo(b.$1);
    });
    return indexed.map((e) => e.$2).toList();
  }

  static List<_Region> _lights(List<_Region> regions, ColorMatch style) {
    final sortedInput = List<_Region>.from(regions)
      ..sort((a, b) => b.share.compareTo(a.share));
    final families = <_Region>[];
    for (final region in sortedInput) {
      if (region.share <= 0) continue;
      var merged = false;
      for (var i = 0; i < families.length; i++) {
        final family = families[i];
        bool same;
        if (family.lab.chroma < 0.032 || region.lab.chroma < 0.032) {
          same = family.lab.chroma < 0.032 &&
              region.lab.chroma < 0.032 &&
              (family.lab.l - region.lab.l).abs() < 0.14;
        } else {
          same = hueGap(family.lab.hue, region.lab.hue) < 0.22 &&
              (family.lab.l - region.lab.l).abs() < 0.22;
        }
        if (same) {
          final share = family.share + region.share;
          family.lab = family.lab.mix(region.lab, region.share / share);
          family.share = share;
          merged = true;
          break;
        }
      }
      if (!merged) families.add(_Region(region.lab, region.share));
    }
    families.sort((a, b) => b.share.compareTo(a.share));
    if (families.isEmpty) return const [];
    final main = families.first;
    final picked = <_Region>[_Region(main.lab, main.share)];
    for (final family in families.skip(1)) {
      if (picked.length < 12 && family.share >= 0.004) {
        picked.add(_Region(family.lab, family.share));
      } else {
        var best = 0;
        var bestDistance = double.infinity;
        for (var i = 0; i < picked.length; i++) {
          final d = picked[i].lab.distance(family.lab);
          if (d < bestDistance) {
            bestDistance = d;
            best = i;
          }
        }
        picked[best].share += family.share;
      }
    }
    final chromatic = picked.where((r) => r.lab.chroma >= 0.035).toList();
    final chromaticShare = chromatic.fold<double>(0, (a, r) => a + r.share);
    _Region? dominantChromatic;
    for (final r in chromatic) {
      if (dominantChromatic == null || r.share > dominantChromatic.share) dominantChromatic = r;
    }
    return switch (style) {
      ColorMatch.trueMatch => _shapeTrueMatch(picked, chromaticShare, dominantChromatic),
      ColorMatch.vibrant => _shapeVibrant(picked, chromatic, chromaticShare),
      ColorMatch.trueNeutrals => _shapeTrueNeutrals(picked, chromaticShare, dominantChromatic),
      // Manual palettes are built by AppSettings from the chosen colors.
      ColorMatch.manual => _shapeTrueMatch(picked, chromaticShare, dominantChromatic),
    };
  }

  static List<_Region> _shapeTrueMatch(
      List<_Region> picked, double chromaticShare, _Region? dominantChromatic) {
    final working = [
      for (final r in picked) _Region(r.lab, r.share, isWhite: r.isWhite)
    ];
    if (chromaticShare >= 0.04) {
      final neutralShare = 1 - chromaticShare;
      if (neutralShare > 0.25) {
        final neutralScale = 0.20 / neutralShare;
        final colorScale = 0.80 / chromaticShare;
        for (final r in working) {
          r.share *= r.lab.chroma < 0.035 ? neutralScale : colorScale;
        }
      }
    }
    final total = math.max(working.fold<double>(0, (a, r) => a + r.share), 1e-6);
    final ordered = _sortAroundHueWheel(working);
    return ordered.map((region) {
      final share = region.share / total;
      final c = region.lab;
      OKLab color;
      if (c.chroma < 0.035) {
        if (dominantChromatic != null && chromaticShare >= 0.04) {
          final h = dominantChromatic.lab.hue;
          if (c.l < 0.35) {
            final l = math.max(0.22, math.min(0.34, 0.18 + c.l * 0.42));
            final cap = OKLab.maxChroma(l, h, OkGamut.displayP3);
            final chroma = math.min(cap, math.max(c.chroma, 0.045));
            color = OKLab.lch(l, chroma, h).gamutMapped(OkGamut.displayP3);
          } else {
            final l = math.min(0.52, math.max(0.32, c.l * 0.56));
            final cap = OKLab.maxChroma(l, h, OkGamut.displayP3);
            final chroma = math.min(cap, math.max(c.chroma, 0.055));
            color = OKLab.lch(l, chroma, h).gamutMapped(OkGamut.displayP3);
          }
        } else {
          // Truly monochrome artwork: clean cool slate instead of stark white glare.
          final l = math.max(0.26, math.min(0.56, 0.22 + c.l * 0.38));
          color = OKLab.lch(l, math.max(c.chroma, 0.035), 4.25).gamutMapped(OkGamut.displayP3);
        }
      } else {
        final h = c.hue;
        var l = c.l;
        if (l < 0.30) l = 0.24 + (l / 0.30) * 0.10;
        if (l > 0.78) l = 0.78 - (l - 0.78) * 0.40;
        final room = OKLab.maxChroma(l, h, OkGamut.displayP3);
        final chroma = math.min(room, math.max(c.chroma * 1.12, c.chroma));
        color = OKLab.lch(l, chroma, h).gamutMapped(OkGamut.displayP3);
      }
      return _Region(color, share, isWhite: c.l >= 0.80 && c.chroma < 0.045);
    }).toList();
  }

  /// Keeps true album whites and blacks pure, while coloured regions use faithful True Match
  /// shaping. Neutral regions are not dropped away, so white and black covers stay true.
  static List<_Region> _shapeTrueNeutrals(
      List<_Region> picked, double chromaticShare, _Region? dominantChromatic) {
    final total = math.max(picked.fold<double>(0, (a, r) => a + r.share), 1e-6);
    final shaped = picked.map((region) {
      final share = region.share / total;
      final c = region.lab;
      if (_isSourcePureWhite(c)) {
        return _Region(OKLab(1, 0, 0), share, isWhite: true);
      }
      if (_isSourcePureBlack(c)) {
        return _Region(OKLab(0, 0, 0), share);
      }
      OKLab color;
      if (c.chroma < 0.035) {
        if (dominantChromatic != null && chromaticShare >= 0.04) {
          final h = dominantChromatic.lab.hue;
          if (c.l < 0.35) {
            final l = math.max(0.22, math.min(0.34, 0.18 + c.l * 0.42));
            final cap = OKLab.maxChroma(l, h, OkGamut.displayP3);
            final chroma = math.min(cap, math.max(c.chroma, 0.045));
            color = OKLab.lch(l, chroma, h).gamutMapped(OkGamut.displayP3);
          } else {
            final l = math.min(0.52, math.max(0.32, c.l * 0.56));
            final cap = OKLab.maxChroma(l, h, OkGamut.displayP3);
            final chroma = math.min(cap, math.max(c.chroma, 0.055));
            color = OKLab.lch(l, chroma, h).gamutMapped(OkGamut.displayP3);
          }
        } else {
          final l = math.max(0.26, math.min(0.56, 0.22 + c.l * 0.38));
          color = OKLab.lch(l, math.max(c.chroma, 0.035), 4.25).gamutMapped(OkGamut.displayP3);
        }
      } else {
        final h = c.hue;
        var l = c.l;
        if (l < 0.30) l = 0.24 + (l / 0.30) * 0.10;
        if (l > 0.78) l = 0.78 - (l - 0.78) * 0.40;
        final room = OKLab.maxChroma(l, h, OkGamut.displayP3);
        final chroma = math.min(room, math.max(c.chroma * 1.12, c.chroma));
        color = OKLab.lch(l, chroma, h).gamutMapped(OkGamut.displayP3);
      }
      return _Region(color, share, isWhite: c.l >= 0.80 && c.chroma < 0.045);
    }).toList();
    return _sortAroundHueWheel(shaped);
  }

  static bool _isSourcePureWhite(OKLab c) => c.l >= 0.982 && c.chroma <= 0.008;
  static bool _isSourcePureBlack(OKLab c) => c.l <= 0.018 && c.chroma <= 0.008;
  static bool _isExactWhite(OKLab c) => c.l >= 0.999 && c.chroma <= 0.002;
  static bool _isExactBlack(OKLab c) => c.l <= 0.001 && c.chroma <= 0.002;

  static List<_Region> _accentRegions(List<_Region> regions) {
    final whiteShare = regions.where((r) => r.isWhite).fold<double>(0, (a, r) => a + r.share);
    if (whiteShare < 0.5) return regions;
    final accents = regions.where((r) => !r.isWhite && r.lab.chroma >= 0.05).toList();
    final total = accents.fold<double>(0, (a, r) => a + r.share);
    if (total < 0.01) return regions;
    return accents.map((r) => _Region(r.lab, r.share / total)).toList();
  }

  static List<_Region> _shapeVibrant(
      List<_Region> picked, List<_Region> chromatic, double chromaticShare) {
    List<_Region> working;
    if (chromaticShare >= 0.025 && chromatic.isNotEmpty) {
      working = chromatic.map((r) => _Region(r.lab, r.share)).toList();
    } else {
      working = picked.map((r) {
        final l = math.max(0.42, math.min(0.68, 0.34 + r.lab.l * 0.38));
        final hue = r.lab.l < 0.45 ? 4.55 : 3.95;
        final cap = OKLab.maxChroma(l, hue, OkGamut.displayP3);
        final chroma = math.min(cap, 0.14);
        return _Region(OKLab.lch(l, chroma, hue).gamutMapped(OkGamut.displayP3), r.share);
      }).toList();
    }
    working = working
        .map((r) => _Region(r.lab, math.pow(math.max(r.share, 1e-4), 0.65).toDouble()))
        .toList();
    final rawTotal = math.max(working.fold<double>(0, (a, r) => a + r.share), 1e-6);
    working = working.map((r) => _Region(r.lab, r.share / rawTotal)).toList();
    working = _sortAroundHueWheel(working);

    var shaped = working.map((region) {
      final c = region.lab;
      if (chromaticShare < 0.025) return _Region(c, region.share);
      final h = c.hue;
      final cusp = _cuspLightness(h, OkGamut.displayP3);
      final l = math.min(math.max(cusp + (c.l - cusp) * 0.22, 0.38), 0.78);
      final room = OKLab.maxChroma(l, h, OkGamut.displayP3);
      final vivid = _smoothstep(0.025, 0.12, c.chroma);
      final chroma = math.min(room, math.max(c.chroma * 1.9, room * (0.72 + 0.26 * vivid)));
      return _Region(OKLab.lch(l, chroma, h).gamutMapped(OkGamut.displayP3), region.share);
    }).toList();

    // Single-hue cover: add a vivid harmonic companion so the palette stays colourful.
    if (shaped.length == 1) {
      final only = shaped.first;
      final h2 = only.lab.hue + 0.32;
      final cusp2 = _cuspLightness(h2, OkGamut.displayP3);
      final l2 = math.min(math.max(cusp2, 0.42), 0.78);
      final c2 = OKLab.maxChroma(l2, h2, OkGamut.displayP3) * 0.92;
      shaped = [
        _Region(only.lab, 0.68),
        _Region(OKLab.lch(l2, c2, h2).gamutMapped(OkGamut.displayP3), 0.32),
      ];
    }
    return shaped;
  }

  static List<_Region> _sortAroundHueWheel(List<_Region> regions) {
    if (regions.isEmpty) return regions;
    var mainIndex = 0;
    for (var i = 1; i < regions.length; i++) {
      if (regions[i].share > regions[mainIndex].share) mainIndex = i;
    }
    final main = regions[mainIndex];
    final rest = <(int, _Region)>[];
    for (var i = 0; i < regions.length; i++) {
      if (i != mainIndex) rest.add((i, regions[i]));
    }
    rest.sort((a, b) {
      final gapA = _angle(main.lab.hue, a.$2.lab.hue);
      final gapB = _angle(main.lab.hue, b.$2.lab.hue);
      final byGap = gapA.compareTo(gapB);
      return byGap != 0 ? byGap : a.$1.compareTo(b.$1);
    });
    return [main, ...rest.map((e) => e.$2)];
  }

  static double _cuspLightness(double h, OkGamut gamut) {
    var best = 0.7;
    var bestC = 0.0;
    var l = 0.32;
    while (l <= 0.97) {
      final c = OKLab.maxChroma(l, h, gamut);
      if (c > bestC) {
        bestC = c;
        best = l;
      }
      l += 0.02;
    }
    return best;
  }

  static double _angle(double a, double b) {
    var d = b - a;
    while (d < 0) {
      d += 2 * math.pi;
    }
    return d;
  }

  static double _smoothstep(double e0, double e1, double x) {
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static AlbumPalette _palette(List<_Region> regions, ColorMatch match) {
    if (match == ColorMatch.trueNeutrals) return _trueNeutralPalette(regions);
    if (regions.isEmpty) return _fallback;
    final primary = regions.first.lab;
    final second = regions.length > 1 ? regions[1].lab : primary;
    final accentBase = regions.length > 1
        ? second
        : OKLab.lch(
            math.min(primary.l + 0.18, 0.86),
            primary.chroma * 0.85,
            primary.hue,
          ).gamutMapped(OkGamut.srgb);
    OKLab accent = accentBase;
    for (final r in regions.skip(1)) {
      if (r.lab.chroma > primary.chroma + 0.015) {
        accent = r.lab;
        break;
      }
    }

    final text = OKLab.lch(
      0.94,
      math.min(math.max(primary.chroma * 0.34, 0.012), 0.055),
      primary.hue,
    ).gamutMapped(OkGamut.srgb);
    final shadow = OKLab.lch(
      0.075,
      math.min(primary.chroma * 0.30, 0.035),
      primary.hue,
    ).gamutMapped(OkGamut.srgb);
    final surface = OKLab.lch(
      0.22,
      math.min(primary.chroma * 0.58, 0.085),
      primary.hue,
    ).gamutMapped(OkGamut.srgb);
    final light = OKLab.lch(
      math.max(0.54, math.min(0.66, accent.l)),
      math.min(math.max(accent.chroma * 0.75, 0.035), 0.13),
      accent.hue,
    ).gamutMapped(OkGamut.srgb);
    final background = AlbumBackground(
      shadow: _toRgba(shadow),
      surface: _toRgba(surface),
      light: _toRgba(light),
    );

    // Both modes keep BeatBorder's hue, but lift dark colours just enough to read on the dark
    // lyric backdrop. Secondary is a softer tint and keeps its existing 62% opacity.
    final highlight = _legible(primary, over: background.surface, minContrast: 4.5);
    final secondary = _legible(second,
        over: background.surface, alpha: 0.62, minContrast: 4.5, chromaCap: 0.085);
    return AlbumPalette(
      lyrics: LyricColors(
        text: _toRgba(text),
        highlight: _toRgba(highlight),
        secondary: _toRgba(secondary, alpha: 0.62),
      ),
      background: background,
    );
  }

  /// True Whites & Blacks: mostly white covers get a pure-white backdrop with dark ink; mostly
  /// black covers get a pure-black backdrop with pure-white text. Colored regions keep faithful
  /// album hues. Mixed covers choose light or dark from the dominant neutral.
  static AlbumPalette _trueNeutralPalette(List<_Region> regions) {
    if (regions.isEmpty) return _fallback;
    final whiteShare = regions.where((r) => _isExactWhite(r.lab)).fold<double>(0, (a, r) => a + r.share);
    final blackShare = regions.where((r) => _isExactBlack(r.lab)).fold<double>(0, (a, r) => a + r.share);
    final colors = regions
        .where((r) => !_isExactWhite(r.lab) && !_isExactBlack(r.lab) && r.lab.chroma >= 0.035)
        .toList();
    // Put the strongest real accent first; the rest keep their hue-wheel order so colored
    // covers match True Match exactly. This avoids a tiny blended edge becoming the accent.
    if (colors.isNotEmpty) {
      var primaryIndex = 0;
      for (var i = 1; i < colors.length; i++) {
        if (colors[i].share > colors[primaryIndex].share) primaryIndex = i;
      }
      final primaryRegion = colors.removeAt(primaryIndex);
      colors.insert(0, primaryRegion);
    }
    final lightMode = whiteShare >= 0.5;
    final pureBlackMode = !lightMode && blackShare >= 0.5;
    if (lightMode) {
      const background = AlbumBackground(
        shadow: RGBA(1, 1, 1),
        surface: RGBA(1, 1, 1),
        light: RGBA(1, 1, 1),
      );
      const text = RGBA(0, 0, 0);
      OKLab highlight;
      OKLab secondary;
      if (colors.isNotEmpty) {
        final first = colors.first.lab;
        final second = colors.length > 1 ? colors[1].lab : first;
        highlight = _legibleDark(first, over: background.surface, minContrast: 4.5);
        secondary = _legibleDark(second, over: background.surface, alpha: 0.62, minContrast: 4.5, chromaCap: 0.085);
      } else {
        highlight = const OKLab(0, 0, 0);
        secondary = const OKLab(0, 0, 0);
      }
      return AlbumPalette(
        lyrics: LyricColors(text: text, highlight: _toRgba(highlight), secondary: _toRgba(secondary, alpha: 0.62)),
        background: background,
      );
    }
    if (pureBlackMode) {
      const background = AlbumBackground(
        shadow: RGBA(0, 0, 0),
        surface: RGBA(0, 0, 0),
        light: RGBA(0, 0, 0),
      );
      const text = RGBA(1, 1, 1);
      OKLab highlight;
      OKLab secondary;
      if (colors.isNotEmpty) {
        final first = colors.first.lab;
        final second = colors.length > 1 ? colors[1].lab : first;
        highlight = _legible(first, over: background.surface, minContrast: 4.5);
        secondary = _legible(second, over: background.surface, alpha: 0.62, minContrast: 4.5, chromaCap: 0.085);
      } else {
        highlight = const OKLab(1, 0, 0);
        secondary = const OKLab(1, 0, 0);
      }
      return AlbumPalette(
        lyrics: LyricColors(text: text, highlight: _toRgba(highlight), secondary: _toRgba(secondary, alpha: 0.62)),
        background: background,
      );
    }
    final primary = colors.isNotEmpty ? colors.first.lab : regions.first.lab;
    final second = colors.length > 1
        ? colors[1].lab
        : (regions.length > 1 ? regions[1].lab : primary);
    final accentBase = colors.length > 1
        ? second
        : OKLab.lch(math.min(primary.l + 0.18, 0.86), primary.chroma * 0.85, primary.hue)
            .gamutMapped(OkGamut.srgb);
    OKLab accent = accentBase;
    for (final r in colors.skip(1)) {
      if (r.lab.chroma > primary.chroma + 0.015) {
        accent = r.lab;
        break;
      }
    }
    final shadow = OKLab.lch(0.075, math.min(primary.chroma * 0.30, 0.035), primary.hue).gamutMapped(OkGamut.srgb);
    final surface = OKLab.lch(0.22, math.min(primary.chroma * 0.58, 0.085), primary.hue).gamutMapped(OkGamut.srgb);
    final light = OKLab.lch(
      math.max(0.54, math.min(0.66, accent.l)),
      math.min(math.max(accent.chroma * 0.75, 0.035), 0.13),
      accent.hue,
    ).gamutMapped(OkGamut.srgb);
    final background = AlbumBackground(shadow: _toRgba(shadow), surface: _toRgba(surface), light: _toRgba(light));
    final highlight = _legible(primary, over: background.surface, minContrast: 4.5);
    final secondary = _legible(second, over: background.surface, alpha: 0.62, minContrast: 4.5, chromaCap: 0.085);
    return AlbumPalette(
      lyrics: LyricColors(text: const RGBA(1, 1, 1), highlight: _toRgba(highlight), secondary: _toRgba(secondary, alpha: 0.62)),
      background: background,
    );
  }

  /// Darkens a colour while preserving hue until it reaches [minContrast] on a light surface.
  static OKLab _legibleDark(
    OKLab lab, {
    required RGBA over,
    double alpha = 1,
    required double minContrast,
    double? chromaCap,
  }) {
    final h = lab.hue;
    final c = math.min(lab.chroma, chromaCap ?? lab.chroma);
    var l = math.min(lab.l, 0.90);
    var candidate = OKLab.lch(l, c, h).gamutMapped(OkGamut.srgb);
    while (l > 0.02) {
      candidate = OKLab.lch(l, c, h).gamutMapped(OkGamut.srgb);
      if (_contrastOver(_toRgba(candidate, alpha: alpha), over) >= minContrast) break;
      l -= 0.01;
    }
    return candidate;
  }

  /// Lifts OKLab lightness, keeping hue (and optionally capping chroma) until the colour has
  /// [minContrast] WCAG contrast against [background] at the given alpha.
  static OKLab _legible(
    OKLab lab, {
    required RGBA over,
    double alpha = 1,
    required double minContrast,
    double? chromaCap,
  }) {
    final h = lab.hue;
    final c = math.min(lab.chroma, chromaCap ?? lab.chroma);
    var l = lab.l;
    var candidate = OKLab.lch(l, c, h).gamutMapped(OkGamut.srgb);
    while (l < 0.98) {
      candidate = OKLab.lch(l, c, h).gamutMapped(OkGamut.srgb);
      if (_contrastOver(_toRgba(candidate, alpha: alpha), over) >= minContrast) break;
      l += 0.01;
    }
    return candidate;
  }

  static double _contrastOver(RGBA foreground, RGBA background) {
    final a = foreground.a.clamp(0.0, 1.0);
    final blended = RGBA(
      foreground.r * a + background.r * (1 - a),
      foreground.g * a + background.g * (1 - a),
      foreground.b * a + background.b * (1 - a),
    );
    final l1 = _luminance(blended);
    final l2 = _luminance(background);
    return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
  }

  static double _luminance(RGBA c) =>
      0.2126 * srgbToLinear(c.r) + 0.7152 * srgbToLinear(c.g) + 0.0722 * srgbToLinear(c.b);

  static RGBA _toRgba(OKLab lab, {double alpha = 1}) {
    final (r, g, b) = lab.gamutMapped(OkGamut.srgb).srgb;
    return RGBA(r, g, b, alpha);
  }
}
