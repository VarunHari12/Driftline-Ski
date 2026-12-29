// Emulator-only entrypoint, not part of the normal app. No user database,
// camera, credentials, GPS, remote services or supplied recordings needed.
import 'dart:typed_data' show Uint32List;
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:skitracker/core/track_point.dart';
import 'package:skitracker/data/database.dart';
import 'package:skitracker/services/drift_relief.dart';
import 'package:skitracker/services/mountain.dart';
import 'package:webview_flutter/webview_flutter.dart';

void report(String s) => debugPrint('DRIFT_TEST $s');
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: Color(0xff071423),
        child: Center(
          child: Text(
            'Testing local storage and MP4…',
            style: TextStyle(color: Color(0xffffffff)),
          ),
        ),
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    var ok = true;
    final dir = await getTemporaryDirectory();
    for (final task in [storage, clips, terrain]) {
      try {
        await task(dir).timeout(const Duration(minutes: 4));
      } catch (e, st) {
        ok = false;
        report('ERROR $e $st');
      }
    }
    report(ok ? 'PASS' : 'FAILED');
  });
}

Future<void> storage(Directory dir) async {
  final db = AppDatabase();
  final path = '${dir.path}/test-${DateTime.now().millisecondsSinceEpoch}.db';
  await db.open(path: path);
  final id = await db.createSession(5000);
  for (int i = 0; i < 5; i++) {
    await db.insertPoint(
      id,
      TrackPoint(
        t: 5000 + i * 1000,
        lat: 48.85,
        lon: -121.66,
        alt: 1600 - i * 10.0,
        accuracy: 4,
      ),
    );
  }
  await db.endSession(id, 10000);
  await db.close();
  final again = AppDatabase();
  await again.open(path: path);
  final points = await again.pointsForSession(id);
  if (points.length != 5 || points.last.alt != 1560) {
    throw StateError('SQLite readback');
  }
  await again.close();
  await File(path).delete();
  report('SQLite 5 points after reopen');
}

Future<void> clips(Directory dir) async {
  const movie = MethodChannel('driftline/movie');
  final pixels = Uint8List(720 * 1280 * 4);
  final p = Uint32List.view(pixels.buffer);
  for (final fps in [30, 60]) {
    final path = '${dir.path}/DRIFT-test-$fps.mp4';
    final file = File(path);
    if (await file.exists()) await file.delete();
    try {
      Future<void> open() => movie.invokeMethod<void>('beginRun', {
        'path': path,
        'count': 6,
        'fps': fps,
      });
      await open();
      await movie.invokeMethod<void>('cancel');
      if (await file.exists()) throw StateError('Cancel left a movie');
      await open();
      for (int i = 0; i < 6; i++) {
        p.fillRange(0, p.length, 0xff0000ff);
        p.fillRange(p.length ~/ 2, p.length, 0xffff0000);
        p.fillRange(720 * i * 50, 720 * (i * 50 + 20), 0xff00ff00);
        await movie.invokeMethod<void>('frame', pixels);
      }
      await movie.invokeMethod<void>('end');
      final bytes = await file.readAsBytes();
      if (bytes.length < 600 || String.fromCharCodes(bytes, 4, 8) != 'ftyp') {
        throw StateError('Bad movie');
      }
      report('MP4 $fps fps ${bytes.length} bytes, cancel clean');
    } finally {
      await movie.invokeMethod<void>('cancel');
    }
  }
}

Future<void> terrain(Directory dir) async {
  final c = WebViewController();
  final loaded = Completer<void>(), painted = Completer<String>();
  await c.setJavaScriptMode(JavaScriptMode.unrestricted);
  await c.addJavaScriptChannel(
    'Peak',
    onMessageReceived: (m) {
      if (!painted.isCompleted && ['ready', 'failed'].contains(m.message)) {
        painted.complete(m.message);
      }
    },
  );
  await c.setNavigationDelegate(
    NavigationDelegate(
      onPageFinished: (_) {
        if (!loaded.isCompleted) loaded.complete();
      },
    ),
  );
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: SafeArea(child: WebViewWidget(controller: c)),
    ),
  );
  await c.loadHtmlString(
    await rootBundle.loadString('assets/baker/summit.html'),
  );
  await loaded.future;
  final list = await regions();
  if (list.length < 721) throw StateError('Missing atlas');
  final a = await atlasPack(list.first, webOnly: true);
  final data = await mountainData(a);
  data['eco'] = true;
  final payload = await bridgePayload(data);
  report('Atlas ${list.length}, Baker ${payload.length} chunks');
  for (final v in payload) {
    await c.runJavaScript('chunks.push($v);void 0;');
  }
  await c.runJavaScript('unpack(true);void 0;');
  if (await painted.future != 'ready') {
    throw StateError(
      'Model: ${await c.runJavaScriptReturningResult("document.getElementById(\"loading\").textContent")}',
    );
  }
  report('Baker WebGL ready');
  await c.runJavaScript("document.getElementById('layers').click();void 0;");
  if ((await c.runJavaScriptReturningResult(
        "!sheet.hidden && sheet.textContent.includes('Map layers')",
      )).toString() !=
      'true') {
    throw StateError('Layer controls did not open');
  }
  await c.runJavaScript("closeSheet();browse();void 0;");
  if ((await c.runJavaScriptReturningResult(
        "!sheet.hidden && !!sheet.querySelector('input')",
      )).toString() !=
      'true') {
    throw StateError('Trail search did not open');
  }
  await c.runJavaScript('closeSheet();void 0;');
  report('Layers and trail search ready');
  a.release();
}
