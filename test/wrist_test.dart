import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skitracker/core/track_analysis.dart';
import 'package:skitracker/data/settings.dart';
import 'package:skitracker/services/wrist.dart';

import 'shots/support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('metric and legacy values agree, weak and stale fixes never presented as live', () {
    Map data(int time, double acc, bool active) => wristSummary(
      stats: const DayStats(
        verticalDescentM: 100,
        skiDistanceM: 1609,
        runCount: 3,
        liftCount: 4,
        skiMs: 90000,
        topSpeed: 18,
      ),
      active: active,
      now: 10000,
      session: 2,
      activity: 'skiing',
      speed: 10,
      fix: time,
      altitude: 1210,
      accuracy: acc,
    );
    final fresh = data(9000, 8, true);
    expect(fresh['vertical'], 328);
    expect(fresh['meters'], 100);
    expect(fresh['speed'], 22);
    expect(fresh['mps'], 10);
    expect(fresh['skiSeconds'], 90);
    expect(fresh['distance'], 1609);
    for (final m in [
      data(0, 5, true),
      data(10000, 60, true),
      data(9000, -1, true),
      data(10000, 2, false),
      data(18000, 3, true),
    ]) {
      expect(m.containsKey('speed'), isFalse);
      expect(m.containsKey('fix'), isFalse);
      expect(m['activity'], 'unknown');
    }
  });
  test('mutating requests require a fresh, matching session and an explicit command', () {
    for (final cmd in [
      'stop',
      'mark',
      'start',
      'toggle',
      'delete',
      'refresh',
    ]) {
      for (final id in [0, 9]) {
        final args = {'cmd': cmd, 'session': id, 'at': 8000};
        expect(
          WristLink.canAct(args, 9000, id),
          id == 0 ? cmd == 'start' : ['mark', 'stop'].contains(cmd),
        );
        expect(WristLink.canAct(args, 9000, id + 1), isFalse);
        expect(WristLink.canAct(args, 20000, id), isFalse);
      }
    }
  });
  test('paired connection sends current snapshot and avoids duplicate inactive updates', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final tracker = FakeTracking(FakeDb(), AppSettings());
    final link = WristLink(tracker, prefs);
    final mock =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    mock.setMockMethodCallHandler(WristLink.channel, (call) async {
      calls.add(call.method);
      return call.method == 'ready' ? true : null;
    });
    addTearDown(() {
      mock.setMockMethodCallHandler(WristLink.channel, null);
      WristLink.channel.setMethodCallHandler(null);
      tracker.dispose();
    });
    link.publish();
    expect(calls, isEmpty);
    await link.bind();
    link.publish();
    expect(calls, ['ready', 'summary']);
  });
}
