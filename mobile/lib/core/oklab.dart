import 'dart:math' as math;

import 'models.dart';

enum OkGamut { srgb, displayP3 }

/// Perceptual OKLab colour, kept in step with LyricScreen's Swift `OKLab`.
///
/// Album pixels are read in the same Display P3 OKLab space as the macOS app: sRGB bytes are
/// linearised, converted to linear Display P3, then transformed to OKLab. Output colours are
/// gamut-mapped and gamma-encoded as sRGB for Flutter.
class OKLab {
  const OKLab(this.l, this.a, this.b);

  final double l;
  final double a;
  final double b;

  static double _cbrt(double x) => x <= 0 ? 0 : math.pow(x, 1 / 3).toDouble();

  /// From linear Display P3 (unclamped, supports wide-gamut values).
  factory OKLab.fromLinearP3(double x, double y, double z) {
    final ll = _cbrt(math.max(0.4813873939 * x + 0.4621125371 * y + 0.0565000705 * z, 0));
    final mm = _cbrt(math.max(0.2288225632 * x + 0.6532215125 * y + 0.1179559252 * z, 0));
    final ss = _cbrt(math.max(0.0839493105 * x + 0.2241824719 * y + 0.6918682323 * z, 0));
    return OKLab(
      0.2104542553 * ll + 0.7936177850 * mm - 0.0040720468 * ss,
      1.9779984951 * ll - 2.4285922050 * mm + 0.4505937099 * ss,
      0.0259040371 * ll + 0.7827717662 * mm - 0.8086757660 * ss,
    );
  }

  /// From gamma-encoded sRGB bytes/rgba, using the same Display P3 analysis space as the Swift app.
  factory OKLab.fromSrgbRgba(RGBA c) {
    final r = srgbToLinear(c.r);
    final g = srgbToLinear(c.g);
    final b = srgbToLinear(c.b);
    final p3r = 0.8224619687 * r + 0.1775380313 * g;
    final p3g = 0.0331941988 * r + 0.9668058012 * g;
    final p3b = 0.0170826307 * r + 0.0723974407 * g + 0.9105199286 * b;
    return OKLab.fromLinearP3(p3r, p3g, p3b);
  }

  static OKLab lch(double l, double c, double h) => OKLab(l, c * math.cos(h), c * math.sin(h));

  double get chroma => math.sqrt(a * a + b * b);
  double get hue => math.atan2(b, a);

  (double, double, double) get _inverseLms {
    final l0 = l + 0.3963377774 * a + 0.2158037573 * b;
    final m0 = l - 0.1055613458 * a - 0.0638541728 * b;
    final s0 = l - 0.0894841775 * a - 1.2914855480 * b;
    return (l0 * l0 * l0, m0 * m0 * m0, s0 * s0 * s0);
  }

  (double, double, double) get linearRGB {
    final (l3, m3, s3) = _inverseLms;
    return (
      4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3,
      -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3,
      -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3,
    );
  }

  (double, double, double) get linearP3 {
    final (l3, m3, s3) = _inverseLms;
    return (
      3.1275980365 * l3 - 2.2569789321 * m3 + 0.1293808914 * s3,
      -1.0908951434 * l3 + 2.4132402457 * m3 - 0.3223450984 * s3,
      -0.0260167007 * l3 - 0.5080943481 * m3 + 1.5341110270 * s3,
    );
  }

  bool inGamut(OkGamut gamut) {
    final (r, g, b) = gamut == OkGamut.displayP3 ? linearP3 : linearRGB;
    return r >= -0.0005 && g >= -0.0005 && b >= -0.0005 &&
        r <= 1.0005 && g <= 1.0005 && b <= 1.0005;
  }

  /// Gamma-encoded sRGB, clamped.
  RMGB get srgb {
    final (r, g, b) = linearRGB;
    return (linearToSrgb(r), linearToSrgb(g), linearToSrgb(b));
  }

  /// The same lightness and hue with chroma reduced just enough to display in [gamut].
  OKLab gamutMapped([OkGamut gamut = OkGamut.srgb]) {
    if (inGamut(gamut)) return this;
    var lo = 0.0;
    var hi = chroma;
    final h = hue;
    for (var i = 0; i < 18; i++) {
      final mid = (lo + hi) / 2;
      if (OKLab.lch(l, mid, h).inGamut(gamut)) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return OKLab.lch(l, lo, h);
  }

  static double maxChroma(double l, double h, [OkGamut gamut = OkGamut.srgb]) {
    var lo = 0.0;
    var hi = gamut == OkGamut.displayP3 ? 0.5 : 0.4;
    for (var i = 0; i < 16; i++) {
      final mid = (lo + hi) / 2;
      if (lch(l, mid, h).inGamut(gamut)) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  double distance(OKLab o) {
    final dl = l - o.l;
    final da = a - o.a;
    final db = b - o.b;
    return math.sqrt(dl * dl + da * da + db * db);
  }

  /// Perceptual blend; hue travels the short way round and chroma stays steady.
  OKLab mix(OKLab o, double t) {
    final c0 = chroma;
    final c1 = o.chroma;
    if (c0 < 0.02 || c1 < 0.02) {
      return OKLab(l + (o.l - l) * t, a + (o.a - a) * t, b + (o.b - b) * t);
    }
    var dh = o.hue - hue;
    if (dh > math.pi) {
      dh -= 2 * math.pi;
    } else if (dh < -math.pi) {
      dh += 2 * math.pi;
    }
    return OKLab.lch(l + (o.l - l) * t, c0 + (c1 - c0) * t, hue + dh * t);
  }
}

typedef RMGB = (double, double, double);

/// Smallest angle between two hues (radians, 0...pi).
double hueGap(double a, double b) {
  var d = (a - b).abs() % (2 * math.pi);
  if (d > math.pi) d = 2 * math.pi - d;
  return d;
}
