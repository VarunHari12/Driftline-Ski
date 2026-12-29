// Run under flutter test. Samples the base data, not downloaded HD layers.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:skitracker/core/map_way.dart';
import 'package:skitracker/services/drift_relief.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('sample horizontal distance against base DEM', () async {
    final sink = File(Platform.environment['PITCH_PATH'] ?? 'pitch.ndjson')
        .openWrite();
    final geometryPath = Platform.environment['REVIEW_PATH'];
    final geometry = geometryPath == null
        ? null
        : File(geometryPath).openWrite();
    for (final r in await regions()) {
      final a = r.national ? await nationalBase(r) : await atlasPack(r);
      final paths = r.national
          ? a.ways
          : [
              for (final item in jsonDecode(
                await rootBundle.loadString(
                  'assets/baker/${r.id == 0 ? "ways" : "lines${r.id}"}.json',
                ),
              )['ways'])
                MapWay.fromJson(item),
            ];
      for (final w in paths.whereType<Piste>()) {
        final c = w.coords;
        geometry?.writeln(
          jsonEncode([
            r.cacheKey,
            w.id,
            w.name,
            w.rawGrade?.name,
            w.isArea,
            w.routable,
            c,
          ]),
        );
        double len = 0;
        final heights = <int>[];
        bool inside = true;
        double px = 0, py = 0;
        for (int j = 0; j < c.length; j += 2) {
          final x = a.x(c[j + 1]), y = a.y(c[j]);
          if (x < 0 || x > 1 || y < 0 || y > 1) inside = false;
          if (j > 0) {
            final dx = x - px,
                dy = y - py,
                ds = math.sqrt(dx * dx + dy * dy) * a.width;
            while (ds > 0 && heights.length * 10 <= len + ds) {
              final f = (heights.length * 10 - len) / ds;
              heights.add((10 * a.h(px + dx * f, py + dy * f)).round());
            }
            len += ds;
          }
          px = x;
          py = y;
        }
        sink.writeln(
          jsonEncode([
            r.cacheKey,
            w.id,
            w.name,
            w.rawGrade?.name,
            w.isArea,
            inside,
            heights,
          ]),
        );
      }
      a.release();
    }
    await sink.close();
    await geometry?.close();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
