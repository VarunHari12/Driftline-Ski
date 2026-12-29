import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skitracker/core/map_way.dart';
import 'package:skitracker/services/drift_relief.dart';
import 'package:skitracker/services/local_only.dart';
import 'package:skitracker/services/mountain.dart';
import 'package:skitracker/ui/map/directions.dart';
import 'package:skitracker/ui/map/route_action.dart';
import 'package:skitracker/ui/map_screen.dart';
import 'package:skitracker/ui/ski_map.dart';
import 'package:skitracker/ui/terrain_safety.dart';
import 'package:skitracker/ui/theme.dart';

import 'shots/support.dart';
import 'support/app_host.dart';
import 'support/piste_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(LocalOnly.install);
  test(
    'disputed locations absent from search, terrain, pins and comparison data',
    () async {
      final atlas = await regions();
      const cases = {
        0: ['Chicken Ridge', 'Willows', 'The Pillows', 'Gunner’s Ridge'],
        2: ['Tye Bowl Exit'],
        5: ['Edelweiss Bowl', 'Gunmount'],
      };
      for (final entry in cases.entries) {
        final r = atlas[entry.key];
        final a = await atlasPack(r, webOnly: true);
        try {
          final m = await mountainData(a);
          final names = <String>{
            ...r.searchableNames,
            ...r.references,
            ...r.local,
            for (final w in a.ways) w.name,
            for (final w in m['items']) w['name'],
            ...List<String>.from(m['refs']),
            for (final row in m['pitch']['lines'])
              ...List<String>.from(row.keys),
          };
          for (final name in entry.value) {
            expect(
              names.map((n) => n.toLowerCase()),
              isNot(contains(name.toLowerCase())),
            );
          }
          if (entry.key == 0) expect(names, contains('Gunsight'));
          if (entry.key == 5) expect(names, contains('Edelweiss'));
        } finally {
          a.release();
        }
      }
      for (final id in [386644175, 126251915, 127125250, 1075934953]) {
        final p = Piste(id: id, name: 'Earlier cache', coords: const []);
        expect(p.omitted, isTrue);
        expect(p.routable, isFalse);
      }
    },
  );
  testWidgets(
    'public edition cannot resume or generate guidance even from a saved destination',
    (t) async {
      shotPhone(t);
      final s = await makeShotApp(t);
      final index = fixtureWays();
      s.app.pistes.setRegionForTesting('fixture', index, fixtureBounds);
      const target = Destination(
        45.32,
        6.54,
        'Piste',
        kind: DestinationKind.piste,
      );
      await s.app.settings.setRouteResume(
        jsonEncode({
          ...target.toJson(),
          'at': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      final d = DirectionsController(s.app);
      addTearDown(d.dispose);
      expect(d.routingEnabled, isFalse);
      expect(d.resumeOffer, isNull);
      d.resume();
      d.pin(const LatLng(45.32, 6.54));
      d.goTo(target);
      d.directionsToWay(index.first);
      expect(d.directionsHome(), isFalse);
      expect(d.directionsToMeetup(), isFalse);
      expect(d.start(), contains('disabled'));
      expect(d.destination, isNull);
      expect(d.phase, DirectionsPhase.none);
      expect(d.route, isNull);
      final focus = ValueNotifier<String?>(null);
      addTearDown(focus.dispose);
      await t.pumpWidget(
        inApp(
          MaterialApp(
            theme: buildTheme(),
            home: Scaffold(
              body: MapScreen(focusMember: focus, directions: d),
            ),
          ),
        ),
      );
      for (int i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      expect(find.byTooltip('Where to?'), findsNothing);
      expect(t.widget<SkiMap>(find.byType(SkiMap)).onLongPress, isNull);
      await t.pumpWidget(
        inApp(
          MaterialApp(
            home: Scaffold(
              body: DirectionsScope(
                controller: d,
                child: RouteHereAction(way: index.first),
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('Directions'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'the license and known limitations are readable before opening the app',
    (t) async {
      shotPhone(t);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          builder: (_, child) => LaunchSafetyGate(child: child!),
          home: const Text('After notice'),
        ),
      );
      expect(find.textContaining('No warranty'), findsOneWidget);
      final open = find.text('Known issues & warranty limits');
      await t.ensureVisible(open);
      await t.pumpAndSettle();
      await t.tap(open);
      await t.pumpAndSettle();
      expect(find.textContaining('not a release'), findsOneWidget);
      expect(
        find.textContaining('16. Limitation of Liability.'),
        findsOneWidget,
      );
      expect(find.textContaining('17. Interpretation'), findsOneWidget);
      expect(find.text('After notice'), findsNothing);
    },
  );
  test('standalone map and native public entry are both guarded', () {
    final viewer = File('assets/baker/summit.html').readAsStringSync();
    expect(viewer, contains('const routingEnabled=false;'));
    expect(
      viewer,
      contains('function startPreview(liveMode){if(!routingEnabled)'),
    );
    expect(viewer, contains('function showRoute(data){if(!routingEnabled'));
    expect(
      File('lib/main.dart').readAsStringSync(),
      contains('LocalOnly.install();'),
    );
  });
}
