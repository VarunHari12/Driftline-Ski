// Derived from original GPS timestamps, never the sped-up replay timeline.
import 'dart:math' as math;

import 'day_profile.dart';
import 'drift.dart';
import 'geo.dart';
import 'track_analysis.dart';

class RunMetrics {
  final Playback clock;
  final Segment run;
  final int first, last;
  DayProfile get day => clock.day;
  int ms(int i) => day.points[i].t - day.points[first].t;
  int get elapsed => ms(last);
  int get still => math.max(0, elapsed - run.movingMs);
  int get count => last - first + 1;
  int get valid => zones.fold(0, (a, b) => a + b);
  final zones = List.filled(4, 0);
  final skipped = <int>{};
  final intervals = <int>[];
  final accuracies = <double>[];
  int peak = 0, longest = 0, holes = 0, weak = 0;
  double? rolling;
  int? rollingEnd;
  final sectors = List.filled(4, 0.0);
  final times = List.filled(4, 0);
  double? get precision =>
      accuracies.isEmpty ? null : accuracies[accuracies.length ~/ 2];
  int get cadence => intervals.isEmpty ? 0 : intervals[intervals.length ~/ 2];
  factory RunMetrics(Playback clock, Segment s) {
    final pair = clock.day.rangeOf(s)!;
    return RunMetrics._(clock, s, pair.start, pair.end);
  }
  RunMetrics._(this.clock, this.run, this.first, this.last) {
    peak = first;
    final p = day.points, v = day.speed;
    int start = first;
    final integrated = List.filled(count, 0.0);
    for (int i = first; i <= last; i++) {
      final a = p[i].accuracy;
      if (a.isFinite && a >= 0) {
        accuracies.add(a);
        if (a > 25) weak++;
      }
      if (v[i] > v[peak]) peak = i;
      if (i == first) continue;
      final dt = ms(i) - ms(i - 1);
      if (dt > 0) {
        intervals.add(dt);
        longest = math.max(longest, dt);
      }
      if (dt <= 0 ||
          dt > 8000 ||
          clock.jump[i] ||
          a > 25 ||
          p[i - 1].accuracy > 25 ||
          !v[i].isFinite ||
          !v[i - 1].isFinite) {
        skipped.add(i);
        if (dt > 8000 || clock.jump[i] || dt <= 0) holes++;
        start = i;
        continue;
      }
      final mean = (v[i] + v[i - 1]) / 2, pace = mean * 2.236936;
      zones[pace < 5
              ? 0
              : pace < 15
              ? 1
              : pace < 25
              ? 2
              : 3] +=
          dt;
      integrated[i - first] = integrated[i - 1 - first] + mean * dt;
      // Exact ten-second integral of piecewise linear speed, including a partial first step.
      final cutoff = ms(i) - 10000;
      while (start < i && ms(start + 1) <= cutoff) {
        start++;
      }
      if (ms(start) <= cutoff && start < i) {
        final delta = cutoff - ms(start);
        final f = delta / (ms(start + 1) - ms(start));
        final omit = delta * (v[start] + (v[start + 1] - v[start]) * f * .5);
        final rate =
            (integrated[i - first] - integrated[start - first] - omit) / 10000;
        if (rolling == null || rate > rolling!) {
          rolling = rate;
          rollingEnd = i;
        }
      }
      if (elapsed > 0) {
        for (int k = 0; k < 4; k++) {
          final msIn =
              math.min(ms(i), elapsed * (k + 1) ~/ 4) -
              math.max(ms(i - 1), elapsed * k ~/ 4);
          if (msIn <= 0) continue;
          times[k] += msIn.toInt();
          sectors[k] += mean * msIn;
        }
      }
    }
    intervals.sort();
    accuracies.sort();
  }
  int at(int offset) {
    int a = first, b = last;
    while (a < b) {
      final mid = (a + b + 1) ~/ 2;
      if (ms(mid) <= offset) {
        a = mid;
      } else {
        b = mid - 1;
      }
    }
    return a;
  }

  bool similar(RunMetrics other) {
    final p = day.points;
    double distance(int a, int b) =>
        haversine(p[a].lat, p[a].lon, p[b].lat, p[b].lon);
    return distance(first, other.first) < 100 &&
        distance(last, other.last) < 100;
  }
}
