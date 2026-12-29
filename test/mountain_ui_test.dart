import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skitracker/ui/settings_screen.dart';
import 'package:skitracker/ui/drift/hub.dart';
import 'package:skitracker/core/day_profile.dart';
import 'package:skitracker/core/map_way.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shots/support.dart';

void main() {
  testWidgets('map access and saved trail signs', (t) async {
    shotPhone(t);
    await makeShotApp(t);
    addTearDown(() {
      europeanGrades = false;
    });
    await pumpShot(t, DriftHub(day: 20261226, profile: DayProfile.empty));
    await settleShot(t);
    expect(find.text('Mountain 3D'), findsOneWidget);
    if (shotDir != null) await shot(t, 'Hub');
    await t.longPress(find.byKey(const Key('terrain-gestures')));
    await t.pumpAndSettle();
    expect(find.text('3D here'), findsOneWidget);
    if (shotDir != null) await shot(t, 'Here');
    Navigator.of(t.element(find.text("3D here"))).pop();
    await t.pumpAndSettle();
    await pumpShot(t, const Scaffold(body: SettingsScreen()));
    await settleShot(t);
    final row = find.text('European trail colors');
    await t.scrollUntilVisible(
      row,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    if (shotDir != null) await shot(t, 'Settings');
    await t.tap(row);
    await t.pumpAndSettle();
    expect(europeanGrades, true);
    expect((await SharedPreferences.getInstance()).getBool('drift.eu'), true);
    if (shotDir != null) await shot(t, 'SettingsEU');
    await pumpShot(t, DriftHub(day: 20261226, profile: DayProfile.empty));
    await settleShot(t);
    if (shotDir != null) await shot(t, 'HubEU');
  });
}
