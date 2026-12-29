import 'dart:io' show ZLibDecoder;
import 'dart:math' as math;

import 'detail_pack.dart';

import 'dart:convert';
import 'dart:ui' as ui;
// Driftline, Dec 2026. GPL-3.0.
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute, ValueNotifier;
import 'package:flutter/services.dart';

import '../core/drift.dart';
import '../core/pistes.dart';
import '../core/terrain.dart';
import '../core/tile_math.dart';
import '../core/track_point.dart';
import 'app.dart';
import 'tile_cache.dart';

// Keep values, not futures tied to a prior platform/test async zone.
final selectedResort = ValueNotifier<Region?>(null);
List<Region>? _atlas;
Future<List<Region>> regions() async => _atlas ??= await _readAtlas();
Future<List<Region>> _readAtlas() async {
  final data = await Future.wait([
    for (final name in ['atlas', 'usa'])
      rootBundle.loadString('assets/baker/$name.json', cache: false),
  ]);
  return compute(_decodeAtlas, data, debugLabel: 'Mountain • directory');
}

List<Region> _decodeAtlas(List<String> data) {
  final items = <Region>[];
  for (final block in data) {
    for (final row in jsonDecode(block) as List) {
      items.add(Region(items.length, row));
    }
  }
  return List.unmodifiable(items);
}

/// Overlapping square cutouts are common in Utah and Tahoe. Score actual
/// recorded samples against each candidate's lift and trail centerlines.
Future<Region?> matchRegion(List<TrackPoint> pts) async {
  final candidates = await regions();
  if (pts.isEmpty) return candidates.first;
  final eligible = candidates
      .where(
        (r) =>
            r.contains(pts.first.lat, pts.first.lon) &&
            pts.every((p) => r.contains(p.lat, p.lon)),
      )
      .toList();
  if (eligible.length < 2) return eligible.firstOrNull;
  double best = double.infinity;
  Region? chosen;
  for (final r in eligible) {
    final ways = r.national
        ? (await nationalBase(r)).ways
        : decodeWays(
            await rootBundle.loadString(
              'assets/baker/${r.id == 0 ? 'ways' : 'lines${r.id}'}.json',
            ),
          );
    double cost = 0;
    final scale = 111320 * math.cos(r.lat * math.pi / 180);
    for (int i = 0; i < pts.length; i += math.max(1, pts.length ~/ 12)) {
      final p = pts[i];
      double closest = double.infinity;
      for (final w in ways) {
        if (w is Piste && w.omitted) continue;
        final c = w.coords;
        for (int j = 0; j < c.length; j += 2) {
          final x = (p.lat - c[j]) * 111320, y = (p.lon - c[j + 1]) * scale;
          closest = math.min(closest, x * x + y * y);
        }
      }
      cost += math.sqrt(closest);
    }
    if (cost < best) {
      best = cost;
      chosen = r;
    }
  }
  return chosen;
}

Uint8List? _usData;
Future<Uint8List> _loadNation() async {
  final data = await rootBundle.load('assets/baker/usa.bin');
  return Uint8List.sublistView(data);
}

class _PackReader {
  final Uint8List bytes;
  int pos;
  _PackReader(this.bytes, this.pos);
  int read() {
    int x = 0;
    for (int i = 0; i < 8; i++) {
      final a = bytes[pos++];
      x |= (a & 127) << (7 * i);
      if (a < 128) return x;
    }
    throw const FormatException('Invalid atlas');
  }

  int delta() {
    final a = read();
    return (a >> 1) ^ -(a & 1);
  }
}

Float32List _nationalElevation(Uint8List packed, int side) {
  final diff = ZLibDecoder().convert(packed) as Uint8List;
  int extra = side * side;
  final h = Float32List(side * side);
  for (int y = 0; y < side; y++) {
    int sum = 0;
    for (int x = 0; x < side; x++) {
      final k = y * side + x;
      int d = diff[k];
      if (d == 128) {
        d = (diff[extra] | diff[extra + 1] << 8).toSigned(16);
        extra += 2;
      } else if (d > 128) {
        d -= 256;
      }
      sum += d;
      h[k] = sum * 0.25 + (y == 0 ? 0.0 : h[k - side]);
    }
  }
  if (extra != diff.length) throw const FormatException('Invalid terrain');
  return h;
}

Future<Relief> nationalBase(Region r) async {
  final bytes = _usData ??= await _loadNation();
  final end = r.offset + r.bytes, n = r.side;
  final h = _nationalElevation(bytes.sublist(r.offset, end), n);
  final reader = _PackReader(bytes, end);
  final land = Relief(r.lat, r.lon, r.width, n, h, [])..region = r;
  const grades = [
    null,
    'novice',
    'easy',
    'intermediate',
    'advanced',
    'expert',
    'freeride',
    'extreme',
  ];
  const lifts = [
    'chair_lift',
    'gondola',
    'cable_car',
    'magic_carpet',
    'rope_tow',
    't-bar',
    'platter',
    'j-bar',
    'mixed_lift',
    'funicular',
    'drag_lift',
  ];
  for (int i = 0; i < r.count + r.zoneCount; i++) {
    final type = reader.read(),
        ref = reader.read(),
        name = ref == 0 ? '' : r.names[ref - 1],
        id = reader.read(),
        length = reader.read();
    final coords = <double>[];
    int x = 0, y = 0;
    for (int j = 0; j < length; j++) {
      x += reader.delta();
      y += reader.delta();
      coords.add(r.lat + y / 222640);
      coords.add(r.lon + x / (2 * land.lonScale));
    }
    if (type == 32) {
      land.zones.add((
        name.isEmpty ? 'Unnamed area' : name,
        [for (int j = 0; j < coords.length; j += 2) (coords[j], coords[j + 1])],
      ));
    } else if (type >= 10) {
      land.ways.add(
        Lift(
          id: id,
          name: name,
          coords: coords,
          type: LiftType.parse(lifts[type - 10]) ?? LiftType.other,
        ),
      );
    } else {
      land.ways.add(
        Piste(
          id: id,
          name:
              r.nameEdits['$id'] ?? (id == 1323298990 ? "Stuie's Slope" : name),
          coords: coords,
          difficulty: Difficulty.parse(r.gradeEdits['$id'] ?? grades[type]),
        ),
      );
    }
  }
  if (r.national && reader.pos + 4 <= bytes.length) {
    final length = ByteData.sublistView(bytes)
        .getUint32(reader.pos, Endian.little);
    if (length > 0) {
      final p = reader.pos + 4;
      final mask = ZLibDecoder().convert(
        Uint8List.sublistView(bytes, p, p + length),
      ) as Uint8List;
      if (mask.length != (481 * 481 + 7) ~/ 8) {
        throw const FormatException('Invalid forest');
      }
      land.forest = mask;
    }
  }
  return land;
}

Float32List _waElevation(ByteData data, int n) {
  final raw = Uint8List.sublistView(data);
  final grid = Float32List(n * n);
  final column = Int32List(n);
  int extra = n * n;
  for (int j = 0; j < n; j++) {
    int elev = 0;
    for (int i = 0; i < n; i++) {
      final k = j * n + i;
      int d = raw[k];
      if (d == 128) {
        d = (raw[extra] | raw[extra + 1] << 8).toSigned(16);
        extra += 2;
      } else if (d > 128) {
        d -= 256;
      }
      column[i] += d;
      elev += column[i];
      grid[k] = elev / 10;
    }
  }
  if (extra != raw.length) throw const FormatException('Invalid terrain');
  return grid;
}

Future<Relief> bakerPack() async => atlasPack((await regions()).first);
Float32List _largeGrid(ByteData bytes) => _waElevation(bytes, 1201);
Future<Relief> atlasPack(Region r, {bool webOnly = false}) async {
  if (r.national) {
    final base = await nationalBase(r);
    base.ways.removeWhere((w) => w is Piste && w.omitted);
    return enhance(base);
  }
  final id = r.id;
  Future<ByteData> data(String s) => rootBundle.load('assets/baker/$s.bin');
  Future<String> str(String s) =>
      rootBundle.loadString('assets/baker/$s.json', cache: false);
  final n = id == 0 ? 1201 : 481;
  final bytes = await data('dem$id');
  final grid = id == 0
      ? await compute(_largeGrid, bytes, debugLabel: 'Mountain • Baker DEM')
      : _waElevation(bytes, n);
  final land = Relief(
    r.lat,
    r.lon,
    r.width,
    n,
    grid,
    decodeWays(await str(id == 0 ? 'ways' : 'lines$id')),
    baker: id == 0,
  );
  land.region = r;
  land.forest = Uint8List.sublistView(await data('forest$id'));
  final f = jsonDecode(await str('features$id'));
  List<(double, double)> path(List v) => [
    for (final q in v) (q[0] as double, q[1] as double),
  ];
  land.cliffs = [for (final w in f['cliffs']) path(w)];
  land.places = [
    for (final p in f['places'])
      (p[0] as String, p[1] as double, p[2] as double),
  ];
  land.zones = [for (final p in f['zones']) (p[0] as String, path(p[1]))];
  // A detailed-only WebView uses the compressed snow asset directly.
  // Defer both native textures until Simple or detail info is opened.
  if (webOnly) {
    try {
      if (!(await DetailStore.local()).hasAny(r)) return land;
    } catch (_) {}
  }
  await loadNativeTextures(land);
  return enhance(land);
}

Future<void> loadNativeTextures(Relief land) async {
  final r = land.region;
  if (r == null || r.national || land.detailPhoto || land.detailElevation) {
    return;
  }
  final id = r.id;
  Future<ui.Image> texture(String key) async {
    final b = await rootBundle.load('assets/baker/$key$id.webp');
    final c = await ui.instantiateImageCodec(Uint8List.sublistView(b));
    try {
      return (await c.getNextFrame()).image;
    } finally {
      c.dispose();
    }
  }

  try {
    land.winter ??= await texture('snow');
    land.aerial ??= await texture('air');
  } catch (_) {
    /* Keep a navigable mesh even if the texture codec fails. */
  }
}

Future<Relief> loadRelief(
  App app,
  List<TrackPoint> pts, {
  bool webOnly = false,
}) async {
  final choice = await matchRegion(pts);
  if (choice != null) return atlasPack(choice, webOnly: webOnly);
  final f = frame(pts);
  if (f == null) {
    throw const FormatException(
      'This track is too spread out for a resort view. Trim any driving first.',
    );
  }
  // Reuse the original offline map store. Never transmit a recorded line.
  const n = 121;
  final h = Float32List(n * n);
  final area = Relief(f.lat, f.lon, f.width, n, h, []);
  final grids = <TileId, TerrainGrid?>{};
  for (int j = 0; j < n; j++) {
    for (int i = 0; i < n; i++) {
      double? v;
      for (final z in heightZooms) {
        final px = terrainPixel(
              area.latitude(j / (n - 1)),
              area.lng(i / (n - 1)),
              z,
            ),
            t = px.tile;
        if (!grids.containsKey(t)) {
          final bytes = await app.tiles.read(terrainLayerName, z, t.x, t.y);
          grids[t] = bytes == null ? null : decodeTerrarium(bytes);
        }
        final g = grids[t];
        if (g == null) continue;
        v = g.at(px.px * g.width / 256, px.py * g.height / 256);
        if (v != null) break;
      }
      if (v == null) {
        throw const FormatException(
          'Download an offline map with relief around the full track, including a margin on all sides. Then reopen Replay.',
        );
      }
      h[j * n + i] = v;
    }
  }
  for (final w in app.pistes.index?.ways ?? []) {
    if (w.isArea) continue;
    for (int i = 0; i < w.coords.length; i += 2) {
      if (area.inside(w.coords[i], w.coords[i + 1])) {
        area.ways.add(w);
        break;
      }
    }
  }
  return area;
}
