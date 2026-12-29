// Synthetic resort data and attributed weather samples. No network.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skitracker/core/mountain_report.dart';
import 'package:skitracker/core/motion_classifier.dart';
import 'package:skitracker/core/snow_directory.dart';
import 'package:skitracker/core/strava_file.dart';
import 'package:skitracker/services/access_inventory.dart';
import 'package:skitracker/services/drift_relief.dart';
import 'package:skitracker/services/kit.dart';
import 'package:skitracker/services/mountain_weather.dart';
import 'package:skitracker/ui/design/activity.dart';
import 'package:skitracker/ui/drift/conditions.dart';
import 'package:skitracker/ui/drift/inspect3d.dart';

import 'shots/support.dart';

final at = DateTime.utc(2026, 12, 27, 18, 16);
String fx(String n) => File('test/fixtures/snow/$n').readAsStringSync();

/// Baker through the real URLs the phone would use.
http.Client baker(List<Uri> log, {Set<String> down = const {}}) => MockClient((r) async {
  log.add(r.url);
  final h = r.url.host;
  if (down.contains(h) || down.contains('all')) return http.Response('', 503);
  final name = switch (h) {
    'api.open-meteo.com' => 'om_baker',
    'www.mtbaker.us' => 'baker',
    'api.weather.gov' => 'st_${r.url.pathSegments[1]}',
    'wcc.sc.egov.usda.gov' => 'sn_baker',
    _ => '',
  };
  return name.isEmpty
      ? http.Response('', 404)
      : http.Response.bytes(File('test/fixtures/snow/$name').readAsBytesSync(), 200);
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Locker.worn.value = SkiKit();
  });

  group('posted', () {
    test('Baker report keeps the words and time as published', () {
      final p = bakerSnow(fx('baker'), at, 'x');
      expect(p.surface, 'Powder/packed powder');
      expect(p.issued, DateTime.utc(2026, 12, 27, 15, 48));
      expect(p.snow['new']! / 2.54, closeTo(7, .01));
      expect(p.snow['24']! / 2.54, closeTo(14, .01));
      expect(p.snow['48']! / 2.54, closeTo(21, .01));
      expect(p.depths['Pan Dome']! / 2.54, closeTo(112, .01));
      expect(p.old(at), false);
      expect(p.old(at.add(const Duration(days: 2))), true);
      expect(SnowPost.read(jsonDecode(jsonEncode(p))).toJson(), p.toJson());
      expect(surfaceMeaning(p.surface), contains('already packed'));
      expect(() => bakerSnow('<html></html>', at, 'x'), throwsFormatException);
    });
    test('relay totals and dated reports', () {
      final r = relaySnow(fx('sl_snowbird'), at);
      expect(r.source, contains('status.live'));
      expect(r.surface, isEmpty);
      expect(r.snow, isNotEmpty);
      final i = datedSnow('vail', fx('iu_vail'), at);
      expect(i.issued, isNotNull);
      expect(i.source, 'iSkiUphill');
      expect(surfaceMeaning('Powder / Groomed'), contains('ungroomed'));
    });
    test('labels only, never loose words or glossaries', () {
      SnowPost p(String s, {bool b = false}) => labelledSnow('R', s, at, 'x', before: b);
      expect(p('<b>Snow Conditions</b>: <i>Packed Powder, Machine Groomed</i>').surface, 'Packed Powder, Machine Groomed');
      expect(p('<i>Loose Granular</i> Surface', b: true).surface, 'Loose Granular');
      for (final s in ['Surface: x', 'Come ski our powder today', '<script>surface: "powder"</script>', '']) {
        expect(() => p(s), throwsFormatException);
      }
    });
    test('printed zones', () {
      expect(postedTime('December 27, 2026 at 5:30 AM MST'), DateTime.utc(2026, 12, 27, 12, 30));
      expect(postedTime('July 4, 2026 12:05 PM', zone: 'PT'), DateTime.utc(2026, 7, 4, 19, 5));
      expect(postedTime('December 27, 2026 5:30 AM'), isNull);
    });
  });

  test('stations: units, quality, wrong station and missing values', () {
    final s = nwsReading(['MTB42', 'MT BAKER HEATHER', 1283, .5], fx('st_MTB42'));
    expect(s.tempC, isNotNull);
    expect(s.name, 'Mt Baker Heather');
    expect(StationReading.read(jsonDecode(jsonEncode(s.toJson()))).toJson(), s.toJson());
    final bad = jsonDecode(fx('st_MTB42'));
    bad['properties']['temperature'] = {'unitCode': 'wmoUnit:degC', 'value': 4, 'qualityControl': 'X'};
    bad['properties']['windSpeed'] = {'unitCode': 'wmoUnit:m_s-1', 'value': 10, 'qualityControl': 'V'};
    final b = nwsReading(['a', 'A', 1, 1], jsonEncode(bad));
    expect(b.tempC, isNull);
    expect(b.windKmh, 36);
    final c = canadaReading(['WHISTLER - NESTERS', 'Whistler', 659, 2], fx('st_WHISTLER_-_NESTERS'));
    expect(c.tempC, isNotNull);
    expect(() => canadaReading(['OTHER', 'x', 1, 1], fx('st_WHISTLER_-_NESTERS')), throwsFormatException);
    final n = snotelReading(['909:WA:SNTL', 'Wells Creek', 1231, 9.2, -8.0], fx('sn_baker'));
    expect(n.depthCm, greaterThan(20));
    expect(at.difference(n.time).inHours.abs(), lessThan(6));
  });

  test('every mountain can request weather and every source key is real', () async {
    final all = await regions();
    expect(all.length, 721);
    final keys = {for (final r in all) r.cacheKey};
    for (final r in all) {
      final p = weatherPlace(r);
      expect(p.lat.abs() <= 90 && p.topElevationM >= p.baseElevationM, true, reason: r.name);
    }
    for (final m in [snowRelayExtra, snowDatedExtra, surfaceLabels]) {
      for (final k in m.keys) {
        expect(keys, contains(k));
      }
    }
    final st = jsonDecode(File('assets/baker/stations.json').readAsStringSync()) as Map;
    expect(keys.containsAll(st.keys.cast<String>()), true);
    for (final r in all.where((r) => surfaceLabels.containsKey(r.cacheKey))) {
      expect((await sourceLinks(r))['report'], startsWith('http'), reason: r.name);
    }
  });

  test('Baker loads, sends fixed places only, saves and survives a dead signal', () async {
    final r = (await regions()).first, log = <Uri>[];
    final w = MountainWeather(r, client: baker(log), now: () => at);
    await w.open();
    expect(w.failed, isEmpty);
    expect(w.typed!.surface, 'Powder/packed powder');
    expect(w.local, isNotNull);
    expect(w.stations.length, greaterThan(1));
    expect(w.forecast!.covers(at), true);
    final om = log.firstWhere((u) => u.host == 'api.open-meteo.com');
    expect(om.queryParameters['latitude'], matches(RegExp(r'^48\.\d{1,2},48\.\d{1,2}$')));
    // A recent copy opens without asking again.
    final n = log.length;
    final again = MountainWeather(r, client: baker(log), now: () => at.add(const Duration(minutes: 5)));
    await again.open();
    expect(log.length, n);
    expect(again.typed!.surface, 'Powder/packed powder');
    // Later without signal: old values stay and are called old.
    final late = at.add(const Duration(days: 2));
    final off = MountainWeather(r, client: baker(log, down: {'all'}), now: () => late);
    await off.open();
    expect(off.failed, containsAll(['forecast', 'report', 'stations']));
    expect(off.forecast, isNotNull);
    expect(off.typed!.old(late), true);
    expect(off.local, isNull);
    // Another mountain never borrows them.
    final other = MountainWeather((await regions())[1], client: baker(log, down: {'all'}), now: () => at);
    await other.open();
    expect(other.forecast, isNull);
    expect(other.posts, isEmpty);
    // Settings switch.
    final m = log.length;
    final quiet = MountainWeather((await regions())[2], client: baker(log), now: () => at);
    await quiet.open(auto: false);
    expect(log.length, m);
  });

  test('a cached page counts its age; an unreadable one is not a dead signal', () async {
    final r = (await regions()).firstWhere((r) => surfaceLabels[r.cacheKey] == false);
    http.Client page(String body, int age) => MockClient(
      (q) async => q.url.host.contains('iskiuphill') || q.url.host == 'status.live'
          ? http.Response('{}', 200)
          : http.Response(body, 200, headers: {'age': '$age'}),
    );
    final w = MountainWeather(r, client: page('Snow conditions: Packed powder', 7200), now: () => at);
    await w.refresh();
    expect(at.difference(w.typed!.checked).inHours, 2);
    final n = MountainWeather(r, client: page('nothing here', 0), now: () => at);
    await n.refresh();
    expect(n.typed, isNull);
    expect(n.failed, isNot(contains('report')));
  });

  test('keeps six mountains', () async {
    for (final r in (await regions()).take(8)) {
      final w = MountainWeather(r, client: baker([]), now: () => at);
      await w.refresh();
    }
    final p = await SharedPreferences.getInstance();
    expect(p.getKeys().where((k) => k.startsWith('drift.wx1.')).length, 6);
  });

  for (final size in const [Size(320, 640), Size(393, 852), Size(852, 393)]) {
    testWidgets('weather page at $size', (t) async {
      shotPhone(t, size: size);
      await makeShotApp(t);
      final r = (await t.runAsync(regions))!.first;
      final w = MountainWeather(r, client: baker([]), now: () => at);
      await t.runAsync(w.open);
      await pumpShot(t, Conditions(r, service: w));
      await t.pumpAndSettle();
      expect(find.text('MEASURED'), findsWidgets);
      for (final s in ['Powder/packed powder', 'Likely off-piste snow', 'Next 36 hours', 'Snow outlook', 'Stations nearby']) {
        await t.scrollUntilVisible(find.text(s), 160, scrollable: find.byType(Scrollable).first);
        expect(find.text(s), findsOneWidget);
      }
      await t.tap(find.text('°F · in'));
      await t.pumpAndSettle();
      expect(find.text('°C · cm'), findsOneWidget);
      expect(t.takeException(), isNull);
      await pumpShot(t, const SizedBox());
    });
  }
  testWidgets('no data says so and does not invent a snow type', (t) async {
    shotPhone(t);
    await makeShotApp(t);
    final r = (await t.runAsync(regions))!.first;
    final w = MountainWeather(r, client: baker([], down: {'all'}), now: () => at);
    await t.runAsync(w.open);
    await pumpShot(t, Conditions(r, service: w));
    await t.pumpAndSettle();
    expect(find.textContaining('No posted snow type'), findsOneWidget);
    expect(find.textContaining('could not be downloaded'), findsOneWidget);
    expect(find.text('POSTED'), findsNothing);
    await pumpShot(t, const SizedBox());
  });

  test('old saved looks stay on skis; sport words follow the locker', () {
    final old = SkiKit().json()..removeWhere((k, _) => const {'ride', 'goofy', 'boardLength', 'sandals'}.contains(k));
    final k = SkiKit.read(old);
    expect([k.board, k.goofy, k.sandals, k.boardLength], [false, false, false, 1.0]);
    expect(activityText(Activity.skiing), 'Skiing');
    Locker.worn.value = SkiKit()..board = true;
    expect(activityText(Activity.skiing), 'Riding');
    expect(activityIcon(Activity.skiing), Icons.snowboarding);
    expect(SkiKit.read(jsonDecode(jsonEncode(Locker.worn.value.json()))).board, true);
    expect(StravaSport.snowboard.apiName, 'Snowboard');
  });
  testWidgets('switching to a snowboard in the locker', (t) async {
    shotPhone(t, size: const Size(320, 700));
    await makeShotApp(t);
    await pumpShot(t, const RiderLocker());
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Snowboarder'));
    await t.pump(const Duration(milliseconds: 300));
    expect(Locker.worn.value.board, false, reason: 'draft until saved');
    await t.tap(find.text('Save'));
    await t.pump(const Duration(milliseconds: 300));
    expect(Locker.worn.value.board, true);
    expect(t.takeException(), isNull);
    await pumpShot(t, const SizedBox());
  });
}
