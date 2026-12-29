import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skitracker/services/ride_power.dart';
import 'package:skitracker/services/ride_sensors.dart';
import 'package:skitracker/services/drift_relief.dart';
import 'package:skitracker/services/detail_pack.dart';
import 'package:skitracker/services/mountain.dart';
import 'package:skitracker/services/recorder_link.dart';
import 'package:skitracker/ui/drift/atlas.dart';
import 'package:skitracker/ui/settings/ride_power_row.dart';
import 'package:skitracker/core/track_point.dart';
import 'package:skitracker/core/drift.dart';
import 'package:skitracker/core/operations.dart' show Board;

import 'shots/support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Idle maps wake at actual GPS and board expiry, not on a loop', () {
    final now = DateTime.utc(2026, 12, 28, 20), t = now.millisecondsSinceEpoch;
    expect(mapDeadline(now, null, null), isNull);
    expect(mapDeadline(now, t - 12000, null), isNull);
    expect(
      mapDeadline(now, t, null)!.inMilliseconds,
      inInclusiveRange(10001, 10010),
    );
    final b = Board(
      'wa0',
      'test',
      '',
      now,
      [],
      issued: now.subtract(const Duration(minutes: 14)),
    );
    expect(mapDeadline(now, null, b)!.inSeconds, 60);
    expect(mapDeadline(now, t - 5000, b)!.inSeconds, 5);
    expect(mapDeadline(now.add(const Duration(hours: 1)), t, b), isNull);
    final plan = Board('wa0', 'test', '', now, [], plan: 'Day plan');
    expect(mapDeadline(now, null, plan)!.inHours, 12);
  });
  test('Automatic 20% / 25% hysteresis, OS signal, missing or invalid sensor values', () {
    final p = RidePower();
    p.observe(21, false);
    expect(p.saving, isFalse);
    p.observe(20, false);
    expect(p.mapSaving, isTrue);
    p.observe(24, null);
    expect(p.saving, isTrue);
    p.observe(-1, null);
    expect(p.percent, 24);
    expect(p.saving, isTrue);
    p.observe(25, false);
    expect(p.saving, isFalse);
    p.observe(85, true);
    expect(p.saving, isTrue);
    p.observe(null, false);
    expect(p.saving, isFalse);
  });
  test(
    'Preferences persist, map override independent, explicit mode resets it',
    () async {
      SharedPreferences.setMockInitialValues({'drift.map.eco': true});
      final prefs = await SharedPreferences.getInstance();
      final p = RidePower()..restore(prefs);
      expect(p.mapSaving, isTrue);
      expect(p.saving, isFalse);
      await p.choose(RideMode.detail);
      p.observe(7, true);
      expect(p.saving, isFalse);
      expect(p.mapSaving, isFalse);
      await p.choose(RideMode.endurance);
      await p.mapChoice(false);
      final copy = RidePower()..restore(prefs);
      expect(copy.saving, isTrue);
      expect(copy.mapSaving, isFalse);
      await copy.choose(RideMode.endurance);
      expect(copy.mapSaving, isTrue);
    },
  );
  test(
    'Airtime is opt-in, speed and accuracy gated, half-rate in Endurance',
    () {
      int? gap(
        bool save, {
        bool enabled = true,
        bool riding = true,
        double v = 9,
        int age = 0,
        double acc = 8,
      }) => RideSensors.samplePeriod(
        enabled: enabled,
        recording: riding,
        saving: save,
        speed: v,
        ageMs: age,
        accuracy: acc,
      );
      for (final flag in [true, false]) {
        expect(gap(flag, enabled: false), isNull);
        expect(gap(flag, riding: false), isNull);
        expect(gap(flag, v: 1), isNull);
        expect(gap(flag, age: 8100), isNull);
        expect(gap(flag, acc: 25), isNull);
        final dt = gap(flag)!;
        expect(dt, flag ? 40 : 20);
        final meter = FlightMeter();
        for (int i = 1000; i < 1400; i += dt) {
          meter.sample(i, .1, true);
        }
        expect(meter.sample(1400, 2.5, true), 400);
      }
      expect(gap(true, v: 2.3), isNull);
      expect(gap(true, age: 4600), isNull);
    },
  );
  test(
    'Solo iPhone housekeeping cannot slow enabled lift warnings or groups',
    () {
      for (final lift in [false, true]) {
        for (final group in [false, true]) {
          expect(
            LocalRecorderLink.heartbeat(lift: lift, group: group).inSeconds,
            lift || group ? 5 : 30,
          );
        }
      }
    },
  );
  test('Map transfer preserves quoted and multilingual text across arbitrary boundaries', () async {
    final data = {
      'value': "\n🗻浮雪 ';\\\"</script>\u2028\u2029",
      'items': [1, true, null],
    };
    for (int n = 2; n < 25; n++) {
      final literals = bridgeStrings(data, limit: n);
      for (final s in literals) {
        expect(utf8.decode(utf8.encode(s)), s);
        expect(s.contains('\u2028'), false);
      }
      expect(jsonDecode(literals.map(jsonDecode).join()), data);
    }
    expect(base64Decode(packGrid(Float32List.fromList([12.2, -1, 7000]))), [
      61,
      0,
      251,
      255,
      255,
      127,
    ]);
  });
  test('Baker detailed-only load, exact grid transfer, deferred textures and recovery', () async {
    final dir = await Directory.systemTemp.createTemp();
    DetailStore.testStore = DetailStore(dir);
    addTearDown(() {
      DetailStore.testStore = null;
      dir.deleteSync(recursive: true);
    });
    final a = await atlasPack((await regions()).first, webOnly: true);
    addTearDown(a.release);
    expect(a.aerial, isNull);
    expect(a.winter, isNull);
    expect(a.n, 1201);
    final data = await mountainData(a);
    expect(data['texture'], startsWith('data:image/webp;base64,'));
    final payload = await bridgePayload(data), raw = jsonEncode(data);
    expect(payload.map(jsonDecode).join(), raw);
    final old = base64Encode(utf8.encode(raw));
    final bytes = payload.fold(0, (v, s) => v + utf8.encode(s).length);
    expect(bytes, lessThan(old.length * .8));
    debugPrint(
      'BAKER transport strings (bytes): ${old.length} => $bytes, ${(old.length / 384000).ceil()} => ${payload.length} chunks',
    );
    await loadNativeTextures(a);
    final image = a.aerial;
    expect(image?.width, 3840);
    expect(a.winter?.width, 2304);
    await loadNativeTextures(a);
    expect(identical(image, a.aerial), isTrue);
  });
  test('Directory: indexed lookup preserves aliases, accents and hint ordering across packs', () async {
    final all = await regions();
    final index = await compute(buildResortIndex, all);
    expect(index.length, 721);
    final terms = [
      'gun',
      'sight',
      'panface',
      'glade',
      'école',
      'couloir',
      'tree',
      'chair',
      'absolutelymissing',
    ].map(simplify).toList();
    final watch = Stopwatch()..start();
    final before = [
      for (final q in terms)
        for (final r in all)
          r.searchableNames
              .where((s) => simplify(s).contains(q))
              .take(2)
              .toList(),
    ];
    final baseline = watch.elapsedMicroseconds;
    watch.reset();
    final after = [
      for (final q in terms)
        for (final r in all) index[r.id].matches(q),
    ];
    final us = watch.elapsedMicroseconds;
    watch.stop();
    expect(after, before);
    debugPrint(
      'DIRECTORY ${terms.length} name scans, microseconds before $baseline, after $us (warm index, no widget work)',
    );
  });
  test('Incremental GPS snapshots match original 650-point line including gaps and restart', () {
    final a = Relief(48, -121, 9500, 2, Float32List(4), []);
    final stream = TrailDelta();
    final all = List.generate(
      1800,
      (i) => TrackPoint(
        t: 100000 + i * 1000 + i ~/ 800 * 15000,
        lat: 48 + i * .000001,
        lon: i % 348 == 0 ? -81 : -121 + i * .000004,
        alt: 1130,
        accuracy: i % 401 == 0 ? 52 : 10,
        breakBefore: i % 207 == 0,
      ),
    );
    final tail = <List<num>?>[];
    int old = 0, fresh = 0;
    for (final size in [for (int i = 3; i <= 1800; i += 3) i, 0, 5, 709]) {
      final fixes = all.sublist(0, size);
      final msg = stream.packet(a, fixes);
      if (msg['reset']) tail.clear();
      tail.addAll(msg['tail']);
      if (tail.length > 650) tail.removeRange(0, tail.length - 650);
      final parts = <List<List<num>>>[];
      var part = <List<num>>[];
      for (final q in tail) {
        if (q == null || q.length == 3) {
          if (part.length > 1) parts.add(part);
          part = [];
        }
        if (q != null) part.add(q.sublist(0, 2));
      }
      if (part.length > 1) parts.add(part);
      final ref = gpsParts(a, fixes.skip((size - 650).clamp(0, size)));
      expect(parts, ref);
      old += jsonEncode({'parts': ref}).length;
      fresh += jsonEncode(msg).length;
    }
    expect(fresh, lessThan(old ~/ 20));
    debugPrint('GPS geometry bytes $old => $fresh');
  });
  testWidgets('Phone power controls choose the global profile', (t) async {
    shotPhone(t, size: const Size(390, 844));
    await makeShotApp(t);
    SharedPreferences.setMockInitialValues({});
    final p = RidePower.shared;
    p.observe(64, false);
    await pumpShot(t, const Scaffold(body: SafeArea(child: PowerSheet())));
    await t.pumpAndSettle();
    await t.tap(find.text('Endurance'));
    await t.pumpAndSettle();
    expect(p.saving, isTrue);
    if (shotDir != null) await shot(t, 'Endurance');
    await t.tap(find.text('Full detail'));
    await t.pumpAndSettle();
    expect(p.saving, isFalse);
  });
}
