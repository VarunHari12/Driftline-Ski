import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skitracker/core/pistes.dart';
import 'package:skitracker/core/ski_route.dart';
import 'package:skitracker/ui/friends/places.dart';
import 'package:skitracker/ui/map/destination.dart';
import 'package:skitracker/ui/onboarding/onboarding_gate.dart';
import 'package:skitracker/ui/onboarding/onboarding_screen.dart';
import 'package:skitracker/ui/terrain_safety.dart';
import 'package:skitracker/ui/theme.dart';

import 'support/app_host.dart';
import 'support/fake_phone.dart';
import 'support/settings_app.dart';

void main() {
  Future<void> press(WidgetTester t, String label) async {
    final button = find.text(label);
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
  }

  Widget launch(Widget home) => MaterialApp(
    theme: buildTheme(),
    builder: (_, child) => LaunchSafetyGate(child: child!),
    home: home,
  );

  for (final returning in [true, false]) {
    testWidgets('warning before onboarding or home: returning=$returning', (
      t,
    ) async {
      usePhoneSize(t);
      await makeTestApp(t, prefs: {'onboardingSeen': returning});
      usePhone(fakePhone());
      await t.pumpWidget(
        inApp(
          launch(const OnboardingGate(child: Scaffold(body: Text('Home')))),
        ),
      );
      expect(find.textContaining('Do not use Driftline'), findsOneWidget);
      expect(find.byType(OnboardingGate), findsNothing);
      expect(find.text('Home'), findsNothing);
      await press(t, 'I understand');
      expect(find.text('Home'), returning ? findsOneWidget : findsNothing);
      expect(
        find.byType(OnboardingScreen),
        returning ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('resume does not interrupt; a cold start always warns again', (
    t,
  ) async {
    usePhoneSize(t, size: const Size(320, 490), textScale: 2);
    Widget root() => launch(const Scaffold(body: Text('Recorder')));
    await t.pumpWidget(root());
    await press(t, 'I understand');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(root());
    expect(find.text('Recorder'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(root());
    expect(find.text('Recorder'), findsNothing);
    expect(find.text('I understand'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a new risk review every time; cancel and back never authorize', (
    t,
  ) async {
    usePhoneSize(t, size: const Size(550, 320), textScale: 1.7);
    final decisions = <bool>[];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                decisions.add(await reviewTerrain(ctx, 'Gunsight'));
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await press(t, 'Open');
    expect(find.text('Gunsight'), findsOneWidget);
    expect(
      find.textContaining('transceiver, shovel and probe'),
      findsOneWidget,
    );
    expect(find.textContaining('partner'), findsWidgets);
    expect(find.textContaining('exit'), findsWidgets);
    await t.tap(find.byTooltip('Cancel'));
    await t.pumpAndSettle();
    await press(t, 'Open');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await press(t, 'Open');
    await press(t, 'I understand · View only');
    await press(t, 'Open');
    expect(find.text('TERRAIN WARNING'), findsOneWidget);
    expect(decisions, [false, false, true]);
    expect(t.takeException(), isNull);
  });

  test('warning hit targets are not GPS labels, destinations, meetups or graph edges', () {
    const pts = [48.8, -121.6, 48.801, -121.601];
    const trail = Piste(
      id: -1,
      name: 'Pine',
      coords: pts,
      difficulty: Difficulty.advanced,
    );
    for (final w in [
      const Piste(id: -2, name: 'Local', coords: pts, explicitLocal: true),
      const Piste(
        id: -3,
        name: 'Closed',
        coords: pts,
        explicitRestricted: true,
      ),
      const Piste(
        id: -4,
        name: 'Ridge',
        coords: pts,
        difficulty: Difficulty.freeride,
      ),
      for (final n in [
        'The Canyon',
        'Gunners Bowl',
        'Hemispheres',
        'Backcountry gate',
        'Out-of-bounds',
        'Hors-piste',
        'Pipeline Couloir',
      ])
        trail.copyWith(name: n),
    ]) {
      final index = PisteIndex([w]);
      expect(
        index.nearest(48.8, -121.6, MapWayKind.piste, includeReferences: true),
        w,
      );
      expect(index.nearest(48.8, -121.6, MapWayKind.piste), isNull);
      expect(destinationOf(w, index: index), isNull);
      expect(namedPlaces(index), isEmpty);
      expect(SkiGraph([w, trail]).ways, [trail]);
    }
    expect(destinationOf(trail, index: null), isNotNull);
    expect(trail.copyWith(name: 'The Canyon').difficulty, Difficulty.advanced);
  });

  test('noGuide atlas ids stay excluded even without a loaded region', () {
    for (final file in ['atlas', 'usa']) {
      final areas = jsonDecode(
        File('assets/baker/$file.json').readAsStringSync(),
      ) as List;
      for (final area in areas) {
        for (final id in area['noGuideIds'] ?? []) {
          expect(
            Piste(id: id, name: 'No guidance', coords: const []).routable,
            isFalse,
            reason: '$id',
          );
        }
      }
    }
  });
}
