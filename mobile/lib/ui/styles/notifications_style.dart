// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/lyric_context.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'mac_kit.dart';
import 'phone_kit.dart';

/// Notifications, ported from NotificationsStyle.swift (Phone Screens): every lyric line arrives as
/// a notification card that drops in from the top with a spring, its body lit word by word. The
/// previous card slides down beneath it and older ones compress into a pile with an "n more"
/// label. Now and then a line shows up as a widget tile instead.
class _Card {
  _Card(this.line, this.widget, this.height, this.cue, this.body);
  final MacLine line;
  final bool widget;
  final double height;
  final NotifCue cue;
  final PhonePara body;
}

class NotificationsPrepared {
  NotificationsPrepared(this.cards, this.starts, this.unit, this.width, this.top, this.accents, this.fill, this.rests);
  final List<_Card> cards;
  final List<double> starts;
  final double unit, width, top;
  final List<Color> accents;
  final Color fill;
  final List<(double, double)> rests;
}

class _Slot {
  const _Slot(this.y, this.height, this.scale, this.opacity, this.content);
  final double y, height, scale, opacity, content;
  static double _l(double a, double b, double f) => a + (b - a) * f;
  static _Slot mix(_Slot a, _Slot b, double f) =>
      _Slot(_l(a.y, b.y, f), _l(a.height, b.height, f.clamp(0.0, 1.0)), _l(a.scale, b.scale, f), _l(a.opacity, b.opacity, f), _l(a.content, b.content, f).clamp(0.0, 1.0));
}

class NotificationsStyle extends MacStyle<NotificationsPrepared> {
  const NotificationsStyle();

  @override
  String get id => 'notifications';

  static const lead = 0.15, restIn = 0.4, restOutA = 0.1, restOutB = 0.2;

  /// Spring settle time of an arrival.
  static const arrive = 0.55;
  static const _accentA = RGBA(0.55, 0.24, 0.95), _accentB = RGBA(0.95, 0.29, 0.56), _accentC = RGBA(0.98, 0.56, 0.23);
  static const _cardFill = RGBA(0.10, 0.08, 0.14, 0.84);
  static const _dim = Color.fromRGBO(255, 255, 255, 0.42);

  @override
  NotificationsPrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    final unit = math.max(math.min(math.min(W / 900, H / 560), env.maxContentScale), 0.18);
    final width = math.min(W * 0.92, 600 * unit);
    final bodySize = math.max(6.0, (24 * unit * env.sizeScale).roundToDouble());
    final rng = SeededRandom(env.seed, 41);
    final cards = <_Card>[];
    for (var i = 0; i < tl.lines.length; i++) {
      final line = tl.lines[i];
      final cue = LyricContext.notificationCue(line.text, i, seed: env.seed);
      final isWidget = i > 0 && i % 5 == 4 && rng.unit() < 0.85;
      final textWidth = width - (isWidget ? 124 : 84) * unit;
      final body = PhoneKit.layout(line.words, bodySize, FontWeight.w600, math.max(textWidth, 10), 3, minScale: 1);
      final rows = body.rows.length.clamp(1, 3);
      final textH = rows * bodySize * 1.22;
      cards.add(_Card(line, isWidget, isWidget ? math.max(textH + 62 * unit, 112 * unit) : textH + 52 * unit, cue, body));
    }
    final rests = <(double, double)>[];
    if (tl.lines.isNotEmpty) rests.add((double.negativeInfinity, tl.lines.first.start - lead));
    for (var i = 0; i < tl.lines.length - 1; i++) {
      final from = tl.lines[i].end, to = tl.lines[i + 1].start - lead;
      if (to - from > 2) rests.add((from, to));
    }
    final heights = [for (final c in cards) c.height]..sort((a, b) => b.compareTo(a));
    final panelHeight = heights.take(2).fold(0.0, (s, h) => s + h) + 60 * unit;
    final anchor = env.fullScreen ? H * 0.36 : H * 0.25;
    final bottom = env.fullScreen ? 76.0 : 12 * unit;
    final top = math.max(env.topInset + 14 * unit, math.min(anchor, math.max(H * 0.16, H - panelHeight - bottom)));
    final album = env.album;
    final accents = album != null
        ? [album.surface.color, album.light.color, album.light.mix(const RGBA(1, 1, 1), 0.38).color]
        : [_accentA.color, _accentB.color, _accentC.color];
    final fill = album != null ? album.shadow.mix(album.surface, 0.20).alpha(0.94).color : _cardFill.color;
    return NotificationsPrepared(cards, [for (final l in tl.lines) l.start - lead], unit, width, top, accents, fill, rests);
  }

  static double _restAmount(NotificationsPrepared p, double t) {
    var k = 0.0;
    for (final (from, to) in p.rests) {
      if (!(t >= from && t < to + restOutB)) continue;
      final inK = from.isFinite ? smoothstep(from, from + restIn, t) : 1.0;
      k = math.max(k, inK * (1 - smoothstep(to - restOutA, to + restOutB, t)));
    }
    return k;
  }

  _Slot _slot(int k, int n, NotificationsPrepared p) {
    final rank = n - k;
    final own = p.cards[k].height;
    final gap = 10 * p.unit;
    if (rank < 0) return _Slot(p.top - 44 * p.unit, own, 0.96, 0, 1);
    if (rank == 0) return _Slot(p.top, own, 1, 1, 1);
    if (rank == 1) return _Slot(p.top + p.cards[n].height + gap, own, 1, 0.86, 1);
    final second = p.top + p.cards[n].height + gap;
    final h = p.cards[n - 1].height;
    final depth = math.min(rank - 1, 3).toDouble();
    final s = 1 - 0.05 * depth;
    return _Slot(second + h * (1 - s) + depth * 8 * p.unit, h, s, rank == 2 ? 0.6 : (rank == 3 ? 0.35 : 0), 0);
  }

  @override
  FrameDemand demand(NotificationsPrepared p, double t, MacEnv env) {
    final newest = _lastIndexWhere(p.starts, (s) => s <= t);
    // A card dropping in and the stack sliding under it: full rate.
    if (newest >= 0 && t - p.starts[newest] < arrive) return const FrameAnimating(120);
    // A rest fading in or out.
    for (final (from, to) in p.rests) {
      if (from.isFinite && t >= from && t < from + restIn) return const FrameAnimating(60);
      if (t >= to - restOutA && t < to + restOutB) return const FrameAnimating(60);
    }
    if (p.rests.any((r) => t >= r.$1 && t < r.$2)) return FrameAnimating(env.reduceMotion ? 10 : 24);
    if (newest >= 0) {
      final line = p.cards[newest].line;
      // While words are being sung the karaoke wipe moves.
      if (t < (line.words.isEmpty ? line.start : line.words.last.end) + 0.6) return const FrameAnimating(60);
    }
    double? next;
    for (final s in p.starts) {
      if (s > t) {
        next = s;
        break;
      }
    }
    for (final (from, to) in p.rests) {
      for (final x in [from, to - restOutA]) {
        if (x > t && (next == null || x < next)) next = x;
      }
    }
    return FrameIdle(next);
  }

  static int _lastIndexWhere(List<double> a, bool Function(double) test) {
    for (var i = a.length - 1; i >= 0; i--) {
      if (test(a[i])) return i;
    }
    return -1;
  }

  @override
  void paint(Canvas canvas, Size size, NotificationsPrepared p, double t, MacEnv env) {
    final newest = PhoneKit.lastIndex(p.starts, t);
    final age = newest >= 0 ? t - p.starts[newest] : 0.0;
    final settle = env.reduceMotion ? 1.0 : Ease.spring(age, response: 0.45, damping: 0.78);
    final rest = _restAmount(p, t);
    final u = p.unit;
    final x0 = (size.width - p.width) / 2;
    if (rest > 0.001) _restingPill(canvas, p, t, size.width, rest);
    if (newest >= 0) {
      for (var k = math.max(0, newest - 4); k <= newest; k++) {
        final a = _slot(k, newest - 1, p), b = _slot(k, newest, p);
        final m = _Slot.mix(a, b, settle);
        final op = m.opacity.clamp(0.0, 1.0) * (1 - 0.65 * rest);
        if (op <= 0.002) continue;
        canvas.save();
        canvas.translate(size.width / 2, m.y);
        canvas.scale(m.scale);
        canvas.translate(-size.width / 2, 0);
        canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, op));
        _card(canvas, p.cards[k], p, t, Rect.fromLTWH(x0, 0, p.width, m.height), m.content, k == newest ? settle : 1.0);
        canvas.restore();
        canvas.restore();
      }
      if (newest >= 2) {
        final n = _slot(newest - 2, newest, p);
        final a = settle.clamp(0.0, 1.0) * (1 - rest) + 0.2 * rest;
        MacText.draw(canvas, '${newest - 1} more', PhoneKit.font(math.max(6, 13 * u), FontWeight.w600), _dim.withValues(alpha: _dim.a * a.clamp(0.0, 1.0)),
            Offset(size.width / 2, n.y + n.height + 24 * u), anchor: MacAnchor.top);
      }
    }
  }

  void _card(Canvas canvas, _Card c, NotificationsPrepared p, double t, Rect r, double content, double landing) {
    final u = p.unit;
    final rr = RRect.fromRectAndRadius(r, Radius.circular(20 * u));
    canvas.drawRRect(rr, Paint()..color = p.fill);
    canvas.drawRRect(rr.deflate(0.5), macStroke(const Color.fromRGBO(255, 255, 255, 0.08), 1));
    final accent = c.cue.accentColor;
    if (content > 0.001) {
      canvas.save();
      canvas.clipRect(r);
      canvas.saveLayer(r, Paint()..color = Color.fromRGBO(0, 0, 0, content));
      final small = PhoneKit.font(math.max(5, 11 * u), FontWeight.w700);
      final headerH = MacText.measure('A', small).height;
      if (!c.widget) {
        final left = r.left + 16 * u, top = r.top + 14 * u;
        _glyph(canvas, c.cue.icon, Rect.fromLTWH(left, top, 40 * u, 40 * u), [accent, accent.withValues(alpha: 0.68), p.accents.last], symbol: c.cue.glyph);
        final colX = left + 40 * u + 12 * u;
        final colW = r.right - 16 * u - colX;
        final appText = c.cue.app.toUpperCase();
        final appFont = small.tracking(0.6);
        final appW = MacText.measure(appText, appFont).width;
        MacText.draw(canvas, appText, appFont, accent.withValues(alpha: 0.95), Offset(colX, top), anchor: MacAnchor.topLeading);
        final nowFont = PhoneKit.font(math.max(5, 11 * u), FontWeight.w500);
        final nowW = MacText.measure('now', nowFont).width;
        MacText.draw(canvas, 'now', nowFont, _dim, Offset(colX + colW, top), anchor: MacAnchor.topTrailing);
        final sub = c.cue.subtitle;
        if (sub != null) {
          final subFont = PhoneKit.font(math.max(5, 11 * u), FontWeight.w600);
          final avail = colW - appW - 6 * u - nowW - 6 * u - 8 * u;
          MacText.draw(canvas, PhoneKit.truncate('· $sub', subFont, math.max(avail, 4)), subFont, const Color.fromRGBO(255, 255, 255, 0.62), Offset(colX + appW + 6 * u, top),
              anchor: MacAnchor.topLeading);
        }
        PhoneKit.karaoke(canvas, _rows3(c.body), Offset(colX, top + headerH + 4 * u), t, base: const RGBA(1, 1, 1, 0.5), lit: const RGBA(1, 1, 1), glow: 0.35);
      } else {
        final body = _rows3(c.body);
        final colH = headerH + 6 * u + body.height;
        final rowH = math.max(76 * u, colH);
        final left = r.left + 16 * u, top = r.top + 16 * u;
        final tile = Rect.fromLTWH(left, top + (rowH - 76 * u) / 2, 76 * u, 76 * u);
        final tileRR = RRect.fromRectAndRadius(tile, Radius.circular(18 * u));
        canvas.drawRRect(tileRR, Paint()..shader = ui.Gradient.linear(tile.topLeft, tile.bottomRight, [accent, p.accents[1], accent.withValues(alpha: 0.75)], const [0, 0.5, 1]));
        PhoneKit.icon(canvas, c.cue.widgetIcon, 34 * u * 1.15, const Color(0xFFFFFFFF), tile.center, symbol: c.cue.widgetSymbol, pointSize: 34 * u);
        final colX = left + 76 * u + 16 * u;
        final colTop = top + (rowH - colH) / 2;
        MacText.draw(canvas, c.cue.widgetCaption.toUpperCase(), small.tracking(0.6), accent, Offset(colX, colTop), anchor: MacAnchor.topLeading);
        PhoneKit.karaoke(canvas, body, Offset(colX, colTop + headerH + 6 * u), t, base: const RGBA(1, 1, 1, 0.5), lit: const RGBA(1, 1, 1), glow: 0.35);
      }
      canvas.restore();
      canvas.restore();
    }
    if (landing < 0.98) {
      final a = (1 - landing).clamp(0.0, 1.0);
      final w = 1.5 * math.max(u, 0.5);
      canvas.drawRRect(
          rr.deflate(w / 2),
          macStroke(const Color(0xFFFFFFFF), w)
            ..shader = ui.Gradient.linear(r.centerLeft, r.centerRight, [for (final c in p.accents) c.withValues(alpha: c.a * a)], const [0, 0.5, 1]));
    }
  }

  /// SwiftUI's lineLimit(3): the body keeps at most three rows.
  static PhonePara _rows3(PhonePara b) {
    if (b.rows.length <= 3) return b;
    final keep = b.rows.take(3).toList();
    return PhonePara(b.words.where((w) => w.row < 3).toList(), keep, b.font, b.size, b.lineHeight, b.width);
  }

  void _glyph(Canvas canvas, IconData icon, Rect r, List<Color> accents, {String? symbol}) {
    canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(r.width * 0.27)),
        Paint()..shader = ui.Gradient.linear(r.topLeft, r.bottomRight, accents, [for (var i = 0; i < accents.length; i++) i / (accents.length - 1)]));
    PhoneKit.icon(canvas, icon, r.width * 0.5 * 1.15, const Color(0xFFFFFFFF), r.center, symbol: symbol, pointSize: r.width * 0.5);
  }

  void _restingPill(Canvas canvas, NotificationsPrepared p, double t, double W, double rest) {
    final u = p.unit;
    final w = 14 * u + 26 * u + 10 * u + 3 * 7 * u + 2 * 6 * u + 14 * u, h = 26 * u + 20 * u;
    final r = Rect.fromLTWH((W - w) / 2, p.top, w, h);
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, rest.clamp(0.0, 1.0)));
    canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(h / 2)), Paint()..color = p.fill);
    _glyph(canvas, Icons.music_note, Rect.fromLTWH(r.left + 14 * u, r.top + 10 * u, 26 * u, 26 * u), p.accents, symbol: 'music.note');
    for (var k = 0; k < 3; k++) {
      final phase = 0.5 + 0.5 * math.sin((t * 1.4 - k * 0.33) * 2 * math.pi);
      canvas.drawCircle(Offset(r.left + 14 * u + 26 * u + 10 * u + 3.5 * u + k * 13 * u, r.center.dy), 3.5 * u,
          Paint()..color = Color.fromRGBO(255, 255, 255, 0.35 + 0.6 * phase));
    }
    canvas.restore();
  }
}
