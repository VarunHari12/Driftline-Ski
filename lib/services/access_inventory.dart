// Same map assets and exclusions as 3D. Never assign opening states here.
import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/drift.dart';
import '../core/map_way.dart';
import '../core/operations.dart';
import '../core/pistes.dart' show decodeWays;
import 'drift_relief.dart';

const bakerRules =
    'https://www.mtbaker.us/safety-education/mountain-safety/extreme-danger-gunners-canyon-zones/';
const sierraKey = '2f54627dcc';
const specialAccess = <String, List<OpRow>>{
  'wa0': [
    OpRow(
      'Zone',
      'Canyon Zone',
      'Patrol',
      'The Canyon • No entry from any point when closed. Check the signed gate.',
    ),
    OpRow(
      'Zone',
      'Gunners Zone',
      'Patrol',
      'Gunners Bowl • No access from the ski area when closed. Check patrol and ropes.',
    ),
    OpRow(
      'Zone',
      'Extreme Danger Zones',
      'Patrol',
      'Check individual signs. Not a boundary exit.',
    ),
    OpRow(
      'Boundary',
      'Backcountry exit & re-entry',
      'Patrol',
      'Separate equipment, partner and knowledge requirements.',
    ),
  ],
  '807e6b5446': [
    OpRow(
      'Zone',
      'The Chutes',
      'Patrol',
      'Nine gates. Check status signs at the two summit lifts and the chain at each gate.',
    ),
  ],
  '127064720a': [
    OpRow(
      'Zone',
      'The Fingers',
      'Unreported',
      'KT-22 area • Lift status does not establish access.',
    ),
    OpRow(
      'Zone',
      'Silverado',
      'Unreported',
      'Check each entry gate. The chair has its own report.',
    ),
    OpRow(
      'Zone',
      'The Palisades',
      'Unreported',
      'Hike-to terrain • check posted patrol access.',
    ),
  ],
  '0c28337780': [
    OpRow('Run', 'Mott Canyon', 'Unreported', 'Check individual gates.'),
    OpRow('Run', 'Killebrew Canyon', 'Unreported', 'Check individual gates.'),
  ],
  sierraKey: [
    OpRow(
      'Zone',
      'Huckleberry Canyon',
      'Patrol',
      'Backcountry • separate status for each of five gates.',
    ),
  ],
};
final _areas = RegExp(
  r'\b(gates?|bowl[s]?|chutes?|couloirs?|canyons?|glades?|zones?|backcountry|boundary|cirques?|hike[ -]to|hors[- ]piste|sous[- ]bois)\b',
  caseSensitive: false,
);
bool inAccess(OpRow x) =>
    !['Lift', 'Connector'].contains(x.kind) &&
    (x.kind != 'Run' || _areas.hasMatch(x.name));
Map<String, dynamic>? _catalog;
Future<List<OpRow>> inventory(Region r) async {
  final k = r.cacheKey;
  final info = <String, OpRow>{};
  void add(String kind, String raw, [String note = '']) {
    final n = raw.trim();
    if (n.isEmpty || n.startsWith('Unnamed ') || isPipeline(k, n)) return;
    final v = OpRow(kind, n, 'Unreported', note);
    info.putIfAbsent(v.id, () => v);
  }

  for (final t in specialAccess[k] ?? const <OpRow>[]) {
    info[t.id] = t;
  }
  if (k == sierraKey) {
    for (int n = 1; n <= 5; n++) {
      add('Gate', 'Huckleberry Gate $n', 'Backcountry • check individual gate');
    }
  }
  final overlay = _catalog ??= jsonDecode(
    await rootBundle.loadString('assets/baker/overlay.json', cache: false),
  );
  final kinds = <int, String>{};
  for (final a in overlay[k] ?? []) {
    final type = switch (a['kind']) {
      'park' => 'Park',
      'glade' => 'Glade',
      'local' => 'Local',
      'terrain' => 'Community',
      'run' => 'Trail area',
      _ => 'Zone',
    };
    if (a['id'] is int) {
      kinds[a['id']] = type;
    } else {
      add(
        type,
        a['name'] ?? '',
        [
          if (a['alias'] != null) a['alias'],
          if (a['note'] != null) a['note'],
        ].join(' • '),
      );
    }
  }
  List<MapWay> ways;
  if (r.national) {
    final l = await nationalBase(r);
    ways = l.ways;
    for (final z in l.zones) {
      add('Zone', z.$1);
    }
  } else {
    ways = decodeWays(
      await rootBundle.loadString(
        'assets/baker/${r.id == 0 ? "ways" : "lines${r.id}"}.json',
      ),
    );
    final extra = jsonDecode(
      await rootBundle.loadString('assets/baker/features${r.id}.json'),
    );
    for (final z in extra['zones']) {
      add('Zone', z[0]);
    }
  }
  final anonymous = <String, int>{};
  for (final w in ways) {
    if (w is Piste && w.omitted) continue;
    final type = switch (w) {
      Lift() => 'Lift',
      Piste(contextOnly: true) => 'Unpatrolled',
      Piste(unofficial: true) => 'Unofficial',
      Piste(restricted: true) => 'Restricted',
      Piste(connector: true) => 'Connector',
      _ => kinds[w.id] ?? (w.isArea ? 'Zone' : 'Run'),
    };
    if (k == 'wa0' && ['The Canyon', 'Gunners Bowl'].contains(w.name)) continue;
    if (w.name.trim().isEmpty) {
      anonymous[type] = (anonymous[type] ?? 0) + 1;
      continue;
    }
    add(
      type,
      w.name,
      r.evidence['${w.id}'] ?? (r.trailName(w) == w.name ? '' : r.trailName(w)),
    );
  }
  final names = {for (final a in info.values) opsNorm(a.name)};
  for (final a in overlay[k] ?? []) {
    final n = a['name'] as String? ?? '';
    if (!names.contains(opsNorm(n))) {
      add(
        a['kind'] == 'glade'
            ? 'Glade'
            : a['kind'] == 'park'
            ? 'Park'
            : 'Local',
        n,
      );
    }
  }
  for (final n in {...r.local, ...r.references}) {
    if (!names.contains(opsNorm(n))) {
      add(
        r.refNotes.containsKey(n) && !r.communityRef(n) ? 'Reference' : 'Local',
        n,
        'Name only • ${r.refNotes[n] ?? "no verified access"}',
      );
    }
  }
  for (final entry in anonymous.entries) {
    add(
      entry.key,
      '${entry.value} unnamed ${entry.key.toLowerCase()} sections',
      'Map objects • no name to match',
    );
  }
  final list = info.values.toList();
  int order(OpRow x) => x.state == 'Patrol'
      ? 0
      : x.kind == 'Gate'
      ? 1
      : x.kind == 'Lift'
      ? 2
      : inAccess(x)
      ? 3
      : 4;
  list.sort((a, b) {
    final d = order(a) - order(b);
    return d == 0 ? a.name.toLowerCase().compareTo(b.name.toLowerCase()) : d;
  });
  return list;
}

List<OpRow> combineBoard(List<OpRow> mapped, Board? board) {
  final reports = board?.rows ?? <OpRow>[];
  final ids = reports.map((x) => x.id).toSet();
  return [
    ...reports,
    for (final r in mapped)
      if (!ids.contains(r.id) &&
          !(board?.key == 'wa0' && r.name == 'The Sticks') &&
          !(r.kind == 'Glade' && ids.contains('Run:${opsNorm(r.name)}')))
        r,
  ];
}

Map<String, dynamic>? _sources;
Future<Map<String, String>> sourceLinks(Region area) async {
  final links = _sources ??= jsonDecode(
    await rootBundle.loadString('assets/baker/access.json'),
  );
  return Map<String, String>.from(links[area.cacheKey] ?? {});
}
