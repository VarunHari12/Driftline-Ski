// Wall-time mapping and captions for synced clips.
import 'dart:math' as math;

import 'pov_path.dart';

/// Video has a wall clock. The POV clock skips breaks. Never display a fix
/// from the next lap or interpolate telemetry through a skipped section.
class ClipClock {
  final List<(double, double, double)> spans;
  ClipClock(this.spans);
  factory ClipClock.of(LinePath line) {
    final knots = <(double, double, double)>[];
    final samples = line.clock.day.points;
    var first = 0;
    for (final i in [...line.cuts, line.times.length]) {
      if (i > first) {
        final epoch = samples[line.first].t;
        // Locate each piece in order using the original fix indices.
        knots.add((
          (samples[line.sampleIndices[first]].t - epoch) / 1000,
          line.times[first],
          line.times[i - 1],
        ));
      }
      first = i;
    }
    return ClipClock(knots);
  }
  double? gps(double wall) {
    for (final (a, b, c) in spans) {
      if (wall < a) return null;
      if (wall <= a + c - b) return b + wall - a;
    }
    return null;
  }

  double wall(double gps) {
    for (final (a, b, c) in spans.reversed) {
      if (gps >= b) return a + math.min(c, gps) - b;
    }
    return 0;
  }
}

String clipTime(int ms) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(ms ~/ 3600000)}:${two(ms ~/ 60000 % 60)}:${two(ms ~/ 1000 % 60)},${(ms % 1000).toString().padLeft(3, '0')}';
}

String clipReading(Eye e) =>
    '${(e.speed * 2.23694).round()} mph   ·   ${(e.elevation * 3.28084).round()} ft   ·   ${(-math.atan(e.pitch) * 180 / math.pi).round()}° est.';
String clipCaptions(
  LinePath line,
  ClipClock clock,
  double offset,
  int lengthMs,
) {
  final out = StringBuffer();
  int n = 0;
  for (final (a, b, c) in clock.spans) {
    final start = math.max(0, ((a - offset) * 1000).ceil());
    final end = math.min(lengthMs, ((a + c - b - offset) * 1000).floor());
    for (int m = start; m < end; m += 500) {
      final t = (m / 1000 + offset - a + b).clamp(b, c);
      out.writeln(
        '${++n}\n${clipTime(m)} --> ${clipTime(math.min(end, m + 500))}\n${clipReading(line.eye(t))}\n',
      );
    }
  }
  return out.toString();
}
