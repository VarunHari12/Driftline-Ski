// Driftline • replay geometry in metres east / south. No changes to GPS fixes.
import 'dart:math' as m;
import 'dart:ui';

import '../../core/day_profile.dart';
import '../../core/drift.dart';
import '../../core/map_way.dart';

const frost = Color(0xff65ffec),
    ember = Color(0xffff805d),
    berry = Color(0xffff437b),
    gold = Color(0xffffce66);
Color pace(double ms) => Color.lerp(
  const Color(0xff09bfc8),
  const Color(0xff136cff),
  (ms / 12).clamp(0.0, 1.0),
)!;
Color traceColor(double ms) => ms < 12
    ? pace(ms)
    : Color.lerp(
        const Color(0xff136cff),
        berry,
        ((ms - 12) / 8).clamp(0.0, 1.0),
      )!;
String stamp(double seconds) {
  final t = seconds.floor();
  return '${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')}';
}

double wrapAngle(double a) => m.atan2(m.sin(a), m.cos(a));

class Moment {
  final double time;
  final String label, source;
  final Color tint;
  final double air;
  final bool personal;
  const Moment(
    this.time,
    this.label,
    this.source,
    this.tint, {
    this.air = 0,
    this.personal = false,
  });
}

class Eye {
  final Offset point;
  final double heading, speed, bank, height, pitch, elevation, lift;
  final int index;
  const Eye(
    this.point,
    this.heading,
    this.speed,
    this.bank,
    this.height,
    this.pitch,
    this.elevation,
    this.lift,
    this.index,
  );
}

/// One entry in POV. Parts are inclusive source index ranges, never lift rides.
/// A gap is a cut within a movie, not an inferred path over unrecorded terrain.
class PovLap {
  final List<(int, int)> parts;
  final String name;
  final int elapsedMs, playMs;
  final double drop;
  const PovLap(this.parts, this.name, this.elapsedMs, this.playMs, this.drop);
  int get first => parts.first.$1;
  int get last => parts.last.$2;
  String get detail =>
      '${stamp(playMs / 1000)} replay  ·  ${ft(drop)} net descent${parts.length > 1 ? '\n${stamp(elapsedMs / 1000)} elapsed  ·  ${parts.length - 1} GPS ${parts.length == 2 ? 'gap' : 'gaps'} skipped' : ''}';

  static List<PovLap> forDay(Playback c) {
    final d = c.day, out = <PovLap>[];
    if (c.last < 1) return out;
    int first = 0;
    String? lift;
    void finish(int end) {
      if (end <= first) return;
      int lo = -1, hi = -1;
      for (int i = first + 1; i <= end; i++) {
        if (c.kind[i] == SpanKind.run) {
          if (lo < 0) lo = i - 1;
          hi = i;
        }
      }
      // Keep the outermost downhill legs; don't include a stationary summit
      // wait or a queue. Short runs occasionally fall below classification.
      final fallback = lo < 0;
      if (fallback) {
        for (int i = first + 1; i <= end; i++) {
          if (c.jump[i] || !LinePath.valid(c, i) || !LinePath.valid(c, i - 1)) {
            continue;
          }
          if (d.speed[i] >= 1.5 || d.speed[i - 1] >= 1.5) {
            if (lo < 0) lo = i - 1;
            hi = i;
          }
        }
        if (lo < 0 && d.runs.isEmpty && d.lifts.isEmpty) {
          lo = first;
          hi = end;
        }
        if (lo < 0 || hi <= lo) return;
      }
      final pieces = LinePath.continuous(c, lo, hi);
      if (pieces.isEmpty) return;
      final a = pieces.first.$1, b = pieces.last.$2;
      final drop = d.altitude[a] - d.altitude[b];
      if (fallback && (d.lifts.isNotEmpty || d.runs.isNotEmpty) && drop < 8) {
        return;
      }
      final elapsed = d.points[b].t - d.points[a].t;
      int play = 0;
      for (final (l, r) in pieces) {
        play += d.points[r].t - d.points[l].t;
      }
      if (play <= 0) return;
      final label = lift ?? d.spanAtIndex(lo)?.segment?.name;
      final name =
          'Run ${out.length + 1}${label != null && label.trim().isNotEmpty ? ' · $label' : ''}';
      out.add(PovLap(List.unmodifiable(pieces), name, elapsed, play, drop));
    }

    // Lift spans have their lower and upper endpoint in common with the
    // neighbouring descents. Session gaps are not the same as dropped fixes.
    for (final span in d.spans) {
      if (span.kind != SpanKind.lift && span.kind != SpanKind.gap) continue;
      finish(span.start);
      first = span.end;
      lift = span.kind == SpanKind.lift ? span.segment?.name : null;
    }
    finish(c.last);
    return out;
  }

  static int at(List<PovLap> laps, int fix) {
    final n = laps.indexWhere((lap) => lap.last >= fix);
    return n < 0 ? laps.length - 1 : n;
  }
}

/// A full export uses the original replay time, independent of cursor/rate.
class PovMovie {
  final double start, length;
  final int fps, frames;
  const PovMovie._(this.start, this.length, this.fps, this.frames);
  factory PovMovie.full(double duration, int fps) =>
      PovMovie._(0, duration, fps, m.max(1, (duration * fps).ceil()));
  factory PovMovie.highlight(double duration, double cursor, int fps) {
    final span = m.min(12.0, duration);
    return PovMovie._(
      (cursor - span * .35).clamp(0.0, duration - span),
      span,
      fps,
      12 * fps,
    );
  }
  double sample(int frame) => start + length * frame / frames;
}

class LinePath {
  final Relief land;
  final Playback clock;
  final int first, last;
  final String name;
  late final List<double> times, speeds, elev, angles, grade;
  final points = <Offset>[];
  final sampleIndices = <int>[];
  final events = <Moment>[];
  final cliffs = <Offset>[];
  final corridor = <(int, int)>{};
  double get duration => times.last;
  double get span => land.width;
  double terrain(Offset p) => land.h(p.dx / span, p.dy / span);
  Offset xy(double lat, double lon) =>
      Offset(land.x(lon) * span, land.y(lat) * span);
  static bool valid(Playback c, int i) {
    final p = c.day.points[i];
    return p.lat.isFinite && p.lon.isFinite && p.accuracy <= 35;
  }

  static List<(int, int)> continuous(Playback c, int from, int to) {
    final pieces = <(int, int)>[];
    int start = -1, lastGood = -1;
    double travel = 0;
    void close() {
      if (start >= 0 && lastGood > start && travel >= 4) {
        pieces.add((start, lastGood));
      }
      start = lastGood = -1;
      travel = 0;
    }

    // Replay only. Ignore a burst of noisy samples when two nearby reliable
    // endpoints agree. Never cross an explicit break, time reversal or jump.
    for (int i = from; i <= to; i++) {
      final p = c.day.points[i];
      if (i > from &&
          (c.jump[i] ||
              c.kind[i] == SpanKind.lift ||
              c.kind[i] == SpanKind.gap)) {
        close();
        if (c.kind[i] == SpanKind.lift || c.kind[i] == SpanKind.gap) continue;
      }
      if (!valid(c, i)) continue;
      if (lastGood >= 0) {
        final q = c.day.points[lastGood], dt = p.t - q.t;
        final metres =
            111320 *
            Offset(
              (p.lon - q.lon) * m.cos(p.lat * m.pi / 180),
              p.lat - q.lat,
            ).distance;
        final poor = i - lastGood > 1;
        final weak = p.accuracy > 20 || q.accuracy > 20;
        final bridge = poor
            ? dt <= 5000 && metres <= 48 && metres <= dt * .018 + 4 && !weak
            : dt <= 8000 || dt <= 12000 && metres <= 65 && !weak;
        if (!bridge || dt <= 0) {
          close();
        } else {
          travel += metres;
        }
      }
      if (start < 0) start = i;
      lastGood = i;
    }
    close();
    return pieces;
  }

  // Retained for single-span diagnostics. The UI always uses the whole lap.
  static List<(int, int, String)> sections(Playback c, int from, int to) => [
    for (final lap in PovLap.forDay(c))
      for (final (l, r) in lap.parts)
        if (m.min(to, r) > m.max(from, l))
          (m.max(from, l), m.min(to, r), lap.name),
  ];

  final cuts = <int>{}; // first fix AFTER a skipped interval
  bool samePiece(double a, double b) {
    if (cuts.isEmpty) return true;
    final l = m.min(a, b), r = m.max(a, b);
    return !cuts.any((j) => times[j] > l && times[j] <= r);
  }

  Map<(int, int), List<Offset>> _cliffIndex() {
    final cliffCells = <(int, int), List<Offset>>{};
    for (final cl in land.cliffs) {
      Offset? prev;
      for (final (lat, lon) in cl) {
        final p = xy(lat, lon), a = prev ?? p;
        prev = p;
        final n = ((p - a).distance / 3).ceil().clamp(1, 5000);
        for (int k = 0; k <= n; k++) {
          final q = Offset.lerp(a, p, k / n)!;
          if (k > 0 && q.dx > 0 && q.dy > 0 && q.dx < span && q.dy < span) {
            cliffs.add(q);
          }
          (cliffCells[(q.dx ~/ 20, q.dy ~/ 20)] ??= []).add(q);
        }
      }
    }
    return cliffCells;
  }

  // Derive the per-fix motion, cliff cues, notes and air events separately
  // for each continuous piece, then put them on one gap-free playback clock.
  LinePath.lap(
    this.land,
    this.clock,
    PovLap lap, {
    List<Map<String, dynamic>> notes = const [],
    List<String> flights = const [],
  }) : first = lap.first,
       last = lap.last,
       name = lap.name {
    times = [];
    speeds = [];
    elev = [];
    angles = [];
    grade = [];
    final cells = _cliffIndex();
    double offset = 0;
    for (final (a, b) in lap.parts) {
      final part = LinePath(
        land,
        clock,
        a,
        b,
        name,
        notes: notes,
        flights: flights,
        sharedCliffs: cells,
      );
      if (points.isNotEmpty) {
        // A tiny hold at the previous endpoint makes both boundary times
        // unambiguous without changing the duration of the complete lap.
        times.last -= m.min(
          .0001,
          (times.last - times[times.length - 2]) * .25,
        );
        cuts.add(points.length);
        events.add(
          Moment(
            offset,
            'GPS gap skipped',
            'No connection drawn. Playback continues at the next recorded fix.',
            gold,
          ),
        );
      }
      points.addAll(part.points);
      sampleIndices.addAll(part.sampleIndices);
      speeds.addAll(part.speeds);
      angles.addAll(part.angles);
      grade.addAll(part.grade);
      elev.addAll(part.elev);
      times.addAll(part.times.map((v) => v + offset));
      corridor.addAll(part.corridor);
      for (final e in part.events) {
        if (!e.personal && e.label.startsWith('Peak ·')) continue;
        events.add(
          Moment(
            e.time + offset,
            e.label,
            e.source,
            e.tint,
            air: e.air,
            personal: e.personal,
          ),
        );
      }
      offset = times.last;
    }
    final top = speeds.reduce(m.max);
    if (top > 2) {
      events.add(
        Moment(
          times[speeds.indexOf(top)],
          'Peak · ${mph(top)}',
          'Recorded speed profile',
          frost,
        ),
      );
    }
    events.sort((a, b) => a.time.compareTo(b.time));
  }
  LinePath(
    this.land,
    this.clock,
    this.first,
    this.last,
    this.name, {
    List<Map<String, dynamic>> notes = const [],
    List<String> flights = const [],
    Map<(int, int), List<Offset>>? sharedCliffs,
  }) {
    final d = clock.day, base = d.points[first].t;
    times = [];
    speeds = [];
    elev = [];
    angles = [];
    grade = [];
    for (int i = first; i <= last; i++) {
      if (!valid(clock, i)) continue;
      final p = d.points[i];
      // Only accepted fixes are knots of the camera curve. No generated GPS.
      if (i > first &&
          (!valid(clock, i - 1) || p.t - d.points[i - 1].t > 8000)) {
        events.add(
          Moment(
            times.last,
            'Estimated motion',
            'Brief GPS dropout · camera interpolated between nearby fixes.',
            gold,
          ),
        );
      }
      points.add(xy(p.lat, p.lon));
      sampleIndices.add(i);
      times.add((p.t - base) / 1000);
      speeds.add(d.speed[i].clamp(0.0, 80.0));
      elev.add(d.altitude[i]);
    }
    final cliffCells = sharedCliffs ?? _cliffIndex();
    double lastCliff = -100, lastDrop = -100;
    for (int i = 0; i < points.length; i++) {
      final p = points[i], time = times[i];
      final a = position(time - 1.05), b = position(time + 1.3), vec = b - a;
      final bearing = vec.distance > 1
          ? vec.direction
          : angles.lastOrNull ?? (position(time + 4) - p).direction;
      angles.add(bearing);
      final slope = (terrain(b) - terrain(a)) / m.max(3.0, vec.distance);
      grade.add(slope.clamp(-1.4, .6));
      final before = i == 0 ? p : points[i - 1], dist = (p - before).distance;
      bool near = false;
      final n = (dist / 3).ceil().clamp(1, 150);
      for (int k = 1; k <= n; k++) {
        final q = Offset.lerp(before, p, k / n)!;
        corridor.add((q.dx ~/ 5, q.dy ~/ 5));
        if (time - lastCliff > 9 && cliffCells.isNotEmpty && !near) {
          for (int x = -1; x <= 1; x++) {
            for (int y = -1; y <= 1; y++) {
              final cell = cliffCells[(q.dx ~/ 20 + x, q.dy ~/ 20 + y)];
              if (cell != null && cell.any((v) => (v - q).distance <= 16)) {
                near = true;
              }
            }
          }
        }
      }
      if (near) {
        events.add(
          Moment(
            time,
            'Mapped cliff nearby',
            'Map line within ~16 m · not a confirmed drop',
            ember,
          ),
        );
        lastCliff = time;
      }
      if (time - lastDrop >= 9 &&
          vec.distance >= 10 &&
          land.spacing <= 16 &&
          slope < -.6 &&
          terrain(a) - terrain(b) > 7) {
        events.add(
          Moment(
            time,
            'Steep roll · ${(-m.atan(slope) * 180 / m.pi).round()}°',
            'Map estimate: ${ft(terrain(a) - terrain(b))} down in ${ft(vec.distance)} horizontally · not airtime',
            gold,
          ),
        );
        lastDrop = time;
      }
    }
    // Smooth the viewing direction without changing a recorded position.
    final initial = List<double>.of(angles), raw = List<double>.of(grade);
    for (int i = 1; i < points.length - 1; i++) {
      final before = (times[i] - times[i - 1]).clamp(.25, 1.0),
          after = (times[i + 1] - times[i]).clamp(.25, 1.0);
      final w1 = .21 * after, w2 = .21 * before;
      angles[i] =
          initial[i] +
          wrapAngle(initial[i - 1] - initial[i]) * w1 +
          wrapAngle(initial[i + 1] - initial[i]) * w2;
      grade[i] = .24 * raw[i - 1] + .52 * raw[i] + .24 * raw[i + 1];
    }
    for (final e in notes) {
      final t = e['t'], lat = e['lat'], lon = e['lon'];
      if (t is! int || lat is! num || lon is! num) continue;
      final time = (t - base) / 1000;
      if (time < 0 ||
          time > duration ||
          (position(time) - xy(lat.toDouble(), lon.toDouble())).distance > 25) {
        continue;
      }
      events.add(
        Moment(
          time,
          '${e['tag']}',
          'Your tag · ${e['note'] ?? ''}',
          frost,
          personal: true,
        ),
      );
    }
    for (final value in flights) {
      final cols = value.split(':');
      if (cols.length != 2) continue;
      final end = int.tryParse(cols[0]), ms = int.tryParse(cols[1]);
      if (end == null || ms == null || ms < 240 || ms >= 2200) continue;
      final time = (end - base - ms) / 1000;
      if (time < 0 || time + ms / 1000 > duration) continue;
      final j = index(time);
      if (times[j + 1] - times[j] > 3 ||
          speeds[j] < 3 ||
          clock.kind[first + j + 1] != SpanKind.run) {
        continue;
      }
      events.add(
        Moment(
          time,
          'Possible air · ${(ms / 1000).toStringAsFixed(2)} s',
          'Motion estimate · arc is illustrative',
          berry,
          air: ms / 1000,
        ),
      );
    }
    final top = speeds.reduce(m.max);
    if (top > 2) {
      events.add(
        Moment(
          times[speeds.indexOf(top)],
          'Peak · ${mph(top)}',
          'Recorded speed profile',
          frost,
        ),
      );
    }
    events.sort((a, b) => a.time.compareTo(b.time));
  }
  int index(double t) {
    int a = 0, b = times.length - 1;
    while (b - a > 1) {
      final i = (a + b) ~/ 2;
      if (times[i] <= t) {
        a = i;
      } else {
        b = i;
      }
    }
    return a;
  }

  double fraction(int i, double t) => cuts.contains(i + 1)
      ? 0.0
      : ((t - times[i]) / (times[i + 1] - times[i])).clamp(0.0, 1.0);
  Offset position(double t) {
    final i = index(t), f = fraction(i, t), p = points[i], q = points[i + 1];
    final dt = times[i + 1] - times[i];
    double mix(double a, double b, double prev, double next) {
      final d = b - a;
      double tangent(double step, double delta) {
        final v = step * dt / delta;
        return v * d <= 0 ? 0 : 2 * v * d / (d + v);
      }

      final u = i == 0 || cuts.contains(i)
          ? d
          : tangent(a - prev, times[i] - times[i - 1]);
      final v = i + 2 == points.length || cuts.contains(i + 2)
          ? d
          : tangent(next - b, times[i + 2] - times[i + 1]);
      return a + d * f * f * (3 - 2 * f) + f * (1 - f) * ((1 - f) * u - f * v);
    }

    final prev = points[m.max(0, i - 1)],
        next = points[m.min(i + 2, points.length - 1)];
    return Offset(
      mix(p.dx, q.dx, prev.dx, next.dx),
      mix(p.dy, q.dy, prev.dy, next.dy),
    );
  }

  Moment? active(double t, {bool private = true}) {
    Moment? best;
    double rank = -1;
    for (final e in events) {
      if (e.time > t + 1.4) break;
      if (!private && e.personal || t - e.time > 2.1) continue;
      if (!samePiece(e.time, t)) continue;
      final score =
          (e.air > 0
              ? 6
              : e.personal
              ? 4
              : 2) -
          (t - e.time).abs();
      if (score > rank) {
        rank = score;
        best = e;
      }
    }
    return best;
  }

  Eye eye(double t) {
    final i = index(t), u = fraction(i, t), p = position(t);
    double lerp(List<double> v) => v[i] + (v[i + 1] - v[i]) * u;
    double yaw(int k) => angles[k.clamp(0, angles.length - 1)];
    final h = yaw(i) + wrapAngle(yaw(i + 1) - yaw(i)) * u;
    double rotation(int k) {
      final a = cuts.contains(k) ? k : (k - 1).clamp(0, angles.length - 1),
          b = cuts.contains(k + 1) ? k : (k + 1).clamp(0, angles.length - 1);
      return wrapAngle(yaw(b) - yaw(a)) / m.max(.5, times[b] - times[a]);
    }

    final turn = rotation(i) * (1 - u) + rotation(i + 1) * u;
    final speed = lerp(speeds);
    final bank = (turn * speed * .039).clamp(-.18, .18);
    double air = 0;
    final e = active(t);
    if (e != null && e.air > 0) {
      final f = ((t - e.time) / e.air).clamp(0.0, 1.0);
      air = f * (1 - f) * m.min(6.0, 4.905 * e.air * e.air);
    }
    return Eye(
      p,
      h,
      speed,
      bank,
      terrain(p) + 1.72 + air,
      lerp(grade),
      lerp(elev),
      air,
      i,
    );
  }

  String? nearest(Offset p) {
    double dist = 22;
    String? name;
    for (final w in land.ways.whereType<Piste>()) {
      if (w.name.isEmpty || !w.countsAsTrail) continue;
      final c = w.coords;
      for (int j = 2; j < c.length; j += 2) {
        final a = xy(c[j - 2], c[j - 1]), b = xy(c[j], c[j + 1]);
        final v = b - a, u = p - a;
        final f = ((u.dx * v.dx + u.dy * v.dy) / m.max(.001, v.distanceSquared))
            .clamp(.0, 1.0);
        final d = (u - v * f).distance;
        if (d < dist) {
          dist = d;
          name = w.name;
        }
      }
    }
    return name;
  }
}
