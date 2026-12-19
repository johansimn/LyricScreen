// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../color_utils.dart';
import 'district_geography.dart';
import 'mac_kit.dart';
import 'map_style.dart';
import 'phone_kit.dart';

/// Japan Map (Japan 3D), ported from DistrictMapStyle.swift, DistrictRouteLyrics.swift and the
/// drawing half of DistrictGeography.swift (Phone Screens): a night walk through Umeda, Osaka, on
/// the surveyed streets, with extruded buildings over a terrain-shaded basemap. Each lyric line
/// drops a pin on the route with a callout; the camera swings its heading to face the path
/// diagonally up-screen and tilts further over sharp bends.
class _JLine {
  const _JLine(this.start, this.end, this.para, this.above);
  final double start, end;
  final PhonePara para;
  final bool above;
}

class _Pin {
  const _Pin(this.ordinal, this.fraction, this.line);
  final int ordinal;
  final double fraction;
  final _JLine line;
}

/// DistrictWalkFrame.
class _Walk {
  const _Walk(this.progress, {this.recentStart = 0, this.previous = const [], this.pin, this.time = 0, this.finish, this.ahead, this.nextWaypoint});
  final double progress, recentStart, time;
  final List<double> previous;
  final _Pin? pin;
  final double? finish, ahead, nextWaypoint;
}

class JapanMapPrepared {
  JapanMapPrepared(this.tl, this.scale, this.u, this.immersive, this.reduceMotion, this.canvas, this.topInset);
  final MacTimeline tl;
  final double scale, u, topInset;
  final bool immersive, reduceMotion;
  final Size canvas;

  // Built on the first frame that has the survey (it loads off the UI thread).
  DistrictGeography? geo;
  List<_JLine> lines = const [];
  List<double> starts = const [], stops = const [0];
  SettledSteps? camX, camY, camZoom, camHeading, camPitch;
}

class JapanMapStyle extends MacStyle<JapanMapPrepared> {
  const JapanMapStyle();

  @override
  String get id => 'japanMap';

  /// The ambient walk's loop when there are no lyrics (DistrictMapStyle.ambientDuration).
  static const ambientDuration = 150.0;
  static const walkingSpeed = 11.0;
  static const _pinLift = 44.0, _pointer = 10.0;
  /// SwiftUI's blur radius 5 as a Gaussian sigma (radius / 2, as macGlow does).
  static const _glowSigma = 2.5;

  static const credit = '© OpenStreetMap contributors · Elevation GSI Japan';

  @override
  JapanMapPrepared prepare(MacTimeline tl, MacEnv env) {
    final immersive = env.fullScreen;
    final u = PhoneKit.unit(env);
    final p = JapanMapPrepared(tl, u * env.sizeScale * (immersive ? 0.85 : 1), u, immersive, env.reduceMotion, env.canvas, env.topInset);
    final geo = DistrictGeography.osaka;
    if (geo != null) _build(p, geo);
    return p;
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  static void _build(JapanMapPrepared p, DistrictGeography geo) {
    p.geo = geo;
    final scale = p.scale, u = p.u;
    final length = math.max(1.0, geo.length);
    const block = MapBackdrop.streetPitch * MapStyle.metersPerUnit;
    final stops = <double>[0];
    for (final line in p.tl.lines) {
      stops.add(stops.last + MapStyle.blocks(line.words.length) * block / length);
    }
    final zBase = (p.immersive ? 0.57 : 0.66) * u / MapStyle.metersPerUnit;
    final zMin = 0.24 * u / MapStyle.metersPerUnit;
    final fit = Size(p.canvas.width - 36 * scale, p.canvas.height - 36 * scale - p.topInset);
    final lyricMax = math.min(440 * scale, p.canvas.width * 0.62);
    final initial = geo.position(0);
    final lines = <_JLine>[];
    final times = <double>[], xs = <double>[], ys = <double>[], zs = <double>[], headings = <double>[], pitches = <double>[];
    const initialHeading = 0.34;
    var heading = initialHeading;
    void key(double time, Offset center, double zoom, double pitch) {
      times.add(time);
      xs.add(center.dx);
      ys.add(center.dy);
      zs.add(math.log(zoom));
      headings.add(heading);
      pitches.add(pitch);
    }

    final tlLines = p.tl.lines;
    for (var i = 0; i < tlLines.length; i++) {
      final line = tlLines[i];
      final start = line.words.isEmpty ? line.start : line.words.first.start;
      final next = i + 1 < tlLines.length ? (tlLines[i + 1].words.isEmpty ? tlLines[i + 1].start : tlLines[i + 1].words.first.start) : line.end;
      final para = PhoneKit.layout(line.words, 32 * scale, FontWeight.w600, math.max(1, lyricMax - 32 * scale), 3, minScale: 0.7, leading: 1.16);
      final callout = Size(math.max(para.width + 32 * scale, 170 * scale), para.height + 46 * scale);
      final leg = [for (var k = 0; k <= 20; k++) geo.position(_lerp(stops[i], stops[i + 1], k / 20))];
      final forward = leg[14] - leg[0];
      final a = leg[6] - leg[0], b = leg[20] - leg[14];
      final bend = math.atan2(a.dx * b.dy - a.dy * b.dx, a.dx * b.dx + a.dy * b.dy);
      final pitch = 0.81 + 0.14 * smoothstep(0.40, 1.85, bend.abs());
      if (!p.reduceMotion && forward.distance > 6) {
        // Face the path diagonally up-screen. Unwrap each swing so it takes the shortest arc.
        final desired = -0.48 - math.atan2(forward.dy, forward.dx);
        heading += math.atan2(math.sin(desired - heading), math.cos(desired - heading));
      }
      final (center, zoom, above) = MapStyle.legFraming(leg, leg[0], callout, scale, heading, zBase, zMin, fit, pitch: pitch);
      lines.add(_JLine(start, next, para, above));
      if (i == 0) key(start - 2.3, leg[0], zoom * 0.63, 0.91);
      key(start - 1.15, center, zoom, pitch);
      final lastEnd = line.words.isEmpty ? line.end : line.words.last.end;
      if (i + 1 < tlLines.length && next - lastEnd > 6.5) key(lastEnd + 1, leg[20], zoom * 0.66, 0.94);
    }
    p.lines = lines;
    p.starts = [for (final l in lines) l.start];
    p.stops = stops;
    p.camX = SettledSteps(times: times, values: xs, initial: initial.dx, duration: MapStyle.camTime);
    p.camY = SettledSteps(times: times, values: ys, initial: initial.dy, duration: MapStyle.camTime);
    p.camZoom = SettledSteps(times: times, values: zs, initial: math.log(zBase * 0.62), duration: MapStyle.camTime);
    p.camHeading = SettledSteps(times: times, values: headings, initial: initialHeading, duration: 2.3);
    p.camPitch = SettledSteps(times: times, values: pitches, initial: 0.91, duration: 1.8);
  }

  static _Walk _walking(JapanMapPrepared p, DistrictGeography geo, double time) {
    final distance = math.max(1.0, geo.length);
    if (p.lines.isEmpty) {
      final along = math.max(0.0, time * walkingSpeed);
      final progress = along / distance;
      return _Walk(progress,
          recentStart: math.max(0, progress - 110 / distance), ahead: progress + 180 / distance, nextWaypoint: ((along / 90).floor() + 1) * 90 / distance);
    }
    final stops = p.stops;
    final active = PhoneKit.lastIndex(p.starts, time);
    var progress = 0.0;
    if (active >= 0) {
      final line = p.lines[active];
      final end = line.para.words.isEmpty ? line.end : line.para.words.last.end;
      final pace = smoothstep(line.start, math.max(line.start + 0.05, end), time);
      progress = _lerp(stops[active], stops[active + 1], pace);
    }
    final arriving = PhoneKit.lastIndex(p.starts, time + 0.20);
    final nextIndex = math.min(stops.length - 1, math.max(1, arriving + 1));
    final ahead = stops[math.min(stops.length - 1, math.max(1, nextIndex + 1))];
    final recent = stops[math.max(0, active - 2)];
    final next = stops[nextIndex];
    if (arriving < 0) return _Walk(progress, recentStart: recent, ahead: ahead, nextWaypoint: next);
    final prior = [for (var k = math.max(0, arriving - 30); k < arriving; k++) stops[k]];
    return _Walk(progress,
        recentStart: recent,
        previous: prior,
        pin: _Pin(arriving + 1, stops[arriving], p.lines[arriving]),
        time: time,
        finish: stops.last,
        ahead: ahead,
        nextWaypoint: next);
  }

  @override
  FrameDemand demand(JapanMapPrepared p, double t, MacEnv env) {
    if (env.reduceMotion) return const FrameAnimating(30);
    if (env.fullScreen) return const FrameAnimating(120);
    return FrameAnimating(env.lowPower ? 30 : 60);
  }

  @override
  void paint(Canvas canvas, Size size, JapanMapPrepared p, double t, MacEnv env) {
    final immersive = env.fullScreen;
    canvas.save();
    if (!immersive) canvas.clipPath(macContinuousRect(Offset.zero & size, 20));
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF121721));
    final geo = p.geo ?? DistrictGeography.osaka;
    if (geo != null) {
      if (p.geo == null) _build(p, geo);
      _drawTerrain(canvas, size, p, geo, t, env);
    }
    if (immersive) {
      MacText.draw(canvas, credit, PhoneKit.font(10, FontWeight.w500), const Color.fromRGBO(255, 255, 255, 0.59), Offset(16, size.height - 12),
          anchor: MacAnchor.bottomLeading);
    }
    canvas.restore();
  }

  // MARK: DistrictTerrainLayer

  static void _drawTerrain(Canvas canvas, Size size, JapanMapPrepared p, DistrictGeography geo, double t, MacEnv env) {
    final walk = _walking(p, geo, t);
    final cameraTime = env.reduceMotion ? t + 0.5 : t;
    final framing = p.lines.isEmpty
        ? null
        : DistrictFraming(Offset(p.camX!.valueAt(cameraTime), p.camY!.valueAt(cameraTime)), math.exp(p.camZoom!.valueAt(cameraTime)),
            p.camHeading!.valueAt(cameraTime), math.min(0.96, math.max(0.76, p.camPitch!.valueAt(cameraTime))));
    final camera = DistrictCamera(walk.progress, geo, size, framing);
    canvas.drawRect(Offset.zero & size, Paint()..color = PhoneKit.color(0x202834));
    final views = WidgetsBinding.instance.platformDispatcher.views;
    final dpr = views.isEmpty ? 2.0 : views.first.devicePixelRatio;
    geo.basemap.draw(canvas, camera, camera.zoom * dpr);
    geo.relief.draw(canvas, camera, pixelRatio: dpr);

    _drawRoute(canvas, camera, geo, walk, p.scale, env.reduceMotion);
    final scale = math.max(0.52, math.min(1.0, math.min(size.width / 1350, size.height / 760)));
    final position = camera.apply(geo.position(walk.progress));
    final dot = Rect.fromCenter(center: position, width: 24 * scale, height: 24 * scale);
    final bubble = _drawLyrics(canvas, walk, geo, camera, size, env.topInset, p.scale, !env.reduceMotion);
    final bounds = Rect.fromLTWH(25 * scale, 62 * scale, size.width - 50 * scale, size.height * 0.64);
    final reserved = <Rect>[Rect.fromLTRB(dot.left - 45 * scale, dot.top - 18 * scale, dot.right + 45 * scale, dot.bottom + 18 * scale)];
    if (bubble != null) reserved.add(bubble.inflate(13 * scale));
    final markerRadius = 18 * p.scale;
    for (final stop in [walk.pin?.fraction, walk.nextWaypoint]) {
      if (stop == null) continue;
      reserved.add(Rect.fromCircle(center: camera.apply(geo.position(stop)), radius: markerRadius));
    }
    if (env.fullScreen) {
      for (final label in DistrictGeography.umedaLandmarks) {
        final elevation = label.elevation * camera.altitudeScale * camera.zoom;
        _placeLabel(canvas, label.title, camera.apply(label.point) - Offset(0, elevation), bounds, scale, reserved);
      }
    }
  }

  static Paint _line(Color c, double w) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = c;

  static void _drawRoute(Canvas canvas, DistrictCamera camera, DistrictGeography geo, _Walk walk, double lyricScale, bool reduceMotion) {
    final s = lyricScale / camera.zoom;
    final goal = walk.ahead ?? walk.progress + 0.065;
    final upcoming = geo.trail(walk.progress, goal);
    final travelled = geo.trail(walk.recentStart, walk.progress);
    final extended = geo.trail(walk.recentStart, goal);
    final flow = walk.time;
    final route = MapStyle.route;
    // The active route sits in the navigation overlay so rooftops cannot cover it: a wide glow,
    // dark casing, bright core and animated flow markings. The glow is stroked on the ground, so
    // it narrows with the pitch like the Mac's; its blur is set in screen pixels. (The Mac's
    // plusLighter acts inside the glow's own empty layer, so the layer lands as a plain fill.)
    canvas.save();
    canvas.transform(camera.matrix);
    canvas.drawPath(extended, _line(route.alpha(0.35).color, 14 * s)..maskFilter = MaskFilter.blur(BlurStyle.normal, _glowSigma * s));
    canvas.drawPath(extended, _line(PhoneKit.color(0x0B151F, 0.92), 11.5 * s));
    canvas.drawPath(extended, _line(PhoneKit.color(0x2A536C, 0.90), 7.4 * s));
    // Upcoming leg: dotted light over a darker casing, moving toward the next stop.
    canvas.drawPath(upcoming, _line(PhoneKit.color(0x102838, 0.80), 7.6 * s));
    canvas.drawPath(upcoming, _line(PhoneKit.color(0x9CDEFF, 0.30), 10 * s));
    canvas.drawPath(MapStyle.dashed(upcoming, 0.1 * s, 9.0 * s, -flow * 14 * s), _line(PhoneKit.color(0xC8EEFF, 0.98), 3.6 * s));
    // Travelled leg: broad glow, casing, solid route line, hot centre line and flow dashes.
    canvas.drawPath(travelled, _line(route.alpha(0.24).color, 17 * s));
    canvas.drawPath(travelled, _line(PhoneKit.color(0x082638, 0.95), 8.8 * s));
    canvas.drawPath(travelled, _line(route.color, 5.6 * s));
    canvas.drawPath(travelled, _line(PhoneKit.color(0xCBEEFF, 0.72), 1.5 * s));
    if (!reduceMotion) {
      canvas.drawPath(MapStyle.dashed(travelled, 4.5 * s, 28 * s, -flow * 34 * s), _line(const Color.fromRGBO(255, 255, 255, 0.80), 2.1 * s));
    }
    canvas.restore();
  }

  // MARK: DistrictRouteLyrics

  static double _cl(double x, double lo, double hi) => math.min(math.max(x, lo), hi);

  static Rect? _drawLyrics(Canvas canvas, _Walk walk, DistrictGeography geo, DistrictCamera camera, Size size, double topInset, double s, bool motion) {
    if (geo.route.isEmpty) return null;
    Offset point(double d) => camera.apply(geo.position(d));
    final player = point(walk.progress);
    final ahead = point(walk.progress + 0.018), behind = point(walk.progress - 0.018);
    final bearing = math.atan2(ahead.dy - behind.dy, ahead.dx - behind.dx);
    final breath = motion && walk.pin == null ? 0.5 + 0.5 * math.sin(walk.time * 2.1) : 0.0;
    final finish = walk.finish;
    if (finish != null) MapStyle.drawFlag(canvas, point(finish), s, walk.progress >= finish - 0.001);
    for (final previous in walk.previous) {
      MapStyle.drawMarker(canvas, point(previous), s, 0.9);
    }
    final next = walk.nextWaypoint;
    if (next != null) {
      final q = point(next);
      if ((q - player).distance > 19 * s) {
        final r = 7 * s;
        canvas.drawCircle(q, r, Paint()..color = PhoneKit.color(0x15202D));
        canvas.drawCircle(q, r, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * s
          ..color = PhoneKit.color(0xBDEBFF));
        canvas.drawCircle(q, 2 * s, Paint()..color = MapStyle.route.color);
      }
    }
    MapStyle.drawDot(canvas, player, bearing, breath, s);

    final active = walk.pin;
    if (active == null) return null;
    final pin = point(active.fraction);
    final line = active.line;
    final t = walk.time;
    final arrive = smoothstep(line.start - 0.20, line.start + 0.15, t);
    final exit = smoothstep(line.end - 0.40, line.end - 0.10, t);
    final settle = smoothstep(line.end - 0.3, line.end, t);
    if (settle > 0) MapStyle.drawMarker(canvas, pin, s, settle * 0.9);
    final age = t - (line.start - 0.42);
    final drop = motion ? Ease.spring(age, response: 0.42, damping: 0.55) : smoothstep(0, 0.3, age);
    final ripple = (t - (line.start - 0.12)) / 0.7;
    if (motion && ripple > 0 && ripple < 1) {
      final r = (8 + 34 * Ease.outCubic(ripple)) * s;
      canvas.drawOval(
          Rect.fromLTWH(pin.dx - r, pin.dy - r * 0.5, 2 * r, r),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 * s
            ..color = MapStyle.pinInk.alpha(0.7 * (1 - ripple)).color);
    }
    MapStyle.drawPin(canvas, pin, (1 - drop) * 70 * s, 1 - 0.4 * settle, smoothstep(0, 0.12, age) * (1 - settle), s);
    final alpha = arrive * (1 - exit);
    if (alpha <= 0.01) return null;
    final box = line.para;
    final margin = math.max(13.0, 14 * s);
    final bounds = Rect.fromLTWH(margin, topInset + 18, size.width - 2 * margin, math.max(1, size.height - topInset - 72 * s - 18));
    final calloutSize = Size(math.max(box.width + 32 * s, 170 * s), box.height + 46 * s);
    final (rect, tip, edge) = _placement(calloutSize, pin, bounds, line.above, s);
    final bubble = macContinuousRect(rect, 18 * s);
    if ((tip.dy - edge.dy).abs() > 1) {
      bubble
        ..moveTo(edge.dx - 9 * s, edge.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(edge.dx + 9 * s, edge.dy)
        ..close();
    }
    // `ink.opacity *= alpha` fades each drawing on its own: the bubble with its shadow (one fill
    // under a shadow filter), the header and the words.
    final a = alpha.clamp(0.0, 1.0);
    canvas.save();
    if (motion) {
      final growth = math.min(1.0, 0.86 + 0.14 * Ease.outBack(arrive, 1.4)) - 0.06 * exit;
      canvas.translate(edge.dx, edge.dy);
      canvas.scale(growth);
      canvas.translate(-edge.dx, -edge.dy);
    }
    canvas.saveLayer(bubble.getBounds().inflate(20 * s), Paint()..color = Color.fromRGBO(0, 0, 0, a));
    canvas.drawPath(
        bubble.shift(Offset(0, 3 * s)),
        Paint()
          ..color = const Color.fromRGBO(0, 0, 0, 0.52)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4.5 * s));
    canvas.drawPath(bubble, Paint()..color = PhoneKit.color(0x222B38, 0.97));
    canvas.restore();
    final distance = geo.length * active.fraction;
    final header = 'STOP ${active.ordinal}  ·  ${distance < 1000 ? '${distance.toInt()} m' : '${(distance / 1000).toStringAsFixed(1)} km'}';
    MacText.draw(canvas, header, PhoneKit.font(12 * s, FontWeight.w700).tracking(1.2 * s), MapStyle.route.alpha(MapStyle.route.a * a).color,
        Offset(rect.left + 16 * s, rect.top + 16 * s),
        anchor: MacAnchor.leading);
    canvas.save();
    canvas.clipRect(rect);
    PhoneKit.paint(canvas, box, Offset(rect.left + 16 * s, rect.top + 30 * s), t,
        dim: PhoneKit.color(0xECF3FD, 0.42 * a), lit: PhoneKit.color(0xECF3FD, a), hot: PhoneKit.color(0x81C8FF, a), afterglow: 0.5);
    canvas.restore();
    canvas.restore();
    return rect;
  }

  /// DistrictRouteLyrics.calloutPlacement: the bubble rect, the wedge tip and the point on its edge.
  static (Rect, Offset, Offset) _placement(Size size, Offset pin, Rect bounds, bool prefersAbove, double scale) {
    final q = Offset(_cl(pin.dx, bounds.left, bounds.right), _cl(pin.dy, bounds.top, bounds.bottom));
    final height = math.min(size.height, bounds.height), width = math.min(size.width, bounds.width);
    final aboveRoom = q.dy - bounds.top - (_pinLift + _pointer + 2) * scale;
    final belowRoom = bounds.bottom - q.dy - (14 + _pointer) * scale;
    final above = prefersAbove ? aboveRoom >= height || aboveRoom >= belowRoom : belowRoom < height && aboveRoom > belowRoom;
    final tipY = _cl(q.dy + (above ? -_pinLift - 2 : 14) * scale, bounds.top, bounds.bottom);
    final y = above ? tipY - height - _pointer * scale : tipY + _pointer * scale;
    final rect = Rect.fromLTWH(_cl(q.dx - width / 2, bounds.left, bounds.right - width), _cl(y, bounds.top, bounds.bottom - height), width, height);
    final edgePad = math.min(23 * scale, width / 2);
    final anchorX = _cl(q.dx, rect.left + edgePad, rect.right - edgePad);
    final edge = Offset(anchorX, above ? rect.bottom : rect.top);
    final direction = above ? 1.0 : -1.0;
    final depth = _cl((tipY - edge.dy) * direction, 0, _pointer * 2 * scale);
    final pointerX = _cl(pin.dx, math.max(bounds.left, anchorX - 30 * scale), math.min(bounds.right, anchorX + 30 * scale));
    return (rect, Offset(pointerX, edge.dy + direction * depth), edge);
  }

  static void _placeLabel(Canvas canvas, String name, Offset p, Rect bounds, double scale, List<Rect> reserved) {
    if (!Rect.fromLTRB(bounds.left - 20, bounds.top - 30, bounds.right + 20, bounds.bottom + 30).contains(p)) return;
    final font = PhoneKit.font(12 * scale, FontWeight.w600);
    final m = MacText.measure(name, font);
    final width = m.width + 17 * scale, height = m.height + 9 * scale;
    for (final offset in [const Offset(0, -25), Offset(width / 2 + 12, 0), const Offset(0, 22), Offset(-width / 2 - 12, 0)]) {
      final at = p + offset;
      final rect = Rect.fromCenter(center: at, width: width, height: height);
      final inside = bounds.contains(rect.topLeft) && bounds.contains(rect.bottomRight);
      if (!inside || reserved.any((r) => r.overlaps(rect))) continue;
      canvas.drawPath(macContinuousRect(rect, 6), Paint()..color = PhoneKit.color(0x132232, 0.86));
      MacText.draw(canvas, name, font, PhoneKit.color(0xC9D8EA), at, anchor: MacAnchor.center);
      reserved.add(Rect.fromLTRB(rect.left - 6 * scale, rect.top - 4 * scale, rect.right + 6 * scale, rect.bottom + 4 * scale));
      break;
    }
  }
}
