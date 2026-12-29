import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart' show MethodChannel, FontLoader;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skitracker/services/gopro_sync.dart';
import 'package:skitracker/services/camera_remote.dart';
import 'package:skitracker/ui/drift/gopro_day.dart';
import 'package:skitracker/core/drift.dart';
import 'package:skitracker/ui/drift/pov_path.dart';

import 'drift_test.dart' show demo, pack;
import 'gopro_sync_test.dart' show header, noon;
import 'shots/support.dart';

Uint8List box(String tag, List<int> body) {
  final b = Uint8List(8 + body.length);
  ByteData.sublistView(b).setUint32(0, b.length);
  b.setAll(4, ascii.encode(tag));
  b.setAll(8, body);
  return b;
}

Uint8List film({int lenses = 1}) {
  final track = box(
    'trak',
    box('mdia', box('hdlr', [...List.filled(8, 0), ...ascii.encode('vide')])),
  );
  return box('moov', [
    ...header(noon, 120000).skip(24),
    for (int i = 0; i < lenses; i++) ...track,
  ]);
}

const name = 'VID_20261226_120000_00_012.mp4';
Map<String, dynamic> entry([String n = name]) => {
  'name': n,
  'size': film().length,
  'fileUrl': 'http://192.168.42.1:80/DCIM/Camera01/$n',
  'dateTimeZone': '2026:12:26 12:02:00-08:00',
  'width': 1920,
  'height': 1080,
};
http.Response page(List<Map> entries, int n) => http.Response(
  jsonEncode({
    'state': 'done',
    'results': {'entries': entries, 'totalEntries': n},
  }),
  200,
);
void main() {
  test('Hotspot recognition does not choose between ambiguous interfaces', () {
    expect(cameraNetwork(['192.168.1.100']), isNull);
    expect(cameraNetwork(['192.168.42.2', '10.5.5.11']), isNull);
    expect(cameraNetwork(['10.5.5.3', '172.16.0.1']), ActionBrand.goPro);
    expect(cameraNetwork(['192.168.42.123']), ActionBrand.insta);
  });
  test(
    'Insta360 start time uses the filename not the final write, with offsets',
    () {
      expect((OscVideos()..add(entry())).videos.single.created, noon);
      expect(oscStamp('20261227', '013000', '2026:12:27 01:30:22+0530'), noon);
      expect(oscStamp('20261226', '200000', '2026:12:26 20:02:00Z'), noon);
      expect(oscStamp('20260230', '120000', ''), isNull);
      expect(
        oscStamp('20261226', '120000', '2026:12:26 12:00:00+30:00'),
        isNull,
      );
      final front = entry(name.replaceFirst('_00_', '_10_'));
      expect((OscVideos()..add(front)).videos.single.insta, isTrue);
      expect(
        (OscVideos()
              ..add(front)
              ..add(entry()))
            .videos,
        isEmpty,
      );
    },
  );
  test('Only fixed local paths and flat camera videos are eligible', () {
    for (final e in [
      entry()..['fileUrl'] = 'https://example.org/DCIM/Camera01/$name',
      entry()..['fileUrl'] = 'http://192.168.42.1:81/DCIM/Camera01/$name',
      entry()..['fileUrl'] = '/DCIM/Camera01/$name?download=1',
      entry()..['fileUrl'] = '/DCIM/Camera01/other.mp4',
      entry('PRO_$name'),
      entry(name.replaceFirst('VID', 'LRV')),
      entry(name.replaceFirst('mp4', 'insv')),
      entry()..['_is360'] = true,
      entry()..['width'] = 2160,
      entry()..['_fileGroup'] = ['left', 'right'],
    ]) {
      expect((OscVideos()..add(e)).videos, isEmpty);
    }
    expect(
      (OscVideos()
            ..add(entry())
            ..add(entry(name.replaceFirst('mp4', 'insv'))))
          .videos,
      isEmpty,
    );
  });
  test('Two video streams in MP4 are not a single-lens recording', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/sample.mp4');
    await f.writeAsBytes(film(lenses: 2));
    expect(await singleLensMovie(f), isFalse);
    await f.writeAsBytes(film());
    expect(await singleLensMovie(f), isTrue);
  });
  for (final mode in ['ok', 'repeat', 'space', 'short', 'cancel']) {
    test('OSC paged wireless replay: $mode', () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final cache = ReelCache(dir), starts = <int>[];
      int transfers = 0;
      final windows = [
        (start: noon + 2000, end: noon + 22000),
        (start: noon + 94000, end: noon + 152000),
      ];
      late GoProSync job;
      final client = MockClient((req) async {
        expect(req.followRedirects, isFalse);
        expect(req.url.host, '192.168.42.1');
        expect(req.headers['X-XSRF-Protected'], '1');
        if (req.method == 'POST') {
          expect(req.url.path, '/osc/commands/execute');
          final body = jsonDecode(req.body);
          expect(body['name'], 'camera.listFiles');
          starts.add(body['parameters']['startPosition']);
          if (starts.last == 0 || mode == 'repeat') {
            return page([entry('VID_20261226_105900_00_011.insv')], 2);
          }
          final e = entry();
          if (mode == 'space') e['size'] = 3000000000;
          return page([e], 2);
        }
        expect(req.url.path, '/DCIM/Camera01/$name');
        transfers++;
        if (mode == 'cancel') job.cancel();
        return http.Response.bytes(mode == 'short' ? [0] : film(), 200);
      });
      job = GoProSync(client, cache, windows, (_) {});
      if (['repeat', 'space', 'cancel'].contains(mode)) {
        await expectLater(job.sync(insta: true), throwsA(isA<CameraProblem>()));
        expect(transfers, mode == 'cancel' ? 1 : 0);
        expect(dir.listSync(), isEmpty);
        return;
      }
      final result = await job.sync(insta: true);
      expect(starts, [0, 1]);
      if (mode == 'short') {
        expect(result, contains('unavailable'));
        expect(dir.listSync(), isEmpty);
        return;
      }
      expect(result, contains('2 of 2'));
      expect(transfers, 1);
      final stored = ReelCache(dir);
      await stored.load();
      final take = stored.takes.values.single;
      expect(take.source.brand, 'Insta360');
      expect(take.full, isTrue);
      expect(await stored.file(take).readAsBytes(), film());
      expect(pairFootage(windows.first, [take]).single.fileStart, 2000);
      expect(pairFootage(windows.last, [take]).single.duration, 26000);
      await job.sync(insta: true);
      expect(transfers, 1);
      await expectLater(job.sync(), throwsA(isA<CameraProblem>()));
      expect(starts, [0, 1, 0, 1]);
    });
  }
  for (final stop in [true, false]) {
    testWidgets(
      'Sync waits for camera Wi-Fi, then ${stop ? 'cancels' : 'checks camera without another tap'}',
      (t) async {
        shotPhone(t, size: const Size(390, 844));
        await makeShotApp(t);
        SharedPreferences.setMockInitialValues({});
        final c = Playback(demo()), laps = PovLap.forDay(c);
        int calls = 0;
        final paths = <String>[];
        await pumpShot(
          t,
          CameraDay(
            pack(),
            c,
            laps,
            0,
            local: ReelCache(Directory('/test')),
            network: () async => ++calls == 1 ? null : ActionBrand.insta,
            transport: () => MockClient((req) async {
              paths.add(req.url.path);
              switch (req.url.path) {
                case '/osc/info':
                  return http.Response('{"model":"Insta360 X4"}', 200);
                case '/osc/state':
                  return http.Response('{"state":{}}', 200);
                default:
                  return page([entry(name.replaceFirst('mp4', 'insv'))], 1);
              }
            }),
          ),
        );
        await t.pumpAndSettle();
        expect(calls, 0);
        await t.tap(find.text('Sync this day'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 150));
        expect(find.textContaining('Waiting for Wi-Fi'), findsOneWidget);
        if (stop) {
          await t.tap(find.text('Stop sync'));
        }
        await t.pump(const Duration(seconds: 2));
        await t.pump(const Duration(milliseconds: 300));
        for (
          int i = 0;
          i < 8 && find.text("Stop sync").evaluate().isNotEmpty;
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(
          paths,
          stop ? [] : ['/osc/info', '/osc/state', '/osc/commands/execute'],
        );
        expect(
          find.textContaining(
            stop ? 'Sync stopped' : '360° video needs stitching',
          ),
          findsOneWidget,
        );
        expect(find.text('Sync this day'), findsOneWidget);
      },
    );
  }
  testWidgets(
    'iPhone helper enables only the selected GoPro and releases on cancel',
    (t) async {
      shotPhone(t, size: const Size(390, 844));
      await makeShotApp(t);
      if (shotDir != null) {
        // Test hosts do not have the native iOS system typeface.
        await t.runAsync(() async {
          final root =
              Platform.environment['FLUTTER_ROOT'] ??
              '${Platform.environment['HOME']}/flutter';
          for (final family in [
            'CupertinoSystemDisplay',
            'CupertinoSystemText',
          ]) {
            final loader = FontLoader(family);
            for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
              final f = File(
                '$root/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
              );
              if (f.existsSync()) {
                loader.addFont(
                  Future.value(ByteData.sublistView(f.readAsBytesSync())),
                );
              }
            }
            await loader.load();
          }
        });
      }
      const radio = MethodChannel('driftline/camera-radio');
      final sent = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(radio, (call) async {
        sent.add(call.method);
        switch (call.method) {
          case 'scan':
            return [
              {'id': '1', 'name': 'Test GoPro'},
              {'id': '2', 'name': 'Second camera'},
            ];
          case 'enable':
            expect(call.arguments, '1');
            return true;
          case 'release':
            return null;
          default:
            fail('Unexpected camera method');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(radio, null));
      final c = Playback(demo());
      await pumpShot(
        t,
        CameraDay(
          pack(),
          c,
          PovLap.forDay(c),
          0,
          local: ReelCache(Directory('/test')),
          network: () async => null,
        ),
      );
      await t.tap(find.text('Sync this day'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(sent, isEmpty);
      if (shotDir != null) await shot(t, 'Waiting');
      await t.tap(find.text('Enable GoPro Wi-Fi'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(sent, ['scan']);
      await t.tap(find.text('Test GoPro'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(sent, ['scan', 'enable']);
      expect(find.textContaining('GoPro Wi-Fi is on.'), findsOneWidget);
      await t.tap(find.text('Stop sync'));
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(sent, ['scan', 'enable', 'release']);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
