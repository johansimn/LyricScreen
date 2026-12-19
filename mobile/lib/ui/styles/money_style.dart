// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/lyric_context.dart';
import '../../core/style_catalog.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'mac_kit.dart';
import 'phone_kit.dart';

/// Money, ported from MoneyStyle.swift (Phone Screens): the song as a run of payments in a small
/// activity screen. Each line arrives at the top as a large payment card whose note is the lyric,
/// lit word by word; it shows a spinner, then a tick, and the balance in the header counts up.
/// When the next payment lands the card folds into a compact row and slides down the history.
class _Pay {
  _Pay(this.para, this.name, this.initials, this.amount, this.amountValue, this.isDebit, this.statusNoun, this.time, this.rowNote, this.tint0, this.tint1,
      this.arrive, this.tick, this.heroH);
  final PhonePara para;
  final String name, initials, amount;
  final double amountValue;
  final bool isDebit;
  final String statusNoun, time, rowNote;
  final RGBA tint0, tint1;
  final double arrive, tick, heroH;
}

class MoneyPrepared {
  MoneyPrepared(this.pays, this.arrivals, this.balance0, this.accent, this.panelFill, this.cardFill, this.pending, this.schedule, this.s, this.panel, this.headerY,
      this.listTop, this.listBottom, this.x, this.w);
  final List<_Pay> pays;
  final List<double> arrivals;
  final double balance0;
  final RGBA accent, panelFill, cardFill;
  final List<(double, double)> pending;
  final PhoneSchedule schedule;
  final double s;
  final Rect panel;
  final double headerY, listTop, listBottom, x, w;
  double get rowH => 72 * s;
  double get heroGap => 10 * s;
  double get pad => 18 * s;
}

class _Slot {
  _Slot(this.top, this.h, this.hero, this.alpha);
  double top, h, hero, alpha;
}

class MoneyStyle extends MacStyle<MoneyPrepared> {
  const MoneyStyle();

  @override
  String get id => 'money';

  static final lime = PhoneKit.rgba(0xC8F53F);
  static final _panelFill = PhoneKit.rgba(0x08100B, 0.62);
  static final _cardFill = PhoneKit.rgba(0x18241B, 0.96);
  static const _tints = [
    (0xC8F53F, 0x5EE07A), (0x41E296, 0x1FB6A6), (0xF4E04D, 0xA6E83F), //
    (0x7FE8C8, 0x41B8E2), (0xB6F08A, 0x3FCF8E), (0xE9F7A0, 0x9BDB4A),
  ];
  static const lead = 0.55, tickDelay = 0.42, swap = 0.16;
  static const _ink = Color(0xFF0B140D);

  static MacFont _rounded(double size, FontWeight w) =>
      MacFont(math.max(size, 1), family: LyricFontChoice.sfRounded.family, weight: w, fontFeatures: const [FontFeature.tabularFigures()], variable: true);

  @override
  MoneyPrepared prepare(MacTimeline tl, MacEnv env) {
    final u = PhoneKit.unit(env);
    final s = u * env.sizeScale;
    final W = env.W, H = env.H;
    final margin = math.max(12 * u, env.topInset + 8 * u);
    final panelW = math.min(680 * s, W - 2 * margin);
    final panel = Rect.fromLTWH((W - panelW) / 2, margin, panelW, H - 2 * margin);
    final inset = 16 * s;
    final x = panel.left + inset, w = panel.width - 2 * inset;
    final pad = 18 * s;
    final headerY = panel.top + 30 * s;
    final listTop = panel.top + 58 * s;
    final noteMax = w - 2 * pad;
    final rowNoteFont = PhoneKit.font(17 * s, FontWeight.w400);
    final rowNoteW = w - 44 * s - 14 * s - 130 * s;

    final rng = SeededRandom(env.seed, 0x6D6F6E);
    final balance0 = 24800 + (rng.unit() * 6400).roundToDouble() + PhoneKit.umod(rng.next(), 100) / 100;
    final baseMinutes = 21 * 60 + PhoneKit.umod(rng.next(), 150);
    final album = env.album;
    final accent = album != null ? album.light.mix(const RGBA(1, 1, 1), 0.56) : lime;
    final panelInk = album != null ? _panelFill.mix(album.shadow.alpha(0.84), 0.75) : _panelFill;
    final cardInk = album != null ? _cardFill.mix(album.shadow.mix(album.surface, 0.32).alpha(0.96), 0.8) : _cardFill;
    var lastName = -1;
    final pays = <_Pay>[];
    final windows = <(double, double, double)>[];
    var prevArrive = -1e9;
    for (var li = 0; li < tl.lines.length; li++) {
      final line = tl.lines[li];
      final r = SeededRandom(env.seed, 0x7061 + li * 31);
      final cue = LyricContext.moneyCue(line.text, li, seed: env.seed);
      final name = cue.counterparty;
      final parts = name.split(' ').where((p) => p.isNotEmpty && p != '·' && p != '&').take(2);
      final two = parts.map((p) => p.characters.first.toUpperCase()).join();
      final initials = two.isEmpty ? 'AP' : two;
      final isDebit = cue.amountValue < 0;
      var ni = PhoneKit.umod(r.next(), _tints.length);
      if (ni == lastName) ni = (ni + 1) % _tints.length;
      lastName = ni;
      const debit = (0xFF6B6B, 0xE63E58);
      final tint = isDebit ? debit : _tints[ni];
      final para = PhoneKit.layout(line.words, 37 * s, FontWeight.w600, noteMax, 3, minScale: 0.72, leading: 1.18);
      final heroH = pad + 50 * s + 8 * s + para.height + pad - 4 * s;
      final arrive = math.max(line.words.first.start - lead, prevArrive + 0.25);
      prevArrive = arrive;
      final minutes = baseMinutes + line.start ~/ 60;
      pays.add(_Pay(
        para,
        name,
        initials,
        (isDebit ? '-' : '+') + LyricContext.formatMoney(cue.amountValue.abs()),
        cue.amountValue,
        isDebit,
        cue.statusNoun,
        PhoneKit.clock(minutes),
        PhoneKit.truncate(line.words.map((w) => w.text).join(' '), rowNoteFont, rowNoteW),
        isDebit ? PhoneKit.rgba(debit.$1) : (album == null ? PhoneKit.rgba(tint.$1) : accent),
        isDebit ? PhoneKit.rgba(debit.$2) : (album != null ? album.surface.mix(accent, 0.72) : PhoneKit.rgba(tint.$2)),
        arrive,
        arrive + tickDelay,
        heroH,
      ));
      // Cards slide and fold at full rate; the spring's slow tail and the tick at 60.
      windows.add((arrive, arrive + 0.9, 120));
      windows.add((arrive + 0.9, arrive + 1.4, 60));
      for (final w in line.words) {
        windows.add((w.start, w.end + 0.52, 60));
      }
    }
    // Waiting: through the intro and any long instrumental gap, a quiet pending indicator.
    final pending = <(double, double)>[];
    for (var i = 0; i < pays.length; i++) {
      final from = i == 0 ? -1e9 : (pays[i - 1].para.words.isEmpty ? 0.0 : pays[i - 1].para.words.last.end) + 1.2;
      if (i == 0 || pays[i].arrive - from > 2.5) {
        pending.add((from, pays[i].arrive));
        if (!env.reduceMotion) {
          windows.add((math.max(from, -1), pays[i].arrive + 0.3, 30));
        } else {
          windows.add((from, from + 0.4, 30));
        }
      }
    }
    return MoneyPrepared(pays, [for (final p in pays) p.arrive], balance0, accent, panelInk, cardInk, pending, PhoneSchedule(windows), s, panel, headerY, listTop, panel.bottom - 8 * s, x, w);
  }

  static _Slot _slotAt(MoneyPrepared p, int i, int m) {
    final pay = p.pays[i];
    if (m < i) return _Slot(p.listTop - pay.heroH * 0.45, pay.heroH, 1, 0);
    if (m == i) return _Slot(p.listTop, pay.heroH, 1, 1);
    final r = m - 1 - i;
    const dim = [0.95, 0.72, 0.52, 0.38, 0.28, 0.2, 0.14];
    return _Slot(p.listTop + p.pays[m].heroH + p.heroGap + r * p.rowH, p.rowH, 0, r < dim.length ? dim[r] : 0.1);
  }

  static _Slot _blended(MoneyPrepared p, int i, int c, double t, bool motion) {
    final out = _slotAt(p, i, c);
    var m = c;
    while (m >= math.max(i, 0) && m >= 0 && t - p.arrivals[m] < 1.4) {
      final age = t - p.arrivals[m];
      final e = motion ? Ease.spring(age, response: 0.5, damping: 0.78) : Ease.inOutCubic(age / 0.35);
      final a = _slotAt(p, i, m - 1), b = _slotAt(p, i, m);
      final k = 1 - e;
      out.top += (a.top - b.top) * k;
      out.h += (a.h - b.h) * k;
      out.hero += (a.hero - b.hero) * smoothstep(0.62, 0.97, k);
      out.alpha += (a.alpha - b.alpha) * clamp01(m == i ? 1 - smoothstep(0, 0.3, age) : k);
      m -= 1;
    }
    return out;
  }

  static double _balance(MoneyPrepared p, double t) {
    final index = PhoneKit.lastIndex(p.arrivals, t);
    if (index < 0) return p.balance0;
    var total = p.balance0;
    for (var i = 0; i <= index; i++) {
      total += p.pays[i].amountValue * Ease.outCubic((t - p.pays[i].tick) / 0.7);
    }
    return total;
  }

  @override
  FrameDemand demand(MoneyPrepared p, double t, MacEnv env) => p.schedule.demand(t);

  @override
  void paint(Canvas canvas, Size size, MoneyPrepared p, double t, MacEnv env) {
    final s = p.s;
    final motion = !env.reduceMotion;
    final c = PhoneKit.lastIndex(p.arrivals, t);
    final slots = <(int, _Slot)>[];
    if (c >= 0) {
      for (var i = math.max(c - 8, 0); i <= c; i++) {
        final sl = _blended(p, i, c, t, motion);
        if (sl.alpha > 0.01 && sl.top < p.listBottom) slots.add((i, sl));
      }
    }
    final firstK = p.arrivals.isEmpty ? 0.0 : smoothstep(p.arrivals.first, p.arrivals.first + 0.25, t);
    var content = p.listTop + 96 * s * (1 - firstK);
    for (final (_, sl) in slots) {
      content = math.max(content, sl.top + sl.h);
    }
    final panel = Rect.fromLTWH(p.panel.left, p.panel.top, p.panel.width, math.min(p.panel.height, content + 14 * s - p.panel.top));
    final panelRR = RRect.fromRectAndRadius(panel, Radius.circular(30 * s));
    canvas.drawRRect(panelRR, Paint()..color = p.panelFill.color);
    canvas.drawRRect(panelRR, macStroke(const Color.fromRGBO(255, 255, 255, 0.07), math.max(1, s)));

    MacText.draw(canvas, 'Activity', PhoneKit.font(24 * s, FontWeight.w700), const Color(0xFFFFFFFF), Offset(p.x + 2 * s, p.headerY), anchor: MacAnchor.leading);
    for (final (a, b) in p.pending) {
      if (!(t >= a && t < b + 0.3)) continue;
      final k = smoothstep(a, a + 0.4, t) * (1 - smoothstep(b, b + 0.3, t));
      PhoneKit.dots(canvas, Offset(p.x + 112 * s, p.headerY + s), 3.4 * s, p.accent.color.withValues(alpha: p.accent.a * k), t, motion);
      break;
    }
    final balFont = _rounded(21 * s, FontWeight.w600);
    final bal = LyricContext.formatMoney(_balance(p, t));
    MacText.draw(canvas, bal, balFont, const Color(0xFFFFFFFF), Offset(p.x + p.w - 2 * s, p.headerY), anchor: MacAnchor.trailing);
    final balW = MacText.measure(bal, balFont).width;
    MacText.draw(canvas, 'Balance', PhoneKit.font(14 * s, FontWeight.w500), const Color.fromRGBO(255, 255, 255, 0.5), Offset(p.x + p.w - 2 * s - balW - 8 * s, p.headerY + s),
        anchor: MacAnchor.trailing);

    // The list: clipped under the header, fading out toward the bottom of the panel.
    final fadeTop = p.listBottom - math.min(110 * s, (p.listBottom - p.listTop) * 0.35);
    final clip = Rect.fromLTWH(p.panel.left, p.listTop - 4 * s, p.panel.width, panel.bottom - 6 * s - p.listTop + 4 * s);
    if (clip.height <= 0) return;
    canvas.saveLayer(clip, Paint());
    canvas.clipRect(clip);
    if (firstK < 1) {
      final k = 1 - firstK;
      final r = Rect.fromLTWH(p.x, p.listTop, p.w, 96 * s);
      _dashed(canvas, RRect.fromRectAndRadius(r, Radius.circular(20 * s)), Color.fromRGBO(255, 255, 255, 0.16 * k), 1.5 * s, 6 * s);
      MacText.draw(canvas, 'No payments yet', PhoneKit.font(20 * s, FontWeight.w600), Color.fromRGBO(255, 255, 255, 0.42 * k), Offset(r.center.dx, r.center.dy - 10 * s));
      PhoneKit.dots(canvas, Offset(r.center.dx, r.center.dy + 18 * s), 3.6 * s, Color.fromRGBO(255, 255, 255, 0.5 * k), t, motion);
    }
    for (final (i, sl) in slots) {
      final rect = Rect.fromLTWH(p.x, sl.top, p.w, math.max(sl.h, 1));
      if (sl.hero < 0.999) _row(canvas, p.pays[i], rect, sl.alpha * (1 - sl.hero), p);
      if (sl.hero > 0.001) _hero(canvas, p.pays[i], rect, sl.alpha * sl.hero, p, t, motion);
    }
    canvas.drawRect(
        clip,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(Offset(0, fadeTop), Offset(0, p.listBottom), const [Color(0xFFFFFFFF), Color(0x00FFFFFF)]));
    canvas.restore();
  }

  static void _dashed(Canvas canvas, RRect rr, Color color, double width, double dash) {
    final path = Path()..addRRect(rr);
    final out = Path();
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        out.addPath(m.extractPath(d, math.min(d + dash, m.length)), Offset.zero);
        d += 2 * dash;
      }
    }
    canvas.drawPath(out, macStroke(color, width));
  }

  static void _avatar(Canvas canvas, _Pay pay, Offset c, double d, MacFont font, double alpha) {
    final r = Rect.fromCenter(center: c, width: d, height: d);
    canvas.drawOval(r, Paint()..shader = ui.Gradient.linear(r.topLeft, r.bottomRight, [pay.tint0.alpha(alpha).color, pay.tint1.alpha(alpha).color]));
    MacText.draw(canvas, pay.initials, font, _ink.withValues(alpha: alpha), c);
  }

  static Path _check(Offset c, double r) => Path()
    ..moveTo(c.dx - r * 0.45, c.dy + r * 0.02)
    ..lineTo(c.dx - r * 0.1, c.dy + r * 0.36)
    ..lineTo(c.dx + r * 0.48, c.dy - r * 0.34);

  static void _badge(Canvas canvas, Offset c, double r, double t, double tick, MoneyPrepared p, bool motion, double alpha) {
    final s = p.s;
    canvas.drawCircle(c, r + 2.5 * s, Paint()..color = p.cardFill.alpha(alpha).color);
    final spin = 1 - smoothstep(tick, tick + swap, t);
    if (spin > 0) {
      final start = motion ? t * 2 * math.pi * 1.6 : 0.0;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.78), start, 4.4, false,
          macStroke(Color.fromRGBO(255, 255, 255, 0.7 * spin * alpha), math.max(1.6 * s, 0.8))..strokeCap = StrokeCap.round);
    }
    if (t < tick) return;
    final k = Ease.outBack((t - tick) / 0.28, 2.0);
    canvas.drawCircle(c, r * k, Paint()..color = p.accent.alpha(alpha).color);
    final draw = clamp01((t - tick - 0.08) / 0.22);
    if (draw > 0) {
      final path = _check(c, r);
      final trimmed = Path();
      for (final m in path.computeMetrics()) {
        trimmed.addPath(m.extractPath(0, m.length * draw), Offset.zero);
      }
      canvas.drawPath(
          trimmed,
          macStroke(_ink.withValues(alpha: alpha), math.max(2.2 * s, 1))
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round);
    }
  }

  static void _hero(Canvas canvas, _Pay pay, Rect rect, double alpha, MoneyPrepared p, double t, bool motion) {
    if (alpha <= 0.002) return;
    final s = p.s;
    canvas.saveLayer(rect.inflate(4 * s), Paint()..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0)));
    final card = RRect.fromRectAndRadius(rect, Radius.circular(22 * s));
    canvas.drawRRect(card, Paint()..color = p.cardFill.color);
    final roleColor = pay.isDebit ? const RGBA(1.0, 0.42, 0.44) : p.accent;
    final glow = clamp01((t - pay.tick) / 0.2) * (1 - smoothstep(pay.tick + 0.3, pay.tick + 1.6, t));
    canvas.drawRRect(card, macStroke(roleColor.alpha(0.14 + 0.45 * glow).color, math.max(1.2 * s, 0.6)));
    canvas.clipRRect(card);

    final pad = p.pad;
    final ac = Offset(rect.left + pad + 25 * s, rect.top + pad + 25 * s);
    _avatar(canvas, pay, ac, 50 * s, _rounded(18 * s, FontWeight.w700), 1);
    _badge(canvas, Offset(ac.dx + 18.5 * s, ac.dy + 18.5 * s), 9 * s, t, pay.tick, p, motion, 1);

    final tx = ac.dx + 25 * s + 14 * s;
    MacText.draw(canvas, pay.name, PhoneKit.font(20 * s, FontWeight.w600), const Color(0xFFFFFFFF), Offset(tx, ac.dy - 11 * s), anchor: MacAnchor.leading);
    final sent = t >= pay.tick;
    final sentK = smoothstep(pay.tick, pay.tick + swap, t);
    final statusAt = Offset(tx, ac.dy + 13 * s);
    final statusFont = PhoneKit.font(15 * s, FontWeight.w500);
    if (sentK < 1) {
      MacText.draw(canvas, pay.isDebit ? 'Authorizing…' : 'Pending…', statusFont, Color.fromRGBO(255, 255, 255, 0.5 * (1 - sentK)), statusAt, anchor: MacAnchor.leading);
    }
    if (sentK > 0) {
      MacText.draw(canvas, pay.statusNoun, statusFont, roleColor.alpha(roleColor.a * sentK).color, statusAt, anchor: MacAnchor.leading);
      final nw = MacText.measure('${pay.statusNoun} ', statusFont).width;
      MacText.draw(canvas, '· now', statusFont, Color.fromRGBO(255, 255, 255, 0.5 * sentK), statusAt.translate(nw, 0), anchor: MacAnchor.leading);
    }
    final pop = sent && motion ? 1 + 0.08 * math.sin(math.min((t - pay.tick) / 0.3, 1) * math.pi) : 1.0;
    final ap = Offset(rect.right - pad, ac.dy - s);
    final amtInk = pay.isDebit ? roleColor.mix(const RGBA(1, 1, 1), 0.25) : const RGBA(1, 1, 1);
    canvas.save();
    canvas.translate(ap.dx, ap.dy);
    canvas.scale(pop);
    MacText.draw(canvas, pay.amount, _rounded(29 * s, FontWeight.w700), amtInk.alpha(0.45 + 0.55 * sentK).color, Offset.zero, anchor: MacAnchor.trailing);
    canvas.restore();

    PhoneKit.paint(canvas, pay.para, Offset(rect.left + pad, ac.dy + 25 * s + 8 * s), t,
        dim: const Color.fromRGBO(255, 255, 255, 0.3), lit: const Color(0xFFFFFFFF), hot: roleColor.color, afterglow: 0.5);
    canvas.restore();
  }

  static void _row(Canvas canvas, _Pay pay, Rect rect, double alpha, MoneyPrepared p) {
    if (alpha <= 0.002) return;
    final s = p.s;
    canvas.saveLayer(rect.inflate(4 * s), Paint()..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0)));
    final cy = rect.center.dy;
    final roleColor = pay.isDebit ? const RGBA(1.0, 0.42, 0.44) : p.accent;
    canvas.drawRect(Rect.fromLTWH(rect.left + 6 * s, rect.top - 0.5, rect.width - 12 * s, math.max(1, s)), Paint()..color = const Color.fromRGBO(255, 255, 255, 0.07));
    final ac = Offset(rect.left + 6 * s + 21 * s, cy);
    _avatar(canvas, pay, ac, 42 * s, _rounded(14.5 * s, FontWeight.w700), 1);
    final bc = Offset(ac.dx + 15 * s, ac.dy + 15 * s);
    final br = 7 * s;
    canvas.drawCircle(bc, br + 2 * s, Paint()..color = PhoneKit.color(0x0E1610));
    canvas.drawCircle(bc, br, Paint()..color = roleColor.color);
    canvas.drawPath(
        _check(bc, br),
        macStroke(_ink, math.max(1.6 * s, 0.8))
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
    final tx = ac.dx + 21 * s + 14 * s;
    MacText.draw(canvas, pay.name, PhoneKit.font(18 * s, FontWeight.w600), const Color(0xFFFFFFFF), Offset(tx, cy - 11 * s), anchor: MacAnchor.leading);
    MacText.draw(canvas, pay.rowNote, PhoneKit.font(17 * s, FontWeight.w400), const Color.fromRGBO(255, 255, 255, 0.6), Offset(tx, cy + 12 * s), anchor: MacAnchor.leading);
    final rx = rect.right - 8 * s;
    final amtCol = pay.isDebit ? roleColor.mix(const RGBA(1, 1, 1), 0.25).color : const Color(0xFFFFFFFF);
    MacText.draw(canvas, pay.amount, _rounded(19 * s, FontWeight.w600), amtCol, Offset(rx, cy - 11 * s), anchor: MacAnchor.trailing);
    MacText.draw(canvas, pay.time, PhoneKit.font(14 * s, FontWeight.w400), const Color.fromRGBO(255, 255, 255, 0.45), Offset(rx, cy + 12 * s), anchor: MacAnchor.trailing);
    canvas.restore();
  }
}
