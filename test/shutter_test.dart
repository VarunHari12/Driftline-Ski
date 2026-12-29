import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skitracker/services/camera_remote.dart';
import 'package:skitracker/ui/drift/camera_remote.dart';

import 'shots/support.dart';

void main() {
  test(
    'Open GoPro: no redirects, fixed hotspot, explicit shutter sequence',
    () async {
      final seq = <String>[];
      final c = Shutter(
        ActionBrand.goPro,
        MockClient((r) async {
          expect(r.url.authority, '10.5.5.9:8080');
          expect(r.method, 'GET');
          expect(r.followRedirects, false);
          seq.add(r.url.path);
          return http.Response(
            seq.length == 1 ? '{"status":{},"settings":{}}' : '{}',
            200,
          );
        }),
      );
      expect(await c.check(), 'GoPro');
      await c.trigger(true);
      await c.trigger(false);
      expect(seq, [
        '/gopro/camera/state',
        '/gopro/camera/shutter/start',
        '/gopro/camera/shutter/stop',
      ]);
    },
  );
  test(
    'OSC: state first, switch to video before recording, reject errors',
    () async {
      final seq = <String>[];
      final c = Shutter(
        ActionBrand.insta,
        MockClient((r) async {
          expect(r.url.host, '192.168.42.1');
          expect(r.headers['X-XSRF-Protected'], '1');
          if (r.url.path == '/osc/info') {
            return http.Response('{"model":"Insta360 X4"}', 200);
          }
          if (r.url.path == '/osc/state') {
            return http.Response('{"state":{}}', 200);
          }
          final m = jsonDecode(r.body);
          seq.add(m['name']);
          if (seq.length == 1) {
            expect(m['parameters']['options']['captureMode'], 'video');
          }
          return http.Response(
            seq.length == 4 ? '{"state":"error"}' : '{"state":"done"}',
            200,
          );
        }),
      );
      expect(await c.check(), 'Insta360 X4');
      await c.trigger(true);
      await c.trigger(false);
      expect(seq, [
        'camera.setOptions',
        'camera.startCapture',
        'camera.stopCapture',
      ]);
      await expectLater(c.trigger(false), throwsFormatException);
    },
  );
  testWidgets('Camera remote requires an explicit camera check', (t) async {
    shotPhone(t);
    await makeShotApp(t);
    await pumpShot(t, const CameraRemote());
    await settleShot(t);
    expect(find.text('Check camera'), findsOneWidget);
    await t.tap(find.text('Insta360'));
    await t.pumpAndSettle();
    expect(find.textContaining('OSC'), findsOneWidget);
    if (shotDir != null) await shot(t, 'Remote');
  });
}
