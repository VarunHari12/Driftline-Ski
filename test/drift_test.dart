import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skitracker/core/drift.dart';
import 'package:skitracker/core/day_profile.dart';
import 'package:skitracker/core/map_way.dart';
import 'package:skitracker/core/pistes.dart' show decodeWays;
import 'package:skitracker/core/motion_classifier.dart';
import 'package:skitracker/core/track_point.dart';
import 'package:skitracker/ui/drift/hub.dart';
import 'package:skitracker/ui/drift/scene.dart';
import 'package:skitracker/ui/drift/field.dart';

import 'shots/support.dart';

Relief pack() => Relief.baker(
  ByteData.sublistView(File('assets/baker/terrain.bin').readAsBytesSync()),
  decodeWays(File('assets/baker/ways.json').readAsStringSync()),
);
// Synthetic telemetry over the Baker map for tests. Never used for navigation.
DayProfile demo() {
  final pts = <TrackPoint>[];
  void leg(double x, double y, double z, int count) {
    final start = pts.lastOrNull;
    for (int i = 1; i <= count; i++) {
      final t = i / count;
      double mix(double? a, double b) => a == null ? b : a + (b - a) * t;
      pts.add(
        TrackPoint(
          t: 1798304400000 + pts.length * 1000,
          lat: mix(start?.lat, x),
          lon: mix(start?.lon, y),
          alt: mix(start?.alt, z),
          accuracy: 6,
          speed: count > 200 ? 2.7 : 9,
        ),
      );
    }
  }

  leg(48.85743, -121.66157, 1114, 1);
  leg(48.85429, -121.67555, 1510, 400);
  leg(48.855, -121.673, 1420, 25);
  leg(48.8547, -121.67, 1330, 24);
  leg(48.85743, -121.66157, 1114, 77);
  leg(48.85024, -121.66371, 1490, 300);
  leg(48.8535, -121.661, 1340, 45);
  leg(48.8578, -121.66006, 1116, 48);
  return DayProfile.of([const MotionClassifier().analyze(pts)]);
}

void main() {
  test('offline pack round-trips and includes all eight chairs plus tows', () {
    final a = pack();
    expect(a.ways.whereType<Lift>(), hasLength(10));
    expect(a.ways.whereType<Piste>(), hasLength(68));
    for (final w in a.ways) {
      for (int i = 0; i < w.coords.length; i += 2) {
        expect(a.inside(w.coords[i], w.coords[i + 1]), isTrue);
      }
    }
    expect(a.latitude(a.y(48.85)), closeTo(48.85, 1e-7));
    expect(a.lng(a.x(-121.662)), closeTo(-121.662, 1e-7));
    final chair = a.ways.firstWhere((w) => w.name == 'Chair 8').coords;
    expect(a.h(a.x(chair[1]), a.y(chair[0])), closeTo(1178, 45));
    expect(
      a.h(a.x(chair.last), a.y(chair[chair.length - 2])),
      closeTo(1550, 45),
    );
  });
  test(
    'replay time compressed, searchable and continuous only within recordings',
    () {
      final d = demo();
      expect(d.runs.length, 2);
      expect(d.lifts.length, 2);
      final p = Playback(d);
      expect(p.gaps, 0);
      expect(p.ticks.last, lessThan(450000));
      expect(p.visits(pack()), isNotEmpty);
      expect(p.visits(pack()).values.every((v) => v <= 2), isTrue);
      expect(p.csv().trim().split('\n').length, 5);
      expect(p.csv(), isNot(contains('-121.')));
      for (int i = 0; i < p.ticks.length; i++) {
        expect(p.at(p.ticks[i].toDouble()), i);
      }
      final both = Playback(
        DayProfile.of([
          const MotionClassifier().analyze(d.points.sublist(0, 100)),
          const MotionClassifier().analyze(d.points.sublist(130)),
        ]),
      );
      expect(both.gaps, 1);
    },
  );
  test('model uses supplied dates and handles missing snow total', () {
    expect(
      summary(
        '{"daily":{"time":["2026-12-26"],"snowfall_sum":[null],"temperature_2m_max":[26],"wind_gusts_10m_max":[17],"temperature_2m_min":[19]}}',
      ),
      contains('Sat 26'),
    );
  });
  test('terrain probe matches map coordinates after rotation, ignores sky', () {
    final a = pack();
    for (final tilt in [0.0, .55, .9]) {
      final v = DriftView(a, 1.23, tilt, const Size(400, 500));
      final hit = v.probe(v.point(.52, .52));
      expect(hit!.dx, closeTo(.52, .0001));
      expect(hit.dy, closeTo(.52, .0001));
      expect(v.probe(const Offset(200, -1000)), isNull);
    }
  });
  testWidgets(
    'small screen • day picker, journal round trip, tools and favorites',
    (tester) async {
      shotPhone(tester, size: const Size(375, 667));
      await makeShotApp(tester);
      await pumpShot(tester, DriftHub(day: 20261226, profile: demo()));
      await settleShot(tester);
      await tester.tap(find.text('Whole day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Run 1'));
      await tester.pumpAndSettle();
      expect(find.text('Run 1'), findsOneWidget);
      await tester.tap(find.byTooltip('Search trails'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save favorite').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Favorites'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Save favorite'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tools'));
      await tester.pumpAndSettle();
      expect(find.text('Export splits to CSV'), findsOneWidget);
      await tester.tap(find.text('Forecast, patrol & journal'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Powder'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('Powder'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save journal'),
        150,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.enterText(find.byType(TextField), 'Two laps');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save journal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save journal'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Field book'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(TextField),
        150,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Two laps',
      );
      expect(tester.takeException(), isNull);
    },
  );
  for (final replay in [false, true]) {
    testWidgets('offline 3D ${replay ? 'activity' : 'resort'}', (tester) async {
      shotPhone(tester);
      await makeShotApp(tester);
      await pumpShot(
        tester,
        DriftHub(day: 20261226, profile: replay ? demo() : DayProfile.empty),
      );
      await settleShot(tester);
      expect(
        find.text('Mt. Baker'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .toString(),
      );
      if (shotDir != null) await shot(tester, replay ? 'Replay' : 'Baker');
      if (!replay) {
        await tester.longPressAt(
          tester.getCenter(find.byKey(const Key('terrain-gestures'))),
        );
        await tester.pumpAndSettle();
        expect(find.text('TERRAIN SAMPLE'), findsOneWidget);
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('Slope °'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Slope °'));
      await tester.pumpAndSettle();
      if (shotDir != null && !replay) await shot(tester, 'Pitch');
      await tester.tap(find.byTooltip('Tilt map'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search trails'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'chair 8');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chair 8'));
      await tester.pumpAndSettle();
      expect(find.text('Chair 8'), findsOneWidget);
      if (replay) {
        await tester.tap(find.byTooltip('Play'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byTooltip('Pause'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Follow rider'));
        await tester.pumpAndSettle();
        final heat = find.widgetWithText(ChoiceChip, 'Lap heat');
        await tester.ensureVisible(heat);
        await tester.pumpAndSettle();
        await tester.tap(heat);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(heat).selected, isTrue);
      }
      await tester.tap(find.byTooltip('Field book'));
      await tester.pumpAndSettle();
      expect(find.text('Baker snow & lift report'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
