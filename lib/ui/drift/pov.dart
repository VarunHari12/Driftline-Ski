// First-person playback. Recorded days only, never a navigation screen.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:webview_flutter/webview_flutter.dart';

import '../../services/mountain.dart';
import '../../services/ride_power.dart';
import 'ride_data.dart';

import 'dart:math' as m;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/drift.dart';
import '../../services/detail_pack.dart';
import 'pov_path.dart';
import 'gopro_day.dart';
import 'pov_world.dart';
import 'scene.dart' show ink, muted;
import '../design/activity.dart';

class PovScreen extends StatefulWidget {
  final Relief map;
  final Playback clock;
  final List<PovLap> cuts;
  final int selected;
  final double start;
  final List<Map<String, dynamic>> notes;
  final List<String> flights;
  const PovScreen(
    this.map,
    this.clock,
    this.cuts,
    this.selected,
    this.start,
    this.notes,
    this.flights, {
    super.key,
  });
  @override
  State<PovScreen> createState() => _PovState();
}

class _PovState extends State<PovScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  WebViewController? gpu;
  bool sent = false, loaded = false, playing = false, closing = false;
  Timer? deadline;
  int epoch = 0;
  LinePath? sentLine;
  String? manualQuality;
  String get mode =>
      manualQuality ?? (RidePower.shared.saving ? 'eco' : 'auto');
  void powerChanged() {
    if (!mounted || manualQuality != null || busy || closing) return;
    setState(() {});
    sync();
  }

  bool get active => loaded ? playing : timer.isActive;
  Map<String, dynamic> controls({bool sync = false}) => {
    if (sync) 't': t,
    'play': playing,
    'stable': stable,
    'trail': trail,
    'rate': rate,
    'look': look,
    'mode': mode,
    'id': epoch,
  };
  Future<void> attach() async {
    if (!Platform.isIOS && !Platform.isAndroid) return;
    try {
      final c = WebViewController();
      await c.setJavaScriptMode(JavaScriptMode.unrestricted);
      await c.addJavaScriptChannel(
        'Peak',
        onMessageReceived: (msg) => message(msg.message),
      );
      await c.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (r) =>
              !sent &&
                  (r.url == 'about:blank' || r.url.startsWith('data:text/html'))
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageFinished: (_) => transfer(c),
        ),
      );
      final html = await rootBundle.loadString('assets/baker/summit.html');
      final code = await rootBundle.loadString('assets/baker/glide.js');
      if (!mounted || closing || busy) return;
      setState(() => gpu = c);
      deadline = Timer(const Duration(seconds: 45), fallback);
      await c.loadHtmlString(html.replaceFirst('</script>', '$code</script>'));
    } catch (_) {
      fallback();
    }
  }

  void fallback() {
    if (!mounted || closing) return;
    deadline?.cancel();
    setState(() {
      gpu = null;
      loaded = false;
      playing = false;
    });
  }

  Future<void> transfer(WebViewController c) async {
    if (sent || !mounted || gpu != c) return;
    try {
      if ((await c.runJavaScriptReturningResult("typeof rideBoot==='function'"))
                  .toString() !=
              'true' ||
          sent ||
          gpu != c) {
        return;
      }
      sent = true;
      final data = await mountainData(widget.map);
      data['runs'] = [
        for (final w in data['items'] as List)
          if (w['kind'] == 'run' &&
              w['grade'] != 'freeride' &&
              w['approx'] != true &&
              w['area'] != true)
            w['p'],
      ];
      data['lifts'] = [
        for (final v in data.remove('items') as List)
          if (v['kind'] == 'lift') v,
      ];
      data.remove('refs');
      data.remove('pitch');
      sentLine = line;
      data['ride'] = rideData(line, controls(sync: true));
      if (!mounted || gpu != c) return;
      for (final literal in await bridgePayload(data)) {
        if (!mounted || gpu != c) return;
        await c.runJavaScript('chunks.push($literal);void 0;');
      }
      if (mounted && gpu == c) await c.runJavaScript('unpack(true);void 0;');
    } catch (_) {
      fallback();
    }
  }

  Future<void> command(String code) async {
    try {
      if (mounted && loaded) await gpu?.runJavaScript('$code;void 0;');
    } catch (_) {
      fallback();
    }
  }

  void sync({bool time = false}) {
    if (!loaded || busy) return;
    if (time) epoch++;
    command('rideControl(${jsonEncode(controls(sync: time))})');
  }

  void message(String msg) {
    if (!mounted || closing || gpu == null) return;
    if (msg == 'failed') {
      fallback();
      return;
    }
    if (msg == 'ready' && !loaded) {
      deadline?.cancel();
      if (busy) {
        fallback();
        return;
      }
      playing = timer.isActive;
      timer.stop();
      setState(() => loaded = true);
      epoch++;
      if (identical(sentLine, line)) {
        sync(time: true);
        return;
      }
      command('rideLoad(${rideMessage(line, controls(sync: true))})');
      return;
    }
    if (!busy && loaded && msg.startsWith('tick:')) {
      final parts = msg.split(':');
      if (parts.length != 4 || int.tryParse(parts[1]) != epoch) return;
      final time = double.tryParse(parts[2]);
      if (time == null || !time.isFinite) return;
      if (playing) {
        setState(() {
          seek(time, notify: false);
          playing = parts[3] == '1';
        });
      }
    }
  }

  Future<Uint8List> exportAt(
    double seconds,
    bool useModel, {
    bool png = false,
  }) async {
    final frame = PovFrame(
      world,
      line,
      seconds,
      film: true,
      trail: trail,
      stable: stable,
    );
    if (!useModel) return frame.pixels(png: png);
    final c = gpu;
    if (c == null) throw StateError('GPU unavailable');
    final raw = await c
        .runJavaScriptReturningResult('rideShot($seconds,$png)')
        .timeout(const Duration(seconds: 12));
    String data = raw.toString();
    if (data.startsWith('"')) data = jsonDecode(data) as String;
    final codec = await ui.instantiateImageCodec(base64Decode(data));
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        return await frame.pixels(png: png, background: image);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  late final world = PovWorld(widget.map);
  late final Ticker timer = createTicker(advance);
  late int pick = widget.selected;
  late LinePath line;
  bool ready = false,
      trail = true,
      stable = false,
      hidden = false,
      busy = false,
      cancel = false;
  double t = 0, rate = 1, look = 0, progress = 0;
  String? error, near;
  int prev = 0, last = -1;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RidePower.shared.addListener(powerChanged);
    unawaited(RidePower.shared.refresh());
    select(pick, widget.start);
    prepare();
    attach();
  }

  Future<void> prepare() async {
    try {
      await world.prepare();
    } catch (_) {
      /* Base geometry is independent of decorative assets. */
    }
    if (!mounted) {
      world.dispose();
      return;
    }
    setState(() => ready = true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    closing = true;
    deadline?.cancel();
    cancel = true;
    RidePower.shared.removeListener(powerChanged);
    timer.dispose();
    if (ready) world.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) {
      pause();
    }
  }

  void select(int n, double start) {
    timer.stop();
    playing = false;
    pick = n;
    last = -1;
    look = 0;
    line = LinePath.lap(
      widget.map,
      widget.clock,
      widget.cuts[n],
      notes: widget.notes,
      flights: widget.flights,
    );
    seek(start, notify: false);
    if (loaded) {
      epoch++;
      command('rideLoad(${rideMessage(line, controls(sync: true))})');
    }
  }

  void seek(double v, {bool notify = true}) {
    t = v.clamp(.0, line.duration);
    if (notify) sync(time: true);
    final i = line.index(t);
    if (i != last) {
      last = i;
      near = line.nearest(line.points[i]);
    }
  }

  void advance(Duration elapsed) {
    final now = elapsed.inMicroseconds;
    if (now - prev < (mode == 'eco' ? 31000 : 15200)) return;
    final dt = (now - prev) / 1000000;
    prev = now;
    setState(() {
      seek(t + dt * rate);
      if (t >= line.duration) timer.stop();
    });
  }

  void pause() {
    if (loaded && playing) {
      setState(() => playing = false);
      sync(time: true);
    }
    if (timer.isActive) setState(timer.stop);
  }

  void toggle() {
    if (loaded) {
      setState(() {
        if (t >= line.duration) seek(0, notify: false);
        playing = !playing;
      });
      sync(time: true);
      return;
    }
    if (timer.isActive) {
      pause();
      return;
    }
    setState(() {
      if (t >= line.duration) seek(0);
      prev = 0;
      timer.start();
    });
  }

  Widget box(Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xe2091a2c),
      borderRadius: BorderRadius.circular(20),
    ),
    child: child,
  );
  Widget button(
    String tip,
    IconData icon,
    VoidCallback action, {
    bool on = false,
  }) => IconButton(
    tooltip: tip,
    onPressed: action,
    icon: Icon(icon, size: 22, color: on ? frost : Colors.white),
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
  );
  Future<void> list(bool moments) async {
    pause();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ink,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          children: [
            Text(
              moments ? 'Run moments' : 'Full runs',
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            if (moments) ...[
              const Text(
                'Tap a moment to start two seconds before it. Vertical gold lines mark skipped GPS gaps. Teal to blue to pink shows increasing speed. Drag the view to look around. Tap the snow to hide controls.',
                style: TextStyle(color: muted, height: 1.4),
              ),
              for (final e in line.events)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.circle, size: 12, color: e.tint),
                  title: Text(e.label),
                  subtitle: Text(
                    e.source,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(stamp(e.time)),
                  onTap: () {
                    setState(() => seek(e.time - 2));
                    Navigator.pop(ctx);
                  },
                ),
              const Divider(),
              Text(
                'GPS reconstruction · ${world.map.spacing.toStringAsFixed(1)} m elevation grid. Camera direction, snow, tree locations and ski movement are simulated. Terrain cues are estimates, not proof of a jump or a safe route. Cliffs are shown only where mapped. A line can show through a ridge.',
                style: const TextStyle(color: muted, height: 1.4),
              ),
              const SizedBox(height: 10),
              const Text(
                'For future air estimates turn on Estimate airtime in map tools before recording. Older jump totals have no timestamps. Use Log route moment on the 3D replay to tag a jump or drop yourself.',
                style: TextStyle(color: muted, height: 1.4),
              ),
            ] else ...[
              const Text(
                'One run per lift. Brief GPS dropouts use estimated motion. Longer gaps and recording breaks are skipped.',
                style: TextStyle(color: muted),
              ),
              for (int i = 0; i < widget.cuts.length; i++)
                ListTile(
                  selected: i == pick,
                  selectedColor: frost,
                  leading: Icon(i == pick ? Icons.play_circle : rideIcon),
                  title: Text(widget.cuts[i].name),
                  subtitle: Text(widget.cuts[i].detail),
                  onTap: () {
                    setState(() => select(i, 0));
                    Navigator.pop(ctx);
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> share() async {
    pause();
    final fps = loaded ? 60 : 30;
    final clip = PovMovie.highlight(line.duration, t, fps);
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: ink,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Share POV',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text(
                'The vertical export shows your mountain, line and stats. Private tags, notes and raw GPS data are excluded. Camera faces forward. Keep Driftline open during export.',
                style: TextStyle(height: 1.4, color: muted),
              ),
              const SizedBox(height: 12),
              if (Platform.isIOS || Platform.isAndroid) ...[
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'full'),
                  icon: const Icon(Icons.movie_outlined),
                  label: Text('Full run · ${stamp(line.duration)} · 30 fps'),
                ),
                if (loaded)
                  OutlinedButton(
                    onPressed: () => Navigator.pop(ctx, 'fine'),
                    child: Text('Full run · ${stamp(line.duration)} · 60 fps'),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    'From the top at 1×. Short dropouts may be interpolated; longer gaps are skipped. Allow about ${(line.duration * .65).ceil()} MB at 30 fps or ${(line.duration * 1.5).ceil()} MB at 60 fps. Long exports can take several minutes.',
                    style: const TextStyle(color: muted),
                  ),
                ),
                if (line.duration > 12)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'clip'),
                    icon: const Icon(Icons.content_cut),
                    label: Text(
                      '12 s clip · ${stamp(clip.start)} – ${stamp(clip.start + clip.length)}',
                    ),
                  ),
              ],
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'still'),
                child: const Text('Share current frame'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final movie = choice != 'still';
    final plan = choice == 'clip'
        ? clip
        : PovMovie.full(line.duration, choice == 'fine' ? 60 : 30);
    setState(() {
      busy = true;
      cancel = false;
      progress = 0;
      error = null;
    });
    const channel = MethodChannel('driftline/movie');
    final useModel = loaded;
    bool opened = false;
    try {
      final dir = await getTemporaryDirectory();
      final f = File(
        '${dir.path}/DRIFT-POV-${DateTime.now().microsecondsSinceEpoch}.${movie ? 'mp4' : 'png'}',
      );
      if (movie) {
        final count = plan.frames;
        await channel.invokeMethod<void>('beginRun', {
          'path': f.path,
          'fps': plan.fps,
          'count': count,
        });
        opened = true;
        for (int i = 0; i < count; i++) {
          if (!mounted || cancel) return;
          final bytes = await exportAt(plan.sample(i), useModel);
          if (!mounted || cancel) return;
          await channel.invokeMethod<void>('frame', bytes);
          if (mounted && (i % 6 == 0 || i + 1 == count)) {
            setState(() => progress = (i + 1) / count);
          }
        }
        if (cancel) return;
        await channel.invokeMethod<void>('end');
        opened = false;
      } else {
        await f.writeAsBytes(
          await exportAt(t, useModel, png: true),
          flush: true,
        );
      }
      if (!mounted || cancel) return;
      final view = context.findRenderObject() as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(f.path, mimeType: movie ? 'video/mp4' : 'image/png')],
          sharePositionOrigin: view.localToGlobal(Offset.zero) & view.size,
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Export failed. Check storage and try again.');
      }
    } finally {
      if (opened) {
        try {
          await channel.invokeMethod<void>('cancel');
        } catch (_) {}
      }
      if (mounted) {
        setState(() => busy = false);
        sync(time: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context),
        short = size.height < 535,
        small = size.width < 375;
    final e = line.eye(t), event = line.active(t);
    final credit = widget.map.region?.national == true
        ? '$skiCredit · Mapzen / USGS'
        : '© OpenStreetMap · Mapzen / USGS${widget.map.forest != null ? ' · ESA WorldCover 2021 · USDA' : ''}';
    final title = widget.map.region?.name ?? 'GPS replay';
    final panel = box(
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!short)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 9, 0),
                child: Row(
                  children: [
                    Text(
                      stamp(t),
                      style: const TextStyle(
                        color: frost,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${ft(e.elevation)}   /   ${stamp(line.duration)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            if (!short)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (ev) {
                    pause();
                    final w =
                        (context.findRenderObject() as RenderBox).size.width;
                    setState(
                      () =>
                          seek(ev.localPosition.dx / (w - 72) * line.duration),
                    );
                  },
                  child: CustomPaint(
                    size: const Size(double.infinity, 35),
                    painter: _SpeedLine(line, t),
                  ),
                ),
              ),
            Row(
              children: [
                button(
                  active ? 'Pause POV' : 'Play POV',
                  active
                      ? Icons.pause_rounded
                      : t >= line.duration
                      ? Icons.replay
                      : Icons.play_arrow_rounded,
                  toggle,
                  on: true,
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 11,
                      ),
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                    ),
                    child: Slider(
                      value: t,
                      min: 0,
                      max: line.duration,
                      activeColor: frost,
                      inactiveColor: const Color(0x55537996),
                      onChanged: (v) {
                        pause();
                        setState(() => seek(v));
                      },
                    ),
                  ),
                ),
                PopupMenuButton<double>(
                  tooltip: 'POV speed',
                  initialValue: rate,
                  onSelected: (v) {
                    setState(() => rate = v);
                    sync();
                  },
                  itemBuilder: (_) => [
                    for (final v in [.25, .5, 1.0, 2.0, 4.0, 8.0])
                      PopupMenuItem(
                        value: v,
                        child: Text('${v % 1 == 0 ? v.toInt() : v}×'),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 7,
                    ),
                    child: Text(
                      '${rate % 1 == 0 ? rate.toInt() : rate}×',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: frost,
                      ),
                    ),
                  ),
                ),
                button('Action camera', Icons.videocam_outlined, () async {
                  pause();
                  final target = await Navigator.push<SwitchToPov>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CameraDay(
                        widget.map,
                        widget.clock,
                        widget.cuts,
                        pick,
                        resume: t,
                      ),
                    ),
                  );
                  if (mounted && target != null) {
                    setState(() {
                      if (pick == target.run) {
                        seek(target.time);
                      } else {
                        select(target.run, target.time);
                      }
                    });
                  }
                }),
                button('Run moments', Icons.flag_outlined, () => list(true)),
              ],
            ),
          ],
        ),
      ),
    );
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: ink,
        body: !ready
            ? const Center(child: CircularProgressIndicator())
            : Stack(
                fit: StackFit.expand,
                children: [
                  if (gpu != null)
                    IgnorePointer(child: WebViewWidget(controller: gpu!)),
                  GestureDetector(
                    key: const Key('pov-view'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => hidden = !hidden),
                    onHorizontalDragUpdate: (d) => setState(() {
                      look = (look - d.delta.dx / size.width * 1.6).clamp(
                        -1.45,
                        1.45,
                      );
                      sync();
                    }),
                    onHorizontalDragEnd: (_) => setState(() {
                      look = 0;
                      sync();
                    }),
                    onHorizontalDragCancel: () => setState(() {
                      look = 0;
                      sync();
                    }),
                    child: loaded
                        ? const SizedBox.expand()
                        : RepaintBoundary(
                            child: CustomPaint(
                              painter: PovFrame(
                                world,
                                line,
                                t,
                                look: look,
                                trail: trail,
                                stable: stable,
                              ),
                            ),
                          ),
                  ),
                  if (!hidden)
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xbb07192b),
                              Color(0x0007192b),
                              Color(0x0007192b),
                              Color(0x8807192b),
                            ],
                            stops: [0, .27, .7, 1],
                          ),
                        ),
                      ),
                    ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Stack(
                        children: [
                          if (!hidden) ...[
                            Row(
                              children: [
                                box(
                                  button(
                                    'Exit POV',
                                    Icons.chevron_left,
                                    () => Navigator.pop(context),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: box(
                                    InkWell(
                                      onTap: () => list(false),
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          13,
                                          6,
                                          8,
                                          6,
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    '${loaded
                                                        ? 'POV 3D'
                                                        : gpu == null
                                                        ? 'POV'
                                                        : 'LOADING 3D'}   /   ${title.toUpperCase()}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: frost,
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      letterSpacing: .8,
                                                    ),
                                                  ),
                                                  Text(
                                                    line.name,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 15,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const Icon(
                                              Icons.expand_more,
                                              color: Colors.white,
                                              size: 17,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                box(
                                  button('Share POV', Icons.ios_share, share),
                                ),
                              ],
                            ),
                            Positioned(
                              top: 56,
                              left: 1,
                              child: box(
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    13,
                                    8,
                                    13,
                                    9,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        mph(e.speed),
                                        style: TextStyle(
                                          fontSize: short ? 19 : 25,
                                          color: Colors.white,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -.6,
                                        ),
                                      ),
                                      Text(
                                        '${(-m.atan(e.pitch) * 180 / m.pi).round()}°  /  EST. PITCH',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          color: frost,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      if (near != null && !short)
                                        SizedBox(
                                          width: small ? 86 : 118,
                                          child: Text(
                                            'Near $near',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 56,
                              right: 0,
                              child: box(
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    button(
                                      'Speed line',
                                      Icons.timeline,
                                      () => setState(() {
                                        trail = !trail;
                                        sync();
                                      }),
                                      on: trail,
                                    ),
                                    button(
                                      'Level camera',
                                      Icons.horizontal_rule,
                                      () => setState(() {
                                        stable = !stable;
                                        sync();
                                      }),
                                      on: stable,
                                    ),
                                    if (loaded)
                                      PopupMenuButton<String>(
                                        tooltip: 'POV quality',
                                        initialValue: mode,
                                        onSelected: (s) {
                                          setState(() => manualQuality = s);
                                          sync();
                                        },
                                        icon: Icon(
                                          mode == 'eco'
                                              ? Icons.battery_saver_outlined
                                              : mode == 'fast'
                                              ? Icons.speed
                                              : mode == 'fine'
                                              ? Icons.hd_outlined
                                              : Icons.auto_awesome_outlined,
                                          color: frost,
                                          size: 21,
                                        ),
                                        itemBuilder: (_) => const [
                                          PopupMenuItem(
                                            value: 'auto',
                                            child: Text('Adaptive'),
                                          ),
                                          PopupMenuItem(
                                            value: 'eco',
                                            child: Text('Battery • 30 fps cap'),
                                          ),
                                          PopupMenuItem(
                                            value: 'fast',
                                            child: Text(
                                              'Smooth • fewer pixels',
                                            ),
                                          ),
                                          PopupMenuItem(
                                            value: 'fine',
                                            child: Text(
                                              'Detail • sharper snow',
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            if (event != null || error != null)
                              Positioned(
                                left: short ? 110 : 10,
                                right: short ? 90 : 10,
                                bottom: short ? 83 : 157,
                                child: Center(
                                  child: box(
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 7,
                                        horizontal: 14,
                                      ),
                                      child: Text(
                                        error ?? event!.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: event?.tint ?? ember,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              left: short ? size.width * .17 : 0,
                              right: short ? size.width * .17 : 0,
                              bottom: short ? 20 : 32,
                              child: panel,
                            ),
                          ],
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: IgnorePointer(
                              child: Text(
                                'SIMULATED   ·   $credit',
                                textAlign: TextAlign.center,
                                maxLines: 3,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  height: 1.1,
                                  shadows: [
                                    Shadow(color: Colors.black, blurRadius: 4),
                                    Shadow(color: Colors.black, blurRadius: 2),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (busy)
                    ColoredBox(
                      color: const Color(0xaa051526),
                      child: Center(
                        child: box(
                          Padding(
                            padding: const EdgeInsets.all(22),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(
                                  value: progress == 0 ? null : progress,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Rendering POV · ${(progress * 100).round()}%',
                                ),
                                TextButton(
                                  onPressed: () => cancel = true,
                                  child: const Text('Cancel export'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _SpeedLine extends CustomPainter {
  final LinePath line;
  final double time;
  const _SpeedLine(this.line, this.time);
  @override
  bool shouldRepaint(_SpeedLine old) => line != old.line || time != old.time;
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final top = m.max(5.0, line.speeds.reduce(m.max));
    Offset pt(int i) => Offset(
      s.width * line.times[i] / line.duration,
      s.height - 3 - line.speeds[i] / top * (s.height - 14),
    );
    for (int i = 1; i < line.points.length; i++) {
      if (line.cuts.contains(i)) {
        c.drawLine(
          Offset(pt(i).dx, 2),
          Offset(pt(i).dx, s.height),
          p..color = gold,
        );
      } else {
        c.drawLine(pt(i - 1), pt(i), p..color = traceColor(line.speeds[i]));
      }
    }
    for (final e in line.events) {
      c.drawCircle(
        Offset(s.width * e.time / line.duration, 6),
        3,
        p..color = e.tint,
      );
    }
    final x = s.width * time / line.duration;
    c.drawLine(
      Offset(x, 2),
      Offset(x, s.height),
      p
        ..color = Colors.white
        ..strokeWidth = 1.6,
    );
  }
}
