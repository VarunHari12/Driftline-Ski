// Driftline, Dec 2026 • GPL-3.0
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;

import 'package:material_ui/material_ui.dart';

import '../../core/day_profile.dart';
import '../../core/drift.dart';
import '../../core/map_way.dart';
import '../../core/track_point.dart';

const ice = Color(0xff60f8e1),
    muted = Color(0xffa3b8cc),
    ink = Color(0xff081523),
    sun = Color(0xffffbd5f);

enum Surface { snow, pitch, aspect, laps, satellite }

String grade(MapWay w) => switch (w) {
  Lift() => 'Lift',
  Piste(contextOnly: true) => 'Unpatrolled reference · no route',
  Piste(unofficial: true) => 'Unofficial · no posted grade',
  Piste(connector: true) => 'Ski connector · ${gradeTitle(w.difficulty)}',
  Piste(restricted: true) => 'Restricted · ${gradeTitle(w.difficulty)}',
  Piste(:final difficulty) =>
    difficulty == null ? 'Unrated' : gradeTitle(difficulty),
};
Color lineColor(MapWay w) => switch (w) {
  Lift() => sun,
  Piste(contextOnly: true) => const Color(0xff773288),
  Piste(unofficial: true) => const Color(0xffae4a13),
  Piste(connector: true) => const Color(0xff607284),
  Piste(:final difficulty) => switch (difficulty) {
    Difficulty.easy when europeanGrades => const Color(0xff1066f2),
    Difficulty.easy || Difficulty.novice => const Color(0xff009956),
    Difficulty.intermediate =>
      europeanGrades ? const Color(0xffd92b31) : const Color(0xff1066f2),
    Difficulty.advanced => const Color(0xff101b2b),
    Difficulty.expert || Difficulty.extreme => const Color(0xff05090e),
    _ => const Color(0xffb15012),
  },
};
Color velocity(double ms) => ms < 9
    ? Color.lerp(ice, const Color(0xff19ccff), (ms / 9).clamp(0.0, 1.0))!
    : Color.lerp(
        const Color(0xff19ccff),
        const Color(0xffff376a),
        ((ms - 9) / 10).clamp(0.0, 1.0),
      )!;

class DriftView {
  final Relief land;
  final double yaw, tilt;
  final Size size;
  final labelHits = <(Rect, MapWay)>[];
  final double zoom;
  final Offset pan;
  Offset get center => Offset(size.width * .5, size.height * .51) + pan;
  late final double c = math.cos(yaw),
      s = math.sin(yaw),
      t = math.cos(tilt),
      v = math.sin(tilt);
  late final double scale =
      zoom *
      math.min(
        size.width * (land.baker ? 1.46 : .94),
        size.height * (land.baker ? 1.52 : .98),
      );
  late final double datum = land.h(.5, .5);
  DriftView(
    this.land,
    this.yaw,
    this.tilt,
    this.size, {
    this.zoom = 1,
    this.pan = Offset.zero,
  });
  Offset point(double x, double y) {
    final a = x - .5, b = y - .5;
    return Offset(
      center.dx + scale * (c * a - s * b),
      center.dy +
          scale *
              ((s * a + c * b) * t - v * (land.h(x, y) - datum) / land.width),
    );
  }

  /// Walk a ray from the camera side to find the front visible surface.
  Offset? probe(Offset p) {
    final u = (p.dx - center.dx) / scale;
    Offset sample(double depth) =>
        Offset(.5 + c * u + s * depth, .5 - s * u + c * depth);
    double? previous;
    for (int i = 0; i <= 1800; i++) {
      final depth = .72 - .0008 * i, xy = sample(depth);
      if (xy.dx < 0 || xy.dx > 1 || xy.dy < 0 || xy.dy > 1) {
        previous = null;
        continue;
      }
      final projected = point(xy.dx, xy.dy).dy;
      if (projected <= p.dy && previous != null) {
        double lo = depth, hi = previous;
        for (int k = 0; k < 14; k++) {
          final mid = (hi + lo) / 2, m = sample(mid);
          if (point(m.dx, m.dy).dy < p.dy) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        return sample((lo + hi) / 2);
      }
      previous = projected >= p.dy ? depth : null;
    }
    return null;
  }

  /// Compare against the same densified, projected strokes as the renderer.
  MapWay? pick(
    Offset tap, {
    bool lines = true,
    bool lifts = true,
    MapWay? chosen,
  }) {
    double best = 15 * 15;
    MapWay? result;
    for (final w in land.ways) {
      if (w != chosen && (w is Lift ? !lifts : !lines)) continue;
      final c = w.coords;
      for (int j = 2; j < c.length; j += 2) {
        if (!land.inside(c[j - 2], c[j - 1]) || !land.inside(c[j], c[j + 1])) {
          continue;
        }
        var a = at(c[j - 2], c[j - 1]);
        final b = at(c[j], c[j + 1]);
        if (tap.dx < math.min(a.dx, b.dx) - 15 ||
            tap.dx > math.max(a.dx, b.dx) + 15) {
          continue;
        }
        final n = ((b - a).distance / 4).ceil().clamp(1, 80);
        for (int k = 1; k <= n; k++) {
          final f = k / n,
              q = k == n
                  ? b
                  : at(
                      c[j - 2] * (1 - f) + c[j] * f,
                      c[j - 1] * (1 - f) + c[j + 1] * f,
                    );
          final d = q - a,
              u = tap - a,
              t =
                  ((d.dx * u.dx + d.dy * u.dy) /
                          math.max(1e-9, d.distanceSquared))
                      .clamp(0.0, 1.0);
          final dist = (u - d * t).distanceSquared;
          if (dist < best) {
            best = dist;
            result = w;
          }
          a = q;
        }
      }
    }
    // A direct hit on a line takes precedence over a neighbouring label.
    if (best > 2.25 * 2.25) {
      for (final (box, w) in labelHits) {
        if (box.contains(tap) && (w == chosen || (w is Lift ? lifts : lines))) {
          return w;
        }
      }
    }
    return result;
  }

  Offset at(double lat, double lon) => point(land.x(lon), land.y(lat));
  Offset fix(TrackPoint p) => at(p.lat, p.lon);
}

/// Orthographic mesh. Rows/columns are traversed back to front. Map lines
/// deliberately stay visible even on the far side of a ridge.
class MountainPainter extends CustomPainter {
  final DriftView view;
  final Surface mode;
  final bool routes, lifts;
  final MapWay? chosen;
  final Map<(int, int), int> density;
  final Playback clock;
  final int first, last;
  final List<(String, double, double)> pins;
  final bool trees, crags, winter, zones;
  final String? focus;
  final List<List<(double, double)>> custom;
  final bool eu = europeanGrades;
  MountainPainter(
    this.view,
    this.mode,
    this.routes,
    this.lifts,
    this.chosen,
    this.density,
    this.clock,
    this.first,
    this.last,
    this.pins, {
    this.winter = false,
    this.zones = true,
    this.focus,
    this.trees = true,
    this.crags = true,
    this.custom = const [],
  });
  @override
  bool shouldRepaint(MountainPainter old) =>
      old.eu != eu ||
      old.mode != mode ||
      old.zones != zones ||
      old.focus != focus ||
      old.view.zoom != view.zoom ||
      old.view.pan != view.pan ||
      old.winter != winter ||
      old.trees != trees ||
      old.crags != crags ||
      !listEquals(old.custom, custom) ||
      old.view.yaw != view.yaw ||
      old.view.tilt != view.tilt ||
      old.view.land != view.land ||
      old.routes != routes ||
      old.lifts != lifts ||
      old.chosen != chosen ||
      old.density != density ||
      old.clock != clock ||
      old.first != first ||
      old.last != last ||
      !listEquals(old.pins, pins);
  @override
  void paint(Canvas canvas, Size size) {
    final a = view.land;
    view.labelHits.clear();
    final texture = mode == Surface.satellite
        ? a.aerial
        : mode == Surface.snow && trees
        ? a.winter
        : null;
    final n = texture != null && view.tilt == 0
        ? 2
        : view.zoom > 1.7
        ? 249
        : 161;
    final uv = texture == null ? null : Float32List(n * n * 2);
    // Restrict orthographic close-ups to the visible terrain footprint plus
    // relief headroom. Full-screen replay uses a separate external transform.
    final frame = Offset.zero & size;
    final px = (frame.center.dx - view.center.dx) / view.scale,
        py = (frame.center.dy - view.center.dy) / view.scale / view.t;
    final midX = .5 + px * view.c + py * view.s,
        midY = .5 - px * view.s + py * view.c;
    final half =
        size.longestSide * .85 / view.scale / view.t + view.v / view.t * .22;
    final loX = view.zoom <= 1.7 ? 0.0 : (midX - half).clamp(0.0, .99),
        loY = view.zoom <= 1.7 ? 0.0 : (midY - half).clamp(0.0, .99);
    final hiX = view.zoom <= 1.7 ? 1.0 : (midX + half).clamp(.01, 1.0),
        hiY = view.zoom <= 1.7 ? 1.0 : (midY + half).clamp(.01, 1.0);
    final xy = Float32List(n * n * 2),
        colors = Int32List(n * n),
        indices = Uint16List((n - 1) * (n - 1) * 6);
    var idx = 0;
    for (int j = 0; j < n; j++) {
      for (int i = 0; i < n; i++) {
        final k = i + j * n,
            x = loX + (hiX - loX) * (view.s < 0 ? n - 1 - i : i) / (n - 1),
            y = loY + (hiY - loY) * (view.c < 0 ? n - 1 - j : j) / (n - 1);
        final p = view.point(x, y);
        xy[k * 2] = p.dx;
        xy[k * 2 + 1] = p.dy;
        if (texture != null) {
          uv![k * 2] = x * texture.width;
          uv[k * 2 + 1] = y * texture.height;
        } else {
          final h = a.shape(x, y);
          final l = ((h.light + .08) * .98).clamp(0.0, 1.0);
          final Color color;
          if (mode == Surface.snow) {
            final woods = trees && a.woods(x, y);
            final sun = ((h.light + .8) / 1.8).clamp(0.0, 1.0);
            color = Color.lerp(
              woods ? const Color(0xff153b2a) : const Color(0xff97a7b7),
              woods ? const Color(0xff719479) : const Color(0xffffffff),
              sun,
            )!;
          } else if (mode == Surface.pitch) {
            final tint = h.tilt < 20
                ? const Color(0xff8dbbd2)
                : h.tilt < 30
                ? const Color(0xffffda70)
                : h.tilt < 40
                ? const Color(0xffff8f48)
                : const Color(0xffeb446a);
            color = Color.lerp(ink, tint, .57 + l * .43)!;
          } else if (mode == Surface.aspect) {
            color = h.tilt < 4
                ? muted
                : HSVColor.fromAHSV(
                    1,
                    (210 + h.aspect) % 360,
                    .57,
                    .61 + .38 * l,
                  ).toColor();
          } else {
            color = Color.lerp(
              const Color(0xff17314f),
              mode == Surface.laps
                  ? const Color(0xff507189)
                  : const Color(0xfff4fbff),
              l,
            )!;
          }
          colors[k] = color.toARGB32();
        }
        if (i > 0 && j > 0) {
          indices[idx++] = k - n - 1;
          indices[idx++] = k - n;
          indices[idx++] = k;
          indices[idx++] = k;
          indices[idx++] = k - 1;
          indices[idx++] = k - n - 1;
        }
      }
    }
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      xy,
      colors: texture == null ? colors : null,
      textureCoordinates: uv,
      indices: indices,
    );
    final paint = Paint()..color = Colors.white;
    if (texture != null) {
      paint.shader = ui.ImageShader(
        texture,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.identity().storage,
        filterQuality: FilterQuality.medium,
      );
    }
    canvas.drawVertices(mesh, BlendMode.src, paint);
    paint.shader?.dispose();
    mesh.dispose();
    if (texture == null && mode == Surface.snow && trees && a.forest != null) {
      final glints = Path(), shade = Path();
      final density = winter ? 300 : 160;
      for (int j = 1; j < density; j++) {
        for (int i = 1; i < density; i++) {
          final seed = (j * 113 + i * 59 + i * j * 11) % 131;
          if (!winter && seed % 3 != 0) continue;
          final x = (i + (seed % 5) / 5) / density,
              y = (j + (seed % 7) / 7) / density;
          if (!a.woods(x, y)) continue;
          final q = view.point(x, y),
              h = (2.4 + seed % 4 * .5) * view.scale / (winter ? 970 : 620);
          shade.moveTo(q.dx - h * .46, q.dy);
          shade.lineTo(q.dx, q.dy - h);
          shade.lineTo(q.dx + h * .46, q.dy);
          shade.close();
          glints.moveTo(q.dx - h * .46, q.dy);
          glints.lineTo(q.dx, q.dy - h);
          glints.lineTo(q.dx, q.dy - h * .25);
          glints.close();
        }
      }
      canvas.drawPath(shade, Paint()..color = const Color(0x99163628));
      canvas.drawPath(
        glints,
        Paint()
          ..color = winter ? const Color(0x99e3ede7) : const Color(0x889ebb99),
      );
    }
    final labels = <(String, Offset, Color)>[];
    final trailLabels = <(String, Offset), MapWay>{};
    if (!winter) {
      for (final (name, poly) in a.zones) {
        if (!zones && focus != name) continue;
        final coords = [for (final q in poly) view.at(q.$1, q.$2)];
        final p = Path()..addPolygon(coords, true);
        final col = focus == name ? sun : const Color(0xffb3a4ff);
        canvas.drawPath(
          p,
          Paint()..color = col.withValues(alpha: focus == name ? .33 : .12),
        );
        canvas.drawPath(
          p,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = focus == name ? 2.5 : 1.1
            ..color = col,
        );
        if (view.zoom > 1.24 || focus == name) {
          labels.add((name, p.getBounds().center, col));
        }
      }
      for (final (name, lat, lon) in a.places) {
        final center = view.at(lat, lon);
        if (focus != name &&
            view.zoom < 2.4 &&
            !name.toLowerCase().contains('lodge')) {
          continue;
        }
        canvas.drawCircle(center, 4.5, Paint()..color = ink);
        canvas.drawCircle(center, 2.8, Paint()..color = ice);
        labels.add((
          name,
          center - const Offset(0, 14),
          focus == name ? sun : Colors.white,
        ));
      }
    }
    for (final w in [...a.ways.where((w) => w != chosen), ?chosen]) {
      final selected = chosen == w, lift = w is Lift;
      if (!selected && (lift ? !lifts : !routes)) continue;
      final path = Path();
      Offset? prev;
      final coords = w.coords;
      for (int i = 0; i < coords.length; i += 2) {
        final lat = coords[i], lon = coords[i + 1];
        if (!a.inside(lat, lon)) {
          prev = null;
          continue;
        }
        final p = view.at(lat, lon);
        if (prev == null) {
          path.moveTo(p.dx, p.dy);
        } else {
          final steps = ((p - prev).distance / 4).ceil().clamp(1, 80);
          for (var q = 1; q <= steps; q++) {
            final f = q / steps,
                r = view.at(
                  coords[i - 2] * (1 - f) + lat * f,
                  coords[i - 1] * (1 - f) + lon * f,
                );
            path.lineTo(r.dx, r.dy);
          }
        }
        prev = p;
      }
      if (!lift && view.zoom > 1.55 && w.name.isNotEmpty && !selected) {
        final mid = w.pointCount ~/ 2 * 2;
        final point = view.at(coords[mid], coords[mid + 1]);
        final title = w is Piste && w.unofficial
            ? 'Unofficial · ${w.name}'
            : w.name;
        trailLabels[(title, point)] = w;
        labels.insert(0, (title, point, Colors.white));
      }
      final color = selected ? const Color(0xffff3467) : lineColor(w);
      final brush = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(
        path,
        brush
          ..color = lift || selected ? ink : const Color(0x90ffffff)
          ..strokeWidth = selected
              ? 5
              : lift
              ? 3
              : 2.8,
      );
      canvas.drawPath(
        path,
        brush
          ..color = color
          ..strokeWidth = selected
              ? 3
              : lift
              ? 1.65
              : 1.35,
      );
      if (lift && coords.length >= 4 && a.inside(coords[0], coords[1])) {
        final p = view.at(coords[0], coords[1]);
        canvas.drawCircle(p, 2.7, Paint()..color = ink);
        if (w.type == LiftType.chairLift && labels.length < 35) {
          final mid = a.baker && w.name == 'Chair 2'
              ? (w.pointCount * 0.24).floor() * 2
              : w.pointCount ~/ 2 * 2;
          final label = w.name.replaceFirst('Chair ', ''),
              pos = view.at(coords[mid], coords[mid + 1]);
          trailLabels[(label, pos)] = w;
          labels.add((label, pos, sun));
        }
      }
    }
    void trace(List<(double, double)> line, bool cliff) {
      final p = Path();
      bool start = true;
      for (int i = 1; i < line.length; i++) {
        final u = line[i - 1], v = line[i];
        final steps = ((view.at(u.$1, u.$2) - view.at(v.$1, v.$2)).distance / 2)
            .ceil()
            .clamp(1, 300);
        for (int j = 0; j <= steps; j++) {
          final lat = u.$1 + (v.$1 - u.$1) * j / steps,
              lon = u.$2 + (v.$2 - u.$2) * j / steps;
          if (!a.inside(lat, lon)) {
            start = true;
            continue;
          }
          final q = view.at(lat, lon);
          if (start) {
            p.moveTo(q.dx, q.dy);
            start = false;
          } else {
            p.lineTo(q.dx, q.dy);
          }
        }
      }
      final pen = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(
        p,
        pen
          ..color = ink
          ..strokeWidth = cliff ? 3.7 : 5,
      );
      canvas.drawPath(
        p,
        pen
          ..color = cliff ? const Color(0xffff5749) : const Color(0xffd9ff54)
          ..strokeWidth = cliff ? 1.9 : 3,
      );
      if (cliff) {
        for (final m in p.computeMetrics()) {
          for (double z = 3; z < m.length; z += 6) {
            final q = m.getTangentForOffset(z)!;
            final off = Offset(-q.vector.dy, q.vector.dx) * 2.7;
            canvas.drawLine(
              q.position - off,
              q.position + off,
              pen..strokeWidth = 1.25,
            );
          }
        }
      }
    }

    if (crags) {
      for (final line in a.cliffs) {
        trace(line, true);
      }
    }
    for (final line in custom) {
      trace(line, false);
    }
    if (mode == Surface.laps) {
      final brush = Paint();
      density.forEach((cell, count) {
        final p = view.point(
          (cell.$1 + .5) * 20 / a.width,
          (cell.$2 + .5) * 20 / a.width,
        );
        canvas.drawCircle(
          p,
          3,
          brush
            ..color = count == 1
                ? ice
                : count == 2
                ? sun
                : const Color(0xffff5377),
        );
      });
    } else if (last >= 0) {
      final byColor = <int, Path>{};
      for (var i = first + 1; i <= last; i++) {
        if (clock.jump[i] || clock.kind[i] == SpanKind.stop) continue;
        final bucket = clock.kind[i] == SpanKind.lift
            ? -1
            : clock.day.speed[i].round().clamp(0, 20);
        final path = byColor.putIfAbsent(bucket, Path.new);
        final start = view.fix(clock.day.points[i - 1]),
            end = view.fix(clock.day.points[i]);
        path.moveTo(start.dx, start.dy);
        path.lineTo(end.dx, end.dy);
      }
      final brush = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      for (final path in byColor.values) {
        canvas.drawPath(
          path,
          brush
            ..color = ink
            ..strokeWidth = 5.3,
        );
      }
      byColor.forEach((k, path) {
        canvas.drawPath(
          path,
          brush
            ..color = k == -1 ? sun : velocity(k.toDouble())
            ..strokeWidth = 3.1,
        );
      });
    }
    for (final pin in pins) {
      if (a.inside(pin.$2, pin.$3)) {
        labels.add((pin.$1, view.at(pin.$2, pin.$3), ice));
      }
    }
    final used = <Rect>[];
    final national = a.region?.national == true;
    final named = <String>{};
    final visible = Offset.zero & size;
    if (national) {
      used.addAll([
        Rect.fromLTWH(0, 0, 97, 42),
        Rect.fromLTWH(size.width - 62, 0, 62, 164),
        Rect.fromLTWH(0, size.height - 83, size.width, 83),
      ]);
    }
    for (final (str, p, col) in labels.reversed) {
      if (national &&
          (str.isEmpty || named.contains(str) || !visible.contains(p))) {
        continue;
      }
      final tp = TextPainter(
        text: TextSpan(
          text: str,
          style: TextStyle(
            color: col,
            fontWeight: FontWeight.bold,
            fontSize: 11,
            fontFamily: "Roboto",
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: view.zoom > 1.5 ? 135 : 94);
      final r = Rect.fromCenter(
        center: p,
        width: math.max(16, tp.width + 8),
        height: 17,
      );
      final box = national ? r.inflate(view.zoom > 1.55 ? 6 : 11) : r;
      if (national &&
          (!visible.contains(r.topLeft) || !visible.contains(r.bottomRight))) {
        tp.dispose();
        continue;
      }
      if (!used.any(box.overlaps) && r.overlaps(visible)) {
        used.add(box);
        if (national) named.add(str);
        final mapped = trailLabels[(str, p)];
        if (mapped != null) view.labelHits.add((r, mapped));
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(5)),
          Paint()..color = ink,
        );
        tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
      }
      tp.dispose();
    }
  }
}

class Spark extends CustomPainter {
  final Playback data;
  final int begin, end;
  Spark(this.data, this.begin, this.end);
  @override
  bool shouldRepaint(Spark old) =>
      data != old.data || old.begin != begin || old.end != end;
  @override
  void paint(Canvas c, Size size) {
    final y = data.day.altitude;
    final low = data.day.minAltitude,
        range = math.max(1, data.day.maxAltitude - low);
    final brush = Paint()
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    Offset at(int i) => Offset(
      size.width *
          (data.ticks[i] - data.ticks[begin]) /
          math.max(1, data.ticks[end] - data.ticks[begin]),
      size.height * (1 - (y[i] - low) / range),
    );
    for (int i = begin + 1; i <= end; i++) {
      if (data.jump[i]) continue;
      c.drawLine(
        at(i - 1),
        at(i),
        brush
          ..color = switch (data.kind[i]) {
            SpanKind.lift => sun,
            SpanKind.run => ice,
            _ => muted,
          },
      );
    }
  }
}

String gpsLabel(bool recording, TrackPoint? p, Relief a, int now) {
  if (!recording) return 'Recording stopped';
  if (p == null) return 'Waiting for GPS';
  if (now - p.t > 10000 || p.t > now + 2000) return 'Last fix stale';
  if (p.accuracy <= 0 || p.accuracy > 35) return 'Low GPS accuracy';
  if (!a.inside(p.lat, p.lon)) return 'Outside view • change area';
  return 'LIVE';
}

class LiveTrail extends CustomPainter {
  final DriftView v;
  final List<TrackPoint> points;
  LiveTrail(this.v, this.points);
  @override
  bool shouldRepaint(LiveTrail old) =>
      v.yaw != old.v.yaw || v.tilt != old.v.tilt || points != old.points;
  @override
  void paint(Canvas c, Size size) {
    final path = Path();
    TrackPoint? prev;
    for (final p in points) {
      if (!v.land.inside(p.lat, p.lon) || p.accuracy <= 0 || p.accuracy > 35) {
        prev = null;
        continue;
      }
      final q = v.fix(p);
      if (prev == null ||
          p.breakBefore ||
          p.t <= prev.t ||
          p.t - prev.t > 15000 ||
          (v.fix(prev) - q).distance >
              v.scale / v.land.width * (40 + (p.t - prev.t) * .065)) {
        path.moveTo(q.dx, q.dy);
      } else {
        path.lineTo(q.dx, q.dy);
      }
      prev = p;
    }
    final pen = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    c.drawPath(
      path,
      pen
        ..color = ink
        ..strokeWidth = 6,
    );
    c.drawPath(
      path,
      pen
        ..color = ice
        ..strokeWidth = 3,
    );
  }
}
