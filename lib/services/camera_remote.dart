// Explicit shutter commands only, on the camera's own hotspot. No discovery,
// credentials, auto-retries, background heartbeats, or media operations.
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

enum ActionBrand { goPro, insta }

class Shutter {
  final ActionBrand brand;
  final http.Client client;
  Shutter(this.brand, this.client);
  bool get go => brand == ActionBrand.goPro;
  static const instaStarts = 'drift.shutter.insta';
  static const goStarts = 'drift.shutter.gopro';
  static const logKey = 'drift.shutter.starts';
  Future<Map> _send(String path, {Map? post}) async {
    final req = http.Request(
      post == null ? 'GET' : 'POST',
      Uri.http(go ? '10.5.5.9:8080' : '192.168.42.1', path),
    )..followRedirects = false;
    if (!go) {
      req.headers.addAll({
        'X-XSRF-Protected': '1',
        'Content-Type': 'application/json;charset=utf-8',
        'Accept': 'application/json',
      });
    }
    if (post != null) req.body = jsonEncode(post);
    final resp = await client.send(req).timeout(const Duration(seconds: 5));
    if (resp.statusCode != 200) throw const FormatException('Camera refused');
    final bytes = <int>[];
    await for (final b in resp.stream.timeout(const Duration(seconds: 5))) {
      if (bytes.length + b.length > 65536) throw const FormatException();
      bytes.addAll(b);
    }
    final m = bytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(bytes));
    if (m is! Map || m['error'] != null || m['state'] == 'error') {
      throw const FormatException();
    }
    return m;
  }

  Future<String> check() async {
    if (go) {
      final s = await _send('/gopro/camera/state');
      if (s['status'] is! Map || s['settings'] is! Map) {
        throw const FormatException();
      }
      return 'GoPro';
    }
    final info = await _send('/osc/info');
    final name = info['model'];
    if (name is! String ||
        (!name.toLowerCase().contains('insta360') &&
            info['manufacturer'] != 'Arashi Vision')) {
      throw const FormatException();
    }
    final s = await _send('/osc/state', post: {});
    if (s['state'] is! Map) throw const FormatException();
    return name;
  }

  Future<void> trigger(bool start) async {
    if (go) {
      await _send('/gopro/camera/shutter/${start ? 'start' : 'stop'}');
      return;
    }
    if (start) {
      final s = await _send(
        '/osc/commands/execute',
        post: {
          'name': 'camera.setOptions',
          'parameters': {
            'options': {'captureMode': 'video'},
          },
        },
      );
      if (s['state'] != 'done') throw const FormatException();
    }
    final s = await _send(
      '/osc/commands/execute',
      post: {'name': start ? 'camera.startCapture' : 'camera.stopCapture'},
    );
    if (!['done', 'inProgress'].contains(s['state'])) {
      throw const FormatException();
    }
  }
}

Future<void> rememberStart(int time, {bool goPro = false}) async {
  final store = await SharedPreferences.getInstance();
  {
    final key = goPro ? Shutter.goStarts : Shutter.instaStarts;
    final starts = store.getStringList(key) ?? [];
    await store.setStringList(key, ['$time', ...starts.take(63)]);
  }
  final entries = store.getStringList(Shutter.logKey) ?? [];
  await store.setStringList(Shutter.logKey, ['$time', ...entries.take(63)]);
}

// Only watch the phone's own interfaces after an explicit request. Do not
// probe other hosts or require access to Wi-Fi names/passwords.
ActionBrand? cameraNetwork(Iterable<String> ipv4) {
  final go = ipv4.any((p) => p.startsWith('10.5.5.'));
  final insta = ipv4.any((p) => p.startsWith('192.168.42.'));
  if (go == insta) return null;
  return go ? ActionBrand.goPro : ActionBrand.insta;
}

Future<ActionBrand?> currentCameraNetwork() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  return cameraNetwork(
    interfaces.expand((i) => i.addresses).map((a) => a.address),
  );
}
