// Driftline • GPS-anchored model, GPL-3.0
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/day_profile.dart';
import 'scene.dart';
import 'skier3d.dart';
import '../../services/kit.dart';
import '../../core/drift.dart';

double fractionAt(Playback clock, int i, int end, double time) {
  if (i >= end || clock.jump[i + 1]) return 0;
  return ((time - clock.ticks[i]) /
          math.max(1, clock.ticks[i + 1] - clock.ticks[i]))
      .clamp(0.0, 1.0);
}

Offset riderAt(
  DriftView view,
  Playback clock,
  int i,
  int end,
  double time, {
  int first = 0,
}) {
  final p = view.fix(clock.day.points[i]);
  final f = fractionAt(clock, i, end, time);
  if (f == 0) return p;
  final q = view.fix(clock.day.points[i + 1]);
  // Shape-preserving Hermite tangents: never go beyond either fix, even on hairpins.
  final dt = clock.ticks[i + 1] - clock.ticks[i];
  final u = i > first && !clock.jump[i] && clock.kind[i] == clock.kind[i + 1]
      ? view.fix(clock.day.points[i - 1])
      : null;
  final v =
      i + 1 < end &&
          !clock.jump[i + 2] &&
          clock.kind[i + 1] == clock.kind[i + 2]
      ? view.fix(clock.day.points[i + 2])
      : null;
  double axis(double a, double b, double? prev, double? next) {
    final d = b - a;
    double tangent(double step, int ms) {
      final r = step * dt / math.max(1, ms);
      return r * d <= 0 ? 0 : 2 * r * d / (r + d);
    }

    final start = prev == null
        ? d
        : tangent(a - prev, clock.ticks[i] - clock.ticks[i - 1]);
    final finish = next == null
        ? d
        : tangent(next - b, clock.ticks[i + 2] - clock.ticks[i + 1]);
    return a +
        d * f * f * (3 - 2 * f) +
        f * (1 - f) * ((1 - f) * start - f * finish);
  }

  return Offset(axis(p.dx, q.dx, u?.dx, v?.dx), axis(p.dy, q.dy, u?.dy, v?.dy));
}

class SkierMarker extends CustomPainter {
  final Offset anchor;
  final bool badge;
  final double unit;
  final SkiPose pose;
  const SkierMarker(
    this.anchor,
    this.pose, {
    this.badge = false,
    this.unit = 51,
  });
  @override
  void paint(Canvas canvas, Size size) {
    if (!badge) {
      drawSkier(canvas, anchor, pose, unit);
      return;
    }
    final center = anchor - const Offset(0, 35);
    canvas.drawLine(
      anchor,
      center,
      Paint()
        ..strokeWidth = 2
        ..color = ink,
    );
    canvas.drawCircle(anchor, 5, Paint()..color = Colors.white);
    canvas.drawCircle(anchor, 3, Paint()..color = ink);
    canvas.drawCircle(center, 25, Paint()..color = ink);
    canvas.drawCircle(center, 23.5, Paint()..color = Colors.white);
    canvas.save();
    final rect = Rect.fromCircle(center: center, radius: 22);
    canvas.clipPath(Path()..addOval(rect));
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff83d0ff), Color(0xffedfaff)],
        ).createShader(rect),
    );
    final portrait = SkiPose(
      azimuth: 1.2 + .21 * math.sin(pose.azimuth),
      elevation: .12,
      phase: pose.phase,
      speed: pose.speed,
      turn: pose.turn,
    );
    drawSkier(
      canvas,
      center + Offset(0, 47 * Locker.worn.value.stature),
      portrait,
      36,
      shadow: false,
      resize: false,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(SkierMarker old) =>
      old.anchor != anchor ||
      old.badge != badge ||
      old.unit != unit ||
      old.pose != pose;
}

Color paceColor(double velocity) {
  final n = (velocity / 18).clamp(0.0, 1.0);
  return n < .46
      ? Color.lerp(const Color(0xffff302d), const Color(0xffffad05), n / .46)!
      : Color.lerp(
          const Color(0xffffad05),
          const Color(0xff05db70),
          (n - .46) / .54,
        )!;
}

class ActivityStrip extends CustomPainter {
  final Playback data;
  final int start, end;
  final double value;
  ActivityStrip(this.data, this.start, this.end, this.value);
  @override
  bool shouldRepaint(ActivityStrip old) =>
      old.value != value ||
      old.start != start ||
      old.end != end ||
      old.data != data;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height / 2;
    final span = math.max(1, data.ticks[end] - data.ticks[start]);
    double x(num t) => w * (t - data.ticks[start]) / span;
    final p = Paint();
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, h - 6, w, 12),
        const Radius.circular(4),
      ),
      p..color = const Color(0x257394ae),
    );
    for (final s in data.day.spans) {
      if (s.end <= start || s.start >= end || s.kind == SpanKind.gap) continue;
      final a = x(data.ticks[math.max(start, s.start)]),
          b = x(data.ticks[math.min(end, s.end)]);
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(a, h - 5, math.max(a + .5, b - 1.4), h + 5),
          const Radius.circular(2),
        ),
        p
          ..color = s.kind == SpanKind.run
              ? const Color(0xfff24449)
              : s.kind == SpanKind.lift
              ? const Color(0xff1d2531)
              : const Color(0xff92a6b8),
      );
    }
    final m = x(value);
    c.drawLine(
      Offset(m, h - 11),
      Offset(m, h + 11),
      p
        ..color = Colors.white
        ..strokeWidth = 5,
    );
    c.drawLine(
      Offset(m, h - 11),
      Offset(m, h + 11),
      p
        ..color = const Color(0xff087de9)
        ..strokeWidth = 2.5,
    );
    c.drawCircle(Offset(m, h - 11), 4, p);
  }
}
