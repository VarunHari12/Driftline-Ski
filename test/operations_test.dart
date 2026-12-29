import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skitracker/core/operations.dart';
import 'package:skitracker/core/ops_directory.dart';
import 'package:skitracker/core/report_adapters.dart';
import 'package:skitracker/core/track_point.dart';
import 'package:skitracker/services/access_inventory.dart';
import 'package:skitracker/services/drift_relief.dart';
import 'package:skitracker/services/mountain_route.dart';
import 'package:skitracker/services/operations_service.dart';
import 'package:skitracker/ui/drift/status.dart';

import 'shots/support.dart';
import 'support/lift_notifier.dart';

class Notice extends FakeLiftNotifier {
  final alerts = <String>[];
  @override
  Future<void> opening(String title, String body) async {
    alerts.add('$title: $body');
  }

  @override
  Future<void> cancelOpening() async {}
}

final time = DateTime.utc(2026, 12, 27, 19);
Board snap(DateTime at, String state, {String plan = '', bool relay = false}) =>
    Board(
      'wa2',
      'Example',
      '',
      at,
      [const OpRow('Lift', 'Summit', 'Open'), OpRow('Run', 'Couloir', state)],
      plan: plan,
      relay: relay,
    );
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'each pack has its own inventory; site links, coverage and roles',
    () async {
      final list = await regions();
      final keys = list.map((r) => r.cacheKey).toSet();
      expect(
        keys,
        containsAll({
          ...opsDirectory.keys,
          ...officialBoards,
          ...countsDirectory.keys,
        }),
      );
      for (final r in list) {
        final rows = await inventory(r);
        expect(rows, isNotEmpty, reason: r.name);
        expect(rows.every((v) => v.state != 'Open'), isTrue);
        expect(forecastLink(r), startsWith('https://'));
        final sources = await sourceLinks(r);
        if (officialBoards.contains(r.cacheKey)) {
          expect(sources.containsKey('report'), isTrue, reason: r.name);
        }
        for (final value in sources.values) {
          final u = Uri.parse(value);
          expect(u.scheme, 'https');
          expect(u.host, isNotEmpty);
        }
      }
      final baker = await inventory(list.first);
      expect(baker.firstWhere((x) => x.name == 'Canyon Zone').state, 'Patrol');
      expect(baker.firstWhere((x) => x.name == 'Gunners Zone').state, 'Patrol');
      expect(opsDirectory['ee8d8abdc5'], 'brighton');
      expect(opsDirectory['af8c7b3564'], 'tremblant');
      expect(opsDirectory['ef08864205'], 'sunshine-village');
    },
  );
  test('plan, stale, missing, duplicate and patrol-only terrain never signal openings', () {
    final h = OpeningHistory();
    final star = {'Run:couloir'};
    expect(
      h.record(snap(time, 'Open', plan: 'tomorrow'), time, star, alerts: true),
      isEmpty,
    );
    expect(
      h.record(snap(time, 'Open'), time.add(liveAge), star, alerts: true),
      isEmpty,
    );
    expect(h.record(snap(time, 'Unknown'), time, star, alerts: true), isEmpty);
    final t = time.add(const Duration(minutes: 1));
    expect(h.record(snap(t, 'Open'), t, star, alerts: true), isEmpty);
    final unique = uniqueRows(birdKey, [
      const OpRow('Zone', 'Pipeline Couloir', 'Open'),
      const OpRow('Run', 'Twin', 'Closed'),
      const OpRow('Run', 'twin', 'Open'),
    ]);
    expect(unique.single.state, 'Unknown');
    expect(opState('Opening soon'), 'Unknown');
    expect(opState('live'), 'Unknown');
    expect(opState(null), 'Unknown');
  });
  test('local share of sampled days; uncommon only at ten prior days and at most 20%', () {
    for (final (n, seen, expected) in [
      (9, 0, false),
      (10, 2, true),
      (10, 3, false),
      (30, 1, true),
    ]) {
      var h = OpeningHistory();
      for (int d = 0; d < n; d++) {
        final at = time.subtract(Duration(days: n - d));
        h.record(snap(at, d < seen ? 'Open' : 'Closed'), at, {}, alerts: false);
        h = OpeningHistory(jsonEncode(h.data));
      }
      expect(h.sample('Run:couloir', OpeningHistory.day(time)), (seen, n));
      expect(
        h.record(snap(time, 'Open'), time, {}, alerts: true).isNotEmpty,
        expected,
      );
      final again = time.add(const Duration(minutes: 5));
      expect(h.record(snap(again, 'Open'), again, {}, alerts: true), isEmpty);
      expect((h.data['days'] as Map).length, lessThanOrEqualTo(30));
    }
  });
  test(
    'starred transition, not first open; suppress repeated same-day notices',
    () {
      final h = OpeningHistory();
      final star = {'Run:couloir'};
      for (final (i, state) in [
        'Open',
        'Closed',
        'Open',
        'Hold',
        'Open',
      ].indexed) {
        final at = time.add(Duration(minutes: 5 * i));
        final out = h.record(snap(at, state), at, star, alerts: true);
        expect(out.isNotEmpty, i == 2);
      }
    },
  );
  test(
    'NWS only active actual avalanche bulletins, expiry, never a danger score',
    () {
      final raw = jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          for (final (event, status) in [
            ('Avalanche Warning', 'Actual'),
            ('Avalanche Watch', 'Test'),
            ('Winter Weather Advisory', 'Actual'),
          ])
            {
              'properties': {
                'event': event,
                'status': status,
                'effective': time.toIso8601String(),
                'expires': time.add(const Duration(hours: 1)).toIso8601String(),
              },
            },
        ],
      });
      final a = NwsBulletins.parse(raw, time);
      expect(a.active(time).single, contains('Avalanche Warning'));
      expect(a.active(time.add(const Duration(hours: 1))), isEmpty);
      expect(() => NwsBulletins.parse('{}', time), throwsFormatException);
    },
  );
  test('explicit table states only, no roads, guesses or totals treated as named access', () async {
    final list = await regions();
    final r = list.firstWhere((v) => reportFormats[v.cacheKey] == 'table');
    const mock = [
      OpRow('Lift', 'Woods', 'Unreported'),
      OpRow('Run', 'Alpine', 'Unreported'),
    ];
    final b = parseReport(
      r,
      '',
      '<tr><td>Woods</td><td>Closed</td></tr><tr><td>Alpine</td><td>Open</td></tr><tr><td>Highway 50</td><td>Open</td></tr>',
      time,
      mock,
    );
    expect(b.rows.length, 2);
    expect(b.exclusions(time), {'Lift:woods'});
    expect(b.exclusions(time.add(liveAge)), isEmpty);
    expect(
      () => parseReport(
        r,
        '',
        '<tr><td>Woods</td><td>Open</td><td>Closed</td></tr>',
        time,
        mock,
      ),
      throwsFormatException,
    );
    final area = list.firstWhere(
      (r) => countsDirectory.containsKey(r.cacheKey),
    );
    final raw = jsonEncode({
      'success': true,
      'data': {
        'resort': {'slug': countsDirectory[area.cacheKey]},
        'conditions': {
          'reportDate': time.toIso8601String(),
          'lastUpdated': time.toIso8601String(),
          'operations': {'openLifts': 0, 'totalLifts': 2},
        },
      },
    });
    expect(DayCounts.parse(area, raw, time).totals, '0/2 lifts');
    expect(
      () => DayCounts.parse(area, raw, time.add(const Duration(days: 8))),
      throwsFormatException,
    );
  });
  test(
    'third-party source must match resort and carry reliable times',
    () async {
      final r = (await regions())[1];
      String body(String slug, bool stale) => jsonEncode({
        'resort': {'id': slug},
        'lifts': {
          'state': 'reported',
          'as_of': time.toIso8601String(),
          'stale': stale,
          'age_s': 45,
          'items': [
            {'name': 'Chair 1', 'status': 'closed'},
          ],
          'source': {'name': 'Example', 'url': 'https://example.org'},
        },
      });
      final data = body(opsDirectory[r.cacheKey]!, false);
      final b = parseRelay(r, data, time);
      expect(b.relay, true);
      expect(b.exclusions(time), isEmpty);
      expect(
        () => parseRelay(r, body('other', false), time),
        throwsFormatException,
      );
      expect(
        () => parseRelay(r, body(opsDirectory[r.cacheKey]!, true), time),
        throwsFormatException,
      );
      expect(() => parseRelay(r, '{}', time), throwsA(anything));
    },
  );
  test('planner skips Baker controlled names and exact matched non-operating chair', () async {
    final r = (await regions()).first, a = await atlasPack(r);
    final request = mountainRequest(
      a,
      0,
      0,
      1,
      1,
      false,
      blocked: const {'Lift:chair 7'},
    );
    expect(
      request.ways.where(
        (w) => ['Chair 7', 'The Canyon', 'Gunners Bowl'].contains(w.name),
      ),
      isEmpty,
    );
    expect(request.ways.any((w) => w.name == 'Chair 8'), true);
  });
  testWidgets(
    'recording scope, permission, real atlas match, notification, cache and network failure',
    (t) async {
      final env = await makeShotApp(t);
      final list = (await t.runAsync(() => regions()))!;
      final r = list[2];
      final note = Notice();
      var at = time;
      String state = 'Closed';
      bool bad = false;
      final paths = <String>[];
      final service = OperationsService(
        env.tracking,
        note,
        now: () => at,
        client: MockClient((req) async {
          paths.add(req.url.toString());
          final src = {
            'resort': {'id': 'stevens'},
            'lifts': {
              'state': 'reported',
              'stale': false,
              'age_s': 0,
              'as_of': at.toIso8601String(),
              'source': {'name': 'Stevens Pass', 'url': 'https://www.stevenspass.com/'},
              'items': [
                {'name': 'Chair A', 'status': state},
                {'name': 'Chair B', 'status': 'Open'},
              ],
            },
          };
          return http.Response(
            jsonEncode(src),
            bad ? 503 : 200,
            headers: {'date': HttpDate.format(at)},
          );
        }),
      );
      addTearDown(service.dispose);
      expect(await service.arm(list.first, true), false);
      note.permitted = false;
      expect(await service.arm(r, true, any: true), false);
      note.permitted = true;
      expect(await service.arm(r, true, any: true), true);
      expect(service.watching(r.cacheKey), true);
      await service.star(r.cacheKey, 'Lift:chair a');
      final land = (await t.runAsync(() => atlasPack(r)))!;
      final c = land.ways.first.coords;
      void fix() => env.tracking.lastFix = TrackPoint(
        t: at.millisecondsSinceEpoch,
        lat: c[0],
        lon: c[1],
        alt: 1500,
        accuracy: 6,
      );
      fix();
      expect(await service.onsite(r), false);
      env.tracking.rec = true;
      expect(await t.runAsync(() => service.onsite(r)), true);
      expect(await service.onsite(list.first), false);
      await t.runAsync(() => service.refresh(r));
      expect(service.errors, isEmpty);
      expect(note.alerts, isEmpty);
      at = at.add(const Duration(minutes: 5));
      expect(await service.onsite(r), false);
      fix();
      state = 'Open';
      await t.runAsync(() => service.refresh(r));
      expect(note.alerts.single, contains('Chair A'));
      expect(paths.toSet().length, 1);
      expect(paths.first, contains('status.live'));
      expect(paths.first, isNot(contains('${c[0]}')));
      service.boards.clear();
      await service.restore(r.cacheKey);
      expect(service.activeBoard(r.cacheKey)!.rows.first.state, 'Open');
      at = at.add(const Duration(minutes: 5));
      bad = true;
      await t.runAsync(() => service.refresh(r));
      expect(service.activeBoard(r.cacheKey), isNull);
      expect(service.boards[r.cacheKey], isNotNull);
      expect(note.alerts.length, 1);
      await service.arm(r, false);
      expect(service.watch, isNull);
    },
  );
  testWidgets(
    'no feed still has searchable access and regional avalanche page',
    (t) async {
      shotPhone(t, size: const Size(335, 720));
      await makeShotApp(t);
      final list = (await t.runAsync(() => regions()))!;
      await t.runAsync(() async {
        await sourceLinks(list.first);
        await inventory(list.first);
      });
      await pumpShot(t, StatusScreen(list.first));
      await settleShot(t);
      expect(find.byType(TextField), findsOneWidget);
      await t.enterText(find.byType(TextField), 'canyon');
      await t.pumpAndSettle();
      await t.drag(find.byType(CustomScrollView), const Offset(0, -345));
      await t.pumpAndSettle();
      expect(find.text('Canyon Zone'), findsOneWidget);
      await t.tap(find.text('Avalanche'));
      await t.pumpAndSettle();
      expect(find.textContaining('West Slopes North'), findsOneWidget);
      await pumpShot(t, const SizedBox());
    },
  );
}
