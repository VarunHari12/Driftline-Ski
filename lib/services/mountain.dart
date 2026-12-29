// Local, metric coordinates only. The renderer has no network access.
import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';

import '../core/day_profile.dart';
import '../core/operations.dart' show Board, liveAge;
import '../core/drift.dart';
import '../core/map_way.dart';
import '../core/trail_review.dart';
import '../core/track_point.dart';
import 'detail_pack.dart';

List<double> localXY(Relief a, double lat, double lon) => [
  (lon - a.lon) * a.lonScale,
  (a.lat - lat) * 111320,
];
List<List<List<double>>> gpsParts(Relief a, Iterable<TrackPoint> points) {
  final parts = <List<List<double>>>[];
  var part = <List<double>>[];
  int last = 0;
  for (final p in points) {
    final ok = a.inside(p.lat, p.lon) && p.accuracy <= 30;
    if (!ok || p.breakBefore || p.t - last > 12000 || p.t <= last) {
      if (part.length > 1) parts.add(part);
      part = [];
    }
    if (ok) part.add(localXY(a, p.lat, p.lon));
    last = p.t;
  }
  if (part.length > 1) parts.add(part);
  return parts;
}

/// IncrementalAnalyzer publishes immutable prefixes of one append-only list.
/// Send only new fixes, using object identity to detect a replaced recording.
/// Nulls and the break flag retain gaps exactly as gpsParts does. Only local
/// coordinates cross into the WebView, never timestamps or raw GPS records.
class TrailDelta {
  static const limit = 650;
  TrackPoint? _last;
  int _count = 0;
  Map<String, dynamic> packet(
    Relief land,
    List<TrackPoint> points, {
    bool reset = false,
  }) {
    final first = (points.length - limit).clamp(0, points.length);
    final append =
        !reset &&
        _count > 0 &&
        _count >= first &&
        _count <= points.length &&
        identical(points[_count - 1], _last);
    final start = append ? _count : first;
    final add = <List<num>?>[];
    for (int i = start; i < points.length; i++) {
      final p = points[i];
      if (!land.inside(p.lat, p.lon) || !(p.accuracy <= 30)) {
        add.add(null);
        continue;
      }
      final prev = i > 0 ? points[i - 1].t : 0;
      final gap = p.breakBefore || p.t - prev > 12000 || p.t <= prev;
      add.add([...localXY(land, p.lat, p.lon), if (gap) 1]);
    }
    _count = points.length;
    _last = points.lastOrNull;
    return {'reset': !append, 'tail': add, 'limit': limit};
  }
}

List<Map<String, dynamic>> mountainRuns(Relief a, int key, DayProfile d) {
  final date = key.toString();
  final label = date.length == 8
      ? '${date.substring(4, 6)}/${date.substring(6)} / ${date.substring(0, 4)}'
      : date;
  return [
    for (final run in d.runs)
      ...() {
        final range = d.rangeOf(run)!;
        final index = d.runNumber(run);
        final parts = gpsParts(
          a,
          d.points.getRange(range.start, range.end + 1),
        );
        return [
          for (final (i, p) in parts.indexed)
            <String, dynamic>{
              'name':
                  '${run.name ?? 'Run $index'} · $label${parts.length > 1 ? ' · part ${i + 1}' : ''}',
              'p': p,
              'kind': 'history',
              'day': key,
              'run': index,
            },
        ];
      }(),
  ];
}

// Loaded once per app. Resort keys match the elevation packs. Preserve the
// graded base path for a dual-tagged park or glade rather than drawing twice.
Map<String, dynamic>? _overlay;
Future<List<Map<String, dynamic>>> mountainFeatures(Relief a) async {
  final r = a.region;
  if (r == null) return [];
  final index = _overlay ??= jsonDecode(
    await rootBundle.loadString('assets/baker/overlay.json', cache: false),
  ) as Map<String, dynamic>;
  return [
    for (final m in index[r.cacheKey] ?? const []) Map<String, dynamic>.of(m),
  ];
}

List<Map<String, dynamic>> mountainNotes(
  Relief a,
  List<Map<String, dynamic>> logs,
) {
  final notes = <Map<String, dynamic>>[];
  for (final mark in logs) {
    final x = mark['lat'], y = mark['lon'];
    if (x is! num || y is! num || !a.inside(x.toDouble(), y.toDouble())) {
      continue;
    }
    notes.add({
      'kind': 'note',
      'name': mark['tag'] ?? 'Route note',
      'note': mark['note'] ?? '',
      'dayLabel': mark['day']?.toString(),
      'p': [localXY(a, x.toDouble(), y.toDouble())],
    });
  }
  return notes;
}

Map<String, dynamic>? _pitchIndex;
Uint8List? _pitchData;
Future<Map<String, dynamic>> pitchProfile(Region? r) async {
  if (r == null) return {};
  final index = _pitchIndex ??= jsonDecode(
    await rootBundle.loadString('assets/baker/pitch.json'),
  ) as Map<String, dynamic>;
  final range = index['index'][r.cacheKey];
  if (range == null) return {};
  final data = _pitchData ??= Uint8List.sublistView(
    await rootBundle.load('assets/baker/pitch.bin'),
  );
  final start = range[0] as int;
  final rec = jsonDecode(
    utf8.decode(Uint8List.sublistView(data, start, start + (range[1] as int))),
  ) as Map<String, dynamic>;
  return {...rec, 'us': index['us']};
}

// Building outlines, named services, marked towers and seat counts from OSM.
// Bundled for every supported map; nothing is requested while skiing.
Map<String, dynamic>? _builtIndex;
Uint8List? _builtData;
Future<Map<String, dynamic>> builtLayer(Region? r) async {
  if (r == null) return {};
  final index = _builtIndex ??=
      (jsonDecode(await rootBundle.loadString('assets/baker/built.json'))
              as Map<String, dynamic>)['index']
          as Map<String, dynamic>;
  final range = index[r.cacheKey];
  if (range == null) return {};
  final data = _builtData ??= Uint8List.sublistView(
    await rootBundle.load('assets/baker/built.bin'),
  );
  final start = range[0] as int;
  return jsonDecode(
    utf8.decode(
      ZLibDecoder().convert(
        Uint8List.sublistView(data, start, start + (range[1] as int)),
      ),
    ),
  ) as Map<String, dynamic>;
}

Map<String, dynamic>? _landIndex;
Uint8List? _landData;
Future<List<dynamic>> landLayer(Region? r) async {
  if (r == null) return [];
  final index = _landIndex ??=
      (jsonDecode(await rootBundle.loadString('assets/baker/land.json'))
              as Map<String, dynamic>)['index']
          as Map<String, dynamic>;
  final range = index[r.cacheKey];
  if (range == null) return [];
  final data = _landData ??= Uint8List.sublistView(
    await rootBundle.load('assets/baker/land.bin'),
  );
  final start = range[0] as int;
  return jsonDecode(
    utf8.decode(
      ZLibDecoder().convert(
        Uint8List.sublistView(data, start, start + (range[1] as int)),
      ),
    ),
  ) as List<dynamic>;
}

// This is sent to evaluateJavaScript, never interpolated into HTML. Encode
// each string literal independently. In particular an apostrophe, newline,
// backslash, U+2028/U+2029 or emoji in a private note cannot end the string.
// JSON already carries packed layers as base64; don't encode it a second time.
List<String> bridgeStrings(Map<String, dynamic> data, {int limit = 384000}) {
  if (limit < 2) throw ArgumentError.value(limit);
  final raw = jsonEncode(data);
  final out = <String>[];
  int start = 0;
  while (start < raw.length) {
    int end = (start + limit).clamp(0, raw.length);
    if (end < raw.length && raw.codeUnitAt(end - 1) & 0xfc00 == 0xd800) end--;
    final literal = jsonEncode(raw.substring(start, end))
        .replaceAll('\u2028', r'\u2028')
        .replaceAll('\u2029', r'\u2029');
    out.add(literal);
    start = end;
  }
  return out;
}

List<String> _prepare(Map<String, dynamic> data) => bridgeStrings(data);
Future<List<String>> bridgePayload(Map<String, dynamic> data) =>
    compute(_prepare, data, debugLabel: 'Mountain • encode WebView chunks');
String packGrid(Float32List grid) {
  final packed = Int16List(grid.length);
  for (int i = 0; i < grid.length; i++) {
    packed[i] = (grid[i] * 5).round().clamp(-32768, 32767);
  }
  return base64Encode(packed.buffer.asUint8List());
}

Future<Map<String, dynamic>> mountainData(
  Relief a, {
  Map<String, List<(double, double)>> saved = const {},
  List<(String, double, double)> pins = const [],
}) async {
  final r = a.region;
  Future<Uint8List> asset(String name) async =>
      Uint8List.sublistView(await rootBundle.load('assets/baker/$name'));
  final stats = await pitchProfile(r);
  final extra = await mountainFeatures(a)
    ..removeWhere((w) => omitIds.contains(w['id']));
  Map<String, dynamic> local(int id) => {
    'kind': 'unofficial',
    'grade': null,
    'why': _pitchIndex?['why']['$id'] ?? 'Community map',
    'estimate': stats['est']?['$id'],
  };
  Map<String, dynamic> alternate(int? id) {
    final alias = stats['aka']?['$id'];
    if (alias != null) return {'alias': alias, 'source': 'Local name'};
    final a = r?.otherNames['$id'];
    return a == null ? <String, dynamic>{} : {'alias': a[0], 'source': a[1]};
  }

  for (final item in extra) {
    item.addAll(alternate(item['id']));
    if (r?.noGuideIds.contains(item['id']) == true) item['noGuide'] = true;
    if (contextIds.contains(item['id'])) {
      item.addAll({
        'kind': 'terrain',
        'grade': null,
        'noGuide': true,
        'unpatrolled': true,
        'note': r?.evidence['${item["id"]}'],
      });
    }
    if (unofficialIds.contains(item['id'])) item.addAll(local(item['id']));
    if (restrictedIds.contains(item['id'])) item['restricted'] = true;
  }
  final catalog = {
    for (final w in extra)
      if (w['id'] != null) w['id'],
  };
  final named = {for (final w in extra) w['name']};
  List<double> xyLocal((double, double) p) => localXY(a, p.$1, p.$2);
  bool newZone((String, List<(double, double)>) z) {
    if (z.$2.isEmpty) return false;
    final p = xyLocal(z.$2.first);
    for (final w in extra) {
      if (w['area'] != true) continue;
      final first = w['p'][0];
      if ((first[0] - p[0]).abs() < 1 && (first[1] - p[1]).abs() < 1) {
        return false;
      }
    }
    return true;
  }

  final grid = await compute(
    packGrid,
    a.grid,
    debugLabel: 'Mountain • elevation grid',
  );
  List<double> xy(double lat, double lon) => localXY(a, lat, lon);
  List<List<double>> pairs(List<(double, double)> path) => [
    for (final p in path) xy(p.$1, p.$2),
  ];
  String? texture;
  var mask = a.forest;
  if (r != null && !r.national && !a.detailPhoto) {
    texture =
        'data:image/webp;base64,${base64Encode(await asset('snow${r.id}.webp'))}';
  } else if (a.winter != null) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final source = a.winter!;
    canvas.drawImageRect(
      source,
      ui.Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
      const ui.Rect.fromLTWH(0, 0, 1536, 1536),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final pic = recorder.endRecording(), im = await pic.toImage(1536, 1536);
    pic.dispose();
    final png = await im.toByteData(format: ui.ImageByteFormat.png);
    if (png != null) {
      texture =
          'data:image/png;base64,${base64Encode(Uint8List.sublistView(png))}';
    }
    if (mask == null) {
      final rgba = await im.toByteData();
      if (rgba != null) {
        mask = Uint8List((481 * 481 + 7) ~/ 8);
        for (int i = 0; i < 481 * 481; i++) {
          final k =
              4 *
              ((i % 481 * 3.19).round() + 1536 * ((i ~/ 481) * 3.19).round());
          if (rgba.getUint8(k + 1) > rgba.getUint8(k) &&
              rgba.getUint8(k + 1) < 148) {
            mask[i >> 3] |= 1 << (i % 8);
          }
        }
      }
    }
    im.dispose();
  }
  return {
    'name': r?.name ?? 'Local terrain',
    'eu': europeanGrades,
    'pitch': stats,
    'built': await builtLayer(r),
    'land': await landLayer(r),
    if (r?.cacheKey == 'wa0')
      'north': base64Encode(ZLibDecoder().convert(await asset('north.bin'))),
    'canada': r?.canada ?? false,
    'upgrade': r != null && !r.canada,
    'savedHD': a.detailElevation || a.detailPhoto,
    'width': a.width,
    'n': a.n,
    'grid': grid,
    'texture': texture,
    'credit':
        '$skiCredit • Names via OpenSnowMap / OSM • Terrain Tiles, Mapzen / USGS • Contains information licensed under the Open Government Licence – Canada • ESA WorldCover 2021 / Copernicus Sentinel (CC BY 4.0)',
    'paper': r?.paper ?? <int>[],
    if (r != null) 'mapCenter': [r.lat, r.lon],
    if (mask != null) 'mask': base64Encode(mask),
    if (a.baker) ...{
      'walls': base64Encode(await asset('wall.bin')),
      'horizon': base64Encode(
        ZLibDecoder().convert(await asset('horizon.bin')),
      ),
    },
    'localNames': r?.local ?? const <String>[],
    'refNotes': r?.refNotes ?? const <String, String>{},
    'refs': [
      for (final ref in r?.unmapped ?? const <String>[])
        if (!named.contains(ref) &&
            !(a.baker && ref == 'Pan Dome') &&
            !(stats['removed'] ?? []).contains(ref))
          ref,
    ],
    'items': [
      for (final w in a.ways)
        if (w.coords.length >= 4 &&
            !catalog.contains(w.id) &&
            !(w is Piste && w.omitted))
          {
            'kind': w is Lift
                ? 'lift'
                : w.isArea
                ? 'zone'
                : 'run',
            'name': w.name,
            'id': w.id,
            if (w is Lift) ...{
              'cable': w.type.liftClass.name,
              if (w.type != LiftType.other) 'type': w.type.osm,
            },
            ...alternate(w.id),
            if (r?.evidence['${w.id}'] case final String note) 'note': note,
            if (w is Piste) 'grade': w.difficulty?.name,
            if (w is Piste && w.unofficial) ...local(w.id),
            if (r?.noGuideIds.contains(w.id) == true || w.referenceOnly) 'noGuide': true,
            if (w is Piste && w.contextOnly) ...{
              'kind': 'terrain',
              'noGuide': true,
              'unpatrolled': true,
            },
            if (w is Piste && w.connector) 'kind': 'connector',
            if (w is Piste && w.restricted) 'restricted': true,
            'p': [
              for (int i = 0; i < w.coords.length; i += 2)
                xy(w.coords[i], w.coords[i + 1]),
            ],
          },
      for (final z in a.zones)
        if (newZone(z)) {'kind': 'zone', 'name': z.$1, 'p': pairs(z.$2)},
      ...extra,
      for (final p in a.places)
        if (a.inside(p.$2, p.$3))
          {
            'kind': 'place',
            if (a.baker && p.$1 == 'Panorama Dome') 'alias': 'Pan Dome',
            'name': p.$1,
            'p': [xy(p.$2, p.$3)],
          },
      for (final p in pins)
        if (a.inside(p.$2, p.$3))
          {
            'kind': 'pin',
            'name': p.$1,
            'p': [xy(p.$2, p.$3)],
          },
      for (final line in saved.entries)
        if (line.value.length > 1 &&
            line.value.every((p) => a.inside(p.$1, p.$2)))
          {'kind': 'saved', 'name': line.key, 'p': pairs(line.value)},
      for (final c in a.cliffs)
        if (c.length > 1)
          {'kind': 'cliff', 'name': 'Mapped cliff', 'p': pairs(c)},
    ],
  };
}

// Re-evaluate badges only at the next possible change. New fixes and new
// boards arrive via listeners. A stale fix doesn't need a repeating timer.
Duration? mapDeadline(DateTime now, int? fixMs, Board? b) {
  final t = now.millisecondsSinceEpoch;
  int? next;
  void consider(int at) {
    if (at > t && (next == null || at < next!)) next = at;
  }

  if (fixMs != null) {
    consider(fixMs - 2000);
    consider(fixMs + 10001);
  }
  if (b != null) {
    final stamps = [
      b.checked,
      if (b.issued != null && b.plan.isEmpty) b.issued!,
    ];
    for (final d in stamps) {
      consider(d.millisecondsSinceEpoch - 30000);
      consider(
        d
            .add(b.plan.isEmpty ? liveAge : const Duration(hours: 12))
            .millisecondsSinceEpoch,
      );
    }
  }
  return next == null ? null : Duration(milliseconds: next! - t + 2);
}
