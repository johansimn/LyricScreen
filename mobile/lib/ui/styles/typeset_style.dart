import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'mac_kit.dart';
import 'phone_kit.dart';

/// Typeset, ported from TypesetStyle.swift: a fixed column of condensed Arial. New words appear in
/// place as the whole block re-fits, every word easing to its new size and slot.
class TypesetStyle extends MacStyle<TypesetPrepared> {
  const TypesetStyle({this.inverted = false});

  final bool inverted;

  @override
  String get id => inverted ? 'typesetInverted' : 'typeset';

  static const squeeze = 0.81;
  static const fontReference = 100.0;
  static const nextWordScale = 0.94, reflow = 0.107, inkTime = 0.058, lead = 0.018;

  /// Arial's stand-in on each platform (the Mac uses ArialMT).
  static String get arialFamily => switch (defaultTargetPlatform) {
        TargetPlatform.linux => 'Liberation Sans',
        TargetPlatform.android => 'sans-serif',
        TargetPlatform.iOS => 'Arial',
        _ => 'Arial',
      };

  static (RGBA paper, RGBA ink) colors(AlbumBackground? album, bool inverted) {
    const dark = RGBA(0.045, 0.046, 0.053, 1);
    const light = RGBA(0.982, 0.979, 0.974, 1);
    if (album == null) return inverted ? (dark, light) : (light, dark);
    if (inverted) return (dark.mix(album.shadow, 0.56), light.mix(album.light, 0.32));
    return (light.mix(album.light, 0.095), dark.mix(album.surface, 0.71));
  }

  @override
  TypesetPrepared prepare(MacTimeline tl, MacEnv env) {
    final height = env.H, width = env.W;
    final sc = env.sizeScale.clamp(0.75, 1.24);
    final block = math.max(12.0, math.min(width * 0.75, height * 0.382) * sc);
    final left = (width - block) * 0.5;
    final face = MacFont(fontReference, family: arialFamily, weight: FontWeight.w400);
    const capHeight = 0.716, headroom = 0.905 - 0.716;
    final maxSize = math.max(5.0, height * 0.194 * sc);
    const measureUnit = squeeze / fontReference;
    final gap = math.max(0.09, MacText.measure(' ', face).width * measureUnit * 0.79);
    final chunks = <List<MacWord>>[
      for (final line in tl.lines)
        for (var s = 0; s < line.words.length; s += 10) line.words.sublist(s, math.min(s + 10, line.words.length)),
    ];
    final phrases = <TypesetPhrase>[];
    final windows = <(double, double, double)>[];
    for (var index = 0; index < chunks.length; index++) {
      final chunk = chunks[index];
      final widths = [for (final w in chunk) MacText.measure(w.text, face).width * measureUnit];
      final starts = [for (final w in chunk) w.start - lead];
      final layouts = <(List<Offset>, double)>[];
      var sizeLimit = maxSize;
      for (var count = 1; count <= chunk.length; count++) {
        final prefix = widths.sublist(0, count);
        final fit = _fit(prefix, block, height * 0.36, sizeLimit, gap, capHeight);
        sizeLimit = fit.$2 * nextWordScale;
        final top = height * 0.31 + (fit.$2 - maxSize) * 0.095;
        final points = <Offset>[];
        for (var rowIndex = 0; rowIndex < fit.$1.length; rowIndex++) {
          final row = fit.$1[rowIndex];
          var used = 0.0;
          for (var i = row.$1; i < row.$2; i++) {
            used += widths[i] * fit.$2;
          }
          final n = row.$2 - row.$1;
          final space = n > 1 ? math.max(gap * fit.$2, (block - used) / (n - 1)) : 0.0;
          final y = top - fit.$2 * headroom + fit.$2 * 0.96 * rowIndex;
          var x = left;
          for (var i = row.$1; i < row.$2; i++) {
            points.add(Offset(x, y));
            x += widths[i] * fit.$2 + space;
          }
        }
        layouts.add((points, fit.$2));
      }
      final words = <TypesetWord>[];
      for (var i = 0; i < chunk.length; i++) {
        final times = starts.sublist(i);
        SettledSteps curve(List<double> values) =>
            SettledSteps(times: times, values: values, initial: values.first, duration: reflow, ease: (x) => smoothstep(0, 1, x));
        final tail = layouts.sublist(i);
        words.add(TypesetWord(
          chunk[i].text,
          times.first,
          curve([for (final l in tail) l.$1[i].dx]),
          curve([for (final l in tail) l.$1[i].dy]),
          curve([for (final l in tail) l.$2]),
        ));
      }
      final start = starts.first;
      final next = index + 1 < chunks.length ? chunks[index + 1].first.start - lead : tl.duration;
      final softLeave = math.max(chunk.last.end + 0.80, starts.last + reflow);
      final fade = softLeave + inkTime < next;
      final leave = fade ? softLeave : next;
      phrases.add(TypesetPhrase(words, start, leave, fade));
      windows.add((start - 0.001, math.min(leave, starts.last + reflow + 0.03), 120));
      windows.add((leave - 0.001, leave + (fade ? inkTime : 0.016), 120));
    }
    return TypesetPrepared(phrases, [for (final p in phrases) p.start], PhoneSchedule(windows), colors(env.album, inverted).$2, face);
  }

  @override
  FrameDemand demand(TypesetPrepared p, double t, MacEnv env) => p.schedule.demand(t);

  static (List<(int, int)>, double) _fit(List<double> widths, double width, double height, double maxSize, double space, double capHeight) {
    List<(int, int)> rows(double size) {
      final limit = width / math.max(size, 0.001);
      final out = <(int, int)>[];
      var start = 0;
      var used = 0.0;
      for (var i = 0; i < widths.length; i++) {
        if (i > start && used + space + widths[i] > limit) {
          out.add((start, i));
          start = i;
          used = 0;
        }
        used += widths[i] + (i == start ? 0 : space);
      }
      out.add((start, widths.length));
      return out;
    }

    final longest = widths.fold<double>(0, math.max);
    var lower = 0.0;
    var upper = math.min(maxSize, width / math.max(longest, 0.01));
    for (var k = 0; k < 19; k++) {
      final size = (lower + upper) / 2;
      final r = rows(size);
      final necessary = (capHeight + (r.length - 1) * 0.96) * size;
      if (necessary <= height) {
        lower = size;
      } else {
        upper = size;
      }
    }
    return (rows(lower), lower);
  }

  @override
  void paint(Canvas canvas, Size size, TypesetPrepared p, double t, MacEnv env) {
    final current = lowerBound(p.starts, t + 1e-12) - 1;
    if (current < 0) return;
    final phrase = p.phrases[current];
    final exit = phrase.fadeOut ? smoothstep(phrase.leave, phrase.leave + inkTime, t) : (t < phrase.leave ? 0.0 : 1.0);
    if (exit >= 1) return;
    for (final word in phrase.words) {
      if (t < word.start) break;
      final reveal = smoothstep(word.start, word.start + inkTime, t);
      double x, y, s;
      if (env.reduceMotion) {
        final step = math.max(0, lowerBound(word.x.times, t + 1e-12) - 1);
        x = word.x.values[step];
        y = word.y.values[step];
        s = word.size.values[step];
      } else {
        x = word.x.valueAt(t);
        y = word.y.valueAt(t);
        s = word.size.valueAt(t);
      }
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(s / fontReference * squeeze, s / fontReference);
      MacText.draw(canvas, word.text, p.font, p.ink.alpha(reveal * (1 - exit)).color, Offset.zero, anchor: MacAnchor.topLeading);
      canvas.restore();
    }
  }
}

class TypesetWord {
  TypesetWord(this.text, this.start, this.x, this.y, this.size);
  final String text;
  final double start;
  final SettledSteps x, y, size;
}

class TypesetPhrase {
  TypesetPhrase(this.words, this.start, this.leave, this.fadeOut);
  final List<TypesetWord> words;
  final double start, leave;
  final bool fadeOut;
}

class TypesetPrepared {
  TypesetPrepared(this.phrases, this.starts, this.schedule, this.ink, this.font);
  final List<TypesetPhrase> phrases;
  final List<double> starts;
  final PhoneSchedule schedule;
  final RGBA ink;
  final MacFont font;
}
