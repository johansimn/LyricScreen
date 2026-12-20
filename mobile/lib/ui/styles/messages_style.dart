// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';
import 'phone_kit.dart';

/// Messages, ported from MessagesStyle.swift (Phone Screens): the song as a chat thread in a
/// narrow centred column. One bubble per lyric line; incoming (left, graphite) and outgoing
/// (right, violet) alternate in runs of one to three lines, and only the last bubble of a run has
/// a tail. A bubble holds only the words sung so far: each new word fades in from 0.6x and springs
/// to size, the word being sung stays at 1.1x, and the bubble grows around them. Now and then a
/// line arrives as a shared card (a place, the weather, a ticket, a link...) with drawn art.
class _Palette {
  _Palette(AlbumBackground? album)
      : incoming = album != null ? album.surface.mix(PhoneKit.rgba(0x101019), 0.38) : PhoneKit.rgba(0x3D3C47, 0.95),
        outTop = album != null ? album.light.mix(PhoneKit.rgba(0x101019), 0.45) : PhoneKit.rgba(0x8B6CFF),
        outBottom = album != null ? album.surface.mix(PhoneKit.rgba(0x101019), 0.13) : PhoneKit.rgba(0x6A47F0),
        incomingText = album != null ? album.surface.mix(const RGBA(1, 1, 1), 0.86) : const RGBA(1, 1, 1),
        outgoingText = album != null ? album.light.mix(const RGBA(1, 1, 1), 0.75) : const RGBA(1, 1, 1),
        stamp = album != null ? album.light.mix(const RGBA(1, 1, 1), 0.65).alpha(0.82) : const RGBA(1, 1, 1, 0.55);
  final RGBA incoming, outTop, outBottom, incomingText, outgoingText, stamp;
  Color text(bool out) => (out ? outgoingText : incomingText).color;
}

class _Art {
  _Art(this.path, this.color, {this.stroke = 0, this.color2, this.start, this.end});
  final Path path;
  final RGBA color;
  final double stroke;
  final RGBA? color2;
  final Offset? start, end;
}

enum _Align { leading, center, trailing }

class _CardText {
  _CardText(this.text, this.x, this.y, this.size, {this.weight = FontWeight.w500, required this.color, this.align = _Align.leading, this.symbol});
  final String text;
  final double x, y, size;
  final FontWeight weight;
  final RGBA color;
  final _Align align;
  final IconData? symbol;
}

class _Card {
  _Card(this.artH, this.art, this.texts, this.caption, this.captionSymbol, this.width);
  final double artH;
  final List<_Art> art;
  final List<_CardText> texts;
  final String caption;
  final IconData captionSymbol;
  final double width;
}

class _Bubble {
  _Bubble(this.para, this.out, this.tail, this.gapAbove, this.appear, this.textW, this.textH, this.card);
  final PhonePara para;
  final bool out, tail;
  final double gapAbove, appear;
  final SettledSteps textW, textH;
  final _Card? card;
}

class _Typing {
  _Typing(this.show, this.hide, this.out, this.bubble);
  final double show, hide;
  final bool out;
  final int bubble;
}

class MessagesPrepared {
  MessagesPrepared(this.bubbles, this.typing, this.schedule, this.palette, this.s, this.colX, this.colW, this.stampY, this.bottomY)
      : appears = [for (final b in bubbles) b.appear];
  final List<_Bubble> bubbles;
  final List<double> appears;
  final List<_Typing> typing;
  final PhoneSchedule schedule;
  final _Palette palette;
  final double s, colX, colW, stampY, bottomY;
  double get threadTop => stampY + 14 * s;
  double get padH => 17 * s;
  double get padV => 10 * s;
  double get radius => 23 * s;
  Size get typingSize => Size(86 * s, 54 * s);
}

class _Place {
  const _Place(this.key, this.name, this.short, this.region, this.code, this.feature);
  final String key, name, short, region, code;
  final int feature;
}

enum _Kind { place, weather, music, ticket, palette, specimen, link, photo, delivery, food, saved, widget }

class _Attachment {
  _Attachment(this.kind, this.variant, this.title, this.subtitle, this.caption, this.captionSymbol,
      {this.flight = false, this.n1 = 0, this.n2 = 0, this.n3 = 0, this.extra = ''});
  final _Kind kind;
  final int variant;
  final bool flight;
  final String title, subtitle, caption;
  final IconData captionSymbol;
  final int n1, n2, n3;
  final String extra;
}

class MessagesStyle extends MacStyle<MessagesPrepared> {
  const MessagesStyle();

  @override
  String get id => 'messages';

  static const wordLead = 0.05, popTime = 0.3;

  @override
  MessagesPrepared prepare(MacTimeline tl, MacEnv env) {
    final u = PhoneKit.unit(env);
    final s = u * env.sizeScale;
    final W = env.W, H = env.H;
    final colW = math.min(560 * s, W - 28 * u);
    final colX = (W - colW) / 2;
    final padH = 17 * s;
    final fontSize = 35 * s;
    final maxBubble = colW * 0.76;
    final cardW = math.min(colW * 0.78, maxBubble);

    final rng = SeededRandom(env.seed, 0x6D7367);
    var out = rng.unit() < 0.5;
    var runLeft = 1 + PhoneKit.umod(rng.next(), 3);
    final bubbles = <_Bubble>[];
    final windows = <(double, double, double)>[];
    final n = tl.lines.length;
    for (var li = 0; li < n; li++) {
      final line = tl.lines[li];
      if (runLeft == 0) {
        out = !out;
        runLeft = 1 + PhoneKit.umod(rng.next(), 3);
      }
      runLeft -= 1;
      final tail = runLeft == 0 || li == n - 1;
      final same = bubbles.isEmpty || bubbles.last.out == out;
      final gapAbove = bubbles.isEmpty ? 0.0 : (same ? 5 * s : 16 * s);
      _Card? card;
      if (line.words.length <= 12) {
        final att = _attachment(line, li, env);
        if (att != null) card = _makeCard(att, cardW, (cardW * 0.46).roundToDouble(), s, cardW - 2 * padH - 20 * s, env);
      }
      final textMax = ((card?.width ?? maxBubble) - 2 * padH) / (env.reduceMotion ? 1 : 1.16);
      final para = PhoneKit.layout(line.words, fontSize, FontWeight.w500, textMax, 6, minScale: 0.8, leading: 1.22);
      final appear = line.words.first.start - wordLead - 0.05;
      final times = [for (final w in para.words) w.start - wordLead - 0.12];
      final first = para.grown(1);
      bubbles.add(_Bubble(
        para,
        out,
        tail,
        gapAbove,
        appear,
        SettledSteps(times: times, values: [for (var k = 1; k <= para.words.length; k++) para.grown(k).width], initial: first.width, duration: 0.22, ease: PhoneKit.glide),
        SettledSteps(times: times, values: [for (var k = 1; k <= para.words.length; k++) para.grown(k).height], initial: first.height, duration: 0.26, ease: PhoneKit.glide),
        card,
      ));

      // The thread scrolls and the bubble springs in: full rate. A new word springs in and the
      // bubble grows around it (full rate), then only settles in scale (60).
      windows.add((appear, appear + 0.75, 120));
      if (card != null) windows.add((appear + 0.35, appear + 1.0, 60));
      for (final w in para.words) {
        windows.add((w.start - wordLead, w.start + 0.4, 120));
        windows.add((w.start + 0.4, w.start + 0.7, 60));
        windows.add((w.end, w.end + 0.32, 60)); // 1.1x settles back
      }
    }
    // Typing indicator: through the intro, and in any gap long enough to notice.
    final typing = <_Typing>[];
    for (var bi = 0; bi < bubbles.length; bi++) {
      final b = bubbles[bi];
      final prevEnd = bi == 0 ? -1e9 : (bubbles[bi - 1].para.words.isEmpty ? 0.0 : bubbles[bi - 1].para.words.last.end) + 0.6;
      final show = bi == 0 ? -1e9 : prevEnd + 0.4;
      if (b.appear - math.max(show, 0) < (bi == 0 ? 0.3 : 1.6)) continue;
      typing.add(_Typing(show, b.appear, b.out, bi));
      if (env.reduceMotion) {
        windows.add((show, show + 0.35, 30));
        windows.add((b.appear, b.appear + 0.35, 30));
      } else {
        // The thread scrolls up to make room for the indicator (full rate), then its dots bob.
        windows.add((math.max(show, -1), b.appear + 0.35, 30));
        if (bi > 0) windows.add((show, show + 0.32, 120));
      }
    }
    final stampY = env.topInset + math.max(16 * s, 10 * u);
    final bottomMargin = env.fullScreen ? math.max(14 * u, 74.0) : 14 * u;
    return MessagesPrepared(bubbles, typing, PhoneSchedule(windows), _Palette(env.album), s, colX, colW, stampY, H - bottomMargin);
  }

  @override
  FrameDemand demand(MessagesPrepared p, double t, MacEnv env) => p.schedule.demand(t);

  // MARK: Drawing

  @override
  void paint(Canvas canvas, Size size, MessagesPrepared p, double t, MacEnv env) {
    final s = p.s;
    MacText.draw(canvas, 'Messages', PhoneKit.font(14 * s, FontWeight.w600), p.palette.stamp.color, Offset(p.colX + p.colW / 2, p.stampY));

    final fadeEnd = p.threadTop + (p.bottomY - p.threadTop) * 0.32;
    final mask = Rect.fromLTWH(0, p.threadTop - 2, p.colX * 2 + p.colW, p.bottomY - p.threadTop + 40 * s);
    canvas.saveLayer(mask, Paint());
    canvas.clipRect(mask);

    var y = p.bottomY;
    final c = PhoneKit.lastIndex(p.appears, t);
    final motion = !env.reduceMotion;
    double? newestFrom;
    _Typing? ty;
    for (final x in p.typing) {
      if (t >= x.show && t < x.hide + popTime) ty = x;
    }
    if (ty != null) {
      final ts = p.typingSize;
      final gapAbove = p.bubbles[ty.bubble].gapAbove;
      if (t < ty.hide) {
        final k = Ease.outCubic((t - ty.show) / 0.3);
        _drawTyping(canvas, p, ty.out, y, k, 0.7 + 0.3 * k, t, motion);
        y -= (ts.height + gapAbove) * PhoneKit.glide((t - ty.show) / 0.3);
      } else {
        final k = Ease.outCubic((t - ty.hide) / popTime);
        _drawTyping(canvas, p, ty.out, y, 1 - k, 1, t, motion);
        newestFrom = ts.height + gapAbove;
      }
    }
    var i = c;
    while (i >= 0 && y > p.threadTop - 20 * s) {
      final b = p.bubbles[i];
      final age = t - b.appear;
      final sz = _bubbleSize(b, p, t, motion);
      final rect = Rect.fromLTWH(b.out ? p.colX + p.colW - sz.width : p.colX, y - sz.height, sz.width, sz.height);
      final pop = motion ? 0.5 + 0.5 * Ease.spring(age, response: 0.36, damping: 0.66) : 1.0;
      _drawBubble(canvas, b, rect, p, t, age < 1 ? pop : 1, smoothstep(0, 0.1, age), motion);
      final full = sz.height + b.gapAbove;
      if (i == c && age < popTime) {
        final k = PhoneKit.glide(age / popTime);
        y -= newestFrom != null ? newestFrom + (full - newestFrom) * k : full * k;
      } else {
        y -= full;
      }
      i -= 1;
    }
    canvas.drawRect(
        mask,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(Offset(0, p.threadTop), Offset(0, fadeEnd), const [Color(0x00FFFFFF), Color(0xFFFFFFFF)]));
    canvas.restore();
  }

  static Size _bubbleSize(_Bubble b, MessagesPrepared p, double t, bool motion) {
    final painted = _paintedTextSize(b.para, t, motion);
    final tw = math.max(b.textW.valueAt(t), painted.width);
    final th = math.max(b.textH.valueAt(t), painted.height);
    final card = b.card;
    if (card != null) return Size(card.width, card.artH + th + 2 * p.padV + 22 * p.s);
    final h = th + 2 * p.padV;
    return Size(math.max(tw + 2 * p.padH, h), h);
  }

  static Path _bubblePath(Rect r, double radius, bool tail, bool out, double s) {
    final rad = math.min(radius, math.min(r.width / 2, r.height / 2));
    if (!tail) return Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(rad)));
    final left = r.left, right = r.right, top = r.top, bottom = r.bottom;
    final corner = rad * 0.55228475;
    final foot = math.min(15 * s, r.height / 2);
    final path = Path()
      ..moveTo(left + rad, top)
      ..lineTo(right - rad, top)
      ..cubicTo(right - rad + corner, top, right, top + rad - corner, right, top + rad)
      ..lineTo(right, bottom - foot)
      ..cubicTo(right, bottom - foot * 0.3, right + 4 * s, bottom - 2 * s, right + 8 * s, bottom - 0.6 * s)
      ..quadraticBezierTo(right + 3 * s, bottom + 1.5 * s, right - 10 * s, bottom)
      ..lineTo(left + rad, bottom)
      ..cubicTo(left + rad - corner, bottom, left, bottom - rad + corner, left, bottom - rad)
      ..lineTo(left, top + rad)
      ..cubicTo(left, top + rad - corner, left + rad - corner, top, left + rad, top)
      ..close();
    if (out) return path;
    final m = Float64List(16)
      ..[0] = -1
      ..[5] = 1
      ..[10] = 1
      ..[12] = left + right
      ..[15] = 1;
    return path.transform(m);
  }

  static void _fillBubble(Canvas canvas, Path path, Rect rect, bool out, _Palette palette) {
    if (out) {
      canvas.drawPath(path, Paint()..shader = ui.Gradient.linear(Offset(0, rect.top), Offset(0, rect.bottom), [palette.outTop.color, palette.outBottom.color]));
    } else {
      canvas.drawPath(path, Paint()..color = palette.incoming.color);
    }
  }

  static void _drawBubble(Canvas canvas, _Bubble b, Rect rect, MessagesPrepared p, double t, double pop, double alpha, bool motion) {
    if (alpha <= 0.001) return;
    final s = p.s;
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0)));
    if (pop != 1) {
      final anchor = Offset(b.out ? rect.right : rect.left, rect.bottom);
      canvas.translate(anchor.dx, anchor.dy);
      canvas.scale(pop);
      canvas.translate(-anchor.dx, -anchor.dy);
    }
    final path = _bubblePath(rect, p.radius, b.tail, b.out, s);
    _fillBubble(canvas, path, rect, b.out, p.palette);
    final textColor = p.palette.text(b.out);
    var textTop = rect.top + p.padV;
    final card = b.card;
    if (card != null) {
      canvas.save();
      canvas.clipPath(path);
      canvas.clipRect(Rect.fromLTWH(rect.left, rect.top, rect.width, card.artH));
      canvas.translate(rect.left, rect.top);
      final age = t - b.appear;
      final reveal = motion ? Ease.outCubic(clamp01(age / 0.55)) : 1.0;
      final zoom = 1.06 - 0.06 * reveal;
      if (zoom != 1) {
        canvas.translate(card.width / 2, card.artH / 2);
        canvas.scale(zoom);
        canvas.translate(-card.width / 2, -card.artH / 2);
      }
      for (final layer in card.art) {
        final paint = Paint();
        final c2 = layer.color2;
        if (c2 != null && layer.start != null && layer.end != null) {
          paint.shader = ui.Gradient.linear(layer.start!, layer.end!, [layer.color.color, c2.color]);
        } else if (layer.stroke > 0) {
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = layer.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = layer.color.color;
        } else {
          paint.color = layer.color.color;
        }
        canvas.drawPath(layer.path, paint);
      }
      for (final tx in card.texts) {
        final anchor = switch (tx.align) { _Align.leading => MacAnchor.leading, _Align.center => MacAnchor.center, _Align.trailing => MacAnchor.trailing };
        final sym = tx.symbol;
        if (sym != null) {
          final g = tx.size * 1.1;
          final dx = switch (tx.align) { _Align.leading => g / 2, _Align.center => 0.0, _Align.trailing => -g / 2 };
          PhoneKit.icon(canvas, sym, g, tx.color.color, Offset(tx.x + dx, tx.y), pointSize: tx.size, weight: tx.weight.value);
        } else {
          MacText.draw(canvas, tx.text, PhoneKit.font(tx.size, tx.weight), tx.color.color, Offset(tx.x, tx.y), anchor: anchor);
        }
      }
      if (motion && age >= 0 && age < 0.95) {
        final k = clamp01(age / 0.95);
        final sweepX = -card.width * 0.35 + (card.width * 1.65) * k;
        final band = Path()
          ..moveTo(sweepX - 42 * s, 0)
          ..lineTo(sweepX + 18 * s, 0)
          ..lineTo(sweepX - 18 * s, card.artH)
          ..lineTo(sweepX - 78 * s, card.artH)
          ..close();
        canvas.drawPath(band, Paint()..color = Color.fromRGBO(255, 255, 255, 0.16 * math.sin(math.pi * k)));
      }
      canvas.restore();
      textTop += card.artH;
      final capY = rect.bottom - p.padV - 8 * s;
      final capFont = PhoneKit.font(13.5 * s, FontWeight.w500);
      PhoneKit.icon(canvas, card.captionSymbol, 13 * s * 1.1, textColor.withValues(alpha: textColor.a * 0.82), Offset(rect.left + p.padH + 13 * s * 0.55, capY),
          pointSize: 13 * s);
      MacText.draw(canvas, card.caption, capFont, textColor.withValues(alpha: textColor.a * 0.72), Offset(rect.left + p.padH + 17 * s, capY), anchor: MacAnchor.leading);
    }
    _drawWords(canvas, b.para, Offset(rect.left + p.padH, textTop), t, motion, textColor);
    canvas.restore();
  }

  static bool _rowIsSettled(PhoneWord last, double t) => t >= last.end + 0.32 && t >= last.start + 0.72;

  static double _wordScale(PhoneWord word, double t, bool motion) {
    if (!motion) return 1;
    final age = t - (word.start - wordLead);
    final hot = smoothstep(word.start - wordLead, word.start + 0.08, t) * (1 - smoothstep(word.end, word.end + 0.28, t));
    return 0.6 + 0.4 * Ease.spring(age, response: 0.32, damping: 0.6) + 0.1 * hot;
  }

  static Size _paintedTextSize(PhonePara para, double t, bool motion) {
    var w = 0.0, h = 0.0;
    for (final row in para.rows) {
      if (t < para.words[row.first].start - wordLead) break;
      h += para.lineHeight;
      if (_rowIsSettled(para.words[row.last], t)) {
        w = math.max(w, row.width);
        continue;
      }
      var shift = 0.0;
      for (var wi = row.first; wi <= row.last; wi++) {
        final word = para.words[wi];
        if (t < word.start - wordLead) break;
        shift += (_wordScale(word, t, motion) - 1) * word.w;
        w = math.max(w, word.x + word.w + shift);
      }
    }
    return Size(w, h);
  }

  static void _drawWords(Canvas canvas, PhonePara para, Offset origin, double t, bool motion, Color ink) {
    final lh = para.lineHeight;
    for (var ri = 0; ri < para.rows.length; ri++) {
      final row = para.rows[ri];
      final first = para.words[row.first], last = para.words[row.last];
      if (t < first.start - wordLead) break;
      final y = origin.dy + (ri + 0.5) * lh;
      if (_rowIsSettled(last, t)) {
        MacText.draw(canvas, row.text, para.font, ink, Offset(origin.dx, y), anchor: MacAnchor.leading);
        continue;
      }
      var shift = 0.0;
      for (var wi = row.first; wi <= row.last; wi++) {
        final w = para.words[wi];
        final age = t - (w.start - wordLead);
        if (age < 0) break;
        final sc = _wordScale(w, t, motion);
        canvas.save();
        canvas.translate(origin.dx + w.x + shift, y);
        if (sc != 1) canvas.scale(sc);
        MacText.draw(canvas, w.text, para.font, ink.withValues(alpha: ink.a * smoothstep(0, 0.12, age)), Offset.zero, anchor: MacAnchor.leading);
        canvas.restore();
        shift += (sc - 1) * w.w;
      }
    }
  }

  static void _drawTyping(Canvas canvas, MessagesPrepared p, bool out, double bottom, double alpha, double scale, double t, bool motion) {
    if (alpha <= 0.001) return;
    final ts = p.typingSize;
    final rect = Rect.fromLTWH(out ? p.colX + p.colW - ts.width : p.colX, bottom - ts.height, ts.width, ts.height);
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0)));
    final anchor = Offset(out ? rect.right : rect.left, rect.bottom);
    canvas.translate(anchor.dx, anchor.dy);
    canvas.scale(scale);
    canvas.translate(-anchor.dx, -anchor.dy);
    _fillBubble(canvas, _bubblePath(rect, ts.height / 2, true, out, p.s), rect, out, p.palette);
    final ink = p.palette.text(out);
    PhoneKit.dots(canvas, Offset(rect.center.dx, rect.center.dy + 1.5 * p.s), 5.2 * p.s, ink.withValues(alpha: ink.a * 0.9), t, motion);
    canvas.restore();
  }

  // MARK: - Content-aware attachments

  static const _placesRaw = [
    _Place('john wayne airport', 'John Wayne Airport', 'John Wayne', 'Santa Ana, California', 'SNA', 0),
    _Place('santa ana', 'Santa Ana', 'Santa Ana', 'California', 'SNA', 0),
    _Place('los angeles', 'Los Angeles', 'Los Angeles', 'California', 'LAX', 0),
    _Place('san francisco', 'San Francisco', 'San Francisco', 'California', 'SFO', 0),
    _Place('san diego', 'San Diego', 'San Diego', 'California', 'SAN', 0),
    _Place('santa monica', 'Santa Monica', 'Santa Monica', 'California', '', 0),
    _Place('orange county', 'Orange County', 'Orange County', 'California', 'SNA', 0),
    _Place('new york', 'New York', 'New York', 'New York', 'JFK', 1),
    _Place('new york city', 'New York', 'New York', 'New York', 'JFK', 1),
    _Place('brooklyn', 'Brooklyn', 'Brooklyn', 'New York', 'JFK', 1),
    _Place('manhattan', 'Manhattan', 'Manhattan', 'New York', 'JFK', 1),
    _Place('london', 'London', 'London', 'United Kingdom', 'LHR', 1),
    _Place('paris', 'Paris', 'Paris', 'France', 'CDG', 1),
    _Place('amsterdam', 'Amsterdam', 'Amsterdam', 'Netherlands', 'AMS', 2),
    _Place('tokyo', 'Tokyo', 'Tokyo', 'Japan', 'HND', 1),
    _Place('shibuya', 'Shibuya', 'Shibuya', 'Tokyo, Japan', 'HND', 1),
    _Place('kerala', 'Kerala', 'Kerala', 'India', 'COK', 3),
    _Place('kochi', 'Kochi', 'Kochi', 'Kerala, India', 'COK', 3),
    _Place('munnar', 'Munnar', 'Munnar', 'Kerala, India', 'COK', 3),
    _Place('osaka', 'Osaka', 'Osaka', 'Japan', 'KIX', 1),
    _Place('umeda', 'Umeda Sky Building', 'Umeda', 'Osaka, Japan', 'KIX', 1),
    _Place('kyoto', 'Kyoto', 'Kyoto', 'Japan', 'KIX', 3),
    _Place('nara', 'Nara', 'Nara', 'Japan', 'KIX', 3),
    _Place('kobe', 'Kobe', 'Kobe', 'Japan', 'KIX', 0),
    _Place('yokohama', 'Yokohama', 'Yokohama', 'Japan', 'HND', 0),
    _Place('nagoya', 'Nagoya', 'Nagoya', 'Japan', 'NGO', 1),
    _Place('sapporo', 'Sapporo', 'Sapporo', 'Hokkaido, Japan', 'CTS', 3),
    _Place('fukuoka', 'Fukuoka', 'Fukuoka', 'Japan', 'FUK', 0),
    _Place('okinawa', 'Okinawa', 'Okinawa', 'Japan', 'OKA', 3),
    _Place('hokkaido', 'Hokkaido', 'Hokkaido', 'Japan', 'CTS', 3),
    _Place('mount fuji', 'Mount Fuji', 'Mt. Fuji', 'Shizuoka, Japan', '', 3),
    _Place('fuji', 'Mount Fuji', 'Mt. Fuji', 'Japan', '', 3),
    _Place('mumbai', 'Mumbai', 'Mumbai', 'India', 'BOM', 0),
    _Place('new delhi', 'New Delhi', 'Delhi', 'India', 'DEL', 1),
    _Place('delhi', 'Delhi', 'Delhi', 'India', 'DEL', 1),
    _Place('bengaluru', 'Bengaluru', 'Bengaluru', 'India', 'BLR', 3),
    _Place('bangalore', 'Bangalore', 'Bangalore', 'India', 'BLR', 3),
    _Place('chennai', 'Chennai', 'Chennai', 'India', 'MAA', 0),
    _Place('kolkata', 'Kolkata', 'Kolkata', 'India', 'CCU', 1),
    _Place('hyderabad', 'Hyderabad', 'Hyderabad', 'India', 'HYD', 1),
    _Place('goa', 'Goa', 'Goa', 'India', 'GOI', 0),
    _Place('seoul', 'Seoul', 'Seoul', 'South Korea', 'ICN', 1),
    _Place('busan', 'Busan', 'Busan', 'South Korea', 'PUS', 0),
    _Place('singapore', 'Singapore', 'Singapore', 'Singapore', 'SIN', 0),
    _Place('hong kong', 'Hong Kong', 'Hong Kong', 'Hong Kong', 'HKG', 0),
    _Place('shanghai', 'Shanghai', 'Shanghai', 'China', 'PVG', 0),
    _Place('beijing', 'Beijing', 'Beijing', 'China', 'PEK', 1),
    _Place('bangkok', 'Bangkok', 'Bangkok', 'Thailand', 'BKK', 2),
    _Place('sydney', 'Sydney', 'Sydney', 'Australia', 'SYD', 0),
    _Place('melbourne', 'Melbourne', 'Melbourne', 'Australia', 'MEL', 0),
    _Place('auckland', 'Auckland', 'Auckland', 'New Zealand', 'AKL', 0),
    _Place('toronto', 'Toronto', 'Toronto', 'Canada', 'YYZ', 0),
    _Place('vancouver', 'Vancouver', 'Vancouver', 'Canada', 'YVR', 0),
    _Place('montreal', 'Montreal', 'Montreal', 'Canada', 'YUL', 1),
    _Place('mexico city', 'Mexico City', 'Mexico City', 'Mexico', 'MEX', 1),
    _Place('rio', 'Rio de Janeiro', 'Rio', 'Brazil', 'GIG', 0),
    _Place('sao paulo', 'São Paulo', 'São Paulo', 'Brazil', 'GRU', 1),
    _Place('buenos aires', 'Buenos Aires', 'Buenos Aires', 'Argentina', 'EZE', 1),
    _Place('chicago', 'Chicago', 'Chicago', 'Illinois', 'ORD', 0),
    _Place('miami', 'Miami', 'Miami', 'Florida', 'MIA', 0),
    _Place('seattle', 'Seattle', 'Seattle', 'Washington', 'SEA', 0),
    _Place('portland', 'Portland', 'Portland', 'Oregon', 'PDX', 3),
    _Place('boston', 'Boston', 'Boston', 'Massachusetts', 'BOS', 0),
    _Place('atlanta', 'Atlanta', 'Atlanta', 'Georgia', 'ATL', 1),
    _Place('houston', 'Houston', 'Houston', 'Texas', 'IAH', 1),
    _Place('dallas', 'Dallas', 'Dallas', 'Texas', 'DFW', 1),
    _Place('austin', 'Austin', 'Austin', 'Texas', 'AUS', 1),
    _Place('denver', 'Denver', 'Denver', 'Colorado', 'DEN', 3),
    _Place('phoenix', 'Phoenix', 'Phoenix', 'Arizona', 'PHX', 3),
    _Place('las vegas', 'Las Vegas', 'Las Vegas', 'Nevada', 'LAS', 3),
    _Place('vegas', 'Las Vegas', 'Las Vegas', 'Nevada', 'LAS', 3),
    _Place('new orleans', 'New Orleans', 'New Orleans', 'Louisiana', 'MSY', 0),
    _Place('nashville', 'Nashville', 'Nashville', 'Tennessee', 'BNA', 1),
    _Place('detroit', 'Detroit', 'Detroit', 'Michigan', 'DTW', 1),
    _Place('philadelphia', 'Philadelphia', 'Philadelphia', 'Pennsylvania', 'PHL', 1),
    _Place('washington', 'Washington', 'Washington', 'District of Columbia', 'DCA', 1),
    _Place('honolulu', 'Honolulu', 'Honolulu', 'Hawaii', 'HNL', 3),
    _Place('hawaii', 'Hawaii', 'Hawaii', 'United States', 'HNL', 3),
    _Place('berlin', 'Berlin', 'Berlin', 'Germany', 'BER', 1),
    _Place('munich', 'Munich', 'Munich', 'Germany', 'MUC', 1),
    _Place('rome', 'Rome', 'Rome', 'Italy', 'FCO', 1),
    _Place('milan', 'Milan', 'Milan', 'Italy', 'MXP', 1),
    _Place('venice', 'Venice', 'Venice', 'Italy', 'VCE', 2),
    _Place('madrid', 'Madrid', 'Madrid', 'Spain', 'MAD', 1),
    _Place('barcelona', 'Barcelona', 'Barcelona', 'Spain', 'BCN', 0),
    _Place('lisbon', 'Lisbon', 'Lisbon', 'Portugal', 'LIS', 0),
    _Place('vienna', 'Vienna', 'Vienna', 'Austria', 'VIE', 1),
    _Place('prague', 'Prague', 'Prague', 'Czechia', 'PRG', 1),
    _Place('stockholm', 'Stockholm', 'Stockholm', 'Sweden', 'ARN', 2),
    _Place('oslo', 'Oslo', 'Oslo', 'Norway', 'OSL', 0),
    _Place('copenhagen', 'Copenhagen', 'Copenhagen', 'Denmark', 'CPH', 2),
    _Place('helsinki', 'Helsinki', 'Helsinki', 'Finland', 'HEL', 0),
    _Place('reykjavik', 'Reykjavik', 'Reykjavik', 'Iceland', 'KEF', 3),
    _Place('dublin', 'Dublin', 'Dublin', 'Ireland', 'DUB', 0),
    _Place('edinburgh', 'Edinburgh', 'Edinburgh', 'Scotland', 'EDI', 1),
    _Place('manchester', 'Manchester', 'Manchester', 'United Kingdom', 'MAN', 1),
    _Place('liverpool', 'Liverpool', 'Liverpool', 'United Kingdom', 'LPL', 0),
    _Place('glasgow', 'Glasgow', 'Glasgow', 'Scotland', 'GLA', 1),
    _Place('dubai', 'Dubai', 'Dubai', 'United Arab Emirates', 'DXB', 3),
    _Place('cairo', 'Cairo', 'Cairo', 'Egypt', 'CAI', 3),
    _Place('cape town', 'Cape Town', 'Cape Town', 'South Africa', 'CPT', 0),
    _Place('lagos', 'Lagos', 'Lagos', 'Nigeria', 'LOS', 0),
    _Place('nairobi', 'Nairobi', 'Nairobi', 'Kenya', 'NBO', 3),
    _Place('istanbul', 'Istanbul', 'Istanbul', 'Türkiye', 'IST', 0),
    _Place('athens', 'Athens', 'Athens', 'Greece', 'ATH', 0),
    _Place('tel aviv', 'Tel Aviv', 'Tel Aviv', 'Israel', 'TLV', 0),
    _Place('moscow', 'Moscow', 'Moscow', 'Russia', 'SVO', 1),
    _Place('lax', 'Los Angeles', 'Los Angeles', 'California · LAX', 'LAX', 0),
    _Place('jfk', 'New York', 'New York', 'New York · JFK', 'JFK', 1),
    _Place('lhr', 'London', 'London', 'United Kingdom · LHR', 'LHR', 1),
    _Place('cdg', 'Paris', 'Paris', 'France · CDG', 'CDG', 1),
    _Place('ams', 'Amsterdam', 'Amsterdam', 'Netherlands · AMS', 'AMS', 2),
    _Place('hnd', 'Tokyo', 'Tokyo', 'Japan · HND', 'HND', 1),
    _Place('nrt', 'Tokyo', 'Tokyo', 'Japan · NRT', 'NRT', 1),
    _Place('kix', 'Osaka', 'Osaka', 'Japan · KIX', 'KIX', 1),
    _Place('sna', 'John Wayne Airport', 'John Wayne', 'Santa Ana, California · SNA', 'SNA', 0),
    _Place('cok', 'Kochi', 'Kochi', 'Kerala, India · COK', 'COK', 3),
  ];

  /// Longest keys first (a stable sort, as Swift's), so "john wayne airport" wins over "john wayne".
  static final List<_Place> _places = () {
    final idx = List<int>.generate(_placesRaw.length, (i) => i);
    int words(_Place p) => p.key.split(' ').length;
    idx.sort((a, b) {
      final d = words(_placesRaw[b]) - words(_placesRaw[a]);
      return d != 0 ? d : a - b;
    });
    return [for (final i in idx) _placesRaw[i]];
  }();

  static final _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  static List<String> _tokens(MacLine line) => [
        for (final w in line.words)
          for (final part in w.text.toLowerCase().split(_nonWord))
            if (part.isNotEmpty) part,
      ];

  static List<_Place> _detectPlaces(List<String> tokens) {
    final used = List<bool>.filled(tokens.length, false);
    final found = <(int, _Place)>[];
    for (final place in _places) {
      final parts = place.key.split(' ');
      if (parts.isEmpty || parts.length > tokens.length) continue;
      var i = 0;
      while (i + parts.length <= tokens.length) {
        var match = true;
        for (var k = 0; k < parts.length; k++) {
          if (used[i + k] || tokens[i + k] != parts[k]) {
            match = false;
            break;
          }
        }
        if (match) {
          for (var k = i; k < i + parts.length; k++) {
            used[k] = true;
          }
          found.add((i, place));
          i += parts.length;
        } else {
          i += 1;
        }
      }
    }
    final order = List<int>.generate(found.length, (i) => i)..sort((a, b) => found[a].$1 != found[b].$1 ? found[a].$1 - found[b].$1 : a - b);
    final seen = <String>{};
    return [for (final i in order) if (seen.add(found[i].$2.name)) found[i].$2];
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static _Attachment? _attachment(MacLine line, int li, MacEnv env) {
    final tk = _tokens(line);
    if (tk.isEmpty) return null;
    final phrase = ' ${tk.join(' ')} ';
    final set = tk.toSet();
    bool has(List<String> words) => words.any(set.contains);
    final rng = SeededRandom(env.seed ^ macStableHash(line.text), 0xCA2D + li);

    // 1. Places and routes.
    final found = _detectPlaces(tk);
    if (found.isNotEmpty) {
      final first = found.first;
      if (found.length >= 2) {
        final a = found[0], b = found[1];
        final travel = has(const ['flight', 'flights', 'flying', 'fly', 'flew', 'airport', 'airports', 'plane', 'airplane', 'boarding', 'departure', 'departures', 'terminal', 'airline']) ||
            a.code.isNotEmpty ||
            b.code.isNotEmpty;
        final mins = travel ? rng.range(85, 735).toInt() : rng.range(22, 420).toInt();
        final km = travel ? rng.range(420, 9400).toInt() : rng.range(8, 760).toInt();
        final h = mins ~/ 60, m = mins % 60;
        final dur = h > 0 ? '${h}h ${_two(m)}m' : '$m min';
        final ca = a.code.isEmpty ? a.short : a.code;
        final cb = b.code.isEmpty ? b.short : b.code;
        return _Attachment(_Kind.place, a.feature, '$ca → $cb', '${travel ? 'Flight' : 'Route'} · ${a.name} to ${b.name}', '$ca → $cb · ${travel ? dur : '$km km'}',
            travel ? Icons.flight : Icons.map,
            flight: travel, n1: mins, n2: km, extra: '${a.short}|${b.short}|$ca|$cb');
      }
      final dist = rng.range(0.4, 18.0);
      final mins = math.max(2, (dist / 0.32).round());
      final code = first.code.isEmpty ? '' : ' · ${first.code}';
      return _Attachment(_Kind.place, first.feature, first.name, first.region + code, 'Shared a place · ${dist.toStringAsFixed(1)} km · $mins min', Icons.location_on,
          n1: mins, n2: (dist * 10).round(), extra: first.code);
    }

    // 2. Weather.
    final weather = _detectWeather(tk, phrase);
    if (weather != null) {
      final (cond, title, symbol) = weather;
      final range = switch (cond) { 0 => (19, 27), 1 => (31, 39), 2 => (12, 19), 3 => (14, 20), 4 => (-7, 1), 5 => (11, 18), 6 => (13, 20), _ => (9, 15) };
      final low = rng.range(range.$1.toDouble(), (range.$1 + 4).toDouble()).toInt();
      final high = rng.range(math.max(range.$2 - 4, range.$1 + 4).toDouble(), range.$2.toDouble()).toInt();
      final temp = cond == 1 ? high - rng.range(0, 3).toInt() : rng.range((low + 1).toDouble(), high.toDouble()).toInt();
      return _Attachment(_Kind.weather, cond, title, 'Local forecast', 'Weather · $title · H $high° L $low°', symbol, n1: temp, n2: high, n3: low);
    }

    // 3. Tickets, concerts, journeys.
    if (has(const ['ticket', 'tickets', 'concert', 'concerts', 'festival', 'festivals', 'boarding', 'pass', 'flight', 'flights', 'airport', 'train', 'trains', 'station', 'subway', 'tour', 'venue', 'admission', 'reservation', 'booking', 'stage'])) {
      final event = has(const ['concert', 'concerts', 'festival', 'festivals', 'tour', 'stage'])
          ? 'Live in concert'
          : has(const ['flight', 'flights', 'airport', 'boarding'])
              ? 'Boarding pass'
              : 'Admit one';
      final title = _trimmedTitle(line.text, 24);
      final letter = const ['A', 'B', 'C', 'D'][PhoneKit.umod(rng.next(), 4)];
      final gate = '$letter${_two(2 + PhoneKit.umod(rng.next(), 28))}';
      final row = 2 + PhoneKit.umod(rng.next(), 18), seat = 2 + PhoneKit.umod(rng.next(), 28);
      return _Attachment(_Kind.ticket, PhoneKit.umod(rng.next(), 3), title, '$event · Sat, 8:00 PM', 'Ticket · $event · Gate $gate · Row $row', Icons.confirmation_number,
          n1: row, n2: seat, extra: gate);
    }

    // 4. Mail, parcels and deliveries.
    if (has(const ['package', 'packages', 'parcel', 'parcels', 'delivery', 'deliver', 'delivered', 'delivering', 'mail', 'letter', 'letters', 'envelope', 'shipping', 'shipment', 'order', 'orders', 'ordered', 'box', 'boxes', 'courier'])) {
      final item = has(const ['letter', 'letters', 'envelope', 'mail'])
          ? 'Letter'
          : has(const ['order', 'orders', 'ordered'])
              ? 'Order'
              : 'Package';
      final eta = 4 + PhoneKit.umod(rng.next(), 18);
      final variant = PhoneKit.umod(rng.next(), 2);
      return _Attachment(_Kind.delivery, variant, '$item on the way', 'Arriving today · $eta min away', 'Delivery · $item · Arriving today', Icons.inventory_2,
          n1: eta, n2: 1 + PhoneKit.umod(rng.next(), 12), extra: item);
    }

    // 5. Food and drink.
    const foodMap = [
      ('coffee', 'Coffee', true), ('tea', 'Tea', true), ('wine', 'Wine', true), ('beer', 'Beer', true), ('drink', 'Drink', true), ('drinks', 'Drinks', true), //
      ('champagne', 'Champagne', true), ('cocktail', 'Cocktail', true), ('cocktails', 'Cocktails', true), ('juice', 'Juice', true), ('lunch', 'Lunch', false),
      ('breakfast', 'Breakfast', false), ('brunch', 'Brunch', false), ('cake', 'Cake', false), ('chocolate', 'Chocolate', false), ('sugar', 'Something sweet', false),
      ('sweets', 'Sweets', false), ('pizza', 'Pizza', false), ('pasta', 'Pasta', false), ('burger', 'Burger', false), ('fries', 'Fries', false), ('toast', 'Toast', false),
      ('soup', 'Soup', false), ('salad', 'Salad', false), ('bread', 'Bread', false), ('cheese', 'Cheese', false), ('dessert', 'Dessert', false), ('food', 'Food', false),
      ('eat', 'Food', false), ('eating', 'Food', false), ('cook', 'Home cooking', false), ('cooking', 'Home cooking', false), ('kitchen', 'Home cooking', false),
      ('restaurant', 'Table for two', false), ('cafe', 'Coffee', true), ('bar', 'Drinks', true),
    ];
    for (final hit in foodMap) {
      if (!set.contains(hit.$1)) continue;
      final price = rng.range(3.2, 14.5);
      final ready = 3 + PhoneKit.umod(rng.next(), 12);
      return _Attachment(_Kind.food, hit.$3 ? 0 : 1, hit.$2, 'Order ahead · Ready in $ready min', 'Order · ${hit.$2} · \$${price.toStringAsFixed(2)}',
          hit.$3 ? Icons.coffee : Icons.restaurant,
          n1: ready, n2: (price * 100).round());
    }

    // 6. Music and sound.
    if (has(const [
      'music', 'song', 'songs', 'sing', 'sings', 'singing', 'sang', 'voice', 'voices', 'beat', 'beats', 'rhythm', 'rhythms', 'dance', 'dancing', 'danced', 'radio', //
      'record', 'records', 'vinyl', 'album', 'albums', 'playlist', 'playlists', 'guitar', 'guitars', 'piano', 'pianos', 'drum', 'drums', 'bass', 'melody', 'melodies',
      'tune', 'tunes', 'sound', 'sounds', 'headphones', 'echo', 'echoes', 'stereo', 'band', 'bands', 'chorus', 'hum', 'humming', 'whistle', 'whistling',
    ])) {
      final title = _trimmedTitle(line.text, 26);
      final secs = 145 + PhoneKit.umod(rng.next(), 115);
      return _Attachment(_Kind.music, PhoneKit.umod(rng.next(), 2), title, 'Lyric Radio · Now playing', 'Music · Now playing · ${secs ~/ 60}:${_two(secs % 60)}', Icons.music_note,
          n1: secs);
    }

    // 7. Colour and palette.
    if (has(const ['color', 'colors', 'colour', 'colours', 'highlight', 'highlights', 'highlighted', 'paint', 'painted', 'painting', 'shade', 'shades', 'hue', 'hues', 'palette', 'pigment', 'dye', 'rainbow', 'neon', 'glow', 'glowing'])) {
      final title = phrase.contains(' highlight ')
          ? 'Highlight color'
          : (phrase.contains(' colour ') || phrase.contains(' color '))
              ? 'Color palette'
              : 'Album palette';
      return _Attachment(_Kind.palette, 0, title, 'Colors from this song', 'Palette · Album colors', Icons.palette);
    }

    // 8. Type and typography.
    const fontWords = ['font', 'fonts', 'typeface', 'typefaces', 'typography', 'serif', 'italic', 'calligraphy', 'handwriting', 'bold', 'fontsize'];
    if (has(fontWords) ||
        phrase.contains(' font size ') ||
        phrase.contains(' text size ') ||
        (phrase.contains(' size ') && has(const ['adjust', 'bigger', 'smaller', 'large', 'small']) && has(const ['text', 'words', 'letter', 'letters', 'font']))) {
      final sizeVariant = phrase.contains(' size ') || phrase.contains(' bigger ') || phrase.contains(' smaller ');
      final title = sizeVariant ? 'Text size' : _trimmedTitle(line.text, 24);
      return _Attachment(_Kind.specimen, sizeVariant ? 1 : 0, title, sizeVariant ? 'Small · Default · Large' : 'SF Pro · Bold',
          sizeVariant ? 'Typography · Text size' : 'Typography · Type specimen', Icons.text_format);
    }

    // 9. Photos, skies and memories.
    if (has(const [
      'photo', 'photos', 'photograph', 'photographs', 'picture', 'pictures', 'pic', 'pics', 'camera', 'cameras', 'memory', 'memories', 'snapshot', 'polaroid', //
      'sunset', 'sunrise', 'sky', 'skies', 'star', 'stars', 'moon', 'moonlight', 'mountain', 'mountains', 'ocean', 'sea', 'beach', 'scene', 'mirror', 'shadow',
      'shadows', 'horizon', 'sunbeam',
    ])) {
      final scene = has(const ['sunset', 'sunrise', 'sunbeam', 'horizon', 'daylight'])
          ? 0
          : has(const ['night', 'moon', 'moonlight', 'star', 'stars', 'shadow', 'shadows'])
              ? 1
              : has(const ['mountain', 'mountains', 'ocean', 'sea', 'beach'])
                  ? 2
                  : PhoneKit.umod(rng.next(), 3);
      final title = _trimmedTitle(line.text, 24);
      final date = const ['JUN 14', 'JUL 02', 'AUG 21', 'SEP 09', 'MAY 18'][PhoneKit.umod(rng.next(), 5)];
      return _Attachment(_Kind.photo, scene, title, '$date · Shared memory', 'Photo · Shared memory', Icons.photo, n1: PhoneKit.umod(rng.next(), 12) + 1);
    }

    // 10. Lock-screen widgets and pinnings.
    if (phrase.contains(' lock screen ') || phrase.contains(' home screen ') || has(const ['widget', 'widgets', 'notification', 'notifications', 'lockscreen'])) {
      return _Attachment(_Kind.widget, 0, _trimmedTitle(line.text, 26), 'Lock Screen · Widget preview', 'Widget · Lock Screen', Icons.lock);
    }
    if (has(const ['pin', 'pins', 'pinned', 'favorite', 'favorites', 'favourite', 'favourites', 'bookmark', 'bookmarks', 'save', 'saved'])) {
      final count = 2 + PhoneKit.umod(rng.next(), 4);
      return _Attachment(_Kind.saved, 0, 'Pinned to favorites', '$count styles · Lock Screen', 'Saved · Favorites · $count styles', Icons.star, n1: count);
    }

    // 11. Links, previews and video.
    if (phrase.contains(' full screen ') || phrase.contains(' live lyrics ') || has(const ['trailer', 'episode', 'clip', 'video', 'videos', 'movie', 'movies', 'film', 'films'])) {
      final secs = 24 + PhoneKit.umod(rng.next(), 110);
      return _Attachment(_Kind.link, 1, _trimmedTitle(line.text, 26), 'LyricScreen · Full Screen', 'Video · ${secs ~/ 60}:${_two(secs % 60)}', Icons.smart_display, n1: secs);
    }
    if (has(const ['preview', 'previews', 'link', 'links', 'story', 'stories', 'article', 'articles', 'website', 'site', 'trailer'])) {
      final slug = tk.where((x) => x.length > 2 && !const ['the', 'and', 'for', 'your', 'with'].contains(x)).take(1).join();
      return _Attachment(_Kind.link, 0, _trimmedTitle(line.text, 26), 'lyricscreen.app/${slug.isEmpty ? 'preview' : slug}', 'Link preview · lyricscreen.app', Icons.link);
    }
    return null;
  }

  static (int, String, IconData)? _detectWeather(List<String> tk, String phrase) {
    final s = tk.toSet();
    bool has(List<String> words) => words.any(s.contains);
    if (has(const ['thunder', 'thunderstorm', 'lightning', 'storm', 'storms', 'stormy', 'hurricane', 'tornado'])) return (3, 'Thunderstorms', Icons.thunderstorm);
    if (has(const ['rain', 'rains', 'rained', 'raining', 'rainy', 'raindrop', 'raindrops', 'drizzle', 'drizzling', 'pour', 'pouring', 'monsoon', 'umbrella', 'umbrellas'])) {
      return (2, 'Rain', Icons.umbrella);
    }
    if (has(const ['snow', 'snows', 'snowed', 'snowing', 'snowy', 'snowflake', 'snowflakes', 'blizzard', 'winter', 'frost', 'frozen', 'freeze', 'freezing'])) {
      return (4, 'Snow', Icons.ac_unit);
    }
    if (has(const ['hot', 'heat', 'boiling', 'scorching', 'sweat', 'sweating'])) return (1, 'Sunny & hot', Icons.thermostat);
    if (has(const ['wind', 'winds', 'windy', 'breeze', 'breezy', 'gust', 'gale'])) return (6, 'Windy', Icons.air);
    if (has(const ['fog', 'foggy', 'mist', 'misty', 'haze', 'hazy'])) return (7, 'Foggy', Icons.dehaze);
    if (has(const ['cloud', 'clouds', 'cloudy', 'overcast', 'gloomy'])) return (5, 'Cloudy', Icons.cloud);
    if (has(const ['sun', 'sunny', 'sunshine', 'sunlight', 'daylight', 'summer', 'clear']) || phrase.contains(' blue sky ')) return (0, 'Sunny', Icons.wb_sunny);
    return null;
  }

  static String _trimmedTitle(String text, int chars) {
    final clean = text.trim();
    final runes = clean.characters;
    if (runes.length <= chars) return clean;
    return '${runes.take(chars - 1).toString().trim()}…';
  }

  // MARK: - Card construction

  static _Card _makeCard(_Attachment att, double w, double h, double s, double captionMax, MacEnv env) {
    final rng = SeededRandom(env.seed ^ macStableHash('${att.title}|${att.caption}'), 0x517C + att.n1 + att.n3 * 17);
    final (layers, texts) = switch (att.kind) {
      _Kind.place => _placeArt(att, att.variant, att.flight, w, h, s, rng),
      _Kind.weather => _weatherArt(att, att.variant, w, h, s, rng),
      _Kind.music => _musicArt(att, att.variant, w, h, s, env, rng),
      _Kind.ticket => _ticketArt(att, att.variant, w, h, s, rng),
      _Kind.palette => _paletteArt(att, w, h, s, env),
      _Kind.specimen => _specimenArt(att, att.variant, w, h, s),
      _Kind.link => _linkArt(att, att.variant, w, h, s),
      _Kind.photo => _photoArt(att, att.variant, w, h, s, env, rng),
      _Kind.delivery => _deliveryArt(att, w, h, s),
      _Kind.food => _foodArt(att, att.variant, w, h, s),
      _Kind.saved => _savedArt(att, w, h, s, env),
      _Kind.widget => _widgetArt(att, w, h, s, env),
    };
    final cap = PhoneKit.truncate(att.caption, PhoneKit.font(13.5 * s, FontWeight.w500), math.max(captionMax, 40 * s));
    return _Card(h, layers, texts, cap, att.captionSymbol, w);
  }

  // MARK: - Shared art helpers

  static Path _rr(double x, double y, double w, double h, double r) => Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(math.max(0, math.min(r, math.min(w, h) / 2)))));
  static Path _orb(double x, double y, double r) => Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
  static Path _rect(double x, double y, double w, double h) => Path()..addRect(Rect.fromLTWH(x, y, w, h));
  static RGBA _rgb(int hex, [double a = 1]) => PhoneKit.rgba(hex, a);
  static String _hexString(RGBA c) {
    String h(double v) => (clamp01(v) * 255).round().toRadixString(16).padLeft(2, '0').toUpperCase();
    return '#${h(c.r)}${h(c.g)}${h(c.b)}';
  }

  static _Art _bg(double w, double h, RGBA top, RGBA bottom) => _Art(_rect(0, 0, w, h), top, color2: bottom, start: Offset.zero, end: Offset(0, h));
  static String _fit(String text, double size, FontWeight weight, double maxW) => PhoneKit.truncate(text, PhoneKit.font(size, weight), maxW);

  static void _addPin(List<_Art> layers, Offset pt, RGBA color, double s) {
    final r = 9 * s;
    final top = Offset(pt.dx, pt.dy - r * 2.15);
    layers.add(_Art(_orb(pt.dx, pt.dy, r * 0.85), _rgb(0x000000, 0.18)));
    final stem = Path()
      ..moveTo(top.dx - r * 0.55, top.dy + r * 0.72)
      ..lineTo(pt.dx, pt.dy)
      ..lineTo(top.dx + r * 0.55, top.dy + r * 0.72)
      ..close()
      ..addOval(Rect.fromCircle(center: top, radius: r));
    layers.add(_Art(stem, color));
    layers.add(_Art(_orb(top.dx, top.dy, r * 0.4), _rgb(0xFFFFFF)));
  }

  static double _deg(double d) => d * math.pi / 180;

  // MARK: - Maps / places

  static (List<_Art>, List<_CardText>) _placeArt(_Attachment att, int feature, bool flight, double w, double h, double s, SeededRandom rng) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    final dark = _rgb(0x172033, 0.92);
    final (landTop, landBottom) = switch (feature) {
      0 => (_rgb(0xE9E6DC), _rgb(0xD7D4C8)),
      2 => (_rgb(0xE5EBE2), _rgb(0xD4DDD4)),
      3 => (_rgb(0xE4EAD8), _rgb(0xCFD9BE)),
      _ => (_rgb(0xECECF1), _rgb(0xDADBE3)),
    };
    layers.add(_bg(w, h, landTop, landBottom));
    final water = _rgb(0x8FC5E8), waterLight = _rgb(0xB8DBF2);
    switch (feature) {
      case 0:
        final shore = Path()
          ..moveTo(0, 0)
          ..lineTo(w * 0.3, 0)
          ..cubicTo(w * 0.18, h * 0.35, w * 0.24, h * 0.72, w * 0.05, h)
          ..lineTo(0, h)
          ..close();
        layers.add(_Art(shore, water));
        final foam = Path()
          ..moveTo(w * 0.3, 0)
          ..cubicTo(w * 0.18, h * 0.35, w * 0.24, h * 0.72, w * 0.05, h);
        layers.add(_Art(foam, _rgb(0xFFFFFF, 0.55), stroke: 3 * s));
      case 2:
        final c = Offset(w * 0.5, h * 0.54);
        layers.add(_Art(_orb(c.dx, c.dy, h * 0.28), waterLight));
        layers.add(_Art(_orb(c.dx, c.dy, h * 0.18), water));
        layers.add(_Art(_orb(c.dx, c.dy, h * 0.09), waterLight));
        final canal = Path()
          ..arcTo(Rect.fromCircle(center: c, radius: h * 0.4), _deg(200), _deg(150), true)
          ..arcTo(Rect.fromCircle(center: c, radius: h * 0.52), _deg(20), _deg(120), false);
        layers.add(_Art(canal, water, stroke: 8 * s));
      case 3:
        final river = Path()
          ..moveTo(w * 0.72, 0)
          ..cubicTo(w * 0.56, h * 0.34, w * 0.58, h * 0.68, w * 0.38, h);
        layers.add(_Art(river, water, stroke: 18 * s));
        layers.add(_Art(river, waterLight, stroke: 6 * s));
      default:
        final river = Path()
          ..moveTo(-10, h * 0.28)
          ..cubicTo(w * 0.32, h * 0.56, w * 0.66, h * 0.38, w + 10, h * 0.74);
        layers.add(_Art(river, water, stroke: 17 * s));
        layers.add(_Art(river, waterLight, stroke: 5 * s));
    }
    final parkColor = _rgb(0xBBDFA8);
    for (var i = 0; i < (feature == 3 ? 4 : 2); i++) {
      final a = rng.range(0.28, 0.82), b = rng.range(0.16, 0.84);
      final pw = rng.range(h * 0.16, h * 0.34), ph = pw * rng.range(0.5, 0.8);
      layers.add(_Art(_rr(w * a - pw / 2, h * b - ph / 2, pw, ph, 6 * s), parkColor.alpha(0.88)));
    }
    final angle = rng.range(-0.2, 0.2);
    final ca = math.cos(angle), sa = math.sin(angle);
    Offset rot(double x, double y) {
      final dx = x - w / 2, dy = y - h / 2;
      return Offset(w / 2 + dx * ca - dy * sa, h / 2 + dx * sa + dy * ca);
    }

    final step = math.max(w, h) / (feature == 1 ? 4.4 : 5.2);
    final grid = Path();
    var k = -w;
    while (k < 2 * w) {
      final a = rot(k, -h), b = rot(k, 2 * h);
      grid
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
      k += step;
    }
    k = -h;
    while (k < 2 * h) {
      final a = rot(-w, k), b = rot(2 * w, k);
      grid
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
      k += step * 0.84;
    }
    layers.add(_Art(grid, _rgb(0xFFFFFF, 0.86), stroke: 2.8 * s));
    final r0 = rng.range(0.56, 0.86), r1 = rng.range(0.14, 0.42), r2 = rng.range(0.32, 0.7);
    final road = Path()
      ..moveTo(-8, h * r0)
      ..quadraticBezierTo(w * 0.5, h * r2, w + 8, h * r1);
    layers.add(_Art(road, _rgb(0xF4D58C), stroke: 5.8 * s));
    final p0 = rot(w * 0.2, h * 0.78), p3 = rot(w * 0.66, h * 0.36);
    final p1 = rot(w * 0.22, h * 0.5), p2 = rot(w * 0.6, h * 0.48);
    final route = Path()..moveTo(p0.dx, p0.dy);
    if (flight) {
      route.quadraticBezierTo(w * 0.46, h * 0.12, p3.dx, p3.dy);
    } else {
      route
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..lineTo(p3.dx, p3.dy);
    }
    final routeColor = flight ? _rgb(0x1E7CF0) : _rgb(0x4E58F5);
    layers.add(_Art(route, _rgb(0xFFFFFF, 0.95), stroke: 8 * s));
    layers.add(_Art(route, routeColor, stroke: 4.4 * s));
    layers.add(_Art(_orb(p0.dx, p0.dy, 4.2 * s), _rgb(0xFFFFFF)));
    layers.add(_Art(_orb(p0.dx, p0.dy, 2.5 * s), routeColor));
    _addPin(layers, p3, _rgb(0xFF4D5E), s);
    final pillBG = _rgb(0xFFFFFF, 0.94);
    layers.add(_Art(_rr(12 * s, 12 * s, 80 * s, 26 * s, 13 * s), pillBG));
    layers.add(_Art(_rr(w - 106 * s, 12 * s, 94 * s, 26 * s, 13 * s), pillBG));
    texts.add(_CardText('', 25 * s, 25.5 * s, 12.5 * s, weight: FontWeight.w600, color: routeColor, align: _Align.center, symbol: flight ? Icons.flight : Icons.location_on));
    texts.add(_CardText(flight ? 'Flight' : 'Map', 41 * s, 25.5 * s, 11.5 * s, weight: FontWeight.w600, color: dark));
    final String rightLabel;
    if (flight) {
      final mins = att.n1, hh = mins ~/ 60, mm = mins % 60;
      rightLabel = hh > 0 ? '${hh}h ${_two(mm)}m' : '$mm min';
    } else {
      rightLabel = '${(att.n2 / 10).toStringAsFixed(1)} km';
    }
    texts.add(_CardText(rightLabel, w - 23 * s, 25.5 * s, 11.5 * s, weight: FontWeight.w600, color: dark, align: _Align.trailing));
    final calloutFont = PhoneKit.font(11.5 * s, FontWeight.w600);
    void callout(String text, Offset pt) {
      final clipped = PhoneKit.truncate(text, calloutFont, 110 * s);
      final tw = MacText.measure(clipped, calloutFont).width;
      final bw = math.min(math.max(tw + 16 * s, 42 * s), w - 20 * s);
      final bh = 22 * s;
      final bx = math.min(math.max(pt.dx - bw / 2, 8 * s), w - bw - 8 * s);
      final by = math.max(pt.dy - (flight ? 34 * s : 44 * s) - bh, 44 * s);
      layers.add(_Art(_rr(bx, by, bw, bh, 8 * s), _rgb(0xFFFFFF, 0.96)));
      texts.add(_CardText(clipped, bx + bw / 2, by + bh / 2 + 0.5 * s, 11.5 * s, weight: FontWeight.w600, color: dark, align: _Align.center));
    }

    if (flight) {
      final parts = att.extra.split('|');
      final aLabel = parts.length >= 3 ? (parts[2].isEmpty ? parts[0] : parts[2]) : att.title;
      final bLabel = parts.length >= 4 ? (parts[3].isEmpty ? parts[1] : parts[3]) : '';
      callout(aLabel, p0);
      if (bLabel.isNotEmpty) callout(bLabel, p3);
      texts.add(_CardText('', w * 0.48, h * 0.2, 15 * s, weight: FontWeight.w600, color: routeColor, align: _Align.center, symbol: Icons.flight));
    } else {
      callout(att.title, p3);
    }
    return (layers, texts);
  }

  // MARK: - Weather

  static (List<_Art>, List<_CardText>) _weatherArt(_Attachment att, int cond, double w, double h, double s, SeededRandom rng) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    final (top, bottom, ink) = switch (cond) {
      0 => (_rgb(0x2778E8), _rgb(0x77C7FF), _rgb(0xFFFFFF)),
      1 => (_rgb(0xF27A28), _rgb(0xFFC85C), _rgb(0x25170C)),
      2 => (_rgb(0x374B72), _rgb(0x7089AE), _rgb(0xFFFFFF)),
      3 => (_rgb(0x1B2042), _rgb(0x4A4F7B), _rgb(0xFFFFFF)),
      4 => (_rgb(0x6C8DB8), _rgb(0xC5DDF4), _rgb(0x12233B)),
      5 => (_rgb(0x6E7E94), _rgb(0xB8C4D2), _rgb(0x112033)),
      6 => (_rgb(0x3C8190), _rgb(0x8BC6D0), _rgb(0xFFFFFF)),
      _ => (_rgb(0x768591), _rgb(0xC2CCD4), _rgb(0x142334)),
    };
    layers.add(_bg(w, h, top, bottom));
    final iconC = Offset(w * 0.78, h * 0.4);
    if (cond == 0 || cond == 1) {
      layers.add(_Art(_orb(iconC.dx, iconC.dy, h * 0.34), _rgb(0xFFFFFF, 0.12)));
      layers.add(_Art(_orb(iconC.dx, iconC.dy, h * 0.25), _rgb(0xFFFFFF, 0.18)));
      layers.add(_Art(_orb(iconC.dx, iconC.dy, h * 0.145), cond == 1 ? _rgb(0xFFF0A8) : _rgb(0xFFF6C7)));
      final rays = Path();
      for (var k = 0; k < 12; k++) {
        final ang = k / 12 * 2 * math.pi + rng.unit() * 0.1;
        final r0 = h * 0.19, r1 = h * (k % 2 == 0 ? 0.29 : 0.25);
        rays
          ..moveTo(iconC.dx + math.cos(ang) * r0, iconC.dy + math.sin(ang) * r0)
          ..lineTo(iconC.dx + math.cos(ang) * r1, iconC.dy + math.sin(ang) * r1);
      }
      layers.add(_Art(rays, _rgb(0xFFFFFF, 0.55), stroke: 3 * s));
    }
    if (cond >= 2 && cond <= 5) {
      final cloudColor = cond == 4 || cond == 5 ? _rgb(0xFFFFFF, 0.9) : _rgb(0xD7DFEA, 0.92);
      final cc = Offset(w * 0.74, h * 0.38);
      layers.add(_Art(_rr(cc.dx - h * 0.25, cc.dy - h * 0.04, h * 0.5, h * 0.17, h * 0.085), cloudColor));
      for (final (dx, dy, r) in const [(-0.15, -0.03, 0.12), (0.0, -0.09, 0.16), (0.15, -0.02, 0.13), (0.26, 0.03, 0.09)]) {
        layers.add(_Art(_orb(cc.dx + h * dx, cc.dy + h * dy, h * r), cloudColor));
      }
      if (cond == 2 || cond == 3) {
        final rain = Path();
        for (var k = 0; k < 14; k++) {
          final x = cc.dx - h * 0.23 + (k % 7) * h * 0.075 + (k ~/ 7) * h * 0.025;
          final y = cc.dy + h * 0.16 + ((k * 3) % 5) * h * 0.035;
          rain
            ..moveTo(x, y)
            ..lineTo(x - 4 * s, y + 12 * s);
        }
        layers.add(_Art(rain, _rgb(0xCDEBFF, 0.8), stroke: 2.4 * s));
      }
      if (cond == 4) {
        final flakes = Path();
        for (var k = 0; k < 12; k++) {
          final x = cc.dx - h * 0.24 + (k % 6) * h * 0.092 + (k ~/ 6) * h * 0.03;
          final y = cc.dy + h * 0.19 + ((k * 2) % 4) * h * 0.055;
          flakes.addOval(Rect.fromCircle(center: Offset(x, y), radius: 2.2 * s));
        }
        layers.add(_Art(flakes, _rgb(0xFFFFFF, 0.92)));
      }
      if (cond == 3) {
        final bolt = Path()
          ..moveTo(iconC.dx + 3 * s, h * 0.5)
          ..lineTo(iconC.dx - 10 * s, h * 0.67)
          ..lineTo(iconC.dx + 2 * s, h * 0.67)
          ..lineTo(iconC.dx - 8 * s, h * 0.86)
          ..lineTo(iconC.dx + 15 * s, h * 0.62)
          ..lineTo(iconC.dx + 3 * s, h * 0.62)
          ..close();
        layers.add(_Art(bolt, _rgb(0xFFE168)));
      }
    }
    if (cond == 6) {
      final wind = Path();
      for (var k = 0; k < 5; k++) {
        final y = h * (0.26 + k * 0.09);
        final startX = w * rng.range(0.42, 0.62);
        wind
          ..moveTo(startX, y)
          ..cubicTo(startX + w * 0.16, y - 14 * s, w * 0.76, y + 10 * s, w * 0.9, y - 7 * s);
      }
      layers.add(_Art(wind, _rgb(0xFFFFFF, 0.55), stroke: 3 * s));
    }
    if (cond == 7) {
      for (var k = 0; k < 5; k++) {
        final y = h * (0.28 + k * 0.085);
        final x = w * (0.44 + (k % 2) * 0.04);
        layers.add(_Art(_rr(x, y, w * 0.4, 5 * s, 2.5 * s), _rgb(0xFFFFFF, 0.32 - k * 0.04)));
      }
    }
    final hill = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.86)
      ..cubicTo(w * 0.32, h * 0.72, w * 0.68, h * 0.99, w, h * 0.88)
      ..lineTo(w, h)
      ..close();
    layers.add(_Art(hill, _rgb(0x0A1626, cond == 4 || cond == 5 ? 0.12 : 0.22)));
    final muted = ink.alpha(0.86);
    texts.add(_CardText(att.subtitle, 18 * s, 21 * s, 11 * s, weight: FontWeight.w600, color: muted));
    texts.add(_CardText(att.title, 18 * s, h - 78 * s, 15 * s, weight: FontWeight.w600, color: ink));
    texts.add(_CardText('${att.n1}°', 16 * s, h - 38 * s, 44 * s, weight: FontWeight.w800, color: ink));
    texts.add(_CardText('H ${att.n2}°  L ${att.n3}°', w - 18 * s, h - 19 * s, 11.5 * s, color: muted, align: _Align.trailing));
    return (layers, texts);
  }

  // MARK: - Music

  static (List<_Art>, List<_CardText>) _musicArt(_Attachment att, int variant, double w, double h, double s, MacEnv env, SeededRandom rng) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    final hl = env.colors.highlight;
    final accent = hl.a < 0.05 ? _rgb(0x9B6BFF) : hl.saturated(0.6, value: 1);
    final deep = accent.mix(_rgb(0x120C22), 0.72);
    layers.add(_bg(w, h, deep, accent.mix(_rgb(0x0A0714), 0.62)));
    layers.add(_Art(_orb(w * 0.88, h * 0.15, h * 0.6), accent.alpha(0.16)));
    final cover = h - 34 * s;
    final cx = 17 * s, cy = 17 * s;
    layers.add(_Art(_rr(cx, cy, cover, cover, 10 * s), accent, color2: accent.mix(_rgb(0xFFFFFF), 0.45), start: Offset(cx, cy), end: Offset(cx + cover, cy + cover)));
    layers.add(_Art(_rr(cx + 7 * s, cy + 7 * s, cover - 14 * s, cover - 14 * s, 7 * s), _rgb(0xFFFFFF, 0.1)));
    layers.add(_Art(_orb(cx + cover / 2, cy + cover / 2, cover * 0.28), _rgb(0x0B0716, 0.24)));
    layers.add(_Art(_orb(cx + cover / 2, cy + cover / 2, cover * 0.16), _rgb(0xFFFFFF, 0.18)));
    texts.add(_CardText('', cx + cover / 2, cy + cover / 2, cover * 0.34, weight: FontWeight.w700, color: _rgb(0xFFFFFF, 0.94), align: _Align.center, symbol: Icons.music_note));
    final tx = cx + cover + 16 * s;
    final avail = math.max(w - tx - 16 * s, 40 * s);
    texts.add(_CardText('NOW PLAYING', tx, 24 * s, 10 * s, weight: FontWeight.w700, color: accent.mix(_rgb(0xFFFFFF), 0.5).alpha(0.9)));
    texts.add(_CardText(_fit(att.title, 16 * s, FontWeight.w600, avail), tx, 48 * s, 16 * s, weight: FontWeight.w600, color: _rgb(0xFFFFFF)));
    texts.add(_CardText(_fit(att.subtitle, 11.5 * s, FontWeight.w500, avail), tx, 71 * s, 11.5 * s, color: _rgb(0xFFFFFF, 0.64)));
    final barY = h - 52 * s;
    layers.add(_Art(_rr(tx, barY, avail, 4 * s, 2 * s), _rgb(0xFFFFFF, 0.18)));
    layers.add(_Art(_rr(tx, barY, avail * 0.42, 4 * s, 2 * s), _rgb(0xFFFFFF, 0.84)));
    final btn = Offset(w - 38 * s, h - 30 * s);
    layers.add(_Art(_orb(btn.dx, btn.dy, 16 * s), _rgb(0xFFFFFF, 0.15)));
    final tri = Path()
      ..moveTo(btn.dx - 4.5 * s, btn.dy - 7 * s)
      ..lineTo(btn.dx + 7.5 * s, btn.dy)
      ..lineTo(btn.dx - 4.5 * s, btn.dy + 7 * s)
      ..close();
    layers.add(_Art(tri, _rgb(0xFFFFFF, 0.92)));
    final secs = att.n1 > 0 ? att.n1 : 206;
    texts.add(_CardText('${secs ~/ 60}:${_two(secs % 60)}', tx, h - 30 * s, 11.5 * s, color: _rgb(0xFFFFFF, 0.62)));
    if (variant == 1) {
      final bars = Path();
      for (var k = 0; k < 5; k++) {
        final bh = ((6 + (k * 5 + PhoneKit.umod(rng.next(), 9)) % 18)) * s;
        final bx = w - 64 * s + k * 9 * s;
        bars.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(bx, 20 * s, 4 * s, bh), Radius.circular(2 * s)));
      }
      layers.add(_Art(bars, accent.mix(_rgb(0xFFFFFF), 0.5).alpha(0.85)));
    }
    return (layers, texts);
  }

  // MARK: - Tickets

  static (List<_Art>, List<_CardText>) _ticketArt(_Attachment att, int variant, double w, double h, double s, SeededRandom rng) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    final accent = [_rgb(0x8F5DFF), _rgb(0xE24C8B), _rgb(0xEE8B3A)][variant % 3];
    layers.add(_bg(w, h, accent.mix(_rgb(0x160B28), 0.72), accent.mix(_rgb(0x090512), 0.58)));
    layers.add(_Art(_orb(w * 0.14, h * 0.12, h * 0.52), accent.alpha(0.26)));
    layers.add(_Art(_orb(w * 0.86, h * 0.92, h * 0.5), _rgb(0xFFFFFF, 0.07)));
    final stubX = w * 0.72;
    final perf = Path();
    var y = 14 * s;
    while (y < h - 10 * s) {
      perf
        ..moveTo(stubX, y)
        ..lineTo(stubX, math.min(y + 5 * s, h - 10 * s));
      y += 11 * s;
    }
    layers.add(_Art(perf, _rgb(0xFFFFFF, 0.34), stroke: 1.5 * s));
    layers.add(_Art(_orb(stubX, 0, 9 * s), _rgb(0x0B0614)));
    layers.add(_Art(_orb(stubX, h, 9 * s), _rgb(0x0B0614)));
    final barcode = Path();
    var bx = stubX + 13 * s;
    while (bx < w - 13 * s) {
      final bw = (2 + PhoneKit.umod(rng.next(), 3)) * s;
      barcode.addRect(Rect.fromLTWH(bx, h - 52 * s, bw, 34 * s));
      bx += bw + (2.5 + PhoneKit.umod(rng.next(), 2)) * s;
    }
    layers.add(_Art(barcode, _rgb(0xFFFFFF, 0.88)));
    texts.add(_CardText('TICKET', 18 * s, 22 * s, 10 * s, weight: FontWeight.w700, color: _rgb(0xFFFFFF, 0.6)));
    texts.add(_CardText(_fit(att.title, 17 * s, FontWeight.w700, stubX - 32 * s), 18 * s, 52 * s, 17 * s, weight: FontWeight.w700, color: _rgb(0xFFFFFF)));
    texts.add(_CardText(_fit(att.subtitle, 11.5 * s, FontWeight.w500, stubX - 34 * s), 18 * s, 81 * s, 11.5 * s, color: _rgb(0xFFFFFF, 0.72)));
    final gate = att.extra.isEmpty ? 'A12' : att.extra;
    texts.add(_CardText('GATE $gate', 18 * s, h - 45 * s, 11 * s, weight: FontWeight.w600, color: _rgb(0xFFFFFF, 0.85)));
    texts.add(_CardText('ROW ${att.n1} · SEAT ${att.n2}', 18 * s, h - 24 * s, 11 * s, color: _rgb(0xFFFFFF, 0.6)));
    texts.add(_CardText('GA', stubX + (w - stubX) / 2, h * 0.34, 25 * s, weight: FontWeight.w800, color: _rgb(0xFFFFFF, 0.92), align: _Align.center));
    texts.add(_CardText('ADMIT ONE', stubX + (w - stubX) / 2, h * 0.34 + 24 * s, 8.5 * s, weight: FontWeight.w700, color: _rgb(0xFFFFFF, 0.56), align: _Align.center));
    return (layers, texts);
  }

  // MARK: - Palette

  static (List<_Art>, List<_CardText>) _paletteArt(_Attachment att, double w, double h, double s, MacEnv env) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    layers.add(_bg(w, h, _rgb(0x191622), _rgb(0x2D2639)));
    for (var k = 0; k < 3; k++) {
      layers.add(_Art(_orb(w * (0.16 + 0.34 * k), h * 0.1, h * 0.55), _rgb(0xFFFFFF, 0.035)));
    }
    const white = RGBA(1, 1, 1);
    final secondary = env.colors.secondary, highlight = env.colors.highlight, text = env.colors.text;
    final album = env.album;
    final swatches = [
      (text.a < 0.1 ? white : text, 'Text'),
      (highlight, 'Highlight'),
      (secondary, 'Secondary'),
      (album?.light ?? highlight.hueShifted(0.18), 'Light'),
      (album?.shadow ?? highlight.mix(_rgb(0x1F1B3A), 0.65), 'Deep'),
    ];
    texts.add(_CardText(_fit(att.title, 13.5 * s, FontWeight.w600, w * 0.55), 18 * s, 25 * s, 13.5 * s, weight: FontWeight.w600, color: _rgb(0xFFFFFF)));
    texts.add(_CardText(_hexString(highlight), w - 18 * s, 25 * s, 11 * s, color: _rgb(0xFFFFFF, 0.55), align: _Align.trailing));
    final inset = 18 * s, gap = 9 * s;
    final tileW = (w - inset * 2 - gap * 4) / 5;
    final tileH = h * 0.34;
    final y = 45 * s;
    for (var i = 0; i < swatches.length; i++) {
      final x = inset + i * (tileW + gap);
      layers.add(_Art(_rr(x, y, tileW, tileH, 10 * s), swatches[i].$1));
      layers.add(_Art(_rr(x, y, tileW, tileH, 10 * s), _rgb(0xFFFFFF, i == 1 ? 0.85 : 0.12), stroke: i == 1 ? 2 * s : s));
      texts.add(_CardText(swatches[i].$2, x + tileW / 2, y + tileH + 15 * s, 9.5 * s, color: _rgb(0xFFFFFF, 0.62), align: _Align.center));
    }
    texts.add(_CardText(_fit(att.subtitle, 11 * s, FontWeight.w500, w - 36 * s), 18 * s, h - 18 * s, 11 * s, color: _rgb(0xFFFFFF, 0.5)));
    return (layers, texts);
  }

  // MARK: - Type specimen

  static (List<_Art>, List<_CardText>) _specimenArt(_Attachment att, int variant, double w, double h, double s) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    layers.add(_bg(w, h, _rgb(0xF6F1E7), _rgb(0xE3DACB)));
    final ink = _rgb(0x1D1A18), muted = _rgb(0x1D1A18, 0.5), accent = _rgb(0xD2552A);
    for (final frac in const [0.32, 0.6, 0.84]) {
      layers.add(_Art(_rect(18 * s, h * frac, w - 36 * s, s), _rgb(0x1D1A18, 0.1)));
    }
    if (variant == 1) {
      texts.add(_CardText('TEXT SIZE', 18 * s, 23 * s, 10 * s, weight: FontWeight.w700, color: muted));
      texts.add(_CardText(_fit(att.subtitle, 12 * s, FontWeight.w500, w - 36 * s), 18 * s, h - 20 * s, 12 * s, color: muted));
      const sizes = [22.0, 34.0, 48.0];
      for (var i = 0; i < 3; i++) {
        final x = 30 * s + i * (w - 60 * s) / 3;
        texts.add(_CardText('A', x, h * 0.62, sizes[i] * s, weight: FontWeight.w800, color: ink));
        texts.add(_CardText(const ['Small', 'Default', 'Large'][i], x, h - 42 * s, 9.5 * s, color: muted));
      }
      final ticks = Path();
      var x = 24 * s;
      while (x < w - 24 * s) {
        ticks
          ..moveTo(x, h * 0.79)
          ..lineTo(x, h * 0.79 + 7 * s);
        x += 12 * s;
      }
      layers.add(_Art(ticks, accent.alpha(0.5), stroke: 1.4 * s));
    } else {
      texts.add(_CardText('TYPE SPECIMEN', 18 * s, 23 * s, 10 * s, weight: FontWeight.w700, color: muted));
      texts.add(_CardText('Aa', 17 * s, h * 0.55, 62 * s, weight: FontWeight.w800, color: ink));
      layers.add(_Art(_rr(16 * s, h * 0.28, 3 * s, h * 0.44, 1.5 * s), accent));
      final tx = 118 * s;
      final avail = math.max(w - tx - 18 * s, 40 * s);
      texts.add(_CardText(_fit(att.title, 17 * s, FontWeight.w700, avail), tx, h * 0.4, 17 * s, weight: FontWeight.w700, color: ink));
      texts.add(_CardText('SF Pro · Bold', tx, h * 0.55, 12 * s, color: muted));
      texts.add(_CardText(_fit('The quick brown fox jumps over the lazy dog.', 10.5 * s, FontWeight.w400, avail), tx, h * 0.7, 10.5 * s, weight: FontWeight.w400, color: muted));
    }
    return (layers, texts);
  }

  // MARK: - Links and video previews

  static (List<_Art>, List<_CardText>) _linkArt(_Attachment att, int variant, double w, double h, double s) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    if (variant == 1) {
      layers.add(_bg(w, h, _rgb(0x19102E), _rgb(0x4B1E78)));
      layers.add(_Art(_orb(w * 0.2, h * 0.25, h * 0.46), _rgb(0xB95CFF, 0.25)));
      layers.add(_Art(_orb(w * 0.82, h * 0.7, h * 0.5), _rgb(0x5C8CFF, 0.22)));
      final c = Offset(w / 2, h * 0.42);
      layers.add(_Art(_orb(c.dx, c.dy, 24 * s), _rgb(0xFFFFFF, 0.18)));
      layers.add(_Art(_orb(c.dx, c.dy, 19 * s), _rgb(0xFFFFFF, 0.94)));
      final tri = Path()
        ..moveTo(c.dx - 5 * s, c.dy - 8 * s)
        ..lineTo(c.dx + 9 * s, c.dy)
        ..lineTo(c.dx - 5 * s, c.dy + 8 * s)
        ..close();
      layers.add(_Art(tri, _rgb(0x24123F)));
      texts.add(_CardText('VIDEO PREVIEW', 18 * s, 22 * s, 10 * s, weight: FontWeight.w700, color: _rgb(0xFFFFFF, 0.55)));
      final secs = att.n1 > 0 ? att.n1 : 32;
      layers.add(_Art(_rr(w - 60 * s, h - 38 * s, 44 * s, 22 * s, 11 * s), _rgb(0x000000, 0.45)));
      texts.add(_CardText('${secs ~/ 60}:${_two(secs % 60)}', w - 38 * s, h - 26.5 * s, 10.5 * s, weight: FontWeight.w600, color: _rgb(0xFFFFFF), align: _Align.center));
      texts.add(_CardText(_fit(att.title, 14.5 * s, FontWeight.w600, w - 36 * s), 18 * s, h - 26 * s, 14.5 * s, weight: FontWeight.w600, color: _rgb(0xFFFFFF)));
    } else {
      layers.add(_bg(w, h, _rgb(0xF3F4FA), _rgb(0xE8E9F2)));
      final thumbH = h * 0.62;
      layers.add(_Art(_rect(0, 0, w, thumbH), _rgb(0x5B5CFF), color2: _rgb(0xC05CFF), start: Offset.zero, end: Offset(w, thumbH)));
      layers.add(_Art(_orb(w * 0.2, thumbH * 0.3, thumbH * 0.48), _rgb(0xFFFFFF, 0.14)));
      layers.add(_Art(_orb(w * 0.78, thumbH * 0.8, thumbH * 0.42), _rgb(0xFFFFFF, 0.12)));
      layers.add(_Art(_orb(w / 2, thumbH / 2, 19 * s), _rgb(0xFFFFFF, 0.94)));
      texts.add(_CardText('', w / 2, thumbH / 2, 18 * s, weight: FontWeight.w700, color: _rgb(0x5B5CFF), align: _Align.center, symbol: Icons.link));
      final ink = _rgb(0x121426);
      texts.add(_CardText(_fit(att.title, 16 * s, FontWeight.w600, w - 36 * s), 18 * s, thumbH + 22 * s, 16 * s, weight: FontWeight.w600, color: ink));
      texts.add(_CardText(_fit(att.subtitle, 11.5 * s, FontWeight.w500, w - 60 * s), 18 * s, h - 20 * s, 11.5 * s, color: ink.alpha(0.55)));
      texts.add(_CardText('', w - 22 * s, h - 20 * s, 12 * s, weight: FontWeight.w600, color: ink.alpha(0.4), align: _Align.trailing, symbol: Icons.north_east));
    }
    return (layers, texts);
  }

  // MARK: - Photos

  static (List<_Art>, List<_CardText>) _photoArt(_Attachment att, int scene, double w, double h, double s, MacEnv env, SeededRandom rng) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    final accent = env.colors.highlight;
    final (top, bottom, ink) = switch (scene) {
      0 => (_rgb(0xF07858), _rgb(0x46255F), _rgb(0xFFFFFF)),
      1 => (_rgb(0x0D1734), _rgb(0x334E86), _rgb(0xFFFFFF)),
      2 => (_rgb(0x4D9FE8), _rgb(0xC7E9FF), _rgb(0x10233A)),
      _ => (accent.mix(_rgb(0x3D1D5C), 0.55), accent.mix(_rgb(0x0D0918), 0.7), _rgb(0xFFFFFF)),
    };
    layers.add(_bg(w, h, top, bottom));
    final sx0 = rng.range(0.55, 0.78), sy0 = rng.range(0.25, 0.4);
    final sun = Offset(w * sx0, h * sy0);
    layers.add(_Art(_orb(sun.dx, sun.dy, h * 0.26), _rgb(0xFFFFFF, 0.12)));
    layers.add(_Art(_orb(sun.dx, sun.dy, h * 0.12), scene == 1 ? _rgb(0xF4F1E8) : _rgb(0xFFF2C4)));
    for (final (k, alpha) in const [(0, 0.28), (1, 0.46), (2, 0.76)]) {
      final base = h * (0.64 + k * 0.1);
      final hill = Path()
        ..moveTo(0, h)
        ..lineTo(0, base)
        ..cubicTo(w * 0.16, base - h * 0.14, w * 0.34, base + h * 0.03, w * 0.5, base - h * (0.09 + (2 - k) * 0.04))
        ..cubicTo(w * 0.68, base - h * 0.16, w * 0.86, base - h * 0.02, w, base + h * 0.04)
        ..lineTo(w, h)
        ..close();
      layers.add(_Art(hill, _rgb(0x0B1020, alpha)));
    }
    if (scene == 2) {
      for (var k = 0; k < 3; k++) {
        final cx = w * (0.15 + 0.25 * k), cy = h * (0.2 + 0.08 * (k % 2));
        layers.add(_Art(_orb(cx, cy, h * 0.09), _rgb(0xFFFFFF, 0.72)));
        layers.add(_Art(_orb(cx + h * 0.1, cy + h * 0.02, h * 0.07), _rgb(0xFFFFFF, 0.72)));
        layers.add(_Art(_orb(cx - h * 0.1, cy + h * 0.025, h * 0.06), _rgb(0xFFFFFF, 0.72)));
      }
    } else {
      for (var k = 0; k < 18; k++) {
        final sx = w * rng.unit(), sy = h * rng.range(0.06, 0.48);
        final r = (0.8 + rng.range(0, 1.2)) * s;
        layers.add(_Art(_orb(sx, sy, r), _rgb(0xFFFFFF, rng.range(0.35, 0.85))));
      }
    }
    layers.add(_Art(_rect(10 * s, 10 * s, w - 20 * s, h - 20 * s), _rgb(0xFFFFFF, 0.32), stroke: 1.2 * s));
    texts.add(_CardText(att.subtitle, 20 * s, 26 * s, 9.5 * s, weight: FontWeight.w700, color: ink.alpha(0.82)));
    texts.add(_CardText('', w - 22 * s, 26 * s, 12 * s, weight: FontWeight.w600, color: ink.alpha(0.72), align: _Align.trailing, symbol: Icons.photo));
    texts.add(_CardText(_fit(att.title, 14 * s, FontWeight.w600, w - 48 * s), 20 * s, h - 27 * s, 14 * s, weight: FontWeight.w600, color: ink));
    return (layers, texts);
  }

  // MARK: - Delivery

  static (List<_Art>, List<_CardText>) _deliveryArt(_Attachment att, double w, double h, double s) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    layers.add(_bg(w, h, _rgb(0xEEF3FB), _rgb(0xDDE6F2)));
    final ink = _rgb(0x16243A), blue = _rgb(0x2878F0);
    layers.add(_Art(_orb(w * 0.88, h * 0.1, h * 0.55), blue.alpha(0.1)));
    layers.add(_Art(_orb(w * 0.08, h * 0.9, h * 0.42), blue.alpha(0.08)));
    texts.add(_CardText('DELIVERY', 18 * s, 22 * s, 10 * s, weight: FontWeight.w700, color: ink.alpha(0.48)));
    texts.add(_CardText(_fit(att.title, 17 * s, FontWeight.w700, w - 120 * s), 18 * s, 49 * s, 17 * s, weight: FontWeight.w700, color: ink));
    texts.add(_CardText(_fit(att.subtitle, 11.5 * s, FontWeight.w500, w - 36 * s), 18 * s, 74 * s, 11.5 * s, color: ink.alpha(0.55)));
    final y = h * 0.64;
    layers.add(_Art(_rr(28 * s, y, w - 56 * s, 4 * s, 2 * s), ink.alpha(0.12)));
    final prog = math.min(math.max(att.n2 / 12.0, 0.18), 0.9);
    layers.add(_Art(_rr(28 * s, y, (w - 56 * s) * prog, 4 * s, 2 * s), blue));
    const fs = [0.0, 0.5, 1.0];
    for (var i = 0; i < 3; i++) {
      final x = 28 * s + (w - 56 * s) * fs[i];
      final done = fs[i] <= prog + 0.01 || i == 0;
      layers.add(_Art(_orb(x, y + 2 * s, 7 * s), done ? blue : _rgb(0xB8C4D4)));
      layers.add(_Art(_orb(x, y + 2 * s, 2.6 * s), _rgb(0xFFFFFF)));
    }
    final bx = w - 60 * s, by = h * 0.2;
    layers.add(_Art(_rr(bx, by, 38 * s, 30 * s, 5 * s), _rgb(0xDDA56A)));
    layers.add(_Art(_rr(bx + 14 * s, by, 10 * s, 30 * s, 2 * s), _rgb(0xF3D3A5)));
    layers.add(_Art(_rect(bx + 7 * s, by + 11 * s, 24 * s, 1.5 * s), _rgb(0x9B6B3C, 0.5)));
    texts.add(_CardText('', bx + 19 * s, by + 40 * s, 15 * s, weight: FontWeight.w600, color: blue, align: _Align.center, symbol: Icons.inventory_2));
    final eta = att.n1 > 0 ? att.n1 : 12;
    texts.add(_CardText('ETA $eta min', 18 * s, h - 22 * s, 11.5 * s, weight: FontWeight.w600, color: blue));
    texts.add(_CardText('Live tracking', w - 18 * s, h - 22 * s, 11 * s, color: ink.alpha(0.48), align: _Align.trailing));
    return (layers, texts);
  }

  // MARK: - Food

  static (List<_Art>, List<_CardText>) _foodArt(_Attachment att, int variant, double w, double h, double s) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    layers.add(_bg(w, h, _rgb(0x2A1610), _rgb(0x6A2E1A)));
    layers.add(_Art(_orb(w * 0.84, h * 0.12, h * 0.55), _rgb(0xFFB35C, 0.14)));
    final cream = _rgb(0xFFF2DE), orange = _rgb(0xFFAD5A);
    texts.add(_CardText('ORDER AHEAD', 18 * s, 23 * s, 10 * s, weight: FontWeight.w700, color: cream.alpha(0.55)));
    texts.add(_CardText(_fit(att.title, 22 * s, FontWeight.w700, w - 140 * s), 18 * s, 53 * s, 22 * s, weight: FontWeight.w700, color: cream));
    texts.add(_CardText(_fit(att.subtitle, 12 * s, FontWeight.w500, w - 38 * s), 18 * s, 82 * s, 12 * s, color: cream.alpha(0.64)));
    final cx = w - 65 * s, cy = h * 0.48;
    if (variant == 0) {
      final steam = Path();
      for (var k = 0; k < 3; k++) {
        final sx = cx - 12 * s + k * 12 * s;
        steam
          ..moveTo(sx, cy - 24 * s)
          ..quadraticBezierTo(sx - 8 * s, cy - 33 * s, sx + 2 * s, cy - 42 * s);
      }
      layers.add(_Art(steam, cream.alpha(0.45), stroke: 2 * s));
      layers.add(_Art(_rr(cx - 26 * s, cy - 16 * s, 52 * s, 44 * s, 11 * s), cream));
      layers.add(_Art(_rr(cx - 31 * s, cy - 22 * s, 62 * s, 10 * s, 5 * s), orange));
      layers.add(_Art(_rr(cx - 21 * s, cy - 3 * s, 42 * s, 17 * s, 4 * s), _rgb(0x8E4A28)));
      layers.add(_Art(_rr(cx - 24 * s, cy + 24 * s, 48 * s, 7 * s, 3.5 * s), _rgb(0xFFE4C4, 0.35)));
      layers.add(_Art(_rr(cx + 23 * s, cy - 7 * s, 15 * s, 26 * s, 7.5 * s), cream));
      layers.add(_Art(_orb(cx + 24 * s, cy + 6 * s, 6 * s), _rgb(0x6A2E1A)));
    } else {
      layers.add(_Art(_orb(cx, cy, 36 * s), cream));
      layers.add(_Art(_orb(cx, cy, 27 * s), _rgb(0x7A391E)));
      layers.add(_Art(_orb(cx, cy, 18 * s), orange));
      layers.add(_Art(_orb(cx - 4 * s, cy - 5 * s, 8 * s), _rgb(0xFFD08A, 0.75)));
    }
    texts.add(_CardText('\$${(att.n2 / 100).toStringAsFixed(2)}', w - 22 * s, h - 22 * s, 13 * s, weight: FontWeight.w600, color: orange, align: _Align.trailing));
    texts.add(_CardText('Ready in ${math.max(att.n1, 3)} min', 18 * s, h - 22 * s, 11.5 * s, color: cream.alpha(0.6)));
    return (layers, texts);
  }

  // MARK: - Saved favourites

  static (List<_Art>, List<_CardText>) _savedArt(_Attachment att, double w, double h, double s, MacEnv env) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    final hl = env.colors.highlight;
    final accent = hl.a < 0.1 ? _rgb(0xFFC857) : hl.saturated(0.6, value: 1);
    layers.add(_bg(w, h, _rgb(0x18142B), _rgb(0x30254F)));
    layers.add(_Art(_orb(w * 0.9, h * 0.15, h * 0.55), accent.alpha(0.15)));
    texts.add(_CardText('SAVED', 18 * s, 22 * s, 10 * s, weight: FontWeight.w700, color: _rgb(0xFFFFFF, 0.55)));
    texts.add(_CardText(_fit(att.title, 17 * s, FontWeight.w700, w - 36 * s), 18 * s, 48 * s, 17 * s, weight: FontWeight.w700, color: _rgb(0xFFFFFF)));
    texts.add(_CardText(_fit(att.subtitle, 11.5 * s, FontWeight.w500, w - 36 * s), 18 * s, 73 * s, 11.5 * s, color: _rgb(0xFFFFFF, 0.58)));
    final n = math.min(math.max(att.n1, 2), 4);
    final tileW = (w - 36 * s - (n - 1) * 10 * s) / n;
    final y = h * 0.48, tileH = h * 0.33;
    const icons = [Icons.favorite, Icons.music_note, Icons.star, Icons.auto_awesome];
    for (var k = 0; k < n; k++) {
      final x = 18 * s + k * (tileW + 10 * s);
      final c = [accent, _rgb(0x7C6BFF), _rgb(0xFF6A8B), _rgb(0x5CC8FF)][k % 4];
      layers.add(_Art(_rr(x, y, tileW, tileH, 9 * s), c.mix(_rgb(0x1A142B), 0.4), color2: c.mix(_rgb(0x080512), 0.55), start: Offset(x, y), end: Offset(x + tileW, y + tileH)));
      layers.add(_Art(_rr(x + 6 * s, y + 6 * s, tileW - 12 * s, tileH - 12 * s, 6 * s), _rgb(0xFFFFFF, 0.08)));
      texts.add(_CardText('', x + tileW / 2, y + tileH * 0.46, 16 * s, weight: FontWeight.w600, color: _rgb(0xFFFFFF, 0.9), align: _Align.center, symbol: icons[k % 4]));
      layers.add(_Art(_rr(x + tileW * 0.22, y + tileH * 0.72, tileW * 0.56, 4 * s, 2 * s), _rgb(0xFFFFFF, 0.3)));
    }
    return (layers, texts);
  }

  // MARK: - Lock-screen widget

  static (List<_Art>, List<_CardText>) _widgetArt(_Attachment att, double w, double h, double s, MacEnv env) {
    final layers = <_Art>[];
    final texts = <_CardText>[];
    final hl = env.colors.highlight;
    final accent = hl.a < 0.1 ? _rgb(0xB889FF) : hl.saturated(0.55, value: 1);
    layers.add(_bg(w, h, _rgb(0x0E1430), _rgb(0x412A70)));
    layers.add(_Art(_orb(w * 0.2, h * 0.1, h * 0.56), _rgb(0x5B8CFF, 0.2)));
    layers.add(_Art(_orb(w * 0.86, h * 0.7, h * 0.55), accent.alpha(0.24)));
    texts.add(_CardText('', w / 2, h * 0.13, 13 * s, weight: FontWeight.w600, color: _rgb(0xFFFFFF, 0.82), align: _Align.center, symbol: Icons.lock));
    texts.add(_CardText('9:41', w / 2, h * 0.28, 34 * s, weight: FontWeight.w700, color: _rgb(0xFFFFFF), align: _Align.center));
    texts.add(_CardText('Saturday, June 14', w / 2, h * 0.44, 12 * s, color: _rgb(0xFFFFFF, 0.82), align: _Align.center));
    final pillX = 16 * s, pillY = h - 64 * s, pillW = w - 32 * s, pillH = 48 * s;
    layers.add(_Art(_rr(pillX, pillY, pillW, pillH, 15 * s), _rgb(0xFFFFFF, 0.16)));
    layers.add(_Art(_rr(pillX, pillY, pillW, pillH, 15 * s), _rgb(0xFFFFFF, 0.24), stroke: s));
    layers.add(_Art(_rr(pillX + 10 * s, pillY + 10 * s, 28 * s, 28 * s, 8 * s), accent));
    texts.add(_CardText('', pillX + 24 * s, pillY + 24 * s, 15 * s, weight: FontWeight.w700, color: _rgb(0x181028), align: _Align.center, symbol: Icons.music_note));
    texts.add(_CardText(_fit(att.title, 12 * s, FontWeight.w600, pillW - 62 * s), pillX + 46 * s, pillY + 17 * s, 12 * s, weight: FontWeight.w600, color: _rgb(0xFFFFFF)));
    texts.add(_CardText('LyricScreen · Live', pillX + 46 * s, pillY + 33 * s, 9.5 * s, color: _rgb(0xFFFFFF, 0.62)));
    return (layers, texts);
  }
}
