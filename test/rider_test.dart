import 'package:skitracker/ui/drift/action_clip.dart';
import 'package:skitracker/ui/drift/ride_data.dart';
import 'package:skitracker/ui/settings/lift_alerts.dart';
import 'package:skitracker/services/kit.dart';
import 'package:skitracker/services/replay_style.dart';
import 'package:skitracker/core/run_metrics.dart';

import 'dart:io';

import 'package:skitracker/core/track_point.dart';

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:skitracker/ui/drift/inspect3d.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skitracker/ui/drift/skier3d.dart';
import 'package:skitracker/ui/drift/scene.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skitracker/ui/drift/hub.dart';
import 'package:skitracker/ui/drift/rider.dart';
import 'package:skitracker/core/drift.dart';
import 'package:skitracker/core/day_profile.dart';
import 'package:skitracker/core/motion_classifier.dart';

import 'drift_test.dart' show demo, pack;
import 'shots/support.dart';

import 'package:skitracker/services/drift_relief.dart';
import 'package:skitracker/ui/drift/pov_world.dart';
import 'package:skitracker/ui/drift/pov_path.dart';

// Demo-only winding telemetry to exercise banking, approach and speed colors.
DayProfile carveExample(Relief a) {
  final pts = <TrackPoint>[];
  for (int i = 0; i <= 96; i++) {
    final t = i * .25;
    final along = t * 10.0 + 1.8 * t * t / 10;
    final cross = 4.8 * math.sin(t * .95);
    final x = .5 + (-772.73 + .921 * along + .39 * cross) / a.width;
    final y = .5 + (134.70 - .39 * along + .921 * cross) / a.width;
    pts.add(
      TrackPoint(
        t: 1798304400000 + i * 250,
        lat: a.latitude(y),
        lon: a.lng(x),
        alt: a.h(x, y),
        accuracy: 4,
        speed: math.sqrt(
          math.pow(10 + t * .36, 2) + math.pow(4.56 * math.cos(t * .95), 2),
        ),
      ),
    );
  }
  return DayProfile.of([const MotionClassifier().analyze(pts)]);
}

DayProfile pausedDay() {
  final original = demo();
  final points = <TrackPoint>[];
  final i = original.rangeOf(original.runs.first)!.start + 47;
  for (final (j, q) in original.points.indexed) {
    points.add(
      TrackPoint(
        t: q.t + (j > i ? 38000 : 0),
        lat: q.lat,
        lon: q.lon,
        alt: q.alt,
        accuracy: q.accuracy,
        speed: q.speed,
      ),
    );
    if (j == i) {
      for (int k = 1; k <= 38; k++) {
        points.add(
          TrackPoint(
            t: q.t + 1000 * k,
            lat: q.lat,
            lon: q.lon,
            alt: q.alt,
            speed: 0,
            accuracy: 6,
          ),
        );
      }
    }
  }
  return DayProfile.of([const MotionClassifier().analyze(points)]);
}

void main() {
  test('one POV per lift across runs, stops, breaks, poor fixes and the last descent', () async {
    final a = await bakerPack();
    addTearDown(a.release);
    const start = 1798304400000;
    final p = [
      for (int i = 0; i <= 200; i++)
        TrackPoint(
          t: start + i * 1000 + (i >= 60 ? 15000 : 0),
          lat: a.lat,
          lon: a.lon + (.0001 * i),
          alt: 1500 - i * 2.0,
          accuracy: i == 85 ? 60 : 5,
          breakBefore: i == 78,
          speed: 8,
        ),
    ];
    Segment leg(int lo, int hi, SegmentType type, [String? name]) => Segment(
      startIndex: lo,
      endIndex: hi,
      type: type,
      startTime: p[lo].t,
      endTime: p[hi].t,
      name: name,
    );
    final d = DayProfile.of([
      TrackAnalysis(
        points: p,
        altitude: p.map((v) => v.alt).toList(),
        speed: List.filled(201, 8.0),
        segments: [
          leg(0, 20, SegmentType.lift, 'Chair 5'),
          leg(20, 52, SegmentType.run),
          leg(52, 55, SegmentType.idle),
          leg(55, 101, SegmentType.run),
          leg(101, 111, SegmentType.idle),
          leg(111, 138, SegmentType.lift, 'Chair 7'),
          leg(138, 200, SegmentType.run),
        ],
        stats: DayStats.empty,
        config: const ClassifierConfig(),
      ),
    ]);
    final c = Playback(d);
    final laps = PovLap.forDay(c);
    expect(laps.length, 2);
    final q = laps.first;
    expect(q.name, 'Run 1 · Chair 5');
    expect(q.first, 20);
    expect(q.last, 101);
    expect(q.elapsedMs, 96000);
    expect(q.playMs, 79000);
    expect(q.parts, [(20, 59), (60, 77), (78, 101)]);
    expect(laps.last.first, 138);
    expect(laps.last.last, 200);
    expect(PovLap.at(laps, 82), 0);
    expect(PovLap.at(laps, 122), 1);
    final l = LinePath.lap(
      a,
      c,
      q,
      notes: [
        {'lat': p[95].lat, 'lon': p[95].lon, 't': p[95].t, 'tag': 'End note'},
      ],
      flights: ['${p[95].t + 500}:500'],
    );
    expect(l.duration, 79);
    final clip=ClipClock.of(l);
    expect(clip.gps(46),isNull);
    expect(clip.gps(90),closeTo(73,.01));
    expect(clip.wall(73),closeTo(90,.01));
    final captions=clipCaptions(l,clip,0,96000);
    expect(captions,contains('00:01:30,000'));
    expect(captions,isNot(contains('00:00:46,000')));
    expect(captions,contains('mph'));
    expect(clipTime(3672456),'01:01:12,456');
    expect(l.cuts.length, 2);
    expect(l.events.singleWhere((e) => e.personal).time, 73);
    expect(l.events.singleWhere((e) => e.air > 0).time, 73);
    expect(l.events.where((e) => e.label == 'GPS gap skipped'), hasLength(2));
    expect(l.events.where((e)=>e.label=='Estimated motion'),hasLength(1));
    expect(l.points, isNot(contains(l.xy(p[85].lat,p[85].lon))));
    expect(l.eye(63).point.dx, closeTo(l.xy(p[85].lat,p[85].lon).dx,0.01));
    expect(c.day.points[85].accuracy,60);
    expect(l.eye(0).point, l.xy(p[20].lat, p[20].lon));
    expect(l.eye(l.duration).point, l.xy(p[101].lat, p[101].lon));
    for (final j in l.cuts) {
      final t = l.times[j];
      expect(l.position(t - .00005), l.points[j - 1]);
      expect(l.position(t), l.points[j]);
      expect(l.samePiece(t - .05, t), isFalse);
    }
    expect(rideData(l, {})['cuts'], [40, 58]);
    expect(c.day.points, hasLength(201));
    expect(d.runs, hasLength(3));
  });
  test(
    'full POV exports cover the full timeline, clips still use the playhead',
    () {
      for (final fps in [30, 60]) {
        final plan = PovMovie.full(135.5, fps);
        expect(plan.frames, 135.5 * fps);
        expect(plan.sample(0), 0);
        expect(plan.sample(plan.frames - 1), closeTo(135.5 - 1 / fps, .0001));
        final clip = PovMovie.highlight(135.5, 132, fps);
        expect(clip.frames, 12 * fps);
        expect(clip.start, 123.5);
        expect(PovMovie.full(8, fps).frames, 8 * fps);
      }
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();
  test('A mid-run stop counts for elapsed and not moving', () {
    final d = pausedDay();
    final run = d.runs.first;
    final stats = RunMetrics(Playback(d), run);
    expect(stats.still, greaterThanOrEqualTo(30000));
    expect(stats.elapsed, run.durationMs);
    expect(stats.elapsed, stats.still + run.movingMs);
    expect(stats.elapsed, greaterThan(150000));
    expect(stats.elapsed, lessThan(190000));
  });
  testWidgets('Lift buffer, elapsed and recorded pace', (tester) async {
    shotPhone(tester);
    final sample = await makeShotApp(tester);
    await pumpShot(
      tester,
      const Scaffold(
        body: SafeArea(child: SingleChildScrollView(child: LiftAlertsGroup())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('+15 s'));
    await tester.pumpAndSettle();
    expect(sample.app.settings.liftBuffer, 15);
    expect(find.textContaining('Aim for 45 s'), findsOneWidget);
    if (shotDir != null) await shot(tester, 'Alert');
    final d = pausedDay();
    await pumpShot(
      tester,
      DriftHub(
        day: 20261226,
        profile: d,
        selected: d.runs.first,
        immersive: true,
      ),
    );
    await settleShot(tester);
    expect(find.text('1×'), findsOneWidget);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byTooltip('Pause'));
    await tester.pumpAndSettle();
    expect(find.textContaining('0:05'), findsWidgets);
    await tester.tap(find.byTooltip('Replay tools'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run lab'));
    await tester.pumpAndSettle();
    expect(find.text('Non-moving'), findsOneWidget);
    if (shotDir != null) await shot(tester, 'Paused');
    expect(tester.takeException(), isNull);
  });

  test('Rider kit settings are bounded and drafts independent', () {
    final k = SkiKit.read({
      'size': 22,
      'cut': 19,
      'length': .07,
      'colors': [23],
    });
    expect(k.size, 1.55);
    expect(SkiKit().markerFactor,.48);
    expect(SkiKit.read({'scalePreset':0}).markerFactor,.25);
    expect(SkiKit.read({'scalePreset':2}).markerFactor,.82);
    expect(k.length, .8);
    expect(k.colors.length, 10);
    final l = k.copy();
    l.colors[0] = 7;
    expect(l.colors[0], isNot(k.colors[0]));
    expect(SkiKit.read(l.json()).json(), l.json());
  });
  test('Run lab elapsed uses original fixes and excludes weak intervals', () {
    final d = demo(), clock = Playback(d, realTime: true);
    expect(clock.ticks.last, d.endTime - d.startTime);
    expect(clock.ticks.last, greaterThan(Playback(d).ticks.last));
    final r = RunMetrics(clock, d.runs.first);
    expect(r.elapsed, r.run.durationMs);
    expect(r.valid, r.elapsed);
    expect(r.precision, 6);
    expect(r.cadence, 1000);
    expect(r.times.reduce((a, b) => a + b), r.valid);
    expect(r.rolling, isNotNull);
    expect(r.rolling!, lessThanOrEqualTo(r.run.maxSpeed + .01));
    expect(r.at(r.elapsed), r.last);
    expect(r.at(0), r.first);
    final pts = [...d.points];
    final j = r.first + 8;
    final p = pts[j];
    pts[j] = TrackPoint(
      t: p.t,
      lat: p.lat,
      lon: p.lon,
      alt: p.alt,
      speed: p.speed,
      accuracy: 35,
    );
    final weak = DayProfile.of([const MotionClassifier().analyze(pts)]);
    final u = RunMetrics(Playback(weak), weak.runs.first);
    expect(u.weak, 1);
    expect(u.elapsed - u.valid, 2000);
  });
  testWidgets('Rider kit save, looks, run lab, light and ghost', (
    tester,
  ) async {
    shotPhone(tester);
    await makeShotApp(tester);
    await pumpShot(
      tester,
      DriftHub(profile: demo(), day: 20261226, immersive: true),
    );
    await settleShot(tester);
    addTearDown(() {
      Locker.worn.value = SkiKit();
      Locker.slots = List.filled(3, null);
    });
    Future<void> tap(Finder f) async {
      await tester.tap(f.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 200));
    }

    Future<void> hit(String t) => tap(find.text(t));
    Future<void> snap(String t) async {
      if (shotDir != null) await shot(tester, t);
      expect(tester.takeException(), isNull);
    }

    await tap(find.byTooltip('Replay tools'));
    await hit('Rider locker');
    await tap(find.byTooltip('Toggle movement'));
    await hit('Aurora');
    await hit('Rider');
    await hit('Small');
    await hit('Woman');
    await tester.drag(find.byType(Slider).first, const Offset(30, 0));
    await tester.pumpAndSettle();
    await snap('Fit');
    await tester.drag(find.byType(ListView).last,const Offset(0,-280));await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Braids'));
    await tester.pumpAndSettle();
    await hit('Braids');
    await hit('Gear');
    await tester.ensureVisible(find.text('Scarf'));
    await tester.pumpAndSettle();
    await hit('Helmet camera');
    await hit('Scarf');
    await snap('Gear');
    await hit('Outfit');
    await snap('Locker');
    if (shotDir != null) {
      await tap(find.widgetWithText(ChoiceChip, 'Yuzu'));
      await hit('Blocks');
      await snap('Yuzu');
      await hit('Alpine');
      await hit('Aurora');
    }
    await tap(find.byTooltip('Spin around'));
    await snap('Hair');
    await hit('Saved');
    await hit('Store');
    await hit('Save');
    await settleShot(tester);
    expect(Locker.worn.value.cam, isTrue);
    expect(Locker.worn.value.scarf, isTrue);
    expect(Locker.worn.value.size, greaterThan(1));
    expect(Locker.worn.value.hair, 2);
    expect(Locker.worn.value.scalePreset,0);
    await Locker.load();
    expect(Locker.worn.value.colors, outfits['Aurora']);
    expect(Locker.slots.first!.identity, 1);
    await tap(find.byTooltip('Replay tools'));
    await hit('Midnight');
    await hit('Comet trail');
    await hit('Loop selection');
    await snap('Tools');
    await hit('Run lab');
    await snap('Metrics');
    await hit('Compare');
    await tap(find.textContaining('Run 2  ·'));
    await tester.tapAt(tester.getCenter(find.byKey(const Key('metric-chart'))));
    await tester.pumpAndSettle();
    await hit('Elevation');
    await snap('Compare');
    await tester.ensureVisible(find.text('Start here'));
    await tester.pumpAndSettle();
    await hit('Start here');
    await snap('Trim');
    await hit('Reset');
    await tester.drag(find.byType(ListView).last, const Offset(0, -660));
    await tester.pumpAndSettle();
    await snap('Detail');
    await tester.drag(find.byType(ListView).last, const Offset(0, 1050));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Replay with ghost at 1×'));
    await tester.pumpAndSettle();
    await hit('Replay with ghost at 1×');
    await tester.pumpAndSettle();
    expect(find.text('1×'), findsOneWidget);
    final strip = find.byKey(const ValueKey('ride-time'));
    await tester.tapAt(tester.getCenter(strip));
    await tester.pumpAndSettle();
    await snap('Ghost');
    await tap(find.byTooltip('Replay tools'));
    await hit('Dusk');
    await hit('Chase');
    await tester.pumpAndSettle();
    await snap('Chase');
    await tap(find.byTooltip('Change imagery'));
    await tester.pumpAndSettle();
    MountainPainter surface() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<MountainPainter>()
        .first;
    expect(surface().mode, Surface.satellite);
    await snap('TrueAir');
    await tap(find.byTooltip('Replay tools'));
    await hit('Natural');
    await tester.tapAt(const Offset(12, 30));
    await tester.pumpAndSettle();
    expect(surface().mode, Surface.snow);
    await snap('Fresh');
    await tap(find.byTooltip('Play'));
    await tester.pump(const Duration(milliseconds: 250));
    await tap(find.byTooltip('Pause'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test(
    'POV uses a continuous descent, the actual fix, and time-matched events',
    () async {
      final a = await bakerPack();
      addTearDown(a.release);
      final clock = Playback(demo());
      final cuts = LinePath.sections(clock, 0, clock.last);
      expect(cuts.length, greaterThanOrEqualTo(2));
      final (lo, hi, name) = cuts.first;
      final p = clock.day.points[lo + 10];
      final l = LinePath(
        a,
        clock,
        lo,
        hi,
        name,
        notes: [
          {'lat': p.lat, 'lon': p.lon, 't': p.t, 'tag': 'Drop'},
          {'lat': 0, 'lon': 0, 't': p.t, 'tag': 'Wrong'},
        ],
        flights: ['${p.t + 500}:500', '123:300'],
      );
      expect(l.events.where((e) => e.personal).single.label, 'Drop');
      expect(l.events.where((e) => e.air > 0).length, 1);
      expect(l.eye(l.times[10] + .25).lift, greaterThan(0));
      expect(l.eye(l.times[10]).point, l.xy(p.lat, p.lon));
      expect(l.eye(l.duration).point, l.points.last);
      expect(l.events.any((e) => e.label.contains('Peak')), true);
      // A nearby mapped feature is not evidence of a jump.
      a.cliffs = [
        [(p.lat, p.lon), (p.lat + .00003, p.lon)],
      ];
      final cliff = LinePath(a, clock, lo, hi, name);
      expect(cliff.events.any((e) => e.label == 'Mapped cliff nearby'), true);
      expect(cliff.events.any((e) => e.air > 0), false);
      expect(cliff.eye(10).lift, 0);
      expect(l.active(10, private: false)?.personal, isFalse);
      clock.jump[lo + 20] = true;
      expect(
        LinePath.sections(
          clock,
          lo,
          hi,
        ).every((r) => r.$2 < lo + 20 || r.$1 >= lo + 20),
        true,
      );
    },
  );
  for (final landscape in [false, true]) {
    testWidgets('POV controls and navigation on a recorded run ($landscape)', (
      tester,
    ) async {
      shotPhone(
        tester,
        size: landscape ? const Size(780, 360) : const Size(390, 844),
      );
      await makeShotApp(tester);
      await pumpShot(
        tester,
        DriftHub(day: 20261226, profile: demo(), immersive: true),
      );
      await settleShot(tester);
      expect(find.text('POV'), findsOneWidget);
      expect(find.text('Camera'), findsOneWidget);
      if (shotDir != null && !landscape) await shot(tester,'Replay');
      await tester.tap(find.text('Camera'));
      await tester.pumpAndSettle();
      expect(find.text('Camera replay'),findsOneWidget);
      await tester.pageBack();await tester.pumpAndSettle();
      await tester.tap(find.text('POV'));
      await tester.pump();
      await settleShot(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pov-view')), findsOneWidget);
      expect(tester.widget<Slider>(find.byType(Slider)).value, 0);
      await tester.tap(find.byTooltip('Play POV'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 11));
      await tester.tap(find.byTooltip('Pause POV'));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(find.byType(Slider)).value, closeTo(11, .1));
      if (shotDir != null) await shot(tester, landscape ? 'Wide' : 'Eyes');
      await tester.tap(find.byTooltip('Action camera'));
      await tester.pumpAndSettle();
      expect(find.text('Camera replay'), findsOneWidget);
      if (shotDir != null && !landscape) await shot(tester, 'Clip');
      await tester.pageBack();await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Run moments'));
      await tester.pumpAndSettle();
      expect(find.text('Run moments'), findsOneWidget);
      if (shotDir != null && !landscape) await shot(tester, 'Moments');
      await tester.tap(find.textContaining('Peak ·').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Level camera'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Speed line'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Run 1').first);
      await tester.pumpAndSettle();
      expect(find.text('Full runs'), findsOneWidget);
      await tester.tap(find.textContaining('Run 2').first);
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 0);
      await tester.tap(find.byTooltip('Share POV'));
      await tester.pumpAndSettle();
      expect(find.text('Share current frame'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Exit POV'));
      await tester.pumpAndSettle();
      expect(find.text('POV'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('POV transmits one relative clip without the journal or original recording date', () async {
    final a = await bakerPack();
    addTearDown(a.release);
    final day = carveExample(a);
    final c = Playback(day);
    final (lo, hi, name) = LinePath.sections(c, 0, c.last).first;
    final point = day.points[lo + 40];
    final l = LinePath(
      a,
      c,
      lo,
      hi,
      name,
      flights: ['${point.t + 630}:630'],
      notes: [
        {
          't': point.t,
          'tag': 'Private tag',
          'note': 'hidden',
          'lat': point.lat,
          'lon': point.lon,
        },
      ],
    );
    final packet = rideData(l, {'play': false});
    expect(l.events.any((e) => e.personal), isTrue);
    expect(packet.toString(), isNot(contains('hidden')));
    expect(packet.toString(), isNot(contains(point.t.toString())));
    final values = packet['fix'] as List;
    expect(values.first[0], 0);
    expect(values.last[0], l.duration);
    expect(values[40][0], 10);
    expect(values.first[1], closeTo(-772.73, .01));
    expect(values.first[2], closeTo(134.7, .01));
    expect(packet['air'], [
      [10.0, .63],
    ]);
    expect(values[40][4], l.elev[40]);
  });
  if (Platform.environment['POV_DIR'] case final String root) {
    test('render POV offline from Mt Baker DEM', () async {
      await loadShotFonts();
      final a = await bakerPack();
      addTearDown(a.release);
      final world = PovWorld(a);
      await world.prepare();
      addTearDown(world.dispose);
      final clock = Playback(
        Platform.environment['CARVE'] != null ? carveExample(a) : demo(),
      );
      int k = 0;
      for (final (lo, hi, name) in LinePath.sections(clock, 0, clock.last)) {
        final p = clock
            .day
            .points[lo + (Platform.environment['CARVE'] != null ? 40 : 10)];
        final line = LinePath(
          a,
          clock,
          lo,
          hi,
          name,
          flights: ['${p.t + 630}:630'],
        );
        debugPrint(
          'RUN $lo $hi $name ${line.duration} ${line.events.map((e) => e.label)}',
        );
        if (Platform.environment['POV_MOVIE'] != null && k == 0) {
          final f = File('$root/demo.rgba').openWrite();
          for (int i = 0; i < 360; i++) {
            final frame = PovFrame(world, line, 3 + i / 30, film: true);
            f.add(await frame.pixels());
            if (i % 30 == 0) {
              await f.flush();
              debugPrint('frame $i');
            }
          }
          await f.close();
        } else {
          for (int j = 0; j < 7; j++) {
            final frame = PovFrame(
              world,
              line,
              j == 0 ? 10.32 : line.duration * j / 7,
              film: true,
            );
            File('$root/view$k-$j.png')
                .writeAsBytesSync(await frame.pixels(png: true));
          }
        }
        k++;
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  }

  if (Platform.environment['MODEL_PREVIEW'] case final String file) {
    testWidgets('deterministic orbit using the same model-preview painter', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final sink = File(file).openSync(mode: FileMode.write);
        try {
          const size = Size(720, 840);
          for (int j = 0; j < 216; j++) {
            final rec = ui.PictureRecorder();
            final c = Canvas(rec);
            c.drawRect(
              Offset.zero & size,
              Paint()
                ..shader = const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xff101f32),
                    Color(0xff305471),
                    Color(0xff172d45),
                  ],
                ).createShader(Offset.zero & size),
            );
            final time = j / 216, angle = 2 * math.pi * time;
            InspectionPainter(
              SkiPose(
                azimuth: 1.02 + angle,
                elevation: .27 + .15 * math.sin(angle),
                phase: angle * 3,
                speed: 11,
              ),
            ).paint(c, size);
            final pic = rec.endRecording();
            final image = await pic.toImage(720, 840);
            pic.dispose();
            final pixels = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            image.dispose();
            sink.writeFromSync(pixels!.buffer.asUint8List());
          }
        } finally {
          sink.closeSync();
        }
      });
    });
  }

  test('never glide through a GPS gap', () {
    final points = demo().points;
    final c = Playback(
      DayProfile.of([
        const MotionClassifier().analyze(points.take(100).toList()),
        const MotionClassifier().analyze(points.sublist(130)),
      ]),
    );
    final i = c.jump.indexOf(true) - 1;
    expect(i, greaterThan(0));
    expect(fractionAt(c, i, c.last, (c.ticks[i] + c.ticks[i + 1]) / 2), 0);
    expect(
      fractionAt(c, i - 1, c.last, (c.ticks[i] + c.ticks[i - 1]) / 2),
      closeTo(.5, .001),
    );
  });
  test('3D skier changes stance, rotates with map and stays in the same recorded location', () {
    final ski = demo(), clock = Playback(ski);
    final run = ski.rangeOf(ski.runs.first)!,
        lift = ski.rangeOf(ski.lifts.first)!;
    final p = pack(),
        v = DriftView(p, .1, .9, const Size(390, 844)),
        w = DriftView(p, .8, .9, const Size(390, 844));
    SkiPose pose(DriftView view, int i) =>
        SkiPose.play(view, clock, 0, clock.last, clock.ticks[i].toDouble());
    final i = (run.start + run.end) ~/ 2;
    expect(pose(v, i).chair, isFalse);
    expect(pose(v, i).speed, greaterThan(0));
    expect(pose(v, (lift.start + lift.end) ~/ 2).chair, isTrue);
    expect(pose(w, i).azimuth - pose(v, i).azimuth, closeTo(.7, 1e-6));
    expect(
      riderAt(v, clock, i, clock.last, clock.ticks[i].toDouble()),
      v.fix(ski.points[i]),
    );
    expect(SkiPose.delta(6.27).abs(), lessThan(.02));
  });
  for (final landscape in [false, true]) {
    testWidgets(
      'rider on full terrain, follow, timeline and layers • landscape $landscape',
      (tester) async {
        shotPhone(
          tester,
          size: landscape ? const Size(780, 360) : const Size(390, 844),
        );
        await makeShotApp(tester);
        await pumpShot(
          tester,
          DriftHub(profile: demo(), day: 20261226, immersive: true),
        );
        await settleShot(tester);
        final strip = find.byKey(const ValueKey('ride-time'));
        expect(strip, findsOneWidget);
        final box = tester.getRect(strip);
        await tester.tapAt(
          box.topLeft + Offset(box.width * .36, box.height / 2),
        );
        await tester.pumpAndSettle();
        Future<void> snap(String s) async {
          if (shotDir != null) await shot(tester, s);
        }

        await snap(landscape ? 'Landscape' : 'Skier');
        await tester.tap(find.byTooltip('Play'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.byTooltip('Pause'));
        await tester.pumpAndSettle();
        if (!landscape) {
          await tester.tap(find.byKey(const ValueKey('inspect-skier')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 460));
          await tester.pump(const Duration(milliseconds: 500));
          await tester.tap(find.byTooltip('Pause motion'));
          await tester.pumpAndSettle();
          expect(find.text('Rider preview'), findsOneWidget);
          await snap('Model');
          await tester.drag(
            find.byKey(const ValueKey('orbit-model')),
            const Offset(-200, -20),
          );
          await tester.pumpAndSettle();
          await snap('Back');
          await tester.tap(find.text('Chairlift'));
          await tester.pumpAndSettle();
          await snap('Chair');
          await tester.tap(find.byTooltip('Close model'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Follow rider'));
          await tester.pumpAndSettle();
          await snap('Close');
          await tester.tap(find.byTooltip('Follow rider'));
          await tester.pumpAndSettle();
          final previous=ReplayStyles.current.value;
          addTearDown(()=>ReplayStyles.current.value=previous);
          await tester.tap(find.byTooltip('Replay marker'));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('marker-badge')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Save'));
          await tester.pumpAndSettle();
          expect(ReplayStyles.current.value.shape,ReplayShape.badge);
          await tester.pumpAndSettle();
          await snap('Badge');
          await tester.tap(find.byTooltip('Follow rider'));
          await tester.pumpAndSettle();
          await snap('Follow');
          await tester.tap(find.byTooltip('Change imagery'));
          await tester.pumpAndSettle();
          await snap('Photo');
          await tester.tap(find.byTooltip('Hide controls'));
          await tester.pumpAndSettle();
          expect(strip, findsNothing);
          await snap('Clean');
          await tester.tapAt(const Offset(164, 207));
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Select run'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Run 2'));
          await tester.pumpAndSettle();
          await snap('Segment');
        }
        await tester.tap(find.byTooltip('Map and tools'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Full screen'), findsOneWidget);
        await tester.tap(find.byTooltip('Full screen'));
        await tester.pumpAndSettle();
        expect(strip, findsOneWidget);
      },
    );
  }
}
