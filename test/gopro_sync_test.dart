import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:skitracker/services/gopro_sync.dart';
import 'package:skitracker/ui/drift/gopro_day.dart';
import 'package:skitracker/core/drift.dart';
import 'package:skitracker/ui/drift/pov_path.dart';

import 'drift_test.dart' show demo, pack;
import 'shots/support.dart';

final noon = DateTime.utc(2026, 12, 26, 20).millisecondsSinceEpoch;
CameraTake take(int index, int start, int duration) => CameraTake(
  CameraFile(
    '100GOPRO/GX01${index.toString().padLeft(4, '0')}.MP4',
    start,
    204800000,
    18000000,
  ),
  start,
  duration,
  18000000,
  false,
  'Movie time',
);
Uint8List header(int epoch, int duration, {bool wide = false}) {
  final d = ByteData(80)
    ..setUint32(0, 16)
    ..setUint32(16, 64)
    ..setUint32(24, 56)
    ..setUint8(32, wide ? 1 : 0);
  final out = d.buffer.asUint8List();
  out.setRange(4, 8, ascii.encode('mdat'));
  out.setRange(20, 24, ascii.encode('moov'));
  out.setRange(28, 32, ascii.encode('mvhd'));
  if (wide) {
    d.setUint64(36, epoch ~/ 1000 + 2082844800);
    d.setUint32(52, 1000);
    d.setUint64(56, duration);
  } else {
    d.setUint32(36, epoch ~/ 1000 + 2082844800);
    d.setUint32(44, 1000);
    d.setUint32(48, duration);
  }
  return out;
}

class TestDecoder extends VideoPlayerPlatform {
  final streams = <int, StreamController<VideoEvent>>{};
  final positions = <int, Duration>{};
  final playing = <int>[];
  @override
  Future<void> init() async {}
  @override
  Future<int> createWithOptions(VideoCreationOptions options) async {
    expect(options.dataSource.uri, startsWith('file:'));
    final id = streams.length;
    final s = StreamController<VideoEvent>(onCancel: () async {});
    streams[id] = s;
    s.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        size: const Size(1920, 1080),
        duration: const Duration(minutes: 10),
      ),
    );
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => streams[playerId]!.stream;
  @override
  Future<void> dispose(int playerId) async {
    streams[playerId]?.close();
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> play(int playerId) async {
    playing.add(playerId);
  }

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    positions[playerId] = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async =>
      positions[playerId] ?? Duration.zero;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const ColoredBox(
    color: Color(0xff102438),
    child: Center(child: Text('Test decoder  /  No camera footage')),
  );
}

void main() {
  test('Ignore other media and invalid camera paths; normal GL proxies', () {
    final a = CameraFile.read({
      'media': [
        {
          'd': '100GOPRO',
          'fs': [
            for (final name in [
              'GX010200.MP4',
              'GH020123.MP4',
              'GL010200.LRV',
              'GS010200.360',
              'GOPR0001.jpg',
              '../GX010200.MP4',
              'GX010200.MP4?x',
            ])
              {'n': name, 'cre': '${noon ~/ 1000}', 'glrv': '1111', 'ls': '-1'},
          ],
        },
      ],
    });
    expect(a, hasLength(2));
    expect(a.first.proxy, '100GOPRO/GL010200.LRV');
    expect(a.first.preview, 1111);
  });
  test(
    'One continuous video spans two runs but lift time is never part of either',
    () {
      final f = take(1, 0, 400000);
      final a = pairFootage((start: 15000, end: 45000), [f]).single,
          b = pairFootage((start: 210000, end: 309000), [f]).single;
      expect(a.fileStart, 15000);
      expect(a.duration, 30000);
      expect(b.fileStart, 210000);
      expect(b.duration, 99000);
      expect(pairFootage((start: 410000, end: 510000), [f]), isEmpty);
    },
  );
  test(
    'Multiple files, no double-counting overlap, preserve actual missing time',
    () {
      final a = pairFootage(
        (start: 0, end: 120000),
        [take(2, 14000, 12000), take(1, 0, 15000), take(3, 65000, 90000)],
        shift: 2000,
      );
      expect(a.map((x) => x.start), [2000, 17000, 67000]);
      expect(a[1].fileStart, 1000);
      expect(a.last.end, 120000);
    },
  );
  test('PST, DST and missing camera time', () {
    expect(
      cameraShift({
        'date': '2026_12_26',
        'time': '12_0_0',
        'tzone': -480,
      }, noon),
      28800000,
    );
    expect(
      cameraShift({
        'date': '2026-12-26',
        'time': '22:00:00',
        'tzone': 120,
        'dst': 1,
      }, noon),
      -7200000,
    );
    expect(cameraShift({}, noon), isNull);
  });
  for (final which in [
    'normal',
    'utc',
    'broken',
    'no proxy',
    'allow original',
    'cancel',
    'no match',
  ]) {
    test('Open GoPro day sync • $which', () async {
      final dir = await Directory.systemTemp.createTemp('drift-test-');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final cache = ReelCache(dir), calls = <String>[];
      final start = noon - 10000, raw = start - (which == 'utc' ? 0 : 28800000);
      final transport = MockClient((r) async {
        expect(r.method, 'GET');
        expect(r.followRedirects, false);
        expect(r.url.authority, '10.5.5.9:8080');
        calls.add(r.url.path);
        switch (r.url.path) {
          case '/gopro/camera/get_date_time':
            return http.Response(
              '{"date":"2026_12_26","time":"12_00_00","tzone":-480}',
              200,
            );
          case '/gopro/media/list':
            return http.Response(
              jsonEncode({
                'media': [
                  {
                    'd': '100GOPRO',
                    'fs': [
                      for (final i in [1, 2])
                        {
                          'n': 'GX0${i}0145.MP4',
                          's': '80',
                          'glrv': '80',
                          'cre': (raw ~/ 1000 + (i == 1 ? 0 : 63)).toString(),
                        },
                    ],
                  },
                ],
              }),
              200,
            );
          case '/gopro/media/info':
            expect(r.url.query, startsWith('path=100GOPRO/GX'));
            return r.url.query.contains('GX02')
                ? http.Response('', 404)
                : http.Response('{"dur":"60"}', 200);
          default:
            if (which == 'broken') return http.Response.bytes([0, 1, 2], 200);
            if (which == 'no proxy' || which == 'allow original') {
              if (r.url.path.endsWith('.LRV')) return http.Response('', 404);
              expect(which, 'allow original');
            } else {
              expect(r.url.path, startsWith('/videos/DCIM/100GOPRO/GL'));
            }
            return http.Response.bytes(
              header(
                start + (r.url.path.contains('02') ? 63000 : 0),
                60000,
                wide: r.url.path.contains('02'),
              ),
              200,
            );
        }
      });
      final runs = [(start: noon, end: noon + 100000)];
      final direct = GoProSync(
        transport,
        cache,
        which == 'no match'
            ? [(start: noon + 90000000, end: noon + 90100000)]
            : runs,
        (_) {},
        now: () => noon,
        markers: [start + 500],
      );
      if (which == 'cancel') direct.cancel();
      if (['no match', 'cancel'].contains(which)) {
        await expectLater(direct.sync(), throwsA(isA<CameraProblem>()));
        expect(calls.where((e) => e.startsWith('/videos')), isEmpty);
        return;
      }
      final result = await direct.sync(originals: which == 'allow original');
      if (which == 'broken' || which == 'no proxy') {
        expect(cache.takes, isEmpty);
        expect(dir.listSync(), isEmpty);
        expect(result, contains('unavailable'));
        return;
      }
      expect(cache.takes.length, 2);
      expect(cache.takes.values.first.basis, 'Shutter time');
      expect(cache.takes.values.last.basis, 'Chapter');
      expect(cache.takes.values.first.full, which == 'allow original');
      final slices = pairFootage(runs.first, cache.takes.values);
      expect(slices.first.fileStart, 9500);
      expect(slices.last.start, slices.first.end);
      expect(slices.last.end, noon + 100000);
      cache.shift = 1500;
      await cache.save();
      final other = ReelCache(dir);
      await other.load();
      expect(other.shift, 1500);
      expect(other.takes.length, 2);
      await direct.sync();
      expect(
        calls.where(
          (e) =>
              e.startsWith('/videos') &&
              e.endsWith(which == 'allow original' ? '.MP4' : '.LRV'),
        ),
        hasLength(2),
      );
      await other.file(other.takes.values.first).delete();
      await other.load();
      expect(other.takes.length, 1);
      await other.clear();
      expect(await dir.exists(), isFalse);
    });
  }
  testWidgets('Camera replay entry, lookup and day-wide matches', (
    tester,
  ) async {
    shotPhone(tester, size: const Size(390, 844));
    await makeShotApp(tester);
    final clock = Playback(demo()), laps = PovLap.forDay(clock);
    final map = pack();
    final cache = ReelCache(Directory('/test'));
    await pumpShot(tester, CameraDay(map, clock, laps, 0, local: cache));
    await tester.pumpAndSettle();
    expect(find.text('Sync this day'), findsOneWidget);
    if (shotDir != null) await shot(tester, 'Connect');
    for (final (i, l) in laps.indexed) {
      final a = clock.day.points[l.first].t;
      final v = take(i + 1, a + (i == 0 ? 0 : 15000), l.elapsedMs);
      cache.takes[v.key] = v;
    }
    await tester.tap(find.text('Timing & storage'));
    await tester.pumpAndSettle();
    if (shotDir != null) await shot(tester, 'Settings');
    await tester.tap(find.text('Timing & storage'));
    await tester.pumpAndSettle();
    await pumpShot(
      tester,
      CameraDay(
        map,
        clock,
        laps,
        0,
        local: cache,
        key: const ValueKey('synced'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Footage'), findsWidgets);
    expect(find.text('3D POV'), findsWidgets);
    if (shotDir != null) await shot(tester, 'Matched');
  });
  testWidgets(
    'Local player seeks into the right file, prepares a chapter and returns to POV time',
    (tester) async {
      final fake = TestDecoder(), old = VideoPlayerPlatform.instance;
      VideoPlayerPlatform.instance = fake;
      addTearDown(() => VideoPlayerPlatform.instance = old);
      shotPhone(tester, size: const Size(390, 844));
      await makeShotApp(tester);
      final c = Playback(demo()), lap = PovLap.forDay(c).first;
      final line = LinePath.lap(pack(), c, lap),
          epoch = c.day.points[lap.first].t;
      final source = pairFootage(
        (start: epoch, end: epoch + lap.elapsedMs),
        [take(1, epoch - 10000, 30000), take(2, epoch + 20000, 70000)],
      );
      double? target;
      await pumpShot(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              target = await Navigator.push<double>(
                context,
                MaterialPageRoute(
                  builder: (_) => GoProPlayer(
                    line,
                    ReelCache(Directory('/test')),
                    source,
                    epoch + 17000,
                  ),
                ),
              );
            },
            child: const Text('Play'),
          ),
        ),
      );
      await tester.tap(find.text('Play'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(fake.positions[0]?.inSeconds, 27);
      expect(fake.playing, contains(0));
      expect(fake.streams, hasLength(2));
      fake.positions[0] = const Duration(seconds: 30);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(fake.playing, contains(1));
      fake.positions[1] = const Duration(seconds: 9);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      await tester.tap(find.text('3D POV'));
      await tester.pumpAndSettle();
      expect(target, closeTo(29, 0.1));
    },
  );
}
