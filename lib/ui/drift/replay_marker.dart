// Screen-space navigation symbols. Rendered identically over the terrain and
// in Studio. This is a visual replay aid, not a compass or a navigation cue.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/drift.dart';
import '../../core/track_point.dart';
import '../../services/kit.dart';
import '../../services/replay_style.dart';
import 'rider.dart';
import 'scene.dart';
import 'skier3d.dart';
part 'marker_sheet.dart';

IconData shapeIcon(ReplayShape s) => switch (s) {
  ReplayShape.rider =>
    Locker.worn.value.board ? Icons.snowboarding : Icons.downhill_skiing,
  ReplayShape.badge => Icons.account_circle_outlined,
  ReplayShape.dot => Icons.circle,
  ReplayShape.arrow => Icons.navigation_rounded,
  ReplayShape.chevron => Icons.expand_less_rounded,
  ReplayShape.triangle => Icons.change_history,
  ReplayShape.ring => Icons.circle_outlined,
  ReplayShape.pin => Icons.place,
  ReplayShape.diamond => Icons.diamond_outlined,
  ReplayShape.bolt => Icons.bolt,
  ReplayShape.target => Icons.gps_fixed,
  ReplayShape.hidden => Icons.visibility_off_outlined,
};

// Use projected terrain, including yaw, tilt and altitude. Clamp the tangent
// to this leg; never point across a gap or at the next session's first fix.
double? replayBearing(
  DriftView view,
  Playback clock,
  int i,
  int first,
  int last,
  double tick,
) {
  final points = clock.day.points;
  final f = fractionAt(clock, i, last, tick);
  final j = f > 0 ? i + 1 : i;
  final here = riderAt(view, clock, i, last, tick, first: first);
  int a = i, b = j;
  for (int k = 0; k < 3; k++) {
    if (a > first && !clock.jump[a] && points[i].t - points[a - 1].t <= 4500) {
      a--;
    }
    if (b < last &&
        !clock.jump[b + 1] &&
        points[b + 1].t - points[j].t <= 4500) {
      b++;
    }
    final before = view.fix(points[a]), after = view.fix(points[b]);
    final inVec = here - before, outVec = after - here;
    final v = inVec * (1 - f) + outVec * f;
    for (final d in [v, after - before, outVec, inVec]) {
      if (d.distanceSquared > 1e-7) return d.direction;
    }
  }
  return null;
}

List<Offset> markerTail(
  DriftView view,
  Playback clock,
  int i,
  int first,
  int last,
  double tick,
  int seconds,
  double zoom,
  Offset anchor,
) {
  final pts = clock.day.points, f = fractionAt(clock, i, last, tick);
  final now = pts[i].t + (f > 0 ? (pts[i + 1].t - pts[i].t) * f : 0);
  final here = riderAt(view, clock, i, last, tick, first: first);
  final result = [anchor];
  for (int j = i; j >= first && i - j < 160; j--) {
    if (j < i && clock.jump[j + 1] || now - pts[j].t > seconds * 1000) break;
    final p = anchor + (view.fix(pts[j]) - here) * zoom;
    if ((result.last - p).distanceSquared > .09) result.add(p);
  }
  return result;
}

class ReplayGlyph extends CustomPainter {
  final ReplayStyle style;
  final Offset anchor;
  final double? bearing;
  final double velocity, compensation;
  final List<Offset> tail;
  ReplayGlyph(
    this.style,
    this.anchor, {
    this.bearing,
    this.velocity = 0,
    this.tail = const [],
    this.compensation = 1,
  });
  factory ReplayGlyph.live(
    ReplayStyle style,
    Offset anchor,
    DriftView view,
    List<TrackPoint> path,
    TrackPoint fix,
    double speed, {
    double compensation = 1,
  }) {
    final angle = SkiPose.live(view, path, fix, speed, false).azimuth;
    return ReplayGlyph(
      style,
      anchor,
      velocity: speed,
      compensation: compensation,
      bearing: math.atan2(math.sin(angle) * view.t, math.cos(angle)),
    );
  }
  factory ReplayGlyph.onTrack(
    ReplayStyle style,
    Offset anchor,
    DriftView view,
    Playback clock,
    int first,
    int last,
    double tick, {
    double zoom = 1,
    double compensation = 1,
  }) {
    final i = clock.at(tick).clamp(first, last);
    final f = fractionAt(clock, i, last, tick);
    final speed = clock.day.speed;
    final v = speed[i] + (f > 0 ? (speed[i + 1] - speed[i]) * f : 0.0);
    return ReplayGlyph(
      style,
      anchor,
      velocity: v,
      compensation: compensation,
      bearing: style.shape.directional && style.course
          ? replayBearing(view, clock, i, first, last, tick)
          : null,
      tail: style.tail == TailStyle.off || style.shape == ReplayShape.hidden
          ? const []
          : markerTail(
              view,
              clock,
              i,
              first,
              last,
              tick,
              style.seconds,
              zoom,
              anchor,
            ),
    );
  }
  @override
  void paint(Canvas canvas, Size size) {
    if (style.shape == ReplayShape.hidden) return;
    final color = style.bySpeed
        ? paceColor(velocity.isFinite ? velocity : 0)
        : Color(0xff000000 | pigments[style.pigment]);
    final s = style.scale / compensation;
    if (tail.length > 1 && style.tail != TailStyle.off) {
      final brush = Paint()..strokeCap = StrokeCap.round;
      for (int k = tail.length - 1; k > 0; k--) {
        final f = 1 - (k - 1) / tail.length;
        brush.color = color.withValues(alpha: .12 + f * .80);
        if (style.tail == TailStyle.dots) {
          canvas.drawCircle(tail[k], (1 + f * 2.7) * s, brush);
        } else {
          brush.strokeWidth = (.85 + f * 5) * s;
          canvas.drawLine(tail[k], tail[k - 1], brush);
        }
      }
    }
    canvas.save();
    canvas.translate(anchor.dx, anchor.dy);
    canvas.scale(s);
    drawSymbol(canvas, style, color, bearing);
    canvas.restore();
  }

  @override
  bool shouldRepaint(ReplayGlyph old) =>
      old.style != style ||
      old.anchor != anchor ||
      old.bearing != bearing ||
      old.compensation != compensation ||
      (style.bySpeed && old.velocity != velocity) ||
      old.tail != tail;
}

void drawSymbol(Canvas c, ReplayStyle style, Color color, double? direction) {
  final kind = style.shape;
  if (kind.model || kind == ReplayShape.hidden) return;
  const dark = Color(0xff071d2c);
  final brush = Paint()
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  final outline = style.edge == 0
      ? 0.0
      : style.edge == 1
      ? 1.75
      : 3.25;
  if (style.halo) {
    for (final r in [23.0, 18.0]) {
      c.drawCircle(Offset.zero, r, brush..color = color.withValues(alpha: .20));
    }
  }
  if (kind.directional) {
    c.rotate(style.course && direction != null ? direction + math.pi / 2 : 0);
  }
  final path = Path()..fillType = PathFillType.evenOdd;
  void circle(double r) =>
      path.addOval(Rect.fromCircle(center: Offset.zero, radius: r));
  void polygon(List<Offset> pts) => path.addPolygon(pts, true);
  switch (kind) {
    case ReplayShape.dot:
      circle(8.4);
    case ReplayShape.arrow:
      polygon(const [
        Offset(0, -16),
        Offset(11, 12),
        Offset(0, 6),
        Offset(-11, 12),
      ]);
    case ReplayShape.chevron:
      polygon(const [
        Offset(0, -12),
        Offset(14, 3),
        Offset(14, 12),
        Offset(0, -2),
        Offset(-14, 12),
        Offset(-14, 3),
      ]);
    case ReplayShape.triangle:
      polygon(const [Offset(0, -15), Offset(13, 10), Offset(-13, 10)]);
    case ReplayShape.ring:
      circle(12);
      circle(6);
    case ReplayShape.diamond:
      polygon(const [
        Offset(0, -14),
        Offset(11, 0),
        Offset(0, 14),
        Offset(-11, 0),
      ]);
    case ReplayShape.pin:
      path
        ..moveTo(0, 0)
        ..cubicTo(-1, -3, -11, -12, -11, -18)
        ..arcToPoint(const Offset(11, -18), radius: const Radius.circular(11))
        ..cubicTo(11, -12, 1, -3, 0, 0)
        ..close()
        ..addOval(Rect.fromCircle(center: const Offset(0, -18), radius: 4));
    case ReplayShape.target:
      circle(11);
      circle(7);
      circle(3);
      for (int k = 0; k < 4; k++) {
        final a = Offset.fromDirection(k * math.pi / 2, 13);
        path.addRect(
          Rect.fromCenter(
            center: a,
            width: k.isEven ? 5 : 3,
            height: k.isEven ? 3 : 5,
          ),
        );
      }
    case ReplayShape.bolt:
      polygon(const [
        Offset(4, -15),
        Offset(-11, 2),
        Offset(-2, 2),
        Offset(-5, 15),
        Offset(11, -3),
        Offset(2, -3),
      ]);
    default:
      return;
  }
  if (outline > 0) {
    brush.style = PaintingStyle.stroke;
    c.drawPath(
      path,
      brush
        ..strokeWidth = outline * 2 + 1.6
        ..color = dark,
    );
    c.drawPath(
      path,
      brush
        ..strokeWidth = outline * 1.45
        ..color = Colors.white,
    );
  }
  c.drawPath(
    path,
    brush
      ..style = PaintingStyle.fill
      ..color = color,
  );
}
