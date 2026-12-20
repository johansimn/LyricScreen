import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/apple_assets.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'mac_kit.dart';

/// MessagesPhoneKit.swift: the shared kit of the Phone Screens family (Messages, Money, Map,
/// Notifications). These styles use their own palettes and the system font; text is laid out word
/// by word once in prepare() and painted on the canvas, so every word can be lit on its own.
abstract final class PhoneKit {
  /// 1 unit = 1 pt on the full lock-screen band (about 1512 x 560).
  static double unit(MacEnv env) => math.max(math.min(math.min(env.H / 560, env.W / 780), env.maxContentScale), 0.12);

  static RGBA rgba(int hex, [double a = 1]) => RGBA(((hex >> 16) & 0xFF) / 255, ((hex >> 8) & 0xFF) / 255, (hex & 0xFF) / 255, a);
  static Color color(int hex, [double a = 1]) => rgba(hex, a).color;

  static MacFont font(double size, FontWeight weight) => MacFont.system(math.max(size, 1), weight: weight);

  /// Ease for things that move: starts from rest, rises quickly and lands at rest.
  static double glide(double u) {
    final x = u.clamp(0.0, 1.0);
    if (x >= 1) return 1;
    const a = 6.0;
    final end = math.exp(-a);
    final correction = a * a * end * x * x * (x - 1);
    return (1 - (1 + a * x) * math.exp(-a * x) - correction) / (1 - (1 + a) * end);
  }

  /// Greedy wrap at [size]; if the line needs more than [maxRows] rows (or one word is wider than
  /// the box) the size steps down to [minScale] of itself.
  static PhonePara layout(List<MacWord> words, double size, FontWeight weight, double maxWidth, int maxRows,
      {double minScale = 0.62, double leading = 1.2}) {
    var s = size;
    while (true) {
      final f = font(s, weight);
      final space = MacText.measure(' ', f).width;
      final widths = [for (final w in words) MacText.measure(w.text, f).width];
      final placed = <PhoneWord>[];
      final rows = <PhoneRow>[];
      var rowFirst = 0;
      var x = 0.0;
      void closeRow(int last) {
        if (last < rowFirst) return;
        rows.add(PhoneRow(words.sublist(rowFirst, last + 1).map((w) => w.text).join(' '), placed[last].x + placed[last].w, rowFirst, last));
      }

      for (var i = 0; i < words.length; i++) {
        var wx = i == rowFirst ? 0.0 : x + space;
        if (i > rowFirst && wx + widths[i] > maxWidth) {
          closeRow(i - 1);
          rowFirst = i;
          wx = 0;
        }
        placed.add(PhoneWord(words[i].text, words[i].start, words[i].end, wx, widths[i], rows.length));
        x = wx + widths[i];
      }
      closeRow(words.length - 1);
      final widest = widths.isEmpty ? 0.0 : widths.reduce(math.max);
      final fits = rows.length <= maxRows && widest <= maxWidth;
      if (fits || (s <= size * minScale + 0.01 && widest <= maxWidth) || s <= size * 0.3) {
        return PhonePara(placed, rows, f, s, (s * leading).roundToDouble(), rows.isEmpty ? 0 : rows.map((r) => r.width).reduce(math.max));
      }
      s = widest > maxWidth ? math.max(math.min(s * 0.93, s * maxWidth / widest * 0.99), size * 0.3) : math.max(s * 0.93, size * minScale);
    }
  }

  /// Fits [text] on one row within [maxWidth], adding an ellipsis when it has to cut.
  static String truncate(String text, MacFont font, double maxWidth) {
    if (MacText.measure(text, font).width <= maxWidth) return text;
    final words = text.split(' ');
    while (words.length > 1) {
      words.removeLast();
      final s = '${words.join(' ')}…';
      if (MacText.measure(s, font).width <= maxWidth) return s;
    }
    var chars = (words.isEmpty ? '' : words.first).characters;
    while (chars.length > 1) {
      chars = chars.skipLast(1);
      final s = '$chars…';
      if (MacText.measure(s, font).width <= maxWidth) return s;
    }
    return '…';
  }

  /// Paints [p] with its top-left at [origin]: unsung words in [dim], sung ones in [lit], the word
  /// being sung wiped with a soft edge in [hot], with a short afterglow.
  static void paint(Canvas canvas, PhonePara p, Offset origin, double t, {required Color dim, required Color lit, required Color hot, double afterglow = 0.5}) {
    final lh = p.lineHeight;
    for (var ri = 0; ri < p.rows.length; ri++) {
      final row = p.rows[ri];
      final y = origin.dy + (ri + 0.5) * lh;
      final first = p.words[row.first], last = p.words[row.last];
      if (t >= last.end + afterglow) {
        MacText.draw(canvas, row.text, p.font, lit, Offset(origin.dx, y), anchor: MacAnchor.leading);
        continue;
      }
      if (t < first.start) {
        MacText.draw(canvas, row.text, p.font, dim, Offset(origin.dx, y), anchor: MacAnchor.leading);
        continue;
      }
      for (var i = row.first; i <= row.last; i++) {
        final w = p.words[i];
        final pt = Offset(origin.dx + w.x, y);
        if (t < w.start) {
          MacText.draw(canvas, w.text, p.font, dim, pt, anchor: MacAnchor.leading);
        } else if (t >= w.end) {
          MacText.draw(canvas, w.text, p.font, lit, pt, anchor: MacAnchor.leading);
          if (t < w.end + afterglow) {
            final k = 1 - smoothstep(w.end, w.end + afterglow, t);
            MacText.draw(canvas, w.text, p.font, hot.withValues(alpha: hot.a * k), pt, anchor: MacAnchor.leading);
          }
        } else {
          MacText.draw(canvas, w.text, p.font, dim, pt, anchor: MacAnchor.leading);
          final pr = ((t - w.start) / math.max(w.end - w.start, 0.001)).clamp(0.0, 1.0);
          final soft = math.max(lh * 0.22, 2.0);
          final edge = pt.dx + (w.w + soft) * pr;
          wipe(canvas, Rect.fromLTWH(pt.dx - soft, y - lh, w.w + 3 * soft, 2 * lh), edge - soft, edge, () {
            MacText.draw(canvas, w.text, p.font, hot, pt, anchor: MacAnchor.leading);
          });
        }
      }
    }
  }

  /// Draws [content] masked by a horizontal ramp: opaque left of [from], clear right of [to].
  static void wipe(Canvas canvas, Rect bounds, double from, double to, void Function() content) {
    canvas.saveLayer(bounds, Paint());
    content();
    canvas.drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(Offset(from, 0), Offset(to, 0), const [Color(0xFFFFFFFF), Color(0x00FFFFFF)]));
    canvas.restore();
  }

  /// KaraokeRenderer over Text.karaoke: every word drawn in [base]; a word in flight wiped to [lit]
  /// over a 12 pt soft edge, with a glow while it is sung and for 0.6 s after.
  static void karaoke(Canvas canvas, PhonePara p, Offset origin, double t, {required RGBA base, required RGBA lit, double glow = 0.6}) {
    final lh = p.lineHeight;
    for (final w in p.words) {
      final pt = Offset(origin.dx + w.x, origin.dy + (w.row + 0.5) * lh);
      MacText.draw(canvas, w.text, p.font, base.color, pt, anchor: MacAnchor.leading);
      final pr = ((t - w.start) / math.max(w.end - w.start, 0.001)).clamp(0.0, 1.0);
      if (pr <= 0) continue;
      if (pr >= 1 && (glow <= 0 || t >= w.end + 0.6)) {
        MacText.draw(canvas, w.text, p.font, lit.color, pt, anchor: MacAnchor.leading);
        continue;
      }
      final r = Rect.fromLTWH(pt.dx - 2, pt.dy - lh / 2 - 4, w.w + 4, lh + 8);
      final edge = r.left + (r.width + 12) * pr;
      final halo = r.height * 0.5;
      wipe(canvas, r.inflate(halo), edge - 12, edge, () {
        if (glow > 0 && t < w.end + 0.6) {
          final fade = 1 - smoothstep(w.end, w.end + 0.6, t);
          final ga = ((glow * fade * lit.a) * 32).roundToDouble() / 32;
          if (ga > 0) {
            MacText.drawWith(
                canvas,
                w.text,
                p.font,
                Paint()
                  ..color = lit.color.withValues(alpha: ga)
                  ..maskFilter = MaskFilter.blur(BlurStyle.normal, Shadow.convertRadiusToSigma(r.height * 0.18)),
                'pkg|${lit.color.withValues(alpha: ga).toARGB32()}|${(r.height * 0.18).toStringAsFixed(1)}',
                pt,
                anchor: MacAnchor.leading);
          }
        }
        MacText.draw(canvas, w.text, p.font, lit.color, pt, anchor: MacAnchor.leading);
      });
    }
  }

  /// Three softly pulsing dots centred at [c] (typing / waiting indicator).
  static void dots(Canvas canvas, Offset c, double r, Color color, double t, bool motion) {
    for (var k = 0; k < 3; k++) {
      final phase = motion ? t * 2 * math.pi / 1.3 - k * 0.75 : 0.0;
      final v = motion ? 0.5 + 0.5 * math.sin(phase) : 0.6;
      final rr = r * (0.82 + 0.18 * v);
      final x = c.dx + (k - 1) * r * 2.9;
      final y = c.dy - (motion ? r * 0.35 * v : 0);
      canvas.drawCircle(Offset(x, y), rr, Paint()..color = color.withValues(alpha: color.a * (0.35 + 0.65 * v)));
    }
  }

  /// Swift's `UInt64 % n` for a 64-bit hash held in a Dart int.
  static int umod(int x, int n) => x >= 0 ? x % n : (((x >>> 1) % n) * 2 + (x & 1)) % n;

  static int lastIndex(List<double> a, double t) {
    var lo = 0, hi = a.length;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (a[m] <= t) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    return lo - 1;
  }

  /// "11:42 PM"-style clock text from minutes after midnight.
  static String clock(int minutes) {
    final m = ((minutes % 1440) + 1440) % 1440;
    final h24 = m ~/ 60, mm = m % 60;
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    return '$h12:${mm.toString().padLeft(2, '0')} ${h24 < 12 ? 'AM' : 'PM'}';
  }

  /// The Mac's SF Symbol centred at [c] where the phone draws them (iOS): [symbol], or the one
  /// [icon] stands in for, at [pointSize] (the Mac's font size) and [weight]. Elsewhere, or until the
  /// symbol arrives, the Material [icon] at [size].
  static void icon(Canvas canvas, IconData icon, double size, Color color, Offset c,
      {String? symbol, double? pointSize, int weight = 600}) {
    if (SymbolImages.draw(canvas, symbol ?? sfSymbolFor(icon), pointSize ?? size / 1.1, color, c, weight: weight, hierarchical: false)) {
      return;
    }
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontSize: size, fontFamily: icon.fontFamily, package: icon.fontPackage, color: color, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // SF Symbols' "link" is a diagonal chain; Material's lies flat.
    final tilt = icon == Icons.link;
    if (tilt) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(-math.pi / 4);
      canvas.translate(-c.dx, -c.dy);
    }
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
    if (tilt) canvas.restore();
    tp.dispose();
  }
}

class PhoneWord {
  const PhoneWord(this.text, this.start, this.end, this.x, this.w, this.row);
  final String text;
  final double start, end, x, w;
  final int row;
}

class PhoneRow {
  const PhoneRow(this.text, this.width, this.first, this.last);
  final String text;
  final double width;
  final int first, last;
}

class PhonePara {
  const PhonePara(this.words, this.rows, this.font, this.size, this.lineHeight, this.width);
  final List<PhoneWord> words;
  final List<PhoneRow> rows;
  final MacFont font;
  final double size, lineHeight, width;
  double get height => rows.length * lineHeight;

  /// Bounding size of the first k words: the paragraph as it is typed.
  Size grown(int k) {
    if (k <= 0 || words.isEmpty) return Size.zero;
    final last = words[math.min(k, words.length) - 1];
    var w = last.x + last.w;
    for (final r in rows.take(last.row)) {
      w = math.max(w, r.width);
    }
    return Size(w, (last.row + 1) * lineHeight);
  }

  Offset center(int i) {
    final w = words[i];
    return Offset(w.x + w.w / 2, (w.row + 0.5) * lineHeight);
  }
}

/// `PhoneKit.Schedule`: busy windows of a song (from, to, fps), flattened once in prepare(): at
/// any t the stage either animates at the highest rate any window asks for, or sleeps until the
/// next window opens.
class PhoneSchedule {
  factory PhoneSchedule(List<(double, double, double)> windows) {
    final events = <(double, int, double)>[];
    for (final (a, b, f) in windows) {
      if (b > a) {
        events.add((a, 1, f));
        events.add((b, -1, f));
      }
    }
    events.sort((x, y) => x.$1.compareTo(y.$1));
    final active = <double, int>{};
    final s = <double>[], e = <double>[], r = <double>[];
    var i = 0;
    while (i < events.length) {
      final time = events[i].$1;
      while (i < events.length && events[i].$1 == time) {
        active[events[i].$3] = (active[events[i].$3] ?? 0) + events[i].$2;
        i++;
      }
      if (i >= events.length) break;
      final next = events[i].$1;
      double? rate;
      for (final MapEntry(:key, :value) in active.entries) {
        if (value > 0 && (rate == null || key > rate)) rate = key;
      }
      if (rate != null) {
        if (e.isNotEmpty && e.last == time && r.last == rate) {
          e[e.length - 1] = next;
        } else {
          s.add(time);
          e.add(next);
          r.add(rate);
        }
      }
    }
    return PhoneSchedule._(s, e, r);
  }
  PhoneSchedule._(this.starts, this.ends, this.fps);

  final List<double> starts, ends, fps;

  FrameDemand demand(double t) {
    var lo = 0, hi = starts.length;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (starts[m] <= t) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    final i = lo - 1;
    if (i >= 0 && t < ends[i]) return FrameAnimating(fps[i]);
    return FrameIdle(lo < starts.length ? starts[lo] : null);
  }
}
