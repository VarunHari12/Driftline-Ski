import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skitracker/core/friends/nearby.dart';
import 'package:skitracker/core/friends/models.dart';
import 'package:skitracker/core/track_point.dart';
import 'package:skitracker/data/settings.dart';
import 'package:skitracker/services/friends_service.dart';
import 'package:skitracker/services/local_only.dart';
import 'package:skitracker/ui/settings/about.dart';

import 'shots/support.dart';

Future<void> until(bool Function() condition) async {
  final where=StackTrace.current.toString();
  for (var i = 0; i < 150 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(condition(), true,reason:where);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync();
  });
  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 30));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  test('Private address and invite bounds; no URL, DNS, public endpoint or former short code', () {
    for (final a in ['10.2.3.4', '172.20.10.1', '192.168.2.1']) {
      expect(privateAddress(a), true);
    }
    for (final a in [
      '127.0.0.1',
      '169.254.169.254',
      '192.168.0.255',
      '172.32.31.22',
      '::1',
      'example.org',
      '8.8.8.8',
    ]) {
      expect(privateAddress(a), false);
    }
    expect(Pass.parse('https://example.org/j/ASDF-1234'), isNull);
    expect(Pass.parse('DL1.${'a' * 43}.12345678.8.8.8.8.END'), isNull);
  });
  test('Three UDP phones, meeting reconciliation, renamed crew, day totals, pause, reboot, cached age and leave', () async {
    var t = DateTime.now().millisecondsSinceEpoch;
    Nearby phone(int n) {
      final a = Nearby(loopbackId: n, clock: () => t);
      addTearDown(a.dispose);
      return a;
    }

    final a = phone(1), b = phone(2)..directory = dir, c = phone(3);
    final aa = await a.createGroup(
      serverUrl: '',
      name: 'Ann',
      groupName: 'Baker',
    );
    final bb = await b.joinGroup(serverUrl: '', code: a.invite!, name: 'Bo');
    await c.joinGroup(serverUrl: '', code: a.invite!, name: 'Cyd');
    await until(() => a.snapshot.members.length == 3);
    await a.pulse();
    await until(() => b.snapshot.groupName == 'Baker');
    t += 1000;
    await b.pulse();
    await c.pulse();
    await until(
      () => c.snapshot.members.length == 3 && b.snapshot.members.length == 3,
    );
    GroupMember ann(Nearby target) =>
        target.snapshot.members.singleWhere((m) => m.name == 'Ann');
    expect(ann(c).position, isNull);
    final fix = SharedPosition(t: t, lat: 48.81, lon: -121.3);
    a.updateFix(fix, const SharedDayStats(day: 20261228, runs: 4));
    await a.setMeetup(
      aa,
      lat: 48.81,
      lon: -121.31,
      label: 'Lower lodge',
      time: t + 3600000,
    );
    await until(() => ann(b).position?.t == fix.t && c.snapshot.meetup != null);
    expect(ann(c).stats?.runs, 4);
    expect(c.snapshot.meetup?.time, t + 3600000);
    await a.setStatus(aa, 'Coffee', ttlMinutes: 1);
    await until(() => ann(b).status?.text == 'Coffee');
    t += 65000;
    expect(ann(b).status!.isExpired(t), true);
    expect(ann(b).lastSeen, fix.t);
    expect(b.connection, contains('Waiting'));
    b.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    final again = phone(2)..directory = dir;
    await again.open(bb, 'Bo');
    expect(ann(again).position!.t, fix.t);
    expect(again.snapshot.meetup!.label, 'Lower lodge');
    expect(again.connection, contains('Waiting'));
    await a.clearMeetup(aa);
    await until(() => again.snapshot.meetup == null);
    await again.setMeetup(bb, lat: 48.88, lon: -121.4, label: 'Chair 8');
    await until(() => a.snapshot.meetup?.label == 'Chair 8');
    await a.renameGroup(aa, 'Afternoon');
    await until(() => again.snapshot.groupName == 'Afternoon');
    a.updateFix(SharedPosition(t: t, lat: 48.82, lon: -121.3), null);
    await a.pulse();
    await until(() => ann(again).position?.t == t);
    a.clearFix();
    await a.pulse();
    await until(() => ann(again).position == null);
    expect(ann(again).stats, isNull);
    await again.leave(bb);
    await until(() => a.snapshot.members.length == 2);
    expect(dir.listSync(), isEmpty);
  }, skip: !Platform.isLinux);
  test('Optical snapshot works without peers, rejects different group, expired and duplicate; clear wins', () async {
    var t = DateTime.now().millisecondsSinceEpoch;
    final a = Nearby(loopbackId: 5, clock: () => t),
        b = Nearby(loopbackId: 6, clock: () => t),
        c = Nearby(loopbackId: 7, clock: () => t);
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    addTearDown(c.dispose);
    final aa = await a.createGroup(
      serverUrl: '',
      name: 'Joe',
      groupName: 'Trip',
    );
    await b.joinGroup(
      serverUrl: '',
      name: 'Lee',
      code: a.invite!.replaceFirst('192.168.55.5', '-'),
    );
    await c.createGroup(serverUrl: '', name: 'Other');
    await a.setMeetup(aa, lat: 48, lon: -121, label: 'Lodge');
    final u = await a.handoff();
    expect(u, isNot(contains('Lodge')));
    expect(await c.importHandoff(u), false);
    expect(await b.importHandoff(u), true);
    expect(b.snapshot.meetup?.label, 'Lodge');
    expect(await b.importHandoff(u), false);
    expect(b.connection, contains('Waiting'));
    await a.clearMeetup(aa);
    expect(await b.importHandoff(await a.handoff()), true);
    expect(b.snapshot.meetup, isNull);
    final old = await a.handoff();
    t += 1000000;
    expect(await b.importHandoff(old), false);
  });
  test('Real service: old group is not reused, no disk backlog, opt-in, pause, stop and leave', () async {
    const old = GroupCredentials(
      serverUrl: 'https://old.example',
      code: 'DEAD-1234',
      groupName: 'Old',
      groupToken: 'old',
      memberId: 'abc',
      memberSecret: 'x',
    );
    SharedPreferences.setMockInitialValues({
      'serverUrl': old.serverUrl,
      'sharingEnabled': true,
      'group': jsonEncode(old.toJson()),
      'strava.account': 'old',
      'ops.watch': '*',
      'displayName': 'A',
      'drift.eu': true,
    });
    final file = File('${dir.path}/friend_queue.json')
      ..writeAsStringSync('old');
    final s = AppSettings();
    await s.load();
    await s.retireHostedServices();
    final track = FakeTracking(FakeDb(), s);
    final f = FriendsService(s, track);
    addTearDown(f.dispose);
    await f.init(dir);
    expect(f.inGroup, false);
    expect(s.sharingEnabled, false);
    expect(s.stravaAccount, null);
    expect(file.existsSync(), false);
    expect((await SharedPreferences.getInstance()).getBool('drift.eu'), true);
    await f.createGroup('Trip');
    expect(f.engine.supports(ServerFeature.meetup), true);
    track.rec = true;
    track.poke();
    track.lastFix = TrackPoint(
      t: DateTime.now().millisecondsSinceEpoch - 500,
      lat: 48,
      lon: -121,
      alt: 1000,
      accuracy: 5,
      speed: 1,
    );
    await f.refresh();
    expect(f.engine.me?.position, isNull);
    await f.setSharing(true);
    expect(f.engine.me?.position, isNull);
    track.lastFix = TrackPoint(
      t: DateTime.now().millisecondsSinceEpoch,
      lat: 48,
      lon: -121,
      alt: 1000,
      accuracy: 5,
      speed: 1,
    );
    await f.refresh();
    expect(f.engine.me?.position?.lat, 48);
    await f.setSharing(false);
    expect(f.engine.me?.position, isNull);
    await f.setSharing(true);
    track.rec = false;
    track.poke();
    await until(() => !s.sharingEnabled && !f.engine.sharingEnabled);
    await f.leaveGroup();
    expect(s.group, isNull);
  });
  test('Installed network policy denies hosted HTTP before lookup, including old settings', () async {
    LocalOnly.install();
    expect(LocalOnly.active, true);
    final client = HttpClient();
    addTearDown(client.close);
    for (final u in [
      'https://falllineapp.co.uk/api',
      'https://api.open-meteo.com/',
      'http://127.0.0.1/',
      'http://10.5.5.9:80/',
      'http://example.invalid/',
    ]) {
      await expectLater(
        client.getUrl(Uri.parse(u)),
        throwsA(
          predicate(
            (e) => e.toString().contains('hosted network requests disabled'),
          ),
        ),
      );
    }
    expect(LocalOnly.camera(Uri.parse('http://10.5.5.9:8080/')), true);
    expect(dataFlows(AppSettings()).expand((f) => f.hosts), [
      '10.5.5.9',
      '192.168.42.1',
    ]);
    for (final path in [
      'lib/main.dart',
      'lib/services/android_recorder_task.dart',
    ]) {
      expect(File(path).readAsStringSync(), contains('LocalOnly.install();'));
    }
    expect(
      File('lib/services/recorder.dart').readAsStringSync(),
      isNot(contains('HttpFriendsApi')),
    );
  });
}
