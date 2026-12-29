import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import '../../services/camera_remote.dart';
import 'scene.dart' show muted, ink;
import 'pov_path.dart' show frost;

class CameraRemote extends StatefulWidget {
  const CameraRemote({super.key});
  @override
  State<CameraRemote> createState() => _CameraRemoteState();
}

class _CameraRemoteState extends State<CameraRemote>
    with WidgetsBindingObserver {
  ActionBrand brand = ActionBrand.goPro;
  bool busy = false, checked = false;
  String? result;
  http.Client? current;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    current?.close();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      setState(() {
        checked = false;
        result = null;
      });
    }
  }

  Future<void> send(bool? start) async {
    if (busy || start != null && !checked) return;
    setState(() {
      busy = true;
      result = null;
    });
    final c = http.Client();
    current = c;
    final remote = Shutter(brand, c);
    try {
      if (start == null) {
        final model = await remote.check();
        checked = true;
        result = '$model responded. Check the video mode on the camera.';
      } else {
        final now = DateTime.now();
        await remote.trigger(start);
        result =
            '${start ? 'Start' : 'Stop'} request accepted. Verify on the camera.';
        if (start) {
          try {
            await rememberStart(
              now.millisecondsSinceEpoch,
              goPro: brand == ActionBrand.goPro,
            );
          } catch (_) {
            result = 'Start request accepted. Sync marker not saved.';
          }
        }
      }
    } catch (_) {
      checked = false;
      result = 'No confirmation. Check camera Wi-Fi, local network access and the camera screen before trying again.';
    } finally {
      c.close();
      current = null;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    appBar: AppBar(title: const Text('Camera remote')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'WI-FI  /  EXPERIMENTAL',
          style: TextStyle(
            color: frost,
            fontSize: 12,
            letterSpacing: 1.6,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          children: [
            for (final v in ActionBrand.values)
              ChoiceChip(
                label: Text(v == ActionBrand.goPro ? 'GoPro' : 'Insta360'),
                selected: brand == v,
                onSelected: busy
                    ? null
                    : (_) => setState(() {
                        brand = v;
                        result = null;
                        checked = false;
                      }),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          brand == ActionBrand.goPro
              ? 'Enable camera Wi-Fi first and stay on your own GoPro hotspot. Select Video on the camera. Requires Open GoPro HTTP.'
              : 'Join your own Insta360 hotspot in Wi-Fi settings. Select standard video. Requires an X-series camera with OSC. Start sets capture mode to video.',
          style: const TextStyle(fontSize: 16, height: 1.45),
        ),
        const SizedBox(height: 12),
        const Text(
          'Allow local network access if asked. This does not start or stop phone GPS. Camera Wi-Fi can interrupt internet access.',
          style: TextStyle(color: muted, height: 1.4),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: busy ? null : () => send(null),
          icon: const Icon(Icons.wifi),
          label: const Text('Check camera'),
        ),
        if (busy) const LinearProgressIndicator(),
        if (result != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(result!, style: const TextStyle(color: frost)),
          ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy || !checked ? null : () => send(true),
                icon: const Icon(
                  Icons.fiber_manual_record,
                  color: Color(0xffff685c),
                ),
                label: const Text('Start'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy || !checked ? null : () => send(false),
                icon: const Icon(Icons.stop),
                label: const Text('Stop'),
              ),
            ),
          ],
        ),
        const Divider(height: 38),
        const Text(
          'Sync with a run',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        const SizedBox(height: 8),
        const Text(
          'Start saves a local time marker. Later, open Replay → POV → camera, choose the flat clip and match its start. Verify sync before exporting captions. Leaving this page does not stop the camera.',
          style: TextStyle(color: muted, height: 1.5),
        ),
      ],
    ),
  );
}
