import 'package:skitracker/services/mountain_route.dart';
import 'package:skitracker/core/route_guide.dart';
import 'package:skitracker/services/mountain.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skitracker/services/detail_pack.dart';

import 'package:material_ui/material_ui.dart';
import 'package:skitracker/ui/theme.dart' show difficultyName;

import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:skitracker/services/mountain_weather.dart';
import 'package:skitracker/core/drift.dart';
import 'package:skitracker/core/pistes.dart';
import 'package:skitracker/core/ski_route.dart' show SkiGraph;
import 'package:skitracker/ui/map/destination.dart' show destinationOf;
import 'package:skitracker/core/motion_classifier.dart';
import 'package:skitracker/core/track_point.dart';
import 'package:skitracker/core/day_profile.dart';
import 'package:skitracker/services/drift_relief.dart';
import 'package:skitracker/services/ride_sensors.dart';
import 'package:skitracker/ui/drift/scene.dart';
import 'package:skitracker/ui/drift/studio.dart';
import 'package:skitracker/ui/drift/conditions.dart';
import 'package:skitracker/ui/drift/hub.dart';
import 'package:skitracker/ui/drift/atlas.dart';

import 'drift_test.dart' show demo, pack;
import 'shots/support.dart';

void main() {
  test(
    'same grade profile is US-only; small cohorts never get ranks',
    () async {
      final list = await regions();
      final first = await pitchProfile(list.first);
      final totals = List.filled(4, 0);
      int ranked = 0, thin = 0;
      for (final r in list) {
        final rec = await pitchProfile(r);
        bool any = false;
        for (int j = 0; j < 4; j++) {
          final row = rec['rows'][j];
          expect(rec['us'][j], first['us'][j]);
          expect(row[0], rec['lines'][j].length);
          if (!r.canada) totals[j] += row[0] as int;
          if (row[0] < 3) {
            expect(row[2], isNull);
            thin++;
          } else {
            any = true;
            expect(row[2], inInclusiveRange(0, 100));
          }
        }
        if (any) ranked++;
      }
      expect(thin, greaterThan(0));
      expect(ranked, greaterThan(550));
      for (int j = 0; j < 4; j++) {
        expect(first['us'][j][0], inInclusiveRange(totals[j] - 150, totals[j]));
      }
      final whistler = await pitchProfile(
        list.firstWhere((r) => r.name == 'Whistler Blackcomb'),
      );
      expect(whistler['rows'][2][0], greaterThan(50));
      expect(first['lines'][3], contains('the chute'));
      expect(first['lines'][2], isNot(contains('gold mine')));
    },
  );
  test('unofficial is neither a double black nor an available route', () async {
    final a = await bakerPack();
    addTearDown(a.release);
    final line = a.ways.whereType<Piste>().firstWhere(
      (w) => w.name == 'Gold Mine',
    );
    expect(line.rawGrade, Difficulty.advanced);
    expect(line.difficulty, isNull);
    expect(grade(line), contains('Unofficial'));
    expect(
      a.ways
          .whereType<Piste>()
          .singleWhere((w) => w.name == "Gabl's")
          .difficulty,
      Difficulty.expert,
    );
    final data = await mountainData(a);
    final x = (data['items'] as List).singleWhere(
      (w) => w['name'] == 'Gold Mine',
    );
    expect(x['kind'], 'unofficial');
    expect(x['grade'], isNull);
    expect(x['estimate'][0], lessThanOrEqualTo(x['estimate'][1]));
    for (final easy in [false, true]) {
      expect(
        mountainRequest(
          a,
          0,
          0,
          10,
          10,
          easy,
        ).ways.whereType<Piste>().every((w) => w.routable),
        true,
      );
    }
    expect(SkiGraph([line]).ways, isEmpty);
    expect(destinationOf(line, index: null), isNull);
    expect(
      PisteIndex([line])
          .nearest(line.coords[0], line.coords[1], MapWayKind.piste),
      isNull,
    );
    final ca = await nationalBase(
      (await regions()).firstWhere((r) => r.name == 'Whistler Blackcomb'),
    );
    addTearDown(ca.release);
    final cc = await mountainData(ca);
    final glade = (cc['items'] as List).singleWhere(
      (w) => w['name'] == 'CBC Trees',
    );
    expect(glade['grade'], isNull);
    expect(glade['kind'], 'unofficial');
    expect(glade['estimate'][2], 'Gladed');
  });
  test('unofficial tags persist, real ski names survive dual-use roads, walks do not', () {
    final ways = parseOverpass(
      jsonEncode({
        'elements': [
          for (final (i, t) in [
            {'highway': 'primary', 'name': 'Road'},
            {'highway': 'footway', 'name': 'Walk'},
            {'ski': 'no', 'name': 'Closed'},
            {
              'highway': 'secondary',
              'name': 'Mount Baker Highway',
              'piste:name': 'Home Run',
              'piste:difficulty': 'easy',
            },
            {'informal': 'yes', 'name': 'Local', 'piste:difficulty': 'expert'},
            {'name': 'Highway 33', 'piste:difficulty': 'intermediate'},
          ].indexed)
            {
              'id': i,
              'type': 'way',
              'tags': {'piste:type': 'downhill', ...t},
              'geometry': [
                {'lat': 1, 'lon': 1},
                {'lat': 1.01, 'lon': 1},
              ],
            },
        ],
      }),
    );
    final decoded = decodeWays(encodeWays(ways)).cast<Piste>();
    expect(decoded.map((w) => w.name), ['Home Run', 'Local', 'Highway 33']);
    expect(decoded[0].difficulty, Difficulty.easy);
    expect(decoded[2].difficulty, Difficulty.intermediate);
    expect(decoded[1].unofficial, true);
    expect(decoded[1].difficulty, isNull);
    expect(decoded[1].rawGrade, Difficulty.expert);
    expect(decoded[1].copyWith().unofficial, true);
  });

  test(
    'North American lift geometry and canopy reach the detailed map and POV',
    () async {
      final list = await regions();
      expect(list.where((r) => r.canada), hasLength(226));
      for (final name in [
        'Whistler Blackcomb',
        'Revelstoke Mountain Resort',
        'Vail',
      ]) {
        final r = list.firstWhere((r) => r.name == name),
            a = await nationalBase(r);
        expect(a.forest!.any((v) => v > 0), true);
        expect(a.spacing, closeTo(10, .1));
        final pack = await mountainData(a);
        final lifts = (pack['items'] as List).where((w) => w['kind'] == 'lift');
        expect(lifts.length, r.liftCount);
        expect(lifts.any((w) => w['cable'] == 'chair'), true);
        a.release();
      }
    },
  );
  test('3D offline routing: use a lift, ski down, reject disconnected and black-only links', () async {
    final a = Relief(
      49,
      -120,
      3600,
      2,
      Float32List.fromList([1400, 1400, 900, 900]),
      [
        const Lift(
          id: 100,
          name: 'Chair',
          coords: [48.992, -120, 49.008, -120],
          type: LiftType.chairLift,
        ),
        const Piste(
          id: 101,
          name: 'Home',
          coords: [48.992, -119.99, 49.008, -120],
          difficulty: Difficulty.intermediate,
        ),
        const Piste(
          id: 102,
          name: 'Black',
          coords: [49.008, -120, 48.992, -120.01],
          difficulty: Difficulty.advanced,
        ),
      ],
    );
    MountainRequest plan(double lon, bool easy) =>
        mountainRequest(a, 0, 890.56, lon * a.lonScale, 890.56, easy);
    final route = await compute(mountainPlan, plan(.01, true));
    expect(route, isNotNull);
    expect(route!.steps.map((step) => step.name), ['Chair', 'Home']);
    expect((planPayload(a, route)['lines'] as List).length, 2);
    expect(mountainPlan(plan(-.01, true)), isNull);
    expect(mountainPlan(plan(-.01, false)), isNotNull);
    final tracker = RouteFollower(route);
    expect(tracker.update(48.992, -120).arrived, false);
    expect(tracker.update(49.008, -120).alongM, greaterThan(1500));
    expect(tracker.update(48.992, -119.99).arrived, true);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Baker 3D exports surveyed wall grids and real selectable features',
    () async {
      final a = await bakerPack();
      addTearDown(a.release);
      final m = await mountainData(a);
      expect(base64Decode(m['walls']).length, 3 * 401 * 401 * 2);
      expect(base64Decode(m['grid']).length, 1201 * 1201 * 2);
      final items = m['items'] as List;
      expect(
        items.where((w) => w['name'] == 'The Canyon').single['p'].length,
        greaterThan(2),
      );
      expect(
        items.where((w) => w['kind'] == 'zone').first['name'],
        contains('Chair #5'),
      );
      expect(m['paper'], [191]);
      expect(m['refs'], contains('Cheap Date'));
      expect(m['refs'], contains('Upper Road Shot (Three Trees)'));
      expect(m['refs'], isNot(contains('Hairy Scary')));
      final locals = items.where((w) => w['kind'] == 'local');
      expect(
        locals.every(
          (w) => w['approx'] == true && w['p'].length == 1 && w['id'] == null,
        ),
        isTrue,
      );
      expect(
        locals.singleWhere((w) => w['name'] == 'Hairy Scary')['note'],
        contains('Locals Only'),
      );
      expect(items.where((w) => w['name'] == 'Cheap Date'), isEmpty);
      expect(
        items.where((w) => w['name'] == 'Easy Money').length,
        greaterThan(1),
      );
      expect(items.where((w) => w['kind'] == 'lift').length, 10);
    },
  );
  test(
    'EU display changes grades not routing, personal lines split at gaps',
    () async {
      final a = await bakerPack();
      addTearDown(a.release);
      addTearDown(() {
        europeanGrades = false;
      });
      final w = a.ways.firstWhere((w) => w.name == 'Big Creek');
      expect(grade(w), 'Green');
      europeanGrades = true;
      expect(grade(w), 'Blue');
      expect(difficultyName(Difficulty.intermediate), 'Red');
      expect(Difficulty.intermediate.rank, 3);
      expect(grade(a.ways.firstWhere((w) => w.name == 'The Chute')), 'Black');
      final points = [
        for (final i in [0, 1, 2, 45, 46])
          TrackPoint(
            t: i * 1000,
            lat: a.lat,
            lon: a.lon + .0001 * i,
            alt: 1300,
          ),
      ];
      expect(gpsParts(a, points).map((q) => q.length), [3, 2]);
    },
  );
  test(
    'offline 3D parks, glades, private notes and local references',
    () async {
      final baker = await bakerPack();
      addTearDown(baker.release);
      final pack = await mountainData(
        baker,
        pins: [('My rock', baker.lat, baker.lon)],
      );
      final ways = pack['items'] as List;
      expect(
        ways.singleWhere((w) => w['kind'] == 'park')['name'],
        'The Sticks',
      );
      expect(ways.where((w) => w['kind'] == 'local').length, 25);
      expect(ways.singleWhere((w) => w['kind'] == 'pin')['name'], 'My rock');
      expect(pack['refs'], isNot(contains('The Sticks')));
      final notes = mountainNotes(baker, [
        {'lat': baker.lat, 'lon': baker.lon, 'tag': 'Drop', 'note': 'Demo'},
        {'lat': 0, 'lon': 0},
      ]);
      expect(notes.single['note'], 'Demo');
      int parks = 0, glades = 0;
      for (final r in await regions()) {
        final data = await mountainFeatures(
          Relief(r.lat, r.lon, r.width, 2, Float32List(4), [])..region = r,
        );
        for (final w in data) {
          if (w['kind'] == 'park') parks++;
          if (w['kind'] == 'glade') glades++;
          for (final p in w['p']) {
            if (p[0].abs() > r.width / 2 || p[1].abs() > r.width / 2) {
              fail('outside pack');
            }
          }
        }
      }
      expect(parks, 581);
      expect(glades, 1797);
    },
  );
  test('offline aliases point to existing lift and run objects', () async {
    final areas = await regions();
    expect(areas.where((r) => r.paper.isNotEmpty).length, 710);
    expect(areas.where((r) => r.otherNames.isNotEmpty).length, 40);
    for (final (name, alias, original) in [
      ('Crystal Mountain', 'REX', 'Rainier Express'),
      ('Alta Ski Area', 'Hi-T', 'High Traverse'),
      ('Winter Park Resort', 'Pioneer Express', 'Wild Spur Express'),
    ]) {
      final r = areas.firstWhere((r) => r.name == name);
      final a = r.national ? await nationalBase(r) : await atlasPack(r);
      final w = a.ways.firstWhere((w) => w.name == original);
      expect(r.trailName(w), contains(alias));
      final m = await mountainData(a);
      expect(
        (m['items'] as List).firstWhere((v) => v['id'] == w.id)['alias'],
        alias,
      );
      a.release();
    }
  });
  test('natural snow has neutral whites, green canopy and opaque terrain', () {
    final flat = Float32List.fromList([99, 99, 99, 99]);
    final plain = winterPixels(flat, 2, 100, 2, null);
    expect(plain[0], greaterThan(215));
    expect(plain[2] - plain[0], lessThan(15));
    expect(plain[3], 255);
    final rgb = Uint8List.fromList(
      List.filled(4, [20, 55, 25, 255]).expand((q) => q).toList(),
    );
    final trees = winterPixels(flat, 2, 100, 2, rgb);
    expect(trees[1], greaterThan(trees[2]));
    expect(trees[1], greaterThan(trees[0]));
    expect(trees[1], lessThan(155));
  });
  test('national atlas decodes, all features inside their cutout', () async {
    final list = await regions();
    expect(list.length, 721);
    expect(list.map((r) => r.cacheKey).toSet().length, list.length);
    expect(list.expand((r) => r.states).toSet().length, 49);
    int runs = 0, lifts = 0, zones = 0;
    for (final r in list.where((r) => r.national)) {
      final a = await nationalBase(r);
      expect(a.grid.length, r.side * r.side);
      expect(a.spacing, lessThanOrEqualTo(10.1));
      if (r.canada) {
        expect(canAddPhoto(r), false);
      }
      if (a.forest != null) {
        expect(a.forest!.length, 28921);
      }
      expect(
        a.grid.every((v) => v.isFinite && v >= -90 && v <= 5500),
        true,
        reason: r.name,
      );
      expect(a.ways.length, r.count);
      expect(a.zones.length, r.zoneCount);
      expect(a.ways.whereType<Lift>().length, r.liftCount, reason: r.name);
      expect(
        a.ways.every((w) {
          final c = w.coords;
          if (c.length < 4) return false;
          for (int j = 0; j < c.length; j += 2) {
            if (!a.inside(c[j], c[j + 1])) return false;
          }
          return true;
        }),
        true,
        reason: r.name,
      );
      expect(
        a.zones.every((z) => z.$2.every((p) => a.inside(p.$1, p.$2))),
        true,
      );
      runs += a.ways.whereType<Piste>().length;
      lifts += r.liftCount;
      zones += r.zoneCount;
    }
    expect([runs, lifts, zones], [28549, 4069, 1995]);
    expect(canAddPhoto(list.first), false);
    for (final entry in {
      'Vail': 'America/Denver',
      'Killington Resort': 'America/New_York',
      'Alyeska Resort': 'America/Anchorage',
      'Palisades Tahoe Olympic Valley': 'America/Los_Angeles',
    }.entries) {
      final r = list.firstWhere((r) => r.name == entry.key);
      expect(r.timeZone, entry.value);
    }
  });
  test('overlapping Utah packs use actual line positions', () async {
    final areas = await regions();
    final alta = areas.firstWhere((r) => r.name == 'Alta Ski Area'),
        snow = areas.firstWhere((r) => r.name == 'Snowbird');
    final a = await nationalBase(alta);
    final points = <TrackPoint>[];
    for (final w in a.ways) {
      final c = w.coords;
      for (int i = 0; i < c.length; i += 2) {
        if (snow.contains(c[i], c[i + 1])) {
          points.add(TrackPoint(t: i, lat: c[i], lon: c[i + 1], alt: 3000));
        }
      }
    }
    expect(points.length, greaterThan(10));
    expect(await matchRegion(points), alta);
  });
  test(
    'partial, canceled and corrupt layers do not hide the base map',
    () async {
      final dir = await Directory.systemTemp.createTemp('detail');
      addTearDown(() => dir.delete(recursive: true));
      final disk = DetailStore(dir);
      final r = (await regions()).firstWhere((r) => r.name == 'Vail');
      final client = CancelClient()..close();
      await disk.download(r, client, (_) => fail('Cancelled'));
      expect(disk.hasAny(r), false);
      await disk.save(r, 'air0', Uint8List(2000));
      await disk.save(r, 'height', Uint8List(33));
      expect(disk.hasAny(r), true);
      expect(disk.photoReady(r), false);
      final a = await enhance(await nationalBase(r), store: disk);
      addTearDown(a.release);
      expect(a.detailElevation, false);
      expect(a.n, r.side);
      expect(a.winter, isNotNull);
      expect(disk.heightReady(r), false);
      await disk.remove(r);
      expect(disk.hasAny(r), false);
    },
  );
  testWidgets('U.S. atlas filters by state, name, alias and saved status', (
    tester,
  ) async {
    shotPhone(tester);
    await makeShotApp(tester);
    await pumpShot(tester, const Atlas());
    await settleShot(tester);
    Future<void> query(String s) async {
      await tester.enterText(find.byType(TextField), s);
      await tester.pumpAndSettle();
    }

    await query('Whistler');
    expect(find.text('Whistler Blackcomb'), findsOneWidget);
    await query('Revelstoke');
    expect(find.text('Revelstoke Mountain Resort'), findsOneWidget);
    await query('PCMR');
    expect(find.text('Park City Mountain Resort'), findsOneWidget);
    await query('CO');
    expect(find.text('Vail'), findsOneWidget);
    expect(find.text('Park City Mountain Resort'), findsNothing);
    if (shotDir != null) await shot(tester, 'Colorado');
    await query('Killington');
    expect(find.text('Killington Resort'), findsOneWidget);
    await tester.tap(find.text('Saved detail'));
    await tester.pumpAndSettle();
    expect(find.text('Killington Resort'), findsNothing);
  });
  if (Platform.environment['HD_FIXTURES'] case final String root) {
    testWidgets(
      'real Vail imagery, float terrain, on-device rendering and removal',
      (tester) async {
        shotPhone(tester);
        await makeShotApp(tester);
        final r = (await tester.runAsync(regions))!
            .firstWhere((r) => r.name == 'Vail');
        final disk = DetailStore(Directory.systemTemp.createTempSync('hd'));
        DetailStore.testStore = disk;
        addTearDown(() {
          DetailStore.testStore = null;
          disk.dir.deleteSync(recursive: true);
        });
        final client = MockClient((request) async {
          final uri = request.url;
          final i = List.generate(4, (i) => photoRequest(r, i)).indexOf(uri);
          final file = i >= 0
              ? 'map$i'
              : uri == demRequest(r, 2001)
              ? 'dem2001'
              : 'missing';
          return http.Response.bytes(
            File('$root/$file').readAsBytesSync(),
            200,
          );
        });
        await tester.runAsync(() async {
          final heights = read3dep(
            File('$root/dem1025').readAsBytesSync(),
            1025,
            r.lat,
            r.lon,
            r.width,
          );
          await disk.download(r, client, debugPrint);
          expect(disk.photoReady(r), true);
          expect(disk.heightReady(r), true);
          final ha = Float32List.view(
            disk.file(r, 'height').readAsBytesSync().buffer,
          );
          expect(ha.length, 2001 * 2001);
          expect(
            (ha[ha.length ~/ 2] - heights[heights.length ~/ 2]).abs(),
            lessThan(3),
          );
          final base = await nationalBase(r);
          for (final y in [100, 1000, 1900]) {
            for (final x in [100, 1000, 1900]) {
              expect(
                (base.h(x / 2000, y / 2000) - ha[y * 2001 + x]).abs(),
                lessThan(40),
              );
            }
          }
        });
        await pumpShot(
          tester,
          DriftHub(day: 20261226, profile: DayProfile.empty, area: r),
        );
        for (int i = 0; i < 6 && find.text('HD').evaluate().isEmpty; i++) {
          await settleShot(tester);
        }
        expect(find.text('Aerial'), findsOneWidget);
        if (shotDir != null) await shot(tester, 'Vail');
        await tester.tap(find.widgetWithText(ActionChip, 'HD'));
        await tester.pumpAndSettle();
        expect(find.textContaining('4096 × 4096'), findsOneWidget);
        if (shotDir != null) await shot(tester, 'Detail');
        await tester.tap(find.text('Back to map'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Aerial'));
        await tester.pumpAndSettle();
        final target = find.byKey(const Key('terrain-gestures'));
        final center = tester.getCenter(target);
        final left = await tester.startGesture(
              center - const Offset(21, 0),
              pointer: 18,
            ),
            right = await tester.startGesture(
              center + const Offset(21, 0),
              pointer: 19,
            );
        for (int i = 1; i <= 9; i++) {
          final delta = Offset(21 + 16.0 * i, 4.0 * i);
          await left.moveTo(center - delta);
          await right.moveTo(center + delta);
          await tester.pump();
        }
        await left.up();
        await right.up();
        await tester.pumpAndSettle();
        if (shotDir != null) await shot(tester, 'VailAir');
        await tester.tap(find.text('Snow'));
        await tester.pumpAndSettle();
        if (shotDir != null) await shot(tester, 'VailSnow');
        await tester.tap(find.widgetWithText(ActionChip, 'HD'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove downloads'));
        for (
          int i = 0;
          i < 5 && find.text('Built-in map restored.').evaluate().isEmpty;
          i++
        ) {
          await settleShot(tester);
        }
        await tester.tap(find.text('Back to map'));
        await tester.pumpAndSettle();
        expect(find.text('Aerial'), findsNothing);
        expect(disk.hasAny(r), false);
        if (shotDir != null) await shot(tester, 'Base');
        expect(tester.takeException(), isNull);
      },
    );
  }
  test('all 15 offline packs, imagery, class masks and cliffs', () async {
    final areas = (await regions()).where((r) => !r.national);
    expect(areas.length, 15);
    for (final r in areas) {
      final a = await atlasPack(r);
      expect(a.grid.length, r.id == 0 ? 1201 * 1201 : 481 * 481);
      expect(a.aerial!.width, greaterThanOrEqualTo(900));
      expect(a.winter, isNotNull);
      expect(a.grid.every((h) => h > 50 && h < 3500), true);
      expect(a.woods(.5, .5), isA<bool>());
      expect(a.forest!.length, (481 * 481 + 7) ~/ 8);
      expect(a.forest!.any((v) => v > 0), true);
      expect(a.ways.whereType<Lift>(), isNotEmpty);
      expect(a.ways.whereType<Piste>(), isNotEmpty);
      expect(a.region!.id, r.id);
      addTearDown(a.release);
      if (r.id == 0) {
        expect(a.aerial!.width, 3840);
        expect(a.zones.first.$1, contains('Cliffs'));
        expect(
          a.cliffs.where((w) => w.any((q) => a.inside(q.$1, q.$2))),
          isNotEmpty,
        );
      }
    }
  });
  test('low g followed by landing, not sparse readings or a stopped phone', () {
    int? trial(bool active, int step) {
      final m = FlightMeter();
      for (int i = 0; i < 400; i += step) {
        m.sample(i, .27, active);
      }
      return m.sample(400, 2, active);
    }

    final flight = FlightMeter();
    for (int i = 0; i < 400; i += 20) {
      flight.sample(i, .3, true);
    }
    flight.sample(400, 1.1, true);
    expect(flight.sample(440, 1.91, true), 400);
    expect(flight.landed, 400);
    expect(trial(true, 20), 400);
    expect(trial(false, 20), isNull);
    expect(trial(true, 100), isNull);
  });
  test('Live marker requires recording, recent fix, in pack, accuracy', () {
    final a = pack();
    const fix = TrackPoint(
      t: 100,
      lat: bakerLat,
      lon: bakerLon,
      alt: 1275,
      accuracy: 7,
    );
    expect(gpsLabel(true, fix, a, 250), 'LIVE');
    expect(gpsLabel(false, fix, a, 250), isNot('LIVE'));
    expect(gpsLabel(true, fix, a, 10700), isNot('LIVE'));
    expect(gpsLabel(true, null, a, 10700), isNot('LIVE'));
    expect(
      gpsLabel(
        true,
        const TrackPoint(
          t: 100,
          lat: bakerLat,
          lon: bakerLon,
          alt: 1200,
          accuracy: 42,
        ),
        a,
        300,
      ),
      isNot('LIVE'),
    );
  });
  test('coverage cannot award unvisited trails', () {
    final c = covered(pack(), {});
    expect(c.$1, 0);
    expect(c.$2, greaterThan(5));
  });
  test('refuse missing ops dates or partial status tables', () {
    expect(() => bakerOps('OPEN'), throwsFormatException);
    final sample =
        '<span class="conditions-update_ops_show_date ">January 2, 2027</span><span class="conditions-reportdate ">January 1, 2027</span><span>Last Updated </span>4:20 PM</p>${List.generate(8, (i) => '<tr><span class="chair-num">${i + 1}</span><span class="sr-only">closed</span></tr>').join()}';
    expect(bakerOps(sample), contains('Chair 7    CLOSED'));
    final withSnow = bakerOps(
      '$sample<span class="conditions-stat_snow_24 unit-i">11<span></span></span><span class="conditions-conditions_slopes ">Corn</span>',
    );
    expect(withSnow, contains('24 hr 11″'));
    expect(withSnow, contains('Surface: Corn'));
    expect(withSnow, isNot(contains('48 hr')));
    expect(
      () => bakerOps(sample.substring(0, sample.lastIndexOf('<tr>'))),
      throwsFormatException,
    );
  });
  if (Platform.environment['REPORT_CHECK'] != null) {
    test('captured report and forecast', () async {
      for (final i in [1, 2, 4]) {
        final snapshot = operations(
          (await regions())[i],
          File('../ops$i').readAsStringSync(),
        );
        expect(snapshot, contains('Snapshot'));
      }
      expect(
        bakerOps(File('../bakerpage').readAsStringSync()),
        contains('Chair 7'),
      );
    });
  }
  testWidgets('replay studio, privacy and actual 9:16 frame generation', (
    tester,
  ) async {
    shotPhone(tester);
    await makeShotApp(tester);

    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });
    final d = demo();
    await pumpShot(tester, DriftHub(profile: d, day: 20261226));
    await settleShot(tester);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await tester.tap(find.byTooltip('Share replay'));
    await tester.pumpAndSettle();
    expect(find.text('Replay studio'), findsOneWidget);
    expect(find.text('Share 9:16 video'), findsOneWidget);
    if (shotDir != null) await shot(tester, 'Studio');
    await tester.tap(find.text('Hide map & place'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Stats and profile only'), findsOneWidget);
    final a = await tester.runAsync(bakerPack);
    final reel = Reel(a!, Playback(d), 0, d.points.length - 1, 3.14);
    await tester.runAsync(() async {
      final rgba = await reel.render(.35);
      expect(rgba.length, 720 * 1280 * 4);
      final png = await reel.render(.81, png: true, coral: true);
      expect(png[0], 137);
      if (shotDir != null) File('$shotDir/story.png').writeAsBytesSync(png);
    });
    if (Platform.environment['MOVIE_FRAMES'] case final String dest) {
      await tester.runAsync(() async {
        final f = File(dest).openSync(mode: FileMode.write);
        try {
          for (int i = 0; i < 360; i++) {
            final bytes = await reel.render(i / 359);
            f.writeFromSync(bytes);
          }
        } finally {
          f.closeSync();
        }
      });
    }
    reel.dispose();
    debugDefaultTargetPlatformOverride = null;
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    '3D live mode follows the active recording and stops showing a live pin on stop',
    (tester) async {
      shotPhone(tester);
      final t = (await makeShotApp(tester)).tracking;
      final pts = demo().points.take(480).toList();
      t
        ..rec = true
        ..spd = 9
        ..simulatedLive = const MotionClassifier().analyze(pts)
        ..lastFix = TrackPoint(
          t: DateTime.now().millisecondsSinceEpoch,
          lat: pts.last.lat,
          lon: pts.last.lon,
          alt: pts.last.alt,
          accuracy: 6,
          speed: 9,
        );
      await pumpShot(
        tester,
        DriftHub(profile: DayProfile.empty, day: 20261226, live: true),
      );
      await settleShot(tester);
      expect(find.textContaining('● LIVE'), findsOneWidget);
      if (shotDir != null) await shot(tester, 'Live');
      await tester.tap(find.byTooltip('Full screen'));
      await tester.pumpAndSettle();
      expect(find.textContaining('●  LIVE'), findsOneWidget);
      if (shotDir != null) await shot(tester, 'FullLive');
      await tester.tap(find.byTooltip('Map and tools'));
      await tester.pumpAndSettle();
      t
        ..rec = false
        ..poke();
      await tester.pump();
      expect(find.text('Recording stopped'), findsOneWidget);
      expect(find.textContaining('● LIVE'), findsNothing);
      MountainWeather.testClient = MockClient(
        (_) async => http.Response('', 503),
      );
      addTearDown(() => MountainWeather.testClient = null);
      await tester.tap(find.byTooltip('Snow and operations'));
      await settleShot(tester);
      expect(find.text('Resort snow report'), findsOneWidget);
      if (shotDir != null) await shot(tester, 'Snow');
      await pumpShot(tester, const Atlas());
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('map switching, forest, satellite and region list', (
    tester,
  ) async {
    shotPhone(tester);
    await makeShotApp(tester);
    await pumpShot(tester, const Atlas());
    await settleShot(tester);
    expect(find.text('Stevens Pass'), findsOneWidget);
    if (shotDir != null) await shot(tester, 'Atlas');
    await pumpShot(tester, DriftHub(profile: DayProfile.empty, day: 20261226));
    await settleShot(tester);
    await tester.ensureVisible(find.text('Aerial'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aerial'));
    await tester.pumpAndSettle();
    expect(find.textContaining('USDA NAIP'), findsOneWidget);
    if (shotDir != null) await shot(tester, 'Satellite');
    expect(tester.takeException(), isNull);
  });
  test('US signs and selection at rotated zoom on Baker', () {
    expect(difficultyName(Difficulty.easy), 'Green');
    expect(difficultyName(Difficulty.intermediate), 'Blue');
    expect(difficultyName(Difficulty.expert), 'Double black');
    final a = pack(),
        v = DriftView(
          a,
          1.22,
          .65,
          const Size(410, 600),
          zoom: 4.5,
          pan: const Offset(-56, 85),
        );
    final w = a.ways.firstWhere((w) => w.name == 'The Chute'), c = w.coords;
    final mid = (w.pointCount ~/ 2) * 2;
    final p = v.at(c[mid], c[mid + 1]);
    expect(v.pick(p, lifts: false)?.name, 'The Chute');
    expect(v.pick(p, lines: false, lifts: false), isNull);
    expect(simplify("Gabl’s"), simplify("Gabl's"));
  });
  testWidgets('pinch, rotate, tap and inspect a mapped run offline', (
    tester,
  ) async {
    shotPhone(tester);
    await makeShotApp(tester);
    await pumpShot(tester, DriftHub(day: 20261226, profile: DayProfile.empty));
    await settleShot(tester);
    final target = find.byKey(const Key('terrain-gestures'));
    final center = tester.getCenter(target);
    final left = await tester.startGesture(
      center - const Offset(25, 0),
      pointer: 11,
    );
    final right = await tester.startGesture(
      center + const Offset(25, 0),
      pointer: 12,
    );
    for (int j = 1; j <= 8; j++) {
      final delta = Offset(25 + j * 13, j * 5);
      await left.moveTo(center - delta);
      await right.moveTo(center + delta);
      await tester.pump();
    }
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    MountainPainter painter() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<MountainPainter>()
        .first;
    final v = painter().view;
    expect(v.zoom, greaterThan(2));
    expect((v.yaw - 3.1415926).abs(), greaterThan(.1));
    expect(painter().mode, Surface.snow);
    if (shotDir != null) await shot(tester, 'Daylight');
    await tester.tap(find.text('Aerial'));
    await tester.pumpAndSettle();
    if (shotDir != null) await shot(tester, 'Zoom');
    await tester.tap(find.byTooltip('Search trails'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'The Chute');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'The Chute').first);
    await tester.pumpAndSettle();
    final w = painter().chosen!;
    expect(w.name, 'The Chute');
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    final c = w.coords, j = w.pointCount ~/ 2 * 2;
    await tester.tapAt(
      tester.getTopLeft(target) + painter().view.at(c[j], c[j + 1]),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(painter().chosen?.name, 'The Chute');
    if (shotDir != null) await shot(tester, 'Selected');
    await tester.tap(find.text(painter().chosen!.name).first);
    await tester.pumpAndSettle();
    expect(find.text('Upper endpoint'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'private note persists at replay fix and is searchable on a new map',
    (tester) async {
      shotPhone(tester);
      await makeShotApp(tester);
      await pumpShot(tester, DriftHub(day: 20261226, profile: demo()));
      await settleShot(tester);
      await tester.tap(find.byTooltip('Log route moment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Side hit'));
      await tester.enterText(find.byType(TextField), 'Pillow by the trees');
      await tester.pumpAndSettle();
      if (shotDir != null) await shot(tester, 'Log');
      await tester.tap(find.text('Save on this phone'));
      await tester.pumpAndSettle();
      await pumpShot(tester, const SizedBox());
      await pumpShot(
        tester,
        DriftHub(day: 20261226, profile: DayProfile.empty),
      );
      await settleShot(tester);
      await tester.tap(find.byTooltip('Search trails'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Pillow');
      await tester.pumpAndSettle();
      expect(find.text('Side hit'), findsOneWidget);
      expect(find.textContaining('Pillow by'), findsOneWidget);
    },
  );
}
