// Offline directions by mapped line. Do not invent a direct path for gaps.
import 'dart:math' as math;

import '../core/drift.dart';
import '../core/operations.dart';
import '../core/map_way.dart';
import '../core/route_guide.dart';
import '../core/ski_route.dart';

// Run in a worker: the detailed map and GPU textures stay on the UI isolate.
typedef MountainRequest = ({
  List<MapWay> ways,
  double x,
  double z,
  double a,
  double b,
  double lat,
  double lon,
  double scale,
  bool easy,
});
MountainRequest mountainRequest(
  Relief land,
  double x,
  double z,
  double a,
  double b,
  bool easy, {
  Set<String> blocked = const {},
}) {
  final ways = <MapWay>[];
  for (final w in land.ways) {
    if (w.isArea || w.coords.length < 4 ||
        land.region?.noGuideIds.contains(w.id) == true ||
        land.region?.local.contains(w.name) == true) {
      continue;
    }
    if (land.region?.cacheKey == 'wa0' &&
        ['The Canyon', 'Gunners Bowl'].contains(w.name)) {
      continue;
    }
    if (blocked.contains('${w is Lift ? "Lift" : "Run"}:${opsNorm(w.name)}') ||
        isPipeline(land.region?.cacheKey ?? '', w.name)) {
      continue;
    }
    // Do not route through expert freeride lines or unrated trails by default.
    if (w is Piste &&
        (!w.routable ||
            w.difficulty == Difficulty.freeride ||
            w.difficulty == Difficulty.extreme ||
            easy && (w.difficulty == null || w.difficulty!.rank > 3))) {
      continue;
    }
    final c = w.coords;
    double h(int i) => land.h(land.x(c[i + 1]), land.y(c[i]));
    final rise = h(c.length - 2) - h(0);
    if ((w is Lift ? rise < -6 : rise > 6)) {
      ways.add(
        w.copyWith(
          coords: [
            for (int i = c.length - 2; i >= 0; i -= 2) ...[c[i], c[i + 1]],
          ],
        ),
      );
    } else {
      ways.add(w);
    }
  }
  return (
    ways: ways,
    x: x,
    z: z,
    a: a,
    b: b,
    lat: land.lat,
    lon: land.lon,
    scale: land.lonScale,
    easy: easy,
  );
}

PlannedRoute? mountainPlan(MountainRequest r) {
  final lat = r.lat - r.b / 111320, lon = r.lon + r.a / r.scale;
  final route = SkiGraph(r.ways).route(
    fromLat: r.lat - r.z / 111320,
    fromLon: r.lon + r.x / r.scale,
    toLat: lat,
    toLon: lon,
    profile: RouteProfile(easy: r.easy, avoidBlack: r.easy),
  );
  if (route == null ||
      !route.legs.any((l) => l.kind != LegKind.walk) ||
      route.legs.any(
        (l) =>
            l.kind == LegKind.liftDown ||
            l.kind == LegKind.walk && l.lengthM > 60,
      )) {
    return null;
  }
  final p = PlannedRoute(route, toLat: lat, toLon: lon);
  return p.steps.isEmpty || p.pointCount < 2 ? null : p;
}

Map<String, dynamic> planPayload(Relief a, PlannedRoute p) => {
  'lines': [
    for (final leg in p.route.legs)
      if (leg.kind != LegKind.walk)
        {
          'mode': leg.kind.isLift ? 'Lift' : 'Ski',
          'opKey': '${leg.kind.isLift ? "Lift" : "Run"}:${opsNorm(leg.name)}',
          'p': [
            for (int i = 0; i + 1 < leg.path.length; i += 2)
              [
                (leg.path[i + 1] - a.lon) * a.lonScale,
                (a.lat - leg.path[i]) * 111320,
              ],
          ],
        },
  ],
  'links': [
    for (final leg in p.route.legs)
      if (leg.kind == LegKind.walk && leg.lengthM > 3)
        [
          for (int i = 0; i + 1 < leg.path.length; i += 2)
            [
              (leg.path[i + 1] - a.lon) * a.lonScale,
              (a.lat - leg.path[i]) * 111320,
            ],
        ],
  ],
  'minutes': math.max(1, (p.seconds / 60).round()),
  'steps': [
    for (final s in p.steps)
      {
        'label': s.kind == LegKind.walk
            ? 'Check connection'
            : s.way is Piste && (s.way! as Piste).connector
            ? (s.name.isEmpty ? 'Ski connector' : 'Ski connector · ${s.name}')
            : s.name.isEmpty
            ? (s.isLift ? 'Unnamed lift' : 'Unnamed trail')
            : s.name,
        'mode': s.isLift
            ? 'Lift'
            : s.kind == LegKind.walk
            ? 'Gap'
            : 'Ski',
        'grade': s.difficulty?.name,
        'length': s.lengthM.round(),
        'p': [
          for (int i = 0; i + 1 < s.path.length; i += 2)
            [
              (s.path[i + 1] - a.lon) * a.lonScale,
              (a.lat - s.path[i]) * 111320,
            ],
        ],
      },
  ],
};
