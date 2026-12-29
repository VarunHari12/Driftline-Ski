// A local camera library for one recorded day. No camera writes or cloud calls.
import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../../core/drift.dart';
import '../../services/gopro_sync.dart';
import '../../services/camera_remote.dart';
import 'pov_path.dart';
import 'scene.dart' show ink, muted;
import 'action_clip.dart';

typedef SwitchToPov = ({int run, double time});

class CameraDay extends StatefulWidget {
  final Relief map;
  final Playback clock;
  final List<PovLap> laps;
  final int selected;
  final double? resume;
  final ReelCache? local;
  final Future<ActionBrand?> Function()? network;
  final http.Client Function()? transport;
  const CameraDay(
    this.map,
    this.clock,
    this.laps,
    this.selected, {
    this.resume,
    this.local,
    this.network,
    this.transport,
    super.key,
  });
  @override
  State<CameraDay> createState() => _CameraDayState();
}

class _CameraDayState extends State<CameraDay> with WidgetsBindingObserver {
  ReelCache? cache;
  GoProSync? job;
  String message = '';
  bool originals = false, pending = true;
  late final windows = [
    for (final l in widget.laps)
      (
        start: widget.clock.day.points[l.first].t,
        end: widget.clock.day.points[l.last].t,
      ),
  ];
  List<ReelPart> parts(int i) => cache == null
      ? []
      : pairFootage(windows[i], cache!.takes.values, shift: cache!.shift);
  LinePath path(int i) =>
      LinePath.lap(widget.map, widget.clock, widget.laps[i]);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.paused && job != null) stop();
  }

  Future<void> load() async {
    try {
      cache =
          widget.local ?? await ReelCache.day(widget.clock.day.points.first.t);
      if (widget.local == null) await cache!.load();
    } catch (_) {
      message = 'Camera storage unavailable. 3D replay still works.';
    }
    if (!mounted) return;
    setState(() => pending = false);
    final pos = widget.resume;
    if (pos != null && parts(widget.selected).isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) play(widget.selected, resume: pos);
      });
    }
  }

  static const radio = MethodChannel('driftline/camera-radio');
  bool scanning = false, waiting = false, stopped = false, helper = false;
  bool foreground = true;
  int attempt = 0;
  Future<void> disconnect() async {
    if (!helper) return;
    helper = false;
    try {
      await radio.invokeMethod<void>('release');
    } catch (_) {}
  }

  void stop() {
    stopped = true;
    attempt++;
    job?.cancel();
    unawaited(disconnect());
  }

  Future<void> wake() async {
    if (stopped || scanning || !waiting) return;
    final token = attempt;
    setState(() {
      scanning = true;
      helper = true;
      message = 'Looking for your GoPro…';
    });
    bool active() => mounted && token == attempt && !stopped && waiting;
    try {
      final found = await radio.invokeListMethod<dynamic>('scan') ?? [];
      if (!active()) return;
      if (found.isEmpty) {
        message = 'No GoPro found. Enable pairing on the camera and disconnect other Bluetooth apps.';
        return;
      }
      if (!mounted) return;
      final key = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Choose your GoPro'),
          children: [
            for (final c in found)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, c['id']),
                child: Text(c['name']),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
      if (!active()) return;
      if (key == null) {
        message = 'Join your camera’s Wi-Fi to continue.';
        return;
      }
      setState(() => message = 'Confirm pairing on your phone and GoPro.');
      await radio.invokeMethod<bool>('enable', key);
      if (active()) {
        message = 'GoPro Wi-Fi is on. Join it in Control Center. Sync starts here when connected.';
      }
    } on PlatformException catch (e) {
      if (active()) {
        message = e.message ?? 'Could not activate Wi-Fi.';
      }
    } catch (_) {
      if (active()) {
        message = 'Could not activate camera Wi-Fi. Use the camera’s pairing app if needed.';
      }
    } finally {
      if (mounted) {
        setState(() => scanning = false);
      }
    }
  }

  Future<void> sync() async {
    if (job != null || pending || cache == null) return;
    final token = ++attempt;
    setState(() {
      stopped = false;
      pending = true;
      waiting = true;
      message = 'Looking for camera Wi-Fi…';
    });
    final client = widget.transport?.call() ?? http.Client();
    bool active() => mounted && attempt == token && !stopped;
    try {
      ActionBrand? brand;
      int ticks = 0;
      while (active() && ticks < 60) {
        if (foreground && !scanning) {
          brand = await (widget.network ?? currentCameraNetwork)();
          if (brand != null) break;
          if (ticks++ == 0 && active()) {
            setState(
              () => message = 'Waiting for Wi-Fi. Sync starts automatically.',
            );
          }
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!active()) return;
      if (brand == null) {
        throw const CameraProblem(
          'No camera network. Join your camera’s Wi-Fi and retry.',
        );
      }
      final insta = brand == ActionBrand.insta;
      final prefs = await SharedPreferences.getInstance();
      final markers =
          prefs.getStringList(insta ? Shutter.instaStarts : Shutter.goStarts) ??
          [];
      if (!active() || !foreground) return;
      // Full-size Wi-Fi transfers can produce many progress reports per
      // frame. Never queue stale progress behind the completed result.
      final progressClock = Stopwatch()..start();
      var nextPaint = 0;
      final task = GoProSync(client, cache!, windows, (s) {
        final ms = progressClock.elapsedMilliseconds;
        if (active() && ms >= nextPaint && message != s) {
          nextPaint = ms + 200;
          setState(() => message = s);
        }
      }, markers: markers.map(int.tryParse).whereType<int>().toList());
      setState(() {
        waiting = false;
        job = task;
        message = 'Checking ${insta ? 'Insta360' : 'GoPro'}…';
      });
      // Require an identified camera before requesting its media.
      await Shutter(brand, client).check();
      task.check();
      message = await task.sync(originals: originals, insta: insta);
    } on CameraProblem catch (e) {
      message = e.text;
    } on FileSystemException {
      message = 'Check free space on your phone and retry.';
    } catch (_) {
      message = 'Camera unavailable. Stop filming, check Wi-Fi and allow Local Network.';
    } finally {
      client.close();
      job = null;
      await disconnect();
      if (mounted) {
        setState(() {
          pending = false;
          waiting = false;
          if (stopped) message = 'Sync stopped. Completed clips are saved.';
        });
      }
    }
  }

  void pov(int i, double t) {
    Navigator.pop<SwitchToPov>(context, (run: i, time: t));
  }

  Future<void> play(int i, {double resume = 0}) async {
    final line = path(i), slices = parts(i);
    if (slices.isEmpty) return;
    final target =
        windows[i].start + (ClipClock.of(line).wall(resume) * 1000).round();
    final exact = slices.any((s) => s.start <= target && target < s.end);
    if (!exact && resume > 0) {
      setState(
        () => message = 'No footage at this moment. Tap Footage to play the filmed sections.',
      );
      return;
    }
    final t = await Navigator.push<double>(
      context,
      MaterialPageRoute(
        builder: (_) => GoProPlayer(line, cache!, slices, target),
      ),
    );
    if (!mounted) return;
    if (t != null) {
      pov(i, t);
    }
  }

  Future<void> edit(bool clear) async {
    final c = cache;
    if (c == null || pending) return;
    int shift = c.shift;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(clear ? 'Clear this day’s clips?' : 'Adjust camera time'),
          content: clear
              ? const Text(
                  'Removes the cached videos and timing adjustment from this phone. Your GPS history and camera originals stay intact.',
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Move all clips earlier (−) or later (+) on this day. Sync again to check for additional matches.',
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '${shift > 0 ? '+' : ''}${(shift / 1000).toStringAsFixed(1)} s',
                      style: const TextStyle(color: frost, fontSize: 22),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        for (final n in [
                          -3600000,
                          -60000,
                          -1000,
                          -100,
                          100,
                          1000,
                          60000,
                          3600000,
                        ])
                          TextButton(
                            onPressed: () => refresh(
                              () => shift = (shift + n).clamp(
                                -50400000,
                                50400000,
                              ),
                            ),
                            child: Text(
                              '${n > 0 ? '+' : '−'}${n.abs() == 3600000
                                  ? '1h'
                                  : n.abs() == 60000
                                  ? '1m'
                                  : n.abs() == 1000
                                  ? '1s'
                                  : '0.1s'}',
                            ),
                          ),
                      ],
                    ),
                    TextButton(
                      onPressed: () => refresh(() => shift = 0),
                      child: const Text('Reset'),
                    ),
                  ],
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(clear ? 'Clear' : 'Apply'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => pending = true);
    try {
      if (clear) {
        await c.clear();
      } else {
        c.shift = shift;
        await c.save();
      }
      message = clear ? 'Local copies removed.' : 'Time adjusted for this day.';
    } catch (_) {
      message = 'Could not update the local cache.';
    }
    if (mounted) setState(() => pending = false);
  }

  Widget run(int i) {
    final clips = parts(i),
        lap = widget.laps[i],
        length = windows[i].end - windows[i].start;
    final filmed = clips.fold(0, (a, b) => a + b.duration);
    final t = DateTime.fromMillisecondsSinceEpoch(windows[i].start)
        .toString()
        .substring(11, 19);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xff102438),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            lap.name,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            '$t   /   ${stamp(length / 1000)} elapsed',
            style: const TextStyle(color: muted, fontSize: 13),
          ),
          if (filmed > 0) ...[
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, box) => SizedBox(
                height: 6,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Stack(
                    children: [
                      const Positioned.fill(
                        child: ColoredBox(color: Color(0xff31465a)),
                      ),
                      for (final c in clips)
                        Positioned(
                          left:
                              (c.start - windows[i].start) *
                              box.maxWidth /
                              length,
                          width: c.duration * box.maxWidth / length,
                          top: 0,
                          bottom: 0,
                          child: const ColoredBox(color: frost),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              '${stamp(filmed / 1000)} filmed  ·  ${clips.length} ${clips.length == 1 ? 'clip' : 'clips'}',
              style: const TextStyle(color: frost, fontSize: 13),
            ),
          ],
          const SizedBox(height: 9),
          Wrap(
            spacing: 10,
            runSpacing: 3,
            children: [
              if (clips.isNotEmpty)
                FilledButton.icon(
                  onPressed: pending ? null : () => play(i),
                  icon: const Icon(Icons.play_arrow, size: 19),
                  label: const Text('Footage'),
                ),
              OutlinedButton.icon(
                onPressed: pending ? null : () => pov(i, 0),
                icon: const Icon(Icons.terrain_outlined, size: 19),
                label: const Text('3D POV'),
              ),
              if (clips.isEmpty && cache?.takes.isNotEmpty == true)
                const Text('No matching clip', style: TextStyle(color: muted)),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final clips = cache?.takes.length ?? 0;
    return Scaffold(
      backgroundColor: ink,
      appBar: AppBar(title: const Text('Camera replay')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 34),
          children: [
            Text(
              '${widget.map.region?.name ?? (widget.map.baker ? 'Mt. Baker' : 'Mountain replay')}   /   ${DateTime.fromMillisecondsSinceEpoch(windows.first.start).toString().substring(0, 10)}',
              style: const TextStyle(
                color: frost,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              clips == 0 ? 'Wireless sync' : 'Your camera runs',
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: -.8,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              clips == 0
                  ? waiting
                        ? 'Join your camera’s Wi-Fi, then return here.'
                        : 'Stop filming. Tap sync, then join your GoPro or Insta360 Wi-Fi if asked. Driftline matches videos to runs by time.'
                  : '${cache!.takes.values.first.source.brand}  ·  $clips cached  ·  ${((cache?.used ?? 0) / 1048576).toStringAsFixed(1)} MB  ·  Available offline',
              style: const TextStyle(color: muted, height: 1.4),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: pending
                  ? (job == null && !waiting ? null : stop)
                  : cache == null
                  ? null
                  : sync,
              icon: Icon(job != null || waiting ? Icons.stop : Icons.wifi),
              label: Text(
                pending
                    ? job == null && !waiting
                          ? "Checking storage…"
                          : "Stop sync"
                    : clips == 0
                    ? 'Sync this day'
                    : 'Sync new clips',
              ),
            ),
            if (job != null || waiting) const LinearProgressIndicator(),
            if (waiting &&
                !stopped &&
                defaultTargetPlatform == TargetPlatform.iOS) ...[
              TextButton.icon(
                onPressed: scanning ? null : wake,
                icon: const Icon(Icons.bluetooth),
                label: const Text('Enable GoPro Wi-Fi'),
              ),
              const Text(
                'GoPro: put the camera in pairing mode before tapping above. Insta360: turn on Wi-Fi on the camera. Choose the network in Control Center.',
                style: TextStyle(color: muted),
              ),
            ],
            if (message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(message, style: const TextStyle(color: frost)),
              ),
            const SizedBox(height: 8),
            Text(
              clips == 0
                  ? 'Leave the card in your camera. No uploads. GoPro uses previews. Insta360 uses single-lens MP4 originals. Keep this screen open. Limit: 2 GiB by default.'
                  : 'Mint shows filmed sections. Matches are estimates based on timestamps, not GPS from the camera.',
              style: const TextStyle(color: muted, fontSize: 13, height: 1.35),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text(
                'Timing & storage',
                style: TextStyle(fontSize: 14),
              ),
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Allow larger transfers'),
                  subtitle: const Text(
                    'Up to 8 GiB per day. Allows GoPro originals when previews are missing. Insta360 copies the full video.',
                  ),
                  value: originals,
                  onChanged: pending
                      ? null
                      : (v) => setState(() => originals = v),
                ),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: pending ? null : () => edit(false),
                      child: Text(
                        'Adjust time · ${((cache?.shift ?? 0) / 1000).toStringAsFixed(1)}s',
                      ),
                    ),
                    TextButton(
                      onPressed: pending ? null : () => edit(true),
                      child: const Text('Clear cache'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final i in [
              widget.selected,
              ...List.generate(
                widget.laps.length,
                (i) => i,
              ).where((i) => i != widget.selected),
            ])
              run(i),
            const Text(
              'Experimental • Open GoPro and compatible Insta360 OSC cameras. Normal-speed video only, not raw 360°. Copies may be cleared by your phone.',
              style: TextStyle(color: muted, fontSize: 12, height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}

/// Local decoding only. No seek per frame. Prepare the next chapter ahead of time.
class GoProPlayer extends StatefulWidget {
  final LinePath line;
  final ReelCache cache;
  final List<ReelPart> parts;
  final int target;
  const GoProPlayer(
    this.line,
    this.cache,
    this.parts,
    this.target, {
    super.key,
  });
  @override
  State<GoProPlayer> createState() => _GoProPlayerState();
}

class _GoProPlayerState extends State<GoProPlayer> with WidgetsBindingObserver {
  late final clock = ClipClock.of(widget.line);
  late final epoch = widget.line.clock.day.points[widget.line.first].t;
  late final length = widget.line.clock.day.points[widget.line.last].t - epoch;
  late final clips = widget.parts;
  int index = 0, token = 0;
  VideoPlayerController? video, next;
  int prepared = -1, failedWarm = -1;
  Future<void>? warming;
  bool loading = true, ended = false, paused = false, drag = false;
  int? thumb;
  String? error;
  ReelPart get part => clips[index];
  int get wall =>
      thumb ??
      (part.start -
              part.fileStart +
              (video?.value.position.inMilliseconds ?? part.fileStart))
          .clamp(part.start, part.end);
  int find(int at) {
    final n = clips.indexWhere((s) => s.end > at);
    return n < 0 ? clips.length - 1 : n;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    open(widget.target, true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    paused = state != AppLifecycleState.resumed;
    if (paused) video?.pause();
  }

  @override
  void dispose() {
    token++;
    WidgetsBinding.instance.removeObserver(this);
    video?.removeListener(tick);
    video?.dispose();
    next?.dispose();
    super.dispose();
  }

  void warm() {
    if (index + 1 >= clips.length ||
        next != null ||
        loading ||
        paused ||
        failedWarm == index + 1) {
      return;
    }
    final c = clips[index + 1];
    prepared = index + 1;
    final player = VideoPlayerController.file(widget.cache.file(c.take));
    next = player;
    warming = player
        .initialize()
        .then((_) async {
          if (next == player && c.fileStart > 0) {
            await player.seekTo(Duration(milliseconds: c.fileStart));
          }
        })
        .catchError((Object _) {
          if (next == player) {
            failedWarm = prepared;
            next = null;
            prepared = -1;
            player.dispose();
          }
        });
  }

  Future<void> open(int target, bool autoplay) async {
    final id = ++token;
    failedWarm = -1;
    final n = find(target), clip = clips[n];
    final reuse =
        n == index &&
        video?.value.isInitialized == true &&
        video?.value.hasError == false;
    final old = video;
    old?.removeListener(tick);
    final pre = prepared == n ? next : null;
    final init = warming;
    if (pre == null && next != null) next!.dispose();
    next = null;
    prepared = -1;
    warming = null;
    final player = reuse
        ? old!
        : pre ?? VideoPlayerController.file(widget.cache.file(clip.take));
    setState(() {
      video = player;
      index = n;
      loading = true;
      error = null;
      thumb = null;
      ended = false;
      drag = false;
    });
    try {
      if (!reuse) {
        if (old != null) {
          unawaited(old.dispose());
        }
        if (id != token) return;
        if (pre == null) {
          await player.initialize().timeout(const Duration(seconds: 20));
        } else {
          await init?.timeout(const Duration(seconds: 20));
        }
      } else {
        await player.pause();
      }
      if (id != token) return;
      if (!player.value.isInitialized || player.value.hasError) {
        throw const FormatException();
      }
      final pos =
          clip.fileStart +
          (target - clip.start).clamp(0, math.max(0, clip.duration - 200));
      if ((player.value.position.inMilliseconds - pos).abs() > 20) {
        await player.seekTo(Duration(milliseconds: pos.toInt()));
      }
      if (id != token) return;
      setState(() => loading = false);
      player.addListener(tick);
      if (autoplay && !paused) await player.play();
    } catch (_) {
      if (id == token) {
        setState(() {
          error =
              'Can’t decode this clip. Try the preview or switch to 3D POV.';
          loading = false;
        });
      }
    }
  }

  Future<void> captions() async {
    final clip = part;
    await video?.pause();
    try {
      final text = clipCaptions(
        widget.line,
        clock,
        (clip.take.start + clip.offset - epoch) / 1000,
        clip.take.length,
      );
      if (text.isEmpty) throw const FormatException();
      final f = File(
        '${(await getTemporaryDirectory()).path}/Driftline-${DateTime.now().millisecondsSinceEpoch}.srt',
      );
      await f.writeAsString(text);
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(f.path, mimeType: 'application/x-subrip')],
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not share GPS captions.')),
        );
      }
    }
  }

  void tick() {
    final v = video;
    if (!mounted || v == null || loading || drag || ended) return;
    if (v.value.hasError) {
      setState(() => error = 'Playback stopped. Retry or switch to 3D POV.');
      return;
    }
    if (v.value.isPlaying && part.end - wall < 6000 && wall < part.end) warm();
    if (wall >= part.end || v.value.isCompleted) {
      if (index + 1 < clips.length) {
        open(clips[index + 1].start, true);
        return;
      }
      ended = true;
      v.pause();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final v = video,
        t = clock.gps((wall - epoch) / 1000),
        wide = MediaQuery.sizeOf(context).aspectRatio > 1.4;
    final gap = index > 0
        ? part.start - clips[index - 1].end
        : part.start - epoch;
    final frame = v != null && v.value.isInitialized && error == null
        ? AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v))
        : const SizedBox.shrink();
    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          t == null ? 'No GPS at this moment' : clipReading(widget.line.eye(t)),
          style: const TextStyle(
            color: frost,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
        Row(
          children: [
            IconButton(
              onPressed: loading ? null : () => open(part.start, true),
              icon: const Icon(Icons.replay),
            ),
            IconButton(
              onPressed: loading || v == null
                  ? null
                  : () => ended || error != null
                        ? open(clips.first.start, true)
                        : v.value.isPlaying
                        ? v.pause()
                        : v.play(),
              icon: Icon(
                v?.value.isPlaying == true ? Icons.pause : Icons.play_arrow,
              ),
            ),
            Expanded(
              child: Slider(
                value: ((wall - epoch) / length).clamp(0.0, 1.0),
                onChangeStart: (_) {
                  drag = true;
                  v?.pause();
                },
                onChanged: loading
                    ? null
                    : (x) =>
                          setState(() => thumb = epoch + (x * length).round()),
                onChangeEnd: (x) => open(epoch + (x * length).round(), true),
              ),
            ),
            Text('${stamp((wall - epoch) / 1000)} / ${stamp(length / 1000)}'),
          ],
        ),
        if (!wide)
          Text(
            '${part.take.source.label}   ·   ${part.take.basis}  ·  ${part.take.full ? 'Original' : 'Preview'}',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
        if (!wide && gap > 1000)
          Text(
            '${stamp(gap / 1000)} without footage before this clip',
            style: const TextStyle(color: gold, fontSize: 12),
          ),
        if (!wide && clips.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, c) in clips.indexed)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        'Clip ${i + 1}  ·  ${stamp((c.start - epoch) / 1000)}',
                      ),
                      selected: index == i,
                      onSelected: loading ? null : (_) => open(c.start, true),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                const BackButton(),
                Expanded(
                  child: Text(
                    widget.line.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  onPressed: loading ? null : captions,
                  tooltip: 'Share GPS captions for this clip',
                  icon: const Icon(Icons.closed_caption_outlined),
                ),
                TextButton.icon(
                  onPressed: t == null || loading
                      ? null
                      : () => Navigator.pop(context, t),
                  icon: const Icon(Icons.terrain_outlined),
                  label: const Text('3D POV'),
                ),
              ],
            ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(child: frame),
                  if (loading) const Center(child: CircularProgressIndicator()),
                  if (error != null)
                    Center(child: Text(error!, textAlign: TextAlign.center)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: controls,
            ),
          ],
        ),
      ),
    );
  }
}
