// Driftline fork, Dec 2026. GPL-3.0. All distances here are metres.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'day_profile.dart';
import 'geo.dart';
import 'map_way.dart';
import 'trail_review.dart';
import 'track_point.dart';

const bakerLat = 48.8555, bakerLon = -121.665;
const feet = 3.280839895;
String ft(double m) => '${(m * feet).round()} ft';
String mi(double m) => '${(m / 1609.344).toStringAsFixed(2)} mi';
String mph(double ms) => '${(ms * 2.236936).toStringAsFixed(1)} mph';

class Region {
  final int id;
  final String name, url;
  final double lat, lon, width;
  final int low, high, count, zoneCount;
  final String year, state, stateName, alias, town, timeZone, key;
  final List<String> states;
  final int offset, bytes, side, liftCount;
  final bool canada;
  bool get national => side != 0;
  String get cacheKey => national ? key : 'wa$id';
  final List<String> names, unmapped, local;
  final List<int> paper;
  final Map<String, dynamic> otherNames;
  final Set<int> noGuideIds;
  final Map<String, String> refNotes,
      placeAliases,
      evidence,
      nameEdits,
      gradeEdits;
  Iterable<String> get searchableNames sync* {
    final skip = hiddenRefs[cacheKey] ?? const <String>[];
    for (final n in names) {
      if (!skip.contains(n)) {
        yield n.replaceFirst('Search Ski Areas, Lifts, and Runs ', '');
      }
    }
    for (final v in placeAliases.values) {
      yield* v.split(' · ');
    }
    for (final v in otherNames.values) {
      yield v[0] as String;
    }
    yield* localRefs[cacheKey] ?? const <String>[];
    if (cacheKey == 'b391d5a4b2') yield* reviewedAliases.values;
  }

  Iterable<String> get references =>
      {...unmapped, ...?localRefs[cacheKey]}
        ..removeAll(hiddenRefs[cacheKey] ?? const <String>[]);
  bool communityRef(String n) => localRefs[cacheKey]?.contains(n) ?? false;
  String trailName(MapWay w) {
    if (reviewedAliases.containsKey(w.id)) {
      return '${w.name} • Local name: ${reviewedAliases[w.id]}';
    }
    final pair = otherNames['${w.id}'];
    return pair == null ? w.name : '${w.name} • ${pair[1]}: ${pair[0]}';
  }

  Region(this.id, Map<String, dynamic> m)
    : canada = m['country'] == 'CA',
      name = m['name'],
      year = m['year'] ?? '',
      state = m['state'] ?? 'WA',
      stateName = m['stateName'] ?? 'Washington',
      alias = m['alias'] ?? '',
      town = m['town'] ?? '',
      timeZone = m['tz'] ?? 'America/Los_Angeles',
      key = m['key'] ?? '',
      states = List<String>.from(m['states'] ?? ['WA']),
      offset = m['offset'] ?? 0,
      bytes = m['bytes'] ?? 0,
      side = m['grid'] ?? 0,
      liftCount = m['lifts'] ?? 0,
      count = m['count'] ?? 0,
      zoneCount = m['zones'] ?? 0,
      local = List<String>.from(m['local'] ?? []),
      paper = List<int>.from(m['paper'] ?? []),
      noGuideIds = Set<int>.from(m['noGuideIds'] ?? []),
      refNotes = Map<String, String>.from(m['refNotes'] ?? {}),
      placeAliases = Map<String, String>.from(m['placeAliases'] ?? {}),
      nameEdits = Map<String, String>.from(m['nameEdits'] ?? {}),
      gradeEdits = Map<String, String>.from(m['gradeEdits'] ?? {}),
      evidence = Map<String, String>.from(m['evidence'] ?? {}),
      otherNames = Map<String, dynamic>.from(m['aka'] ?? {}),
      names = List<String>.from(m['names'] ?? []),
      unmapped = List<String>.from(m['unmapped'] ?? []),
      url = m['report'],
      lat = m['lat'],
      lon = m['lon'],
      width = (m['width'] as num).toDouble(),
      low = m['low'],
      high = m['high'];
  bool contains(double x, double y) =>
      (x - lat).abs() * 111320 <= width / 2 &&
      (y - lon).abs() * 111320 * math.cos(lat * math.pi / 180) <= width / 2;
}

class Relief {
  Region? region;
  Uint8List? forest;
  ui.Image? aerial, winter;
  bool detailElevation = false, detailPhoto = false;
  double get spacing => width / (n - 1);
  List<(String, double, double)> places = [];
  List<(String, List<(double, double)>)> zones = [];
  void release() {
    aerial?.dispose();
    winter?.dispose();
    aerial = null;
    winter = null;
  }

  List<List<(double, double)>> cliffs = [];
  int cell(double x, double y) =>
      (x * 480).round().clamp(0, 480) + (y * 480).round().clamp(0, 480) * 481;
  bool woods(double x, double y) {
    final k = cell(x, y);
    return ((forest?[k >> 3] ?? 0) & (1 << (k % 8))) != 0;
  }

  final double lat, lon, width;
  final int n;
  final Float32List grid;
  final List<MapWay> ways;
  final bool baker;
  late final double lonScale = metresPerDegree * math.cos(lat * math.pi / 180);
  Relief(
    this.lat,
    this.lon,
    this.width,
    this.n,
    this.grid,
    this.ways, {
    this.baker = false,
  });
  factory Relief.baker(ByteData data, List<MapWay> ways) {
    if (data.lengthInBytes != 321 * 321 * 2) {
      throw const FormatException('Incomplete terrain');
    }
    final samples = Float32List(321 * 321);
    for (int i = 0; i < samples.length; i++) {
      samples[i] = data.getInt16(i * 2, Endian.little) / 10;
    }
    return Relief(bakerLat, bakerLon, 4800, 321, samples, ways, baker: true);
  }
  double x(double longitude) => (longitude - lon) * lonScale / width + .5;
  double y(double latitude) => (lat - latitude) * metresPerDegree / width + .5;
  double lng(double x) => lon + (x - .5) * width / lonScale;
  double latitude(double y) => lat - (y - .5) * width / metresPerDegree;
  bool inside(double a, double b) =>
      x(b) >= 0 && x(b) <= 1 && y(a) >= 0 && y(a) <= 1;
  double h(double x, double y) {
    final a = x.clamp(0.0, 1.0) * (n - 1), b = y.clamp(0.0, 1.0) * (n - 1);
    final i = math.min(a.floor(), n - 2),
        j = math.min(b.floor(), n - 2),
        k = i + j * n;
    final f = a - i, g = b - j;
    return (1 - g) * ((1 - f) * grid[k] + f * grid[k + 1]) +
        g * ((1 - f) * grid[k + n] + f * grid[k + n + 1]);
  }

  ({double tilt, double aspect, double light}) shape(double x, double y) {
    final s = 1 / (n - 1),
        dx = (h(x + s, y) - h(x - s, y)) / (2 * s * width),
        dy = (h(x, y + s) - h(x, y - s)) / (2 * s * width);
    final steep = math.sqrt(dx * dx + dy * dy);
    return (
      tilt: math.atan(steep) * 180 / math.pi,
      aspect: (math.atan2(-dx, dy) * 180 / math.pi + 360) % 360,
      light: ((.48 + dx * .74 + dy * .47) / math.sqrt(1 + steep * steep)).clamp(
        -.8,
        1.0,
      ),
    );
  }
}

/// An independent replay clock, so the original track never changes. No lines
/// across separate sessions, implausible teleports or lost GPS intervals.
class Playback {
  final DayProfile day;
  late final List<int> ticks;
  late final List<SpanKind> kind;
  late final List<bool> jump;
  int get last => ticks.length - 1;
  final bool realTime;
  Playback(this.day, {this.realTime = false}) {
    final pts = day.points;
    ticks = List.filled(pts.length, 0);
    kind = List.filled(pts.length, SpanKind.stop);
    jump = List.filled(pts.length, false);
    for (final s in day.spans) {
      for (int i = s.start + 1; i <= s.end; i++) {
        kind[i] = s.kind;
        if (s.kind == SpanKind.gap) jump[i] = true;
      }
    }
    for (int i = 1; i < pts.length; i++) {
      final p = pts[i - 1], q = pts[i], dt = q.t - p.t;
      jump[i] =
          jump[i] ||
          q.breakBefore ||
          dt <= 0 ||
          dt > 30000 ||
          groundDistanceM(p.lat, p.lon, q.lat, q.lon) > dt * .065 + 40;
      ticks[i] =
          ticks[i - 1] +
          (realTime && dt > 0
              ? dt
              : jump[i]
              ? 180
              : switch (kind[i]) {
                  SpanKind.lift => math.max(1, dt ~/ 5),
                  SpanKind.stop => math.max(1, dt ~/ 25),
                  _ => dt,
                });
    }
    if (pts.length > 1) kind[0] = kind[1];
  }
  int at(double t) {
    if (ticks.isEmpty) return -1;
    int a = 0, b = last;
    while (a < b) {
      final m = (a + b + 1) ~/ 2;
      if (ticks[m] <= t) {
        a = m;
      } else {
        b = m - 1;
      }
    }
    return a;
  }

  int get gaps => jump.where((j) => j).length;

  /// Compact 20m cells for a day-density overlay. At most one visit per
  /// descent per cell, no more weight just for sitting still.
  Map<(int, int), int> visits(Relief area) {
    final counts = <(int, int), int>{};
    for (final run in day.runs) {
      final r = day.rangeOf(run)!, seen = <(int, int)>{};
      for (int i = r.start; i <= r.end; i++) {
        final p = day.points[i];
        if (!area.inside(p.lat, p.lon)) continue;
        seen.add((
          (area.x(p.lon) * area.width / 20).floor(),
          (area.y(p.lat) * area.width / 20).floor(),
        ));
      }
      for (final key in seen) {
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    return counts;
  }

  String csv() {
    final o = StringBuffer(
      'leg,start_utc,duration_s,distance_m,drop_m,gain_m,peak_mph,pause_s,queue_s,moving_s,nonmoving_s,end_utc,fix_count\r\n',
    );
    final legs = [...day.runs, ...day.lifts]
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    for (final l in legs) {
      o.writeln(
        '${l.type.name},${DateTime.fromMillisecondsSinceEpoch(l.startTime, isUtc: true).toIso8601String()},${(l.endTime - l.startTime) / 1000},${l.distanceM.round()},${l.verticalDropM.round()},${l.verticalGainM.round()},${(l.maxSpeed * 2.236936).toStringAsFixed(1)},${l.pauseMs / 1000},${l.queueMs / 1000},${l.movingMs / 1000},${(l.durationMs - l.movingMs) / 1000},${DateTime.fromMillisecondsSinceEpoch(l.endTime, isUtc: true).toIso8601String()},${l.endIndex - l.startIndex + 1}\r',
      );
    }
    return o.toString();
  }
}

/// Local square for other mountains. Return null for multi-resort drives,
/// instead of pretending that contours could be accurate across such a span.
({double lat, double lon, double width})? frame(List<TrackPoint> pts) {
  if (pts.isEmpty) return null;
  double a = pts.first.lat, b = a, c = pts.first.lon, d = c;
  for (final p in pts) {
    a = math.min(a, p.lat);
    b = math.max(b, p.lat);
    c = math.min(c, p.lon);
    d = math.max(d, p.lon);
  }
  final lat = (a + b) / 2, lon = (c + d) / 2;
  final width = math.max(
    1200.0,
    math.max(b - a, (d - c) * math.cos(lat * math.pi / 180)) *
        metresPerDegree *
        1.12,
  );
  if (width > 25000 || lat.abs() > 84 || d - c > 2) return null;
  return (lat: lat, lon: lon, width: width);
}
