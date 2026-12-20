// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/apple_assets.dart';
import '../../core/models.dart';
import '../../core/symbol_matcher.dart';
import '../color_utils.dart';
import 'mac_kit.dart';

/// Codestyle and Codestyle Visual, ported from CodestyleStyle.swift: the lyric is typed out as code
/// under a blinking red block cursor, one statement per lyric line in a small made-up "lyric script".
class CodestyleStyle extends MacStyle<CodePrepared> {
  const CodestyleStyle({this.symbols = false});

  final bool symbols;

  @override
  String get id => symbols ? 'codestyleVisual' : 'codestyle';

  static const burstRate = 0.034, maxCharTime = 0.2, gapThreshold = 3.0, scrollTime = 0.34, dimTime = 0.4;
  static const holdLit = 0.25, glowTail = 0.5, popTime = 0.32, charFadeT = 0.07, charGlide = 0.06, cutFade = 0.12;
  static const blinkFade = 0.1, wakeFade = 0.06, numFade = 0.15, rowFade = 0.12, endFade = 0.3;
  static const caretColor = RGBA(1.0, 0.24, 0.27);
  static const callees = ['sing', 'echo', 'hum', 'play', 'say'];

  static double glide(double t) {
    final x = clamp01(t), u = 1 - x;
    return 1 - u * u * u * u * (1 + 4 * x);
  }

  static final _trimSet = RegExp('^[,.;:!?"\'()\\[\\]{}\u2018\u2019\u201C\u201D\u2026\\-\u2014]+|[,.;:!?"\'()\\[\\]{}\u2018\u2019\u201C\u201D\u2026\\-\u2014]+\$');
  static final _alnum = RegExp(r'^[\p{L}\p{N}]+$', unicode: true);

  static String? identifier(String word) {
    final s = word.toLowerCase().replaceAll(_trimSet, '');
    if (s.isEmpty || s.characters.length > 14 || !_alnum.hasMatch(s)) return null;
    if (RegExp(r'^\p{N}', unicode: true).hasMatch(s)) return null;
    return s;
  }

  static (int, List<_Tok>) statement(List<String> words, SeededRandom rng, List<int> avoid, String callee) {
    final n = words.length;
    final ids = [for (final w in words.take(2)) identifier(w)];
    final options = <(int, double)>[(1, 2.2), (4, 1.2)];
    if (n >= 2 && ids[0] != null) options.addAll([(0, 3), (3, 1.4)]);
    if (n >= 3 && ids[0] != null && ids[1] != null) options.add((2, 2));
    for (final a in avoid) {
      if (options.length > 1) options.removeWhere((o) => o.$1 == a);
    }
    final total = options.fold<double>(0, (s, o) => s + o.$2);
    var roll = rng.unit() * total;
    var pick = options.first.$1;
    for (final o in options) {
      if (roll < o.$2) {
        pick = o.$1;
        break;
      }
      roll -= o.$2;
    }
    List<_Tok> string(int k) {
      final out = [const _Tok('"', _K.punct, -1)];
      for (var i = k; i < n; i++) {
        if (i > k) out.add(const _Tok(' ', _K.space, -1));
        out.add(_Tok(words[i], _K.lyric, i));
      }
      out.add(const _Tok('"', _K.punct, -1));
      return out;
    }

    switch (pick) {
      case 0:
        return (0, [const _Tok('let ', _K.keyword, -1), _Tok(ids[0]!, _K.lyric, 0), const _Tok(' = ', _K.punct, -1), ...string(1)]);
      case 2:
        return (
          2,
          [
            _Tok(ids[0]!, _K.lyric, 0),
            const _Tok('.', _K.punct, -1),
            _Tok(ids[1]!, _K.lyric, 1),
            const _Tok('(', _K.punct, -1),
            ...string(2),
            const _Tok(')', _K.punct, -1),
          ]
        );
      case 3:
        return (3, [_Tok(ids[0]!, _K.lyric, 0), const _Tok(' += ', _K.punct, -1), ...string(1)]);
      case 4:
        return (4, [const _Tok('return ', _K.keyword, -1), ...string(0)]);
      default:
        return (1, [_Tok(callee, _K.callee, -1), const _Tok('(', _K.punct, -1), ...string(0), const _Tok(')', _K.punct, -1)]);
    }
  }

  @override
  CodePrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    final fit = math.min(math.min(env.fullScreen ? env.maxContentScale : 1.0, H / 560), W * 1.5 / 1512);
    final fs = math.max(6.0, (42 * env.sizeScale * fit * 2).roundToDouble() / 2);
    final font = MacFont.system(fs, weight: FontWeight.w700, mono: true);
    final numFont = MacFont.system(fs * 0.62, weight: FontWeight.w500, mono: true);
    final adv = MacText.measure('0', font).width;
    final box = MacText.measure('Hg', font);
    final lineH = (fs * 1.42).roundToDouble();
    final padH = fs * 0.8, padV = fs * 0.42;
    final digits = math.max(2, '${tl.lines.length + 1}'.length);
    final numW = MacText.measure('0' * digits, numFont).width;
    final gutter = numW + fs * 0.9;
    final panelMax = W - 2 * math.max(W * 0.06, 10);
    final maxRowW = math.max(adv * 12, panelMax - 2 * padH - gutter - adv * 1.2);
    final indent = adv * 2;
    final visRows = math.min(5, math.max(2, ((H * 0.92 - 2 * padV) / lineH).floor()));
    const matcher = SymbolMatcher();
    final widthCache = <String, double>{};
    double width(String ch) => widthCache[ch] ??= MacText.measure(ch, font).width;

    final lines = <_Line>[];
    final rowLine = <int>[];
    var prevDone = double.negativeInfinity, prevFree = double.negativeInfinity;
    final recent = <int>[];
    var calls = (BigInt.from(env.seed).toUnsigned(64) % BigInt.from(callees.length)).toInt();
    var widest = 0.0;

    for (var li = 0; li < tl.lines.length; li++) {
      final lyric = tl.lines[li];
      final words = lyric.words;
      final rng = SeededRandom(env.seed, li + 0xC0DE);
      final (template, toks) = statement([for (final w in words) w.text], rng,
          recent.length > 2 ? recent.sublist(recent.length - 2) : List.of(recent), callees[calls % callees.length]);
      recent.add(template);
      if (template == 1) calls++;
      final symbolFor = symbols ? matcher.symbols([for (final w in words) w.text]) : const <String?>[];
      SymbolImages.preload(symbolFor, weight: 600, hierarchical: false); // ready before the chips pop in

      final g = <_Glyph>[];
      final chips = <_Chip>[];
      for (var ti = 0; ti < toks.length; ti++) {
        final tok = toks[ti];
        for (final ch in tok.text.characters) {
          final kind = (ch == ' ' && tok.kind != _K.lyric) ? _K.space : tok.kind;
          g.add(_Glyph(ch, kind, tok.word, width(ch)));
        }
        final nextIsWord = ti + 1 < toks.length && toks[ti + 1].kind == _K.lyric;
        if (tok.kind == _K.lyric && tok.word >= 0 && tok.word < symbolFor.length && symbolFor[tok.word] != null && !nextIsWord) {
          // Every matched word gets a chip where the phone draws real SF Symbols (iOS), as on the
          // Mac; elsewhere only words with a Material stand-in do.
          final icon = materialForSymbol(symbolFor[tok.word]);
          if (icon != null || AppleAssets.available) {
            chips.add(_Chip(g.length, tok.word, icon, symbolFor[tok.word]!));
            g.add(_Glyph(' ', _K.chip, -1, adv * 2));
          }
        }
      }

      for (var k = 0; k < words.length; k++) {
        final w = words[k];
        final idx = [for (var i = 0; i < g.length; i++) if (g[i].kind == _K.lyric && g[i].word == k) i];
        final m = idx.length.toDouble();
        if (m == 0) continue;
        final d = math.min(math.max(w.end - w.start, 0.03), m * maxCharTime);
        for (var j = 0; j < idx.length; j++) {
          g[idx[j]].reveal = w.start + d * j / m;
        }
      }
      for (final c in chips) {
        final last = g[c.glyph - 1].reveal;
        final next = c.word + 1 < words.length ? words[c.word + 1].start : last + 0.4;
        g[c.glyph].reveal = last + math.min(0.09, math.max(0, (next - last) * 0.5));
      }
      var firstWord = g.indexWhere((x) => !x.reveal.isNaN);
      if (firstWord < 0) firstWord = 0;
      final q0 = firstWord.toDouble();
      final firstT = g.isEmpty ? lyric.start : g[firstWord].reveal;
      var prefixStart = prevDone.isFinite ? math.max(prevDone + 0.1, firstT - q0 * burstRate) : firstT - q0 * burstRate;
      if (prefixStart > firstT) prefixStart = firstT;
      double newline;
      var ghostFrom = 1.0, ghostTo = 0.0;
      if (!prevDone.isFinite) {
        newline = -1e6;
        ghostFrom = -1e6;
        ghostTo = prefixStart - 0.12;
      } else if (prefixStart - prevFree > gapThreshold) {
        newline = prevFree + 1.0;
        ghostFrom = newline + 0.3;
        ghostTo = prefixStart - 0.12;
      } else {
        newline = math.min(prefixStart, math.max(prevDone + 0.03, prefixStart - 0.08));
      }
      var i = 0;
      while (i < g.length) {
        if (!g[i].reveal.isNaN) {
          i++;
          continue;
        }
        var j = i;
        while (j < g.length && g[j].reveal.isNaN) {
          j++;
        }
        final q = (j - i).toDouble();
        if (j < g.length) {
          final hi = g[j].reveal;
          final lo = i == 0 ? prefixStart : g[i - 1].reveal + 0.03;
          final start = math.min(i == 0 ? prefixStart : math.max(lo, hi - q * burstRate), hi);
          for (var k = i; k < j; k++) {
            g[k].reveal = start + (hi - start) * (k - i) / q;
          }
        } else {
          final lo = i == 0 ? prefixStart : g[i - 1].reveal;
          for (var k = i; k < j; k++) {
            g[k].reveal = lo + burstRate * (k - i + 1);
          }
        }
        i = j;
      }
      var floor = newline + 0.01;
      for (final x in g) {
        x.reveal = math.max(x.reveal, floor);
        floor = x.reveal;
      }

      var rowStarts = _wrap(g, maxRowW, indent).$1;
      if (rowStarts.length > 1) {
        var lo = maxRowW * 0.4, hi = maxRowW;
        for (var it = 0; it < 12; it++) {
          final mid = (lo + hi) / 2;
          final trial = [for (final x in g) x.copy()];
          final r = _wrap(trial, mid, indent);
          if (r.$2 || r.$1.length > rowStarts.length) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        rowStarts = _wrap(g, hi, indent).$1;
      }
      for (final x in g) {
        widest = math.max(widest, x.x + x.w);
      }

      final rows = <_Row>[];
      for (var r = 0; r < rowStarts.length; r++) {
        final s = rowStarts[r];
        final e = r + 1 < rowStarts.length ? rowStarts[r + 1] : g.length;
        final runs = <_Run>[];
        var a = s;
        while (a < e) {
          final kind = g[a].kind, word = g[a].word;
          var b = a + 1;
          if (kind != _K.chip) {
            while (b < e && g[b].kind != _K.chip && (g[b].kind == _K.space || (g[b].kind == kind && g[b].word == word))) {
              b++;
            }
          }
          runs.add(_Run(a, b, kind, word, _piece(g, a, b)));
          a = b;
        }
        rows.add(_Row(s, e, runs, r == 0 ? newline : g[s].reveal));
      }
      final cut = [
        for (var k = 0; k < words.length; k++)
          k + 1 < words.length ? words[k + 1].start : (li + 1 < tl.lines.length ? tl.lines[li + 1].words.first.start : double.infinity),
      ];
      final firstRow = rowLine.length;
      for (var r = 0; r < rows.length; r++) {
        rowLine.add(lines.length);
      }
      lines.add(_Line(li + 1, newline, firstRow, g, [for (final x in g) x.reveal], rows, words, cut, chips, ghostFrom, ghostTo));
      prevDone = g.isEmpty ? newline : g.last.reveal;
      prevFree = math.max(prevDone, words.isEmpty ? prevDone : words.last.end);
    }

    final endNewline = prevDone.isFinite ? prevFree + 1.2 : -1e6;
    rowLine.add(lines.length);
    lines.add(_Line(lines.length + 1, endNewline, rowLine.length - 1, const [], const [], [_Row(0, 0, const [], endNewline)], const [],
        const [], const [], 1, 0));

    final times = <double>[], scrollV = <double>[], growV = <double>[], caretV = <double>[];
    for (final line in lines) {
      for (var r = 0; r < line.rows.length; r++) {
        final row = line.rows[r];
        if (row.event <= -1e5) continue;
        final gr = (line.firstRow + r).toDouble();
        times.add(row.event);
        scrollV.add(math.max(0, gr - visRows + 1));
        growV.add(math.min(gr + 1, visRows.toDouble()));
        caretV.add(gr);
      }
    }
    final motion = !env.reduceMotion;
    final dur = motion ? scrollTime : 0.001;
    final scroll = SettledSteps(times: times, values: scrollV, initial: 0, duration: dur, ease: glide);
    final grow = SettledSteps(times: times, values: growV, initial: 1, duration: dur, ease: glide);
    final caret = SettledSteps(times: times, values: caretV, initial: 0, duration: dur, ease: glide);

    final newlines = [for (final l in lines) l.newline];
    final stepTimes = [for (final n in newlines) if (n > -1e5) n];
    for (final line in lines) {
      stepTimes.addAll(line.reveals);
    }
    stepTimes.sort();
    final cT = <double>[], cDX = <double>[], cD = <double>[], cX = <double>[];
    final rT = <double>[], rOldX = <double>[], rOldRow = <int>[];
    var prevCaret = _discreteCaret(lines, newlines, -1e7);
    final caretX0 = prevCaret.$1;
    final glideD = motion ? charGlide : 0.001;
    var lastStep = double.negativeInfinity;
    for (final st in stepTimes) {
      if (st <= lastStep) continue;
      lastStep = st;
      final now = _discreteCaret(lines, newlines, st);
      if (now.$1 == prevCaret.$1 && now.$2 == prevCaret.$2) continue;
      if (now.$2 != prevCaret.$2) {
        rT.add(st);
        rOldX.add(_glideSum(cT, cDX, cD, cX, caretX0, glideD, st - 1e-9));
        rOldRow.add(prevCaret.$2);
      }
      if (now.$1 != prevCaret.$1) {
        cT.add(st);
        cDX.add(now.$1 - prevCaret.$1);
        cX.add(now.$1);
        cD.add(now.$2 != prevCaret.$2 ? 1e-6 : glideD);
      }
      prevCaret = now;
    }
    // Demand bookkeeping.
    final fade = motion ? charFadeT : 0.0;
    final events = <double>[];
    final fast = <(double, double)>[];
    final windows = <(double, double)>[];
    final calm = <(double, double)>[];
    for (final line in lines) {
      if (line.newline > -1e5) {
        events.add(line.newline);
        fast.add((line.newline, line.newline + dur));
        windows.add((line.newline, line.newline + math.max(math.max(dur, dimTime), motion ? numFade : 0.0)));
      }
      events.addAll(line.reveals);
      for (final r in line.rows.skip(1)) {
        fast.add((r.event, r.event + dur));
      }
      if (motion) {
        for (final r in line.reveals) {
          windows.add((r, r + fade));
        }
      }
      for (var k = 0; k < line.words.length; k++) {
        final w = line.words[k];
        final a = w.end + holdLit, b = math.min(a + glowTail, line.wordCut[k]);
        if (b > a) calm.add((a, b)); // colour fade: 30 fps is plenty
        // The highlight hands over to the next word with a short fade.
        if (motion && line.wordCut[k].isFinite && litBase(w, line.wordCut[k]) > 0.02) {
          windows.add((line.wordCut[k], line.wordCut[k] + cutFade));
        }
      }
      if (motion) {
        for (final c in line.chips) {
          final r = line.glyphs[c.glyph].reveal;
          windows.add((r, r + popTime));
        }
      }
      if (line.ghostTo > line.ghostFrom) calm.add((line.ghostFrom, line.ghostTo));
    }
    for (var k = 0; k < cT.length; k++) {
      if (cD[k] > 0.001) windows.add((cT[k], cT[k] + cD[k]));
    }
    events.sort();
    final fastMerged = mergeWindows(fast);
    final merged = mergeWindows(windows);
    final calmMerged = mergeWindows(calm);
    final codeX = padH + gutter;
    final panelW = math.min(panelMax, codeX + widest + padH + adv * 1.2);
    return CodePrepared(
      lines: lines,
      rowLine: rowLine,
      scroll: scroll,
      grow: grow,
      caretRow: caret,
      newlines: newlines,
      font: font,
      numFont: numFont,
      fontSize: fs,
      advance: adv,
      lineH: lineH,
      padH: padH,
      padV: padV,
      numRight: padH + numW,
      codeX: codeX,
      panelW: panelW,
      caretTop: -(box.ascent + box.descent) * 0.5,
      caretH: box.ascent + box.descent,
      events: events,
      animStart: [for (final w in merged) w.$1],
      animEnd: [for (final w in merged) w.$2],
      calmStart: [for (final w in calmMerged) w.$1],
      calmEnd: [for (final w in calmMerged) w.$2],
      fastStart: [for (final w in fastMerged) w.$1],
      fastEnd: [for (final w in fastMerged) w.$2],
      blinkStop: math.max(tl.duration, endNewline) + 2,
      symbols: symbols,
      caretT: cT,
      caretDX: cDX,
      caretD: cD,
      caretX: cX,
      caretX0: caretX0,
      caretMaxD: glideD,
      rowT: rT,
      rowOldX: rOldX,
      rowOldRow: rOldRow,
      charFade: motion ? charFadeT : 0,
      motion: motion,
    );
  }

  static (double, int) _discreteCaret(List<_Line> lines, List<double> newlines, double t) {
    final cur = math.max(0, countUpTo(newlines, t, 0, newlines.length) - 1);
    final line = lines[cur];
    final typed = countUpTo(line.reveals, t, 0, line.reveals.length);
    if (typed <= 0) return (0, line.firstRow);
    final gl = line.glyphs[typed - 1];
    return (gl.x + gl.w, line.firstRow + gl.row);
  }

  static double _glideSum(List<double> tt, List<double> dxs, List<double> ds, List<double> xs, double x0, double maxD, double t) {
    final n = tt.length;
    final lo = countUpTo(tt, t - maxD, 0, n);
    var x = lo > 0 ? xs[lo - 1] : x0;
    var k = lo;
    while (k < n && tt[k] <= t) {
      x += dxs[k] * glide((t - tt[k]) / ds[k]);
      k++;
    }
    return x;
  }

  static (List<int>, bool) _wrap(List<_Glyph> g, double maxW, double indent) {
    final rowStarts = [0];
    var hard = false;
    var x = 0.0;
    var lastBreak = -1;
    var i = 0;
    for (final x in g) {
      x.w = x.full;
    }
    while (i < g.length) {
      final rs = rowStarts.last;
      if (x + g[i].w > maxW && i > rs) {
        if (lastBreak > rs) {
          if (g[lastBreak].kind == _K.space) g[lastBreak].w = 0;
          rowStarts.add(lastBreak + 1);
          x = indent;
          for (var k = lastBreak + 1; k < i; k++) {
            g[k].x = x;
            x += g[k].w;
          }
        } else {
          rowStarts.add(i);
          x = indent;
          hard = true;
        }
        lastBreak = -1;
        continue;
      }
      g[i].x = x;
      x += g[i].w;
      if (g[i].kind == _K.space || (g[i].kind == _K.punct && g[i].ch == '(')) lastBreak = i;
      i++;
    }
    for (var r = 0; r < rowStarts.length; r++) {
      final e = r + 1 < rowStarts.length ? rowStarts[r + 1] : g.length;
      for (var k = rowStarts[r]; k < e; k++) {
        g[k].row = r;
      }
    }
    return (rowStarts, hard);
  }

  static String _piece(List<_Glyph> g, int a, int b) {
    final s = StringBuffer();
    for (var k = a; k < b; k++) {
      s.write(g[k].kind == _K.chip ? '  ' : g[k].ch);
    }
    return s.toString();
  }

  /// Number of sorted values <= t in a[lo..<hi].
  static int countUpTo(List<double> a, double t, int lo, int hi) {
    var l = lo, h = hi;
    while (l < h) {
      final m = (l + h) >> 1;
      if (a[m] <= t) {
        l = m + 1;
      } else {
        h = m;
      }
    }
    return l - lo;
  }

  static double lit(_Line line, int k, double t) {
    final w = line.words[k], cut = line.wordCut[k];
    if (t < w.start) return 0;
    final base = 1 - smoothstep(w.end + holdLit, w.end + holdLit + glowTail, t);
    if (t < cut) return base;
    return base * (1 - smoothstep(cut, cut + cutFade, t));
  }

  /// The word's highlight just before its cut (to know whether the hand-over fade is visible).
  static double litBase(MacWord w, double cut) => cut < w.start ? 0 : 1 - smoothstep(w.end + holdLit, w.end + holdLit + glowTail, cut);

  static List<(double, double)> mergeWindows(List<(double, double)> w) {
    final out = <(double, double)>[];
    for (final x in [...w]..sort((a, b) => a.$1.compareTo(b.$1))) {
      if (out.isNotEmpty && x.$1 <= out.last.$2) {
        out[out.length - 1] = (out.last.$1, math.max(out.last.$2, x.$2));
      } else {
        out.add(x);
      }
    }
    return out;
  }

  /// Last discrete change at or before t (typing, newline), for the cursor's blink phase.
  static double lastEvent(CodePrepared p, double t) {
    final n = countUpTo(p.events, t, 0, p.events.length);
    return n > 0 ? p.events[n - 1] : -1e6;
  }

  @override
  FrameDemand demand(CodePrepared p, double t, MacEnv env) {
    final f = countUpTo(p.fastStart, t, 0, p.fastStart.length) - 1;
    if (f >= 0 && t < p.fastEnd[f]) return const FrameAnimating(120);
    final a = countUpTo(p.animStart, t, 0, p.animStart.length) - 1;
    if (a >= 0 && t < p.animEnd[a]) return const FrameAnimating(60);
    // Something starts within a 30 fps frame: wake at its rate now, so it is not shown late.
    if (f + 1 < p.fastStart.length && p.fastStart[f + 1] - t < 1.0 / 30) return const FrameAnimating(120);
    if (a + 1 < p.animStart.length && p.animStart[a + 1] - t < 1.0 / 30) return const FrameAnimating(60);
    final c = countUpTo(p.calmStart, t, 0, p.calmStart.length) - 1;
    if (c >= 0 && t < p.calmEnd[c] && !env.reduceMotion) return const FrameAnimating(30);
    var next = double.infinity;
    final e = countUpTo(p.events, t, 0, p.events.length);
    if (e < p.events.length) next = math.min(next, p.events[e]);
    if (f + 1 < p.fastStart.length) next = math.min(next, p.fastStart[f + 1]);
    if (a + 1 < p.animStart.length) next = math.min(next, p.animStart[a + 1]);
    if (c + 1 < p.calmStart.length) next = math.min(next, p.calmStart[c + 1]);
    if (!env.reduceMotion && t < p.blinkStop + endFade) {
      final last = lastEvent(p, t);
      // Inside a blink fade, the wake-up fade or the final settle: the caret is fading.
      if (t - last < wakeFade || t >= p.blinkStop) return const FrameAnimating(60);
      final idle = t - last - 0.5;
      if (idle >= 0 && _truncatingRemainder(idle, 0.5) < blinkFade) return const FrameAnimating(60);
    }
    if (!env.reduceMotion && t <= p.blinkStop) {
      final last = lastEvent(p, t);
      final idle = t - last - 0.5;
      final toggle = idle < 0 ? last + 0.5 : last + 0.5 + ((idle / 0.5).floorToDouble() + 1) * 0.5;
      next = math.min(next, math.min(toggle, p.blinkStop + 0.001));
    }
    return FrameIdle(next.isFinite ? next : null);
  }

  /// Swift's `truncatingRemainder(dividingBy:)` (the sign follows the dividend).
  static double _truncatingRemainder(double x, double y) => x.remainder(y);

  static double blink(double since) {
    final idle = since - 0.5;
    if (idle < 0) return 1;
    final ph = idle % 1.0;
    return ph < 0.5 ? 1 - smoothstep(0, blinkFade, ph) : smoothstep(0.5, 0.5 + blinkFade, ph);
  }

  static double caretAlpha(CodePrepared p, double t, MacEnv env) {
    if (env.reduceMotion) return 1;
    final a = _typingAlpha(p, countUpTo(p.events, t, 0, p.events.length), t, 0);
    final end = smoothstep(p.blinkStop, p.blinkStop + endFade, t);
    return a + (1 - a) * end;
  }

  static double _typingAlpha(CodePrepared p, int n, double t, int depth) {
    if (n <= 0) return blink(t + 1e6);
    final last = p.events[n - 1];
    if (!(t - last < wakeFade && n > 1 && depth < 4)) return blink(t - last);
    final before = _typingAlpha(p, n - 1, last, depth + 1);
    return before + (1 - before) * smoothstep(0, wakeFade, t - last);
  }

  @override
  void paint(Canvas canvas, Size size, CodePrepared p, double t, MacEnv env) {
    final c = env.colors;
    final scroll = p.scroll.valueAt(t);
    final rowsNow = p.grow.valueAt(t);
    final caretF = p.caretRow.valueAt(t);
    final fs = p.fontSize, lineH = p.lineH;

    final panelH = rowsNow * lineH + 2 * p.padV;
    final panel = Rect.fromLTWH((size.width - p.panelW) / 2, (size.height - panelH) / 2, p.panelW, panelH);
    final shape = RRect.fromRectAndRadius(panel, Radius.circular(fs * 0.42));
    canvas.drawRRect(shape, Paint()..color = const Color.fromRGBO(0, 0, 0, 0.30));
    canvas.drawRRect(shape, macStroke(const Color.fromRGBO(255, 255, 255, 0.09), 1));

    canvas.save();
    canvas.clipRRect(shape);
    final top = panel.top + p.padV;
    double yOf(double row) => top + (row - scroll + 0.5) * lineH;
    final codeX = panel.left + p.codeX;
    canvas.drawRect(Rect.fromLTWH(panel.left, yOf(caretF) - lineH / 2, panel.width, lineH), Paint()..color = c.text.alpha(0.055).color);

    final cur = math.max(0, countUpTo(p.newlines, t, 0, p.newlines.length) - 1);
    final keyword = c.secondary.mix(c.text, 0.18);
    final punct = c.secondary;
    final callee = c.secondary.mix(c.text, 0.5);
    final numCur = c.text.alpha(0.62), numOld = c.secondary.alpha(0.75);
    final r0 = math.max(0, scroll.floor() - 1);
    final r1 = math.min(p.rowLine.length - 1, (scroll + rowsNow).ceil());

    RGBA colour(_K kind, _Line line, int word) => switch (kind) {
          _K.lyric => c.text.mix(c.highlight, lit(line, word, t)),
          _K.keyword => keyword,
          _K.callee => callee,
          _ => punct,
        };

    for (var r = r0; r <= r1; r++) {
      final li = p.rowLine[r];
      if (li > cur) break;
      final line = p.lines[li];
      final k = r - line.firstRow;
      final row = line.rows[k];
      if (k > 0 && row.event > t) continue;
      final vis = row.from + countUpTo(line.reveals, t, row.from, row.to);
      final settled = p.charFade > 0 ? row.from + countUpTo(line.reveals, t - p.charFade, row.from, vis) : vis;
      final y = yOf(r.toDouble());
      var alpha = clamp01(r - scroll + 1);
      var dimK = 0.0;
      if (li < cur) {
        dimK = smoothstep(p.lines[li + 1].newline, p.lines[li + 1].newline + dimTime, t);
        alpha *= 1 - dimK * (0.42 + 0.07 * math.min(math.max(caretF - r - 1, 0), 3));
      }
      if (alpha <= 0.01) continue;

      if (k == 0) {
        var numCol = li == cur ? numCur : numOld.mix(numCur, 1 - dimK);
        if (li == cur && p.motion) numCol = numCol.alpha(smoothstep(line.newline, line.newline + numFade, t));
        MacText.draw(canvas, '${line.number}', p.numFont, numCol.alpha(alpha).color, Offset(panel.left + p.numRight, y + fs * 0.06),
            anchor: MacAnchor.trailing);
      }
      if (vis <= row.from) continue;

      final spans = <TextSpan>[];
      final glows = <(double, String, double)>[];
      for (final run in row.runs) {
        if (run.from >= settled) continue;
        final s = run.to <= settled ? run.text : _piece(line.glyphs, run.from, settled);
        final col = colour(run.kind, line, run.word);
        if (run.kind == _K.lyric) {
          final h = lit(line, run.word, t);
          if (h > 0.02) glows.add((line.glyphs[run.from].x, s, h));
        }
        spans.add(TextSpan(text: s, style: TextStyle(color: col.alpha(alpha).color)));
      }
      if (spans.isNotEmpty) _drawSpans(canvas, spans, p.font, Offset(codeX + line.glyphs[row.from].x, y));
      for (final glow in glows) {
        MacText.draw(canvas, glow.$2, p.font, c.highlight.alpha(alpha * glow.$3).color, Offset(codeX + glow.$1, y),
            anchor: MacAnchor.leading, shadow: c.highlight.alpha(0.75 * alpha * glow.$3).color, shadowRadius: fs * 0.28);
      }
      for (var i = settled; i < vis; i++) {
        final gl = line.glyphs[i];
        if (gl.kind == _K.space || gl.kind == _K.chip || gl.ch == ' ') continue;
        final a = smoothstep(0, p.charFade, t - gl.reveal);
        if (a <= 0.004) continue;
        final at = Offset(codeX + gl.x, y);
        MacText.draw(canvas, gl.ch, p.font, colour(gl.kind, line, gl.word).alpha(alpha * a).color, at, anchor: MacAnchor.leading);
        if (gl.kind == _K.lyric) {
          final h = lit(line, gl.word, t);
          if (h > 0.02) {
            MacText.draw(canvas, gl.ch, p.font, c.highlight.alpha(alpha * a * h).color, at,
                anchor: MacAnchor.leading, shadow: c.highlight.alpha(0.75 * alpha * a * h).color, shadowRadius: fs * 0.28);
          }
        }
      }
      if (p.symbols) {
        for (final chip in line.chips) {
          if (chip.glyph >= row.from && chip.glyph < vis) _drawChip(canvas, chip, line, p, t, env, Offset(codeX, y), alpha);
        }
      }
    }

    final line = p.lines[cur];
    final typed = countUpTo(line.reveals, t, 0, line.reveals.length);
    final caretRow = line.firstRow + (typed > 0 ? line.glyphs[typed - 1].row : 0);
    final caret = Offset(codeX + _glideSum(p.caretT, p.caretDX, p.caretD, p.caretX, p.caretX0, p.caretMaxD, t), yOf(caretRow.toDouble()));

    if (typed == 0 && line.ghostTo > line.ghostFrom && t < line.ghostTo) {
      final fade = smoothstep(line.ghostFrom, line.ghostFrom + 0.5, t) * (1 - smoothstep(line.ghostTo - 0.3, line.ghostTo, t));
      if (fade > 0.01) {
        for (var i = 0; i < 3; i++) {
          final phase = env.reduceMotion ? 0.5 : 0.5 + 0.5 * math.sin(2 * math.pi * (t * 0.7) - i * 0.9);
          final rr = fs * (0.075 + 0.02 * phase);
          final cx = caret.dx + p.advance * (1.7 + 0.75 * i);
          canvas.drawOval(Rect.fromCircle(center: Offset(cx, caret.dy), radius: rr),
              Paint()..color = c.secondary.mix(c.text, 0.35 * phase).alpha(fade * (0.45 + 0.55 * phase)).color);
        }
      }
    }

    final on = caretAlpha(p, t, env);
    if (on > 0.004) {
      final ended = env.reduceMotion ? (t > p.blinkStop ? 1.0 : 0.0) : smoothstep(p.blinkStop, p.blinkStop + endFade, t);
      void block(double x, double y, double opacity) {
        if (opacity <= 0.004) return;
        final rect = RRect.fromRectAndRadius(Rect.fromLTWH(x + 1, y + p.caretTop, p.advance - 1, p.caretH), Radius.circular(fs * 0.06));
        canvas.drawRRect(rect, macGlow(caretColor.alpha(0.7 * opacity).color, fs * 0.22));
        canvas.drawRRect(rect, Paint()..color = caretColor.alpha(opacity).color);
      }

      final o = on * (1 - 0.5 * ended);
      final j = countUpTo(p.rowT, t, 0, p.rowT.length) - 1;
      final k = j >= 0 && p.motion ? smoothstep(0, rowFade, t - p.rowT[j]) : 1.0;
      if (k < 1) block(codeX + p.rowOldX[j], yOf(p.rowOldRow[j].toDouble()), o * (1 - k));
      block(caret.dx, caret.dy, o * k);
    }
    canvas.restore();
  }

  static void _drawSpans(Canvas canvas, List<TextSpan> spans, MacFont font, Offset leftCentre) {
    final tp = TextPainter(
      text: TextSpan(style: font.style(const Color(0xFFFFFFFF)), children: spans),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, Offset(leftCentre.dx, leftCentre.dy - tp.height / 2));
    tp.dispose();
  }

  void _drawChip(Canvas canvas, _Chip chip, _Line line, CodePrepared p, double t, MacEnv env, Offset origin, double alpha) {
    final gl = line.glyphs[chip.glyph];
    final c = env.colors;
    final age = t - gl.reveal;
    final pop = env.reduceMotion ? 1.0 : 0.55 + 0.45 * Ease.outBack(age / popTime, 2.2);
    final h = chip.word < line.words.length ? lit(line, chip.word, t) : 0.0;
    final inset = p.advance * 0.14;
    final w = gl.w - 2 * inset, hgt = p.fontSize * 0.98;
    final a = alpha * smoothstep(0, 0.08, age);
    if (a <= 0.004) return;
    canvas.save();
    canvas.translate(origin.dx + gl.x + gl.w / 2, origin.dy);
    canvas.scale(pop, pop);
    final shape = RRect.fromRectAndRadius(Rect.fromLTWH(-w / 2, -hgt / 2, w, hgt), Radius.circular(p.fontSize * 0.2));
    canvas.drawRRect(shape, Paint()..color = c.secondary.alpha(0.32).mix(c.highlight.alpha(0.3), h).alpha(a).color);
    canvas.drawRRect(shape, macStroke(c.secondary.mix(c.highlight, h).alpha(0.75 * a).color, math.max(0.5, p.fontSize * 0.03)));
    final ink = c.text.mix(c.highlight, h).alpha(a).color;
    // The Mac's `Text(Image(systemName:))` at .system(size: fontSize * 0.6, weight: .semibold), one flat colour.
    if (!SymbolImages.draw(canvas, chip.symbol, p.fontSize * 0.6, ink, Offset.zero, weight: 600, hierarchical: false)) {
      final icon = chip.icon;
      if (icon != null) {
        MacText.draw(canvas, String.fromCharCode(icon.codePoint), MacFont(p.fontSize * 0.66, family: icon.fontFamily, weight: FontWeight.w400),
            ink, Offset.zero);
      }
    }
    canvas.restore();
  }
}

enum _K { keyword, punct, callee, lyric, chip, space }

class _Tok {
  const _Tok(this.text, this.kind, this.word);
  final String text;
  final _K kind;
  final int word;
}

class _Glyph {
  _Glyph(this.ch, this.kind, this.word, this.full);
  final String ch;
  final _K kind;
  final int word;
  final double full;
  double reveal = double.nan;
  double x = 0, w = 0;
  int row = 0;

  _Glyph copy() => _Glyph(ch, kind, word, full)
    ..reveal = reveal
    ..x = x
    ..w = w
    ..row = row;
}

class _Run {
  const _Run(this.from, this.to, this.kind, this.word, this.text);
  final int from, to;
  final _K kind;
  final int word;
  final String text;
}

class _Row {
  const _Row(this.from, this.to, this.runs, this.event);
  final int from, to;
  final List<_Run> runs;
  final double event;
}

class _Chip {
  const _Chip(this.glyph, this.word, this.icon, this.symbol);
  final int glyph, word;
  final IconData? icon;
  final String symbol;
}

class _Line {
  const _Line(this.number, this.newline, this.firstRow, this.glyphs, this.reveals, this.rows, this.words, this.wordCut, this.chips,
      this.ghostFrom, this.ghostTo);
  final int number;
  final double newline;
  final int firstRow;
  final List<_Glyph> glyphs;
  final List<double> reveals;
  final List<_Row> rows;
  final List<MacWord> words;
  final List<double> wordCut;
  final List<_Chip> chips;
  final double ghostFrom, ghostTo;
}

class CodePrepared {
  CodePrepared({
    required this.lines,
    required this.rowLine,
    required this.scroll,
    required this.grow,
    required this.caretRow,
    required this.newlines,
    required this.font,
    required this.numFont,
    required this.fontSize,
    required this.advance,
    required this.lineH,
    required this.padH,
    required this.padV,
    required this.numRight,
    required this.codeX,
    required this.panelW,
    required this.caretTop,
    required this.caretH,
    required this.events,
    required this.animStart,
    required this.animEnd,
    required this.calmStart,
    required this.calmEnd,
    required this.fastStart,
    required this.fastEnd,
    required this.blinkStop,
    required this.symbols,
    required this.caretT,
    required this.caretDX,
    required this.caretD,
    required this.caretX,
    required this.caretX0,
    required this.caretMaxD,
    required this.rowT,
    required this.rowOldX,
    required this.rowOldRow,
    required this.charFade,
    required this.motion,
  });
  final List<_Line> lines;
  final List<int> rowLine;
  final SettledSteps scroll, grow, caretRow;
  final List<double> newlines;
  final MacFont font, numFont;
  final double fontSize, advance, lineH, padH, padV, numRight, codeX, panelW, caretTop, caretH;
  final List<double> events; // discrete changes: reveals, newlines (sorted)
  final List<double> animStart, animEnd; // merged windows of continuous motion
  final List<double> calmStart, calmEnd; // ghost dots, colour fades (30 fps)
  final List<double> fastStart, fastEnd; // big moves (scroll, caret sweep): 120 fps
  final double blinkStop;
  final bool symbols;
  final List<double> caretT, caretDX, caretD, caretX;
  final double caretX0, caretMaxD;
  final List<double> rowT, rowOldX;
  final List<int> rowOldRow;
  final double charFade;
  final bool motion;
}
