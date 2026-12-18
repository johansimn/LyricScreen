// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'mac_kit.dart';

/// Branches, ported from BranchesStyle.swift: the song grows as one long vine. Every lyric line is a
/// new shoot forking from just behind the tip of the previous one; its tip advances under the words as
/// they are sung, a bud pops at each word's onset, a leaf unfolds beneath it, a tendril curls at the
/// end of the line, and the view pans to follow.
class BranchesStyle extends MacStyle<BranchesPrepared> {
  const BranchesStyle();

  @override
  String get id => 'branches';

  static const fadeOutDuration = 1.8, restMin = 3.0, tipSmooth = 0.06, introFade = 0.25;

  static double stemYRaw(double x0, double y0, double forkX, double level, double amp, double freq, double phase, double x) {
    final wave = level + amp * math.sin(freq * x + phase);
    if (x >= forkX) return wave;
    final u = clamp01((x - x0) / math.max(forkX - x0, 1));
    final s = 1 - math.pow(1 - u, 2.4);
    return y0 + (wave - y0) * s;
  }

  static double stemY(_Branch b, double x) => stemYRaw(b.x0, b.y0, b.forkX, b.level, b.amp, b.freq, b.phase, x);

  @override
  BranchesPrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    final fit = math.min(math.min(H / 560, W / 1000), env.maxContentScale);
    final fs = math.max(9.0, (52 * env.sizeScale * fit).roundToDouble());
    final font = MacFont.lyric(env.font, fs);
    final metrics = MacText.measure('Hg', font);
    final pad = fs * 0.17, space = fs * 0.36, lift = fs * 0.30;
    final block = metrics.ascent + lift + fs * 0.75;
    final delta = math.max(math.min(H * 0.34, H - block - fs * 0.6), fs * 1.2);
    final mid = H / 2 + fs * 0.32;
    final levels = [mid - delta / 2, mid + delta / 2];
    final lines = tl.lines.where((l) => l.words.isNotEmpty).toList();
    final n = lines.length;
    final rng = SeededRandom(env.seed, 0xB4A9C4);

    final born = <double>[];
    for (var k = 0; k < n; k++) {
      final first = lines[k].words.first.start;
      if (k == 0) {
        born.add(first - 1.0);
        continue;
      }
      final prevLast = lines[k - 1].words.last.start;
      born.add(math.min(math.max(first - 0.75, prevLast + 0.3), first - 0.08));
    }

    final branches = <_Branch>[];
    final rests = <_Rest>[];
    final lineSteps = <List<(double, double)>>[];
    var prevJ = 0.0, prevJY = 0.0;
    for (var k = 0; k < n; k++) {
      final words = lines[k].words;
      final level = levels[k % 2] + rng.range(-0.03, 0.03) * H;
      final amp = fs * rng.range(0.10, 0.2);
      final freq = 2 * math.pi / (fs * rng.range(5.5, 8.5));
      final phase = rng.range(0, 2 * math.pi);
      final x0 = k == 0 ? 0.0 : prevJ;
      final y0 = k == 0 ? level + fs * 1.05 : prevJY;
      final forkX = x0 + (k == 0 ? fs * 1.7 : math.max(fs * 1.7, (level - y0).abs() * 0.95));
      double y(double x) => stemYRaw(x0, y0, forkX, level, amp, freq, phase, x);

      final xs = <double>[], lxs = <double>[], ws = <double>[];
      var x = forkX;
      for (final w in words) {
        final ww = MacText.measure(w.text, font).width;
        xs.add(x);
        lxs.add(x + pad);
        ws.add(ww);
        x = x + pad + ww + space;
      }
      final lastLabelEnd = lxs.last + ws.last;
      final jx = lastLabelEnd + fs * 0.3;
      final tipX = jx + fs * 0.6;

      final nextBorn = k + 1 < n ? born[k + 1] : double.infinity;
      final gt = <double>[born[k]], gx = <double>[x0];
      for (var j = 0; j < words.length; j++) {
        final w = words[j];
        final nextStart = j + 1 < words.length ? words[j + 1].start : nextBorn - 0.05;
        gt.add(w.start);
        gx.add(xs[j]);
        gt.add(math.max(w.start + 0.03, math.min(w.end, nextStart - 0.03)));
        gx.add(lxs[j] + ws[j]);
      }
      final lastEnd = gt.last;
      final tJ = math.max(lastEnd + 0.01, math.min(lastEnd + 0.3, nextBorn));
      gt.add(tJ);
      gx.add(jx);
      gt.add(tJ + 0.35);
      gx.add(tipX);
      for (var i = 1; i < gt.length; i++) {
        if (gt[i] <= gt[i - 1]) gt[i] = gt[i - 1] + 0.001;
      }
      final gi = <double>[0];
      for (var i = 1; i < gt.length; i++) {
        gi.add(gi[i - 1] + segmentIntegral(gx[i - 1], gx[i], gt[i] - gt[i - 1], 1, i == 1));
      }
      final curlFrom = tJ + 0.35, curlTo = tJ + 1.3;

      final nodes = <_Node>[];
      for (var j = 0; j < words.length; j++) {
        final w = words[j];
        var top = double.infinity;
        for (var s = 0; s <= 10; s++) {
          top = math.min(top, y(lxs[j] - pad + (ws[j] + pad) * s / 10));
        }
        final nextWordStart = j + 1 < words.length ? words[j + 1].start : (k + 1 < n ? lines[k + 1].words.first.start : double.infinity);
        final bx = xs[j] + fs * 0.14;
        final slope = (y(bx + 1) - y(bx - 1)) / 2;
        final side = j % 2 == 0 ? 1.0 : -1.0;
        final lean = rng.range(0.5, 0.9);
        final angle = math.atan(slope) + math.pi / 2 - side * lean;
        nodes.add(_Node(w, xs[j], lxs[j], top - lift, ws[j], math.min(nextWordStart, w.end + 1.2), Offset(bx, y(bx)), angle,
            fs * rng.range(0.62, 0.86)));
      }
      final leaves = <_Leaf>[];
      for (final (u, side) in const [(0.38, 1.0), (0.62, -1.0)]) {
        final lx = x0 + (forkX - x0) * u;
        final slope = (y(lx + 1) - y(lx - 1)) / 2;
        final ang = math.atan2(slope, 1) + side * (math.pi / 2 - rng.range(0.6, 0.9));
        leaves.add(_Leaf(Offset(lx, y(lx)), ang, fs * rng.range(0.5, 0.7), born[k] + (words.first.start - born[k]) * (0.15 + 0.5 * u)));
      }

      final nextUp = k + 1 < n ? levels[(k + 1) % 2] < level : true;
      final dir = nextUp ? 1.0 : -1.0;
      final tendril = <Offset>[Offset.zero];
      var p = Offset.zero;
      final theta0 = math.atan((y(tipX + 1) - y(tipX - 1)) / 2);
      const steps = 30;
      final total = fs * 1.15;
      for (var i = 0; i < steps; i++) {
        final u = i / steps;
        final th = theta0 + dir * math.pow(u, 1.5) * 2.3 * math.pi;
        final len = total / steps * (1.25 - 0.75 * u);
        p = Offset(p.dx + math.cos(th) * len, p.dy + math.sin(th) * len);
        tendril.add(p);
      }

      final goneAt = k + 2 < n ? born[k + 2] + 0.4 : double.infinity;
      final minX = x0 - fs, maxX = tipX + fs * 2.2;
      branches.add(_Branch(x0, y0, forkX, level, amp, freq, phase, tipX, nodes, leaves, gt, gx, gi, tendril, curlFrom, curlTo, born[k],
          words.last.end, nextBorn, goneAt, minX, maxX));
      prevJ = jx;
      prevJY = y(jx);

      final mL = W * 0.10, mR = W * 0.08, avail = W - mL - mR;
      final lo = x0 - (k == 0 ? fs * 0.8 : fs * 0.2), hi = maxX;
      final camSteps = <(double, double)>[];
      if (hi - lo <= avail) {
        camSteps.add((born[k] - 0.25, lo - mL - (avail - (hi - lo)) / 2));
      } else {
        var last = lo - mL;
        camSteps.add((born[k] - 0.25, last));
        for (var j = 1; j < words.length; j++) {
          final want = math.min(math.max(xs[j] + ws[j] / 2 - W * 0.5, lo - mL), hi + mR - W);
          if (want > last + 1) {
            camSteps.add((words[j].start - 0.35, want));
            last = want;
          }
        }
        camSteps.add((curlFrom - 0.3, hi + mR - W));
      }
      lineSteps.add(camSteps);

      if (k == 0) {
        rests.add(_Rest(0, born[0] + 0.25, x0, y0));
      } else {
        final gapFrom = branches[k - 1].lastWordEnd, gapTo = born[k];
        if (gapTo - gapFrom >= restMin) {
          final b = branches[k - 1];
          rests.add(_Rest(gapFrom + 1.4, gapTo + 0.25, b.tipX + fs * 1.05, stemY(b, b.tipX) - fs * 0.1));
        }
      }
    }
    final camT = <double>[], camV = <double>[];
    for (var k = 0; k < n; k++) {
      final handover = k + 1 < n ? lineSteps[k + 1].first.$1 - 0.1 : double.infinity;
      for (var i = 0; i < lineSteps[k].length; i++) {
        final st = lineSteps[k][i];
        if (i == 0 || st.$1 < handover) {
          camT.add(math.max(st.$1, camT.isEmpty ? double.negativeInfinity : camT.last));
          camV.add(st.$2);
        }
      }
    }
    final camDur = env.reduceMotion ? 0.5 : 1.15;
    final lastEnd = branches.isEmpty ? 0.0 : branches.last.lastWordEnd;
    var fadeOut = lastEnd + 3, fadeLength = fadeOutDuration;
    if (tl.duration > lastEnd) {
      fadeOut = math.max(math.min(fadeOut, tl.duration - fadeLength), lastEnd);
      fadeLength = math.min(fadeLength, math.max(tl.duration - fadeOut, 0.3));
    }
    // When something moves (for demand()).
    final spans = <BranchesSpan>[];
    for (final b in branches) {
      spans.add(BranchesSpan(b.born - 0.3, b.curlTo + 0.2, 60, false));
      for (final nd in b.nodes) {
        spans.add(BranchesSpan(nd.litUntil, nd.litUntil + 0.65, 60, false));
      }
    }
    for (final r in rests) {
      spans.add(BranchesSpan(r.from, r.to, 30, true));
    }
    for (final tm in camT) {
      spans.add(BranchesSpan(tm, tm + camDur, 60, false));
    }
    spans.add(BranchesSpan(fadeOut, fadeOut + fadeLength, 60, false));
    spans.add(BranchesSpan(0, introFade, 60, false));
    spans.sort((a, b) => a.from.compareTo(b.from));
    final camera = SettledSteps(times: camT, values: camV, initial: camV.isEmpty ? 0 : camV.first, duration: camDur);
    return BranchesPrepared(branches, rests, camera, font, fs, metrics.descent, spans, fadeOut, fadeLength);
  }

  @override
  FrameDemand demand(BranchesPrepared p, double t, MacEnv env) {
    var fps = 0.0;
    double? next;
    for (final s in p.spans) {
      if (s.breathing && env.reduceMotion) {
        // Without breathing only the fades move.
        for (final (a, b) in [(s.from, s.from + 0.6), (s.to - 0.6, s.to)]) {
          if (t >= a && t < b) {
            fps = math.max(fps, 60);
          } else if (a > t) {
            next = math.min(next ?? a, a);
          }
        }
        continue;
      }
      if (t >= s.from && t < s.to) {
        fps = math.max(fps, s.fps);
      } else if (s.from > t) {
        next = math.min(next ?? s.from, s.from);
      }
    }
    return fps > 0 ? FrameAnimating(fps) : FrameIdle(next);
  }

  static double segmentIntegral(double a, double b, double d, double u, bool first) {
    final shape = first ? u + (math.pow(1 - u, 4) - 1) / 4 : u * u / 2;
    return d * (a * u + (b - a) * shape);
  }

  static double tipIntegral(_Branch b, double t) {
    final tt = b.growT, xx = b.growX, n = tt.length;
    if (t <= tt[0]) return xx[0] * (t - tt[0]);
    if (t >= tt[n - 1]) return b.growI[n - 1] + xx[n - 1] * (t - tt[n - 1]);
    var lo = 0, hi = n - 1;
    while (hi - lo > 1) {
      final m = (lo + hi) >> 1;
      if (tt[m] <= t) {
        lo = m;
      } else {
        hi = m;
      }
    }
    final d = math.max(tt[hi] - tt[lo], 1e-6);
    return b.growI[lo] + segmentIntegral(xx[lo], xx[hi], d, (t - tt[lo]) / d, lo == 0);
  }

  static double tip(_Branch b, double t) => (tipIntegral(b, t + tipSmooth) - tipIntegral(b, t - tipSmooth)) / (2 * tipSmooth);

  @override
  void paint(Canvas canvas, Size size, BranchesPrepared p, double t, MacEnv env) {
    final ending = (1 - smoothstep(p.fadeOut, p.fadeOut + p.fadeLength, t)) * smoothstep(0, introFade, t);
    if (ending <= 0.001 || p.branches.isEmpty) return;
    final cam = p.camera.valueAt(t);
    final W = size.width;
    final fs = p.fontSize;
    final c = env.colors;
    final m = env.reduceMotion ? 0.0 : 1.0;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Color.fromRGBO(0, 0, 0, ending));
    for (final b in p.branches) {
      if (!(t >= b.born && b.maxX > cam - 10 && b.minX < cam + W + 10)) continue;
      final gone = 1 - smoothstep(b.goneAt, b.goneAt + 1.2, t);
      if (gone <= 0.01) continue;
      final layered = gone < 0.999;
      if (layered) canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, gone));
      _drawBranch(canvas, b, p, t, cam, W, env, m);
      if (layered) canvas.restore();
    }
    for (final r in p.rests) {
      if (!(t >= r.from && t < r.to)) continue;
      final vis = smoothstep(r.from, r.from + 0.6, t) * (1 - smoothstep(r.to - 0.5, r.to, t));
      for (var i = 0; i < 3; i++) {
        final phase = m * (0.5 + 0.5 * math.sin(2 * math.pi * (t / 1.6 - i * 0.17))) + (1 - m) * 0.5;
        final cx = r.x - cam + i * fs * 0.36, cy = r.y - i * fs * 0.1;
        final rad = fs * (0.06 + 0.025 * phase);
        canvas.drawOval(Rect.fromCircle(center: Offset(cx, cy), radius: rad),
            Paint()..color = c.text.mix(c.highlight, 0.35 * phase).alpha(vis * (0.3 + 0.6 * phase)).color);
      }
      final sprig = Path()
        ..moveTo(r.x - cam - fs * 0.35, r.y + fs * 0.12)
        ..quadraticBezierTo(r.x - cam + fs * 0.2, r.y + fs * 0.12, r.x - cam + fs * 0.72, r.y - fs * 0.2);
      canvas.drawPath(sprig, macStroke(c.text.alpha(0.3 * vis).color, math.max(1, fs * 0.03), cap: StrokeCap.round));
      break;
    }
    // Soft edges: older shoots fade out past the left edge, long ones fade in at the right.
    final left = W * 0.16, right = W * 0.05;
    final stripW = math.max(2.0, (W / 380).roundToDouble());
    final mask = Paint()..blendMode = BlendMode.dstIn;
    var x = 0.0;
    while (x < left) {
      final a = smoothstep(0, left, x + stripW / 2);
      canvas.drawRect(Rect.fromLTWH(x, 0, math.min(stripW, left - x), size.height), mask..color = Color.fromRGBO(255, 255, 255, a));
      x += stripW;
    }
    x = W - right;
    while (x < W) {
      final a = smoothstep(W, W - right, x + stripW / 2);
      canvas.drawRect(Rect.fromLTWH(x, 0, math.min(stripW, W - x), size.height), mask..color = Color.fromRGBO(255, 255, 255, a));
      x += stripW;
    }
    canvas.restore();
  }

  void _drawBranch(Canvas canvas, _Branch b, BranchesPrepared p, double t, double cam, double W, MacEnv env, double m) {
    final fs = p.fontSize;
    final c = env.colors;
    final tipNow = tip(b, t);
    final grown = math.min(tipNow, b.tipX);
    final dim = smoothstep(b.dimAt, b.dimAt + 0.8, t);
    final stemCol = c.text.alpha(0.5).mix(c.secondary.alpha(0.7), dim);
    final wBase = fs * 0.11, wTip = fs * 0.03;

    final v0 = math.max(b.x0, cam - fs), v1 = math.min(grown, cam + W + fs);
    if (v1 > v0) {
      final step = math.max(2.5, fs * 0.09);
      final count = ((v1 - v0) / step).ceil() + 1;
      final leftSide = <Offset>[], rightSide = <Offset>[];
      for (var i = 0; i < count; i++) {
        final x = math.min(v0 + i * step, v1);
        final y = stemY(b, x);
        final d = stemY(b, x + 0.5) - stemY(b, x - 0.5);
        final inv = 1 / math.sqrt(1 + d * d);
        final wdt = (wTip + (wBase - wTip) * smoothstep(0, fs * 5, grown - x)) * 0.5;
        final bornK = 0.55 + 0.45 * smoothstep(b.x0, b.x0 + fs * 0.8, x);
        final nx = -d * inv * wdt * bornK, ny = inv * wdt * bornK;
        leftSide.add(Offset(x - cam + nx, y + ny));
        rightSide.add(Offset(x - cam - nx, y - ny));
      }
      final stem = Path()..moveTo(leftSide.first.dx, leftSide.first.dy);
      for (final q in leftSide.skip(1)) {
        stem.lineTo(q.dx, q.dy);
      }
      for (final q in rightSide.reversed) {
        stem.lineTo(q.dx, q.dy);
      }
      stem.close();
      canvas.drawPath(stem, Paint()..color = stemCol.color);
    }

    if (t > b.curlFrom && b.tipX > cam - fs * 2 && b.tipX < cam + W + fs * 2) {
      final k = Ease.outCubic((t - b.curlFrom) / (b.curlTo - b.curlFrom));
      final f = (b.tendril.length - 1) * k;
      final whole = math.min(f.floor(), b.tendril.length - 1);
      final o = Offset(b.tipX - cam, stemY(b, b.tipX));
      final curl = Path()..moveTo(o.dx, o.dy);
      for (var i = 1; i <= whole; i++) {
        curl.lineTo(o.dx + b.tendril[i].dx, o.dy + b.tendril[i].dy);
      }
      if (whole + 1 < b.tendril.length && f > whole) {
        final a = b.tendril[whole], q = b.tendril[whole + 1], u = f - whole;
        curl.lineTo(o.dx + a.dx + (q.dx - a.dx) * u, o.dy + a.dy + (q.dy - a.dy) * u);
      }
      canvas.drawPath(curl, macStroke(stemCol.color, wTip * 1.5, cap: StrokeCap.round, join: StrokeJoin.round));
    }

    final tipGlow = smoothstep(b.born, b.born + 0.1, t) *
        (1 - smoothstep(b.lastWordEnd + 0.25, b.lastWordEnd + 0.4, t)) *
        (1 - smoothstep(b.tipX - fs * 0.3, b.tipX, tipNow));
    if (tipGlow > 0.005 && tipNow > cam - fs && tipNow < cam + W + fs) {
      final r = fs * 0.05;
      final ctr = Offset(tipNow - cam, stemY(b, tipNow));
      canvas.drawCircle(ctr, r, macGlow(c.highlight.alpha(0.9 * tipGlow).color, fs * 0.16));
      canvas.drawCircle(ctr, r, Paint()..color = c.highlight.alpha(tipGlow).color);
    }

    for (final lf in b.leaves) {
      if (t <= lf.appear) continue;
      final age = t - lf.appear;
      final grow = m > 0 ? Ease.outBack(age / 0.7, 1.2) : smoothstep(0, 0.4, age);
      _drawLeaf(canvas, lf.base, lf.angle, lf.length * grow, cam, fs, c.text.alpha(0.24).mix(c.secondary.alpha(0.45), dim));
    }

    for (final nd in b.nodes) {
      if (t < nd.word.start - 0.01) continue;
      if (!(nd.labelX + nd.width > cam - fs && nd.x < cam + W + fs)) continue;
      final age = t - nd.word.start;
      final lit = t < nd.litUntil ? 1.0 : 1 - smoothstep(nd.litUntil, nd.litUntil + 0.6, t);
      final pop = m > 0 ? Ease.outBack(age / 0.4, 2.4) : smoothstep(0, 0.2, age);
      final grow = m > 0 ? Ease.outBack((age - 0.05) / 0.65, 1.3) : smoothstep(0.05, 0.4, age);
      final leafCol = c.text.alpha(0.3).mix(c.highlight.alpha(0.62), lit * 0.8).mix(c.secondary.alpha(0.5), dim);
      _drawLeaf(canvas, nd.leafBase, nd.leafAngle, nd.leafLength * grow, cam, fs, leafCol);

      final bud = Offset(nd.x - cam, stemY(b, nd.x));
      final br = fs * 0.085 * pop;
      if (br > 0.2) {
        final budCol = c.text.mix(c.highlight, lit).mix(c.secondary, dim);
        if (lit > 0.05) canvas.drawCircle(bud, br, macGlow(c.highlight.alpha(0.85 * lit).color, fs * 0.2));
        canvas.drawCircle(bud, br, Paint()..color = budCol.color);
      }

      final appear = smoothstep(-0.01, 0.2, age);
      final rise = (1 - Ease.outCubic(age / 0.35)) * fs * 0.22 * m;
      final origin = Offset(nd.labelX - cam, nd.baseline + p.descent + rise);
      final baseCol = c.text.mix(c.secondary, dim);
      MacText.draw(canvas, nd.word.text, p.font, baseCol.alpha(appear).color, origin, anchor: MacAnchor.bottomLeading);
      if (lit > 0.01) {
        final wipe = clamp01((tipNow - nd.labelX) / math.max(nd.width, 1));
        if (wipe > 0) {
          canvas.save();
          if (wipe < 1) canvas.clipRect(Rect.fromLTWH(origin.dx - fs, origin.dy - fs * 2, fs + nd.width * wipe, fs * 3));
          final a = appear * lit;
          MacText.draw(canvas, nd.word.text, p.font, c.highlight.alpha(a).color, origin,
              anchor: MacAnchor.bottomLeading, shadow: c.highlight.alpha(0.7 * lit * a).color, shadowRadius: fs * 0.2);
          canvas.restore();
        }
      }
    }
  }

  static void _drawLeaf(Canvas canvas, Offset base, double angle, double length, double cam, double fs, RGBA color) {
    if (length <= 0.5) return;
    final o = Offset(base.dx - cam, base.dy);
    final ca = math.cos(angle), sa = math.sin(angle);
    Offset at(double u, double v) => Offset(o.dx + (u * ca - v * sa) * length, o.dy + (u * sa + v * ca) * length);
    final a0 = at(0, 0), c1 = at(0.25, -0.34), c2 = at(0.7, -0.26), a1 = at(1, 0), c3 = at(0.72, 0.24), c4 = at(0.3, 0.3);
    final leaf = Path()
      ..moveTo(a0.dx, a0.dy)
      ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, a1.dx, a1.dy)
      ..cubicTo(c3.dx, c3.dy, c4.dx, c4.dy, a0.dx, a0.dy);
    canvas.drawPath(leaf, Paint()..color = color.color);
    final r0 = at(0.02, 0), rc = at(0.45, 0.04), r1 = at(0.86, -0.02);
    final rib = Path()
      ..moveTo(r0.dx, r0.dy)
      ..quadraticBezierTo(rc.dx, rc.dy, r1.dx, r1.dy);
    canvas.drawPath(rib, macStroke(RGBA(color.r, color.g, color.b, math.min(1, color.a * 1.5)).color, math.max(0.6, fs * 0.014)));
  }
}

class _Node {
  _Node(this.word, this.x, this.labelX, this.baseline, this.width, this.litUntil, this.leafBase, this.leafAngle, this.leafLength);
  final MacWord word;
  final double x, labelX, baseline, width, litUntil;
  final Offset leafBase;
  final double leafAngle, leafLength;
}

class _Leaf {
  _Leaf(this.base, this.angle, this.length, this.appear);
  final Offset base;
  final double angle, length, appear;
}

class _Branch {
  _Branch(this.x0, this.y0, this.forkX, this.level, this.amp, this.freq, this.phase, this.tipX, this.nodes, this.leaves, this.growT,
      this.growX, this.growI, this.tendril, this.curlFrom, this.curlTo, this.born, this.lastWordEnd, this.dimAt, this.goneAt, this.minX,
      this.maxX);
  final double x0, y0, forkX, level, amp, freq, phase, tipX;
  final List<_Node> nodes;
  final List<_Leaf> leaves;
  final List<double> growT, growX, growI;
  final List<Offset> tendril;
  final double curlFrom, curlTo, born, lastWordEnd, dimAt, goneAt, minX, maxX;
}

class _Rest {
  _Rest(this.from, this.to, this.x, this.y);
  final double from, to, x, y;
}

/// When something moves (`BranchesStyle.Span`): breathing spans are the rests' dots.
class BranchesSpan {
  const BranchesSpan(this.from, this.to, this.fps, this.breathing);
  final double from, to, fps;
  final bool breathing;
}

class BranchesPrepared {
  BranchesPrepared(this.branches, this.rests, this.camera, this.font, this.fontSize, this.descent, this.spans, this.fadeOut, this.fadeLength);
  final List<_Branch> branches;
  final List<_Rest> rests;
  final SettledSteps camera;
  final MacFont font;
  final double fontSize, descent;

  /// Sorted by start.
  final List<BranchesSpan> spans;
  final double fadeOut, fadeLength;
}
