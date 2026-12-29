import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skitracker/services/replay_style.dart';
import 'package:skitracker/core/drift.dart';
import 'package:skitracker/core/motion_classifier.dart';
import 'package:skitracker/core/day_profile.dart';
import 'package:skitracker/ui/drift/hub.dart';
import 'package:skitracker/ui/drift/scene.dart';
import 'package:skitracker/ui/drift/replay_marker.dart';
import 'package:skitracker/ui/drift/studio.dart';

import 'drift_test.dart' show demo, pack;
import 'shots/support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    ReplayStyles.current.value = ReplayStyle();
    SharedPreferences.setMockInitialValues({'ski-day': 42});
  });
  test(
    'all 12 modes and tail styles persist, old preferences untouched',
    () async {
      for (final shape in ReplayShape.values) {
        for (final tail in TailStyle.values) {
          final s = ReplayStyle(
            shape: shape,
            tail: tail,
            seconds: 15,
            scale: 1.8,
            bySpeed: true,
            halo: true,
          );
          final expected = s.toJson();
          expect(await ReplayStyles.save(s), isTrue);
          s.scale = 1;
          ReplayStyles.current.value = ReplayStyle();
          await ReplayStyles.load();
          expect(ReplayStyles.current.value.toJson(), expected);
          final r = ui.PictureRecorder();
          final c = Canvas(r);
          ReplayGlyph(
            ReplayStyles.current.value,
            const Offset(40, 40),
            bearing: -.2,
            velocity: 8,
            tail: const [Offset(40, 40), Offset(25, 50), Offset(15, 50)],
          ).paint(c, const Size(80, 80));
          r.endRecording().dispose();
        }
      }
      expect((await SharedPreferences.getInstance()).getInt('ski-day'), 42);
      expect(
        ReplayStyle.read({'shape': 'unknown', 'scale': double.nan}).toJson(),
        ReplayStyle().toJson(),
      );
    },
  );
  test('rotating the camera changes arrow direction, tails and headings stop at breaks', () {
    final points = demo().points;
    final c = Playback(
      DayProfile.of([
        const MotionClassifier().analyze(points.take(100).toList()),
        const MotionClassifier().analyze(points.sublist(130)),
      ]),
    );
    final i = c.jump.indexOf(true), p = pack();
    expect(i, greaterThan(5));
    DriftView view(double yaw) => DriftView(p, yaw, .9, const Size(390, 844));
    final v = view(.1), w = view(1.5);
    double tick(int j) => c.ticks[j].toDouble();
    expect(markerTail(v, c, i, 0, c.last, tick(i), 15, 1, Offset.zero), [
      Offset.zero,
    ]);
    expect(replayBearing(v, c, i - 1, i - 1, c.last, tick(i - 1)), isNull);
    final k = i - 15;
    final a = replayBearing(v, c, k, 0, c.last, tick(k));
    expect(a, isNotNull);
    expect(
      (a! - replayBearing(w, c, k, 0, c.last, tick(k))!).abs(),
      greaterThan(.2),
    );
  });
  test('Studio freezes the chosen marker for a whole export', () async {
    final c = Playback(demo());
    ReplayStyles.current.value = ReplayStyle(
      shape: ReplayShape.arrow,
      tail: TailStyle.fade,
    );
    final reel = Reel(pack(), c, 0, c.last, .5);
    ReplayStyles.current.value = ReplayStyle();
    expect(reel.style.shape, ReplayShape.arrow);
    expect((await reel.render(.41)).length, 720 * 1280 * 4);
    reel.terrain.dispose();
  });
  for (final wide in [false, true]) {
    testWidgets('edit, save, cancel, reset in replay • landscape $wide', (
      t,
    ) async {
      shotPhone(t, size: wide ? const Size(780, 360) : const Size(390, 844));
      await makeShotApp(t);
      await pumpShot(
        t,
        DriftHub(profile: demo(), day: 20261226, immersive: true),
      );
      await settleShot(t);
      Future<void> hit(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Future<void> snap(String name) async {
        if (shotDir != null) await shot(t, name);
      }

      final box = t.getRect(find.byKey(const ValueKey('ride-time')));
      await t.tapAt(box.topLeft + Offset(box.width * .36, box.height / 2));
      await t.pumpAndSettle();
      final edit = find.byTooltip('Replay marker');
      await hit(edit);
      await hit(find.byKey(const ValueKey('marker-arrow')));
      if (!wide) await snap('Editor');
      await hit(find.text('Fade'));
      await hit(find.text('Halo'));
      if (!wide) await snap('Options');
      await hit(find.text('Save'));
      expect(ReplayStyles.current.value.shape, ReplayShape.arrow);
      expect(ReplayStyles.current.value.tail, TailStyle.fade);
      await snap(wide ? 'WideArrow' : 'Arrow');
      await hit(edit);
      await hit(find.text('Reset symbol style'));
      expect(ReplayStyles.current.value.tail, TailStyle.off);
      await hit(find.byTooltip('Cancel marker changes'));
      expect(ReplayStyles.current.value.tail, TailStyle.fade);
      await hit(edit);
      await hit(find.byKey(const ValueKey('marker-dot')));
      await hit(find.text('Save'));
      expect(ReplayStyles.current.value.shape, ReplayShape.dot);
      if (!wide) {
        await hit(find.byTooltip('Follow rider'));
        await snap('Dot');
      }
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('simple replay renders nonhuman symbols', (t) async {
    shotPhone(t);
    await makeShotApp(t);
    ReplayStyles.current.value = ReplayStyle(shape: ReplayShape.diamond);
    await pumpShot(t, DriftHub(profile: demo(), day: 20261226));
    await settleShot(t);
    expect(t.takeException(), isNull);
    if (shotDir != null) await shot(t, 'Simple');
  });
}
