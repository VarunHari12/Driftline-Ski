import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skitracker/core/friends/models.dart';
import 'package:skitracker/core/friends/nearby.dart';
import 'package:skitracker/services/local_only.dart';
import 'package:skitracker/ui/friends/invite_sheet.dart';
import 'package:skitracker/ui/friends_screen.dart';

import 'shots/support.dart';

void main() {
  testWidgets(
    'Local release: crew, optical meetup, two distinct QR actions and no false live banner',
    (tester) async {
      LocalOnly.install();
      shotPhone(tester);
      final s = await makeShotApp(tester);
      final f = s.app.friends;
      await tester.runAsync(() async {
        await f.createGroup('Baker crew');
        final other = Nearby(loopbackId: 9);
        final c = await other.joinGroup(
          serverUrl: '',
          name: 'Sam',
          code: f.inviteText!.replaceAll(
            RegExp(r'\.[0-9,.-]+\.END$'),
            '.-.END',
          ),
        );
        await other.setMeetup(
          c,
          lat: 48.86,
          lon: -121.67,
          label: 'White Salmon Lodge',
          time: DateTime.now()
              .add(const Duration(minutes: 40))
              .millisecondsSinceEpoch,
        );
        await other.setStatus(c, 'Lunch break');
        other.updateFix(
          SharedPosition(
            t: DateTime.now().millisecondsSinceEpoch - 12000,
            lat: 48.859,
            lon: -121.668,
          ),
          null,
        );
        final ok = await f.readPass(await other.handoff());
        other.dispose();
        expect(ok, true);
      });
      await pumpShot(
        tester,
        Scaffold(body: FriendsScreen(onShowOnMap: (_) {})),
      );
      expect(find.text('Baker crew'), findsOneWidget);
      expect(find.text('White Salmon Lodge'), findsOneWidget);
      expect(find.textContaining('Live · updated'), findsNothing);
      expect(find.text('GPS & day totals off'), findsOneWidget);
      if (shotDir != null) await shot(tester, 'group');
      await tester.tap(find.text('Show check-in'));
      for (int i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(
        tester.widget<QrView>(find.byType(QrView)).data,
        startsWith('DLC1.'),
      );
      await tester.tapAt(const Offset(50, 40));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Invite friends'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<QrView>(find.byType(QrView)).data,
        startsWith('DL1.'),
      );
      expect(tester.takeException(), isNull);
      await tester.runAsync(() => f.leaveGroup());
      await tester.pumpWidget(const SizedBox());
    },
  );
}
