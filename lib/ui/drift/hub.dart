import '../../services/local_only.dart';
// Driftline, Dec 2026 • GPL-3.0
import 'dart:async';
import '../../services/wrist.dart';

import 'package:geolocator/geolocator.dart' as geo;

import '../../services/location_sources.dart' show foregroundLocationSource;

import 'dart:io' show Platform;

import '../../core/route_guide.dart';
import '../../services/mountain_route.dart';

import 'package:url_launcher/url_launcher.dart' show launchUrl, LaunchMode;

import 'package:flutter/scheduler.dart' show Ticker;

import 'dart:ui' as ui;
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/day_profile.dart';
import '../../core/drift.dart';
import '../../core/format.dart';
import '../../core/map_way.dart';
import '../../core/geo.dart';
import '../../core/track_analysis.dart';
import '../../services/drift_relief.dart';
import '../../services/detail_pack.dart';
import '../app_scope.dart';
import '../terrain_safety.dart';
import '../theme.dart' show DifficultyDot;
import '../widgets.dart';
import 'field.dart';
import 'scene.dart';
import 'conditions.dart';
import 'status.dart';
import '../../core/operations.dart';
import 'studio.dart';
import 'pov.dart';
import 'gopro_day.dart';
import 'camera_remote.dart';

import 'package:flutter/foundation.dart' show Factory, compute;
import 'package:flutter/gestures.dart' show EagerGestureRecognizer;
import 'package:flutter/services.dart' show rootBundle;
import 'package:webview_flutter/webview_flutter.dart';

import '../../services/mountain.dart';
import 'pov_path.dart';
import 'atlas.dart';
import '../../services/ride_sensors.dart';
import '../../services/ride_power.dart';
import '../../core/season.dart';
import '../../core/track_point.dart';

import 'rider.dart';
import 'replay_marker.dart';
import '../../services/replay_style.dart';
import 'skier3d.dart';
import 'inspect3d.dart';
import 'run_lab.dart';
import '../../core/run_metrics.dart';
import '../../services/kit.dart';
import '../design/activity.dart';
part 'full.dart';
part 'mountain_view.dart';
part 'navigator.dart';
part 'detail.dart';

// Direct taps open the last mountain (or the current fix when recording).
// Friend focus and classic directions still reach their own map surface.
Future<void> openMountainTab(BuildContext context) async {
  if (!Platform.isIOS && !Platform.isAndroid) return;
  final t = AppScope.of(context).tracking;
  final f = t.lastFix;
  final maps = await regions();
  final key = (await SharedPreferences.getInstance()).getString(
    'drift.lastMap',
  );
  final nearby = t.isRecording && f != null ? await matchRegion([f]) : null;
  final area =
      nearby ?? maps.where((r) => r.cacheKey == key).firstOrNull ?? maps.first;
  if (!context.mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => DriftHub(
        day: t.today,
        profile: DayProfile.empty,
        area: area,
        live: t.isRecording,
      ),
    ),
  );
}

Future<void> openAtlas(BuildContext context) async {
  final tracking = AppScope.of(context).tracking;
  String query = '';
  final area = await Navigator.push<Region>(
    context,
    MaterialPageRoute(builder: (_) => Atlas(onQuery: (v) => query = v)),
  );
  if (area == null || !context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => DriftHub(
        day: tracking.today,
        profile: DayProfile.empty,
        area: area,
        live: tracking.isRecording,
        query: query,
      ),
    ),
  );
}

class HubLink extends StatelessWidget {
  final int? day;
  final DayProfile? profile;
  final Segment? selected;
  const HubLink({super.key, this.day, this.profile, this.selected});
  @override
  Widget build(BuildContext context) {
    final replay = profile != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Material(
        color: ink,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: const Icon(Icons.landscape_outlined, color: ice, size: 30),
          trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: ice),
          title: Text(
            replay ? 'Replay in 3D' : 'Search offline ski maps',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          subtitle: Text(
            replay ? 'Speed • laps • journal' : 'US + Canada • detailed 3D',
            style: const TextStyle(color: muted, fontSize: 13),
          ),
          onTap: () {
            final t = AppScope.of(context).tracking;
            final current = profile == null && t.isRecording;
            if (!replay && !current) {
              openAtlas(context);
              return;
            }
            Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => DriftHub(
                  day: day ?? t.today,
                  profile: profile ?? DayProfile.empty,
                  live: current,
                  immersive: current || replay,
                  selected: selected,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class DriftHub extends StatefulWidget {
  final DayProfile profile;
  final Region? area;
  final String query;
  final bool live, immersive;
  final Segment? selected;
  final int day;
  const DriftHub({
    super.key,
    required this.profile,
    this.area,
    this.query = '',
    this.live = false,
    this.immersive = false,
    required this.day,
    this.selected,
  });
  @override
  State<DriftHub> createState() => _DriftHubState();
}

class _DriftHubState extends State<DriftHub>
    with AppState<DriftHub>, WidgetsBindingObserver, TickerProviderStateMixin {
  late Playback clock = Playback(widget.profile);
  late Future<Relief> land = initialLand();
  bool forest = true, crags = true;
  late bool full = widget.immersive;
  bool locked = false, clean = false;
  ReplayStyle get markerStyle {
    final selected = ReplayStyles.current.value;
    // Never hide the user's actual fix when live tracking.
    return !recorded && selected.shape == ReplayShape.hidden
        ? ReplayStyle(shape: ReplayShape.dot)
        : selected;
  }

  Future<void> editMarker() async {
    stop();
    await editReplayMarker(context);
  }

  double lens = 1, startLens = 1;
  // Bound apparent cadence at high replay rates, independent of frame rate.
  double stridePhase = 0;
  Offset offset = Offset.zero, startPoint = Offset.zero, startPan = Offset.zero;
  _Camera? camera;
  void change(VoidCallback fn) => setState(fn);
  Timer? freshness;
  List<TrackPoint> path = [];
  int? lastT;
  Map<String, List<(double, double)>> saved = {};
  String get routeKey => 'drift.routes.v1';
  Future<Relief> initialLand() async {
    if (widget.area != null) return atlasPack(widget.area!, webOnly: detailed);
    if (widget.live) {
      final p = app.tracking.lastFix;
      if (p != null) {
        final r = await matchRegion([p]);
        if (r != null) return atlasPack(r, webOnly: detailed);
      }
    }
    return loadRelief(app, widget.profile.points, webOnly: detailed);
  }

  late final AnimationController glide =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 520),
      )..addListener(() {
        if (mounted) change(() {});
      });
  TrackPoint? fromFix, lastRendered;
  Offset liveDot(DriftView v, TrackPoint fix) {
    final p = fromFix;
    if (p == null ||
        fix.t != lastRendered?.t ||
        glide.isCompleted ||
        !v.land.inside(p.lat, p.lon)) {
      return v.fix(fix);
    }
    return Offset.lerp(
      v.fix(p),
      v.fix(fix),
      Curves.easeOut.transform(glide.value),
    )!;
  }

  void refreshPath() {
    if (!mounted ||
        (detailed && marksReady) ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      return;
    }
    final fix = app.tracking.lastFix, old = lastRendered;
    if (fix?.t != old?.t) {
      lastRendered = fix;
      fromFix = null;
      if (old != null &&
          fix != null &&
          !fix.breakBefore &&
          fix.t > old.t &&
          fix.t - old.t <= 3000 &&
          old.accuracy >= 0 &&
          old.accuracy <= 25 &&
          groundDistanceM(old.lat, old.lon, fix.lat, fix.lon) < 65) {
        fromFix = old;
        glide.forward(from: 0);
      }
    }
    final points = app.tracking.live.points;
    final last = points.lastOrNull?.t;
    setState(() {
      if (lastT != last) {
        path = List.of(points);
        lastT = last;
      }
    });
  }

  Future<void> saveLines() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      routeKey,
      jsonEncode(
        saved.map(
          (k, v) => MapEntry(k, [
            for (final a in v) [a.$1, a.$2],
          ]),
        ),
      ),
    );
  }

  Future<void> saveRun() async {
    final r = segment;
    if (r == null || r.type != SegmentType.run) {
      showSnack(context, 'Choose a single run first');
      return;
    }
    if (clock.jump.sublist(begin + 1, end + 1).contains(true)) {
      showSnack(context, 'GPS break in this run. Choose a continuous run.');
      return;
    }
    final name = await promptText(
      context,
      title: 'Save this run as a private trail',
      hint: 'Unique name',
      maxLength: 26,
      action: 'Save',
    );
    if (!mounted || name == null || name.trim().isEmpty) return;
    if (saved.containsKey(name.trim())) {
      showSnack(context, 'Name already in use');
      return;
    }
    setState(() {
      saved = {
        ...saved,
        name.trim(): [
          for (final p in d.points.sublist(begin, end + 1)) (p.lat, p.lon),
        ],
      };
    });
    await saveLines();
    if (mounted) showSnack(context, 'Private trail saved on this phone');
  }

  bool simple = false, marksReady = false;
  bool get detailed =>
      !simple && !recorded && (Platform.isIOS || Platform.isAndroid);
  bool textureBusy = false;
  Future<bool> ensureNative(Relief a) async {
    if (textureBusy || !mounted) return false;
    if (a.region == null ||
        a.region!.national ||
        a.aerial != null ||
        a.detailPhoto ||
        a.detailElevation) {
      return true;
    }
    textureBusy = true;
    try {
      await loadNativeTextures(a);
    } finally {
      textureBusy = false;
    }
    if (!mounted || loaded != a) {
      a.release();
      return false;
    }
    return true;
  }

  Widget terrainView(
    Relief a, {
    Offset? center,
    String? localName,
    bool primary = false,
  }) => MountainView(
    a,
    center: center,
    localName: localName,
    selection: choice?.id,
    run: segment == null ? null : d.runNumber(segment!),
    pins: pins,
    notes: logs,
    savePin: (mark) async {
      if (!mounted) return false;
      final candidate = [...pins, mark];
      final prefs = await SharedPreferences.getInstance();
      final ok = await prefs.setStringList(_pinKey, [
        for (final m in candidate) jsonEncode([m.$1, m.$2, m.$3]),
      ]);
      if (mounted && ok) setState(() => pins = candidate);
      return ok;
    },
    saved: saved,
    day: widget.day,
    profile: d,
    key: ObjectKey(a),
    query: primary ? widget.query : '',
    simple: () async {
      if (primary) {
        if (!await ensureNative(a)) return;
        setState(() {
          simple = true;
          full = false;
        });
      } else {
        Navigator.pop(context);
      }
    },
    changeArea: explore,
    weather: () => go(Conditions(a.region!)),
    details: () async {
      if (!primary) {
        Navigator.pop(context);
      }
      if (await ensureNative(a)) await mapDetail(a);
    },
  );
  Future<void> mountain(Relief a, [Offset? center, String? localName]) async {
    stop();
    if (!recorded &&
        center == null &&
        localName == null &&
        (Platform.isIOS || Platform.isAndroid)) {
      setState(() => simple = false);
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => terrainView(a, center: center, localName: localName),
      ),
    );
    if (mounted) {
      setState(() {
        activeView = null;
      });
    }
  }

  void go(Widget screen) {
    stop();
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
  }

  Future<void> goPro(Relief a) async {
    stop();
    final cuts = PovLap.forDay(clock);
    if (cuts.isEmpty) {
      showSnack(context, 'No timed GPS descents for camera sync.');
      return;
    }
    final chosen = await Navigator.push<SwitchToPov>(
      context,
      MaterialPageRoute(
        builder: (_) => CameraDay(a, clock, cuts, PovLap.at(cuts, index)),
      ),
    );
    if (mounted && chosen != null) {
      go(
        PovScreen(
          a,
          clock,
          cuts,
          chosen.run,
          chosen.time,
          logs,
          RideSensors.instance?.stamps(widget.day) ?? const [],
        ),
      );
    }
  }

  void firstPerson(Relief a) {
    stop();
    final cuts = PovLap.forDay(clock);
    if (cuts.isEmpty) {
      showSnack(context, 'No continuous, moving GPS descent for POV.');
      return;
    }
    // Always start at the top, even when entering from a point halfway down.
    final selected = PovLap.at(cuts, index);
    go(
      PovScreen(
        a,
        clock,
        cuts,
        selected,
        0.0,
        logs,
        RideSensors.instance?.stamps(widget.day) ?? const [],
      ),
    );
  }

  Future<void> explore() async {
    stop();
    String query = '';
    final r = await Navigator.push<Region>(
      context,
      MaterialPageRoute(builder: (_) => Atlas(onQuery: (v) => query = v)),
    );
    if (!mounted || r == null) return;
    final next = DriftHub(
      query: query,
      profile: DayProfile.empty,
      day: app.tracking.today,
      area: r,
      live: app.tracking.isRecording,
    );
    if (recorded || widget.live) {
      go(next);
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(builder: (_) => next),
      );
    }
  }

  double mapZoom = 1.14, startZoom = 1, startYaw = 0, fullYaw = 0;
  Offset pan = Offset.zero, startXY = Offset.zero, initialPan = Offset.zero;
  Offset? touchLand;
  DriftView? activeView;
  String? focus;
  bool showZones = false;
  (String, double, double)? target;
  List<Map<String, dynamic>> logs = [];
  Relief? loaded;
  Ticker? timer;
  void resetMap() {
    pan = Offset.zero;
    mapZoom = 1;
    focus = null;
    target = null;
    choice = null;
    follow = false;
  }

  late int begin, end;
  double tick = 0, rate = 32, yaw = math.pi, tilt = .90;
  bool lines = true, lifts = true, playing = false, follow = false;
  Surface mode = Surface.snow;
  Segment? segment;
  MapWay? choice;
  Map<(int, int), int>? density;
  List<(String, double, double)> pins = [];
  final Set<int> fav = {};
  static const _pinKey = 'drift.marks', _favKey = 'drift.stars';
  bool get recorded => clock.last >= 0;
  int get index => clock.at(tick).clamp(begin, math.max(begin, end));
  DayProfile get d => widget.profile;
  @override
  void initState() {
    super.initState();
    WristLink.moment.addListener(reloadMoments);
    WidgetsBinding.instance.addObserver(this);
    if (widget.live) {
      refreshPath();
      app.tracking.addListener(refreshPath);
      if (!detailed) {
        freshness = Timer.periodic(
          const Duration(seconds: 4),
          (_) => refreshPath(),
        );
      }
    }
    if (recorded) lines = false;
    Locker.worn.addListener(reoutfit);
    ReplayStyles.current.addListener(reoutfit);
    choose(widget.selected);
    readMarks().whenComplete(() {
      if (mounted) setState(() => marksReady = true);
    });
    land.then((a) {
      if (!mounted) {
        a.release();
        return;
      }
      loaded = a;
      if (a.region != null && !recorded) {
        selectedResort.value = a.region;
        SharedPreferences.getInstance().then(
          (p) => p.setString('drift.lastMap', a.region!.cacheKey),
        );
      }
      if (!detailed && widget.query.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) browse(a, widget.query);
        });
      }
    }, onError: (Object _) {});
  }

  void reoutfit() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WristLink.moment.removeListener(reloadMoments);
    Locker.worn.removeListener(reoutfit);
    ReplayStyles.current.removeListener(reoutfit);
    timer?.stop();
    timer?.dispose();
    if (widget.live) app.tracking.removeListener(refreshPath);
    freshness?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (widget.live) glide.dispose();
    loaded?.release();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && playing) stop();
    if (state == AppLifecycleState.resumed && widget.live) refreshPath();
  }

  bool speedInk = false;
  int look = 0;
  bool comet = false, loopReplay = false;
  RunMetrics? other;
  bool trimmed = false;
  void setRate(double v) {
    final target = v == 1 || segment?.type == SegmentType.run || other != null;
    if (target != clock.realTime) {
      final i = index;
      final f = fractionAt(clock, i, end, tick);
      clock = Playback(d, realTime: target);
      tick = clock.ticks[i].toDouble();
      if (i < end) {
        tick += f * (clock.ticks[i + 1] - clock.ticks[i]);
      }
      camera = null;
    }
    rate = v;
  }

  Future<void> lab() async {
    stop();
    if (d.runs.isEmpty) return;
    final result = await Navigator.push<RunCut>(
      context,
      MaterialPageRoute(builder: (_) => RunLab(clock, index)),
    );
    if (result == null || !mounted) return;
    setState(() {
      choose(result.main.run);
      other = result.ghost;
      begin = result.start;
      end = result.end;
      trimmed = begin != result.main.first || end != result.main.last;
      tick = clock.ticks[begin].toDouble();
      camera = null;
      full = true;
      clean = false;
      resetLens();
    });
  }

  Future<void> extras() async {
    stop();
    final selection = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ink,
      builder: (ctx) => SafeArea(
        child: StatefulBuilder(
          builder: (ctx, refresh) {
            void option(VoidCallback fn) {
              setState(fn);
              refresh(() {});
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Replay tools',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  if (d.runs.isNotEmpty)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.query_stats, color: ice),
                      title: const Text('Run lab'),
                      subtitle: const Text(
                        'GPS timing, comparison and ghost replay',
                      ),
                      onTap: () => Navigator.pop(ctx, 'lab'),
                    ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.checkroom, color: ice),
                    title: const Text('Rider locker'),
                    subtitle: const Text('Fit, colors, gear and saved outfits'),
                    onTap: () => Navigator.pop(ctx, 'kit'),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(shapeIcon(markerStyle.shape), color: ice),
                    title: const Text('Replay marker'),
                    subtitle: Text(
                      '${markerStyle.shape.title} · Shape, color, size and trail',
                    ),
                    onTap: () => Navigator.pop(ctx, 'marker'),
                  ),
                  const Text(
                    'CAMERA',
                    style: TextStyle(color: muted, letterSpacing: 1.5),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final (i, name) in [
                        'Wide',
                        'Chase',
                        'Overhead',
                        'Low angle',
                      ].indexed)
                        ActionChip(
                          label: Text(name),
                          onPressed: () {
                            option(() {
                              resetLens();
                              tilt = [.9, .86, 0.0, 1.18][i];
                              yaw = math.pi;
                              locked = i == 1 || i == 3;
                              lens = i == 1 ? 1.65 : 1;
                            });
                            Navigator.pop(ctx);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'SNOW LIGHTING',
                    style: TextStyle(color: muted, letterSpacing: 1.5),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final (i, name) in [
                        'Natural',
                        'Dusk',
                        'Midnight',
                        'Film',
                      ].indexed)
                        ChoiceChip(
                          selected: mode != Surface.satellite && i == look,
                          label: Text(name),
                          showCheckmark: false,
                          onSelected: (_) => option(() {
                            look = i;
                            mode = Surface.snow;
                            forest = true;
                          }),
                        ),
                    ],
                  ),
                  if (recorded) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Color route by speed'),
                      value: speedInk,
                      onChanged: (v) => option(() => speedInk = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Comet trail'),
                      subtitle: const Text('Last 8 seconds of recorded motion'),
                      value: comet,
                      onChanged: (v) => option(() => comet = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Loop selection'),
                      value: loopReplay,
                      onChanged: (v) => option(() => loopReplay = v),
                    ),
                    if (other != null)
                      TextButton(
                        onPressed: () => option(() {
                          other = null;
                          camera = null;
                        }),
                        child: const Text('Remove ghost'),
                      ),
                    Text(
                      clock.realTime ? 'Original GPS clock • pauses included' : 'Highlights • stops and lifts compressed. Choose 1× for original time.',
                      style: const TextStyle(color: muted),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
    if (!mounted) return;
    if (selection == 'marker') {
      await editMarker();
    } else if (selection == 'kit') {
      go(const RiderLocker());
    } else if (selection == 'lab') {
      lab();
    }
  }

  void choose(Segment? s) {
    other = null;
    trimmed = false;
    camera = null;
    if (clock.realTime != (s?.type == SegmentType.run)) {
      clock = Playback(d, realTime: s?.type == SegmentType.run);
    }
    timer?.stop();
    playing = false;
    segment = s;
    final r = s == null ? null : d.rangeOf(s);
    begin = r?.start ?? 0;
    end = r?.end ?? clock.last;
    tick = recorded ? clock.ticks[begin].toDouble() : 0;
    stridePhase = 0;
    if (recorded) {
      final length = clock.ticks[end] - clock.ticks[begin];
      rate = clock.realTime
          ? 1
          : length > 1500000
          ? 128
          : length > 400000
          ? 32
          : 8;
    }
  }

  void copyMoments(SharedPreferences pref) {
    logs = [];
    for (final v in pref.getStringList('drift.moments') ?? <String>[]) {
      try { logs.add(jsonDecode(v) as Map<String, dynamic>); } catch (_) {}
    }
  }
  Future<void> reloadMoments() async {
    final pref = await SharedPreferences.getInstance();
    if (mounted) setState(() => copyMoments(pref));
  }
  Future<void> readMarks() async {
    final pref = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      try {
        final raw = jsonDecode(pref.getString(routeKey) ?? '{}') as Map;
        saved = {
          for (final e in raw.entries)
            e.key as String: [
              for (final q in e.value) (q[0] as double, q[1] as double),
            ],
        };
      } catch (_) {}
      copyMoments(pref);
      for (final text in pref.getStringList(_pinKey) ?? <String>[]) {
        try {
          final a = jsonDecode(text);
          pins.add((
            a[0] as String,
            (a[1] as num).toDouble(),
            (a[2] as num).toDouble(),
          ));
        } catch (_) {}
      }
      fav.addAll(
        (pref.getStringList(_favKey) ?? <String>[])
            .map(int.tryParse)
            .whereType<int>(),
      );
    });
  }

  Future<void> store() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_pinKey, [
      for (final m in pins) jsonEncode([m.$1, m.$2, m.$3]),
    ]);
    await p.setStringList(_favKey, fav.map((v) => '$v').toList());
  }

  Future<void> mark() async {
    stop();
    final f = d.points[index];
    final name = await promptText(
      context,
      title: 'Mark recorded point',
      hint: 'Name on this phone',
      maxLength: 26,
      action: 'Pin',
    );
    if (!mounted || name == null || name.trim().isEmpty) return;
    setState(() => pins = [...pins, (name.trim(), f.lat, f.lon)]);
    await store();
  }

  void stop() {
    timer?.stop();
    if (mounted && playing) setState(() => playing = false);
  }

  void play() {
    if (playing) {
      stop();
      return;
    }
    if (begin >= end) return;
    if (tick >= clock.ticks[end]) tick = clock.ticks[begin].toDouble();
    setState(() => playing = true);
    timer?.dispose();
    double prev = 0;
    timer = createTicker((elapsed) {
      final now = elapsed.inMicroseconds / 1000;
      if (now - prev < (RidePower.shared.saving ? 31 : 15.2)) {
        return;
      } // Keep real replay time, avoid 120 rebuilds/s.
      setState(() {
        tick = math.min(
          clock.ticks[end].toDouble(),
          tick + (now - prev) * rate,
        );
        stridePhase += (now - prev) * .0031;
        prev = now;
        if (tick >= clock.ticks[end]) {
          if (loopReplay) {
            tick = clock.ticks[begin].toDouble();
          } else {
            timer?.stop();
            playing = false;
          }
        }
      });
    })..start();
  }

  void book(Relief? area) {
    stop();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => FieldBook(
          day: widget.day,
          fix: recorded ? d.points[index] : null,
          baker: area?.baker ?? false,
        ),
      ),
    );
  }

  Future<void> export() async {
    try {
      final path = await FilePicker.saveFile(
        fileName: 'drift-${widget.day}.csv',
        mimeType: 'text/csv',
        bytes: utf8.encode(clock.csv()),
      );
      if (mounted && path != null) showSnack(context, 'Saved run & lift stats');
    } catch (e) {
      if (mounted) showSnack(context, 'Could not save: $e');
    }
  }

  bool loadingHistory = false;
  int merged = 0;
  String coverageInfo = '';
  Future<void> recent(Relief area, {bool season = false}) async {
    if (loadingHistory) return;
    setState(() {
      loadingHistory = true;
    });
    try {
      final rows = await app.db.listDays();
      final map = clock.visits(area);
      int days = map.isEmpty ? 0 : 1;
      final relevant = rows.where((r) => r.day != widget.day || !recorded);
      for (final r
          in season
              ? relevant.where(
                  (r) => seasonOfDay(r.day) == seasonOfDay(widget.day),
                )
              : relevant.take(7)) {
        if (!mounted) return;
        final profile = DayProfile.of(
          (await app.tracking.analyseDay(r.day)).sessions,
        );
        final cells = Playback(profile).visits(area);
        if (cells.isNotEmpty) days++;
        cells.forEach((key, count) {
          map[key] = (map[key] ?? 0) + count;
        });
      }
      if (!mounted) return;
      if (days == 0) {
        showSnack(context, 'No recorded descents here in recent days.');
        return;
      }
      final coverage = covered(area, map);
      setState(() {
        coverageInfo =
            '${coverage.$1} / ${coverage.$2} named trails · ${coverage.$2 == 0 ? '–' : '${(100 * coverage.$1 / coverage.$2).round()}%'}${season ? ' • ${seasonLabel(seasonOfDay(widget.day))}' : ''}';
        density = map;
        merged = days;
        mode = Surface.laps;
        choice = null;
      });
    } catch (_) {
      if (mounted) showSnack(context, 'Could not open recorded days');
    } finally {
      if (mounted) {
        setState(() {
          loadingHistory = false;
        });
      }
    }
  }

  Future<void> inspect(DriftView view, Offset scene) async {
    stop();
    final hit = view.probe(scene);
    if (hit == null) return;
    final a = view.land,
        x = hit.dx,
        y = hit.dy,
        lat = a.latitude(y),
        lon = a.lng(x),
        s = a.shape(x, y);
    final orientation = [
      'N',
      'NE',
      'E',
      'SE',
      'S',
      'SW',
      'W',
      'NW',
    ][(s.aspect / 45).round() % 8];
    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'TERRAIN SAMPLE',
                style: TextStyle(color: ice, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text(
                '${ft(a.h(x, y))}    ${s.tilt.round()}°    ${s.tilt < 4 ? 'Flat' : orientation}',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SelectableText(
                '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}',
              ),
              const SizedBox(height: 8),
              if (a.forest != null)
                Text(
                  a.woods(x, y)
                      ? 'Tree cover estimated • ESA 2021'
                      : 'Trees may still be present • ESA 2021',
                  style: const TextStyle(color: ice),
                ),
              const Text(terrainReminder, style: TextStyle(color: sun)),
              const Text(
                'Estimated ground slope, not a trail grade or avalanche assessment. No boundary or closure information.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  if (!await reviewTerrain(ctx, 'Terrain sample') || !mounted || !ctx.mounted) return;
                  Navigator.pop(ctx);
                  mountain(a, hit);
                },
                icon: const Icon(Icons.threed_rotation),
                label: const Text('3D here'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.add_location_alt_outlined),
                onPressed: () => Navigator.pop(ctx, true),
                label: const Text('Add a private pin'),
              ),
            ],
          ),
        ),
      ),
    );
    if (save != true || !mounted) return;
    final name = await promptText(
      context,
      title: 'Name this place',
      maxLength: 26,
      action: 'Save',
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => pins = [...pins, (name.trim(), lat, lon)]);
    await store();
  }

  Future<void> savePins() async {
    final body = jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        for (final p in pins)
          {
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              'coordinates': [p.$3, p.$2],
            },
            'properties': {'name': p.$1},
          },
      ],
    });
    try {
      final file = await FilePicker.saveFile(
        fileName: 'drift-pins.geojson',
        mimeType: 'application/geo+json',
        bytes: utf8.encode(body),
      );
      if (mounted && file != null) showSnack(context, 'Pins saved');
    } catch (_) {
      if (mounted) showSnack(context, 'Could not save pins');
    }
  }

  void tools(Relief? a) {
    stop();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .8,
          child: StatefulBuilder(
            builder: (ctx, refresh) => ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Field tools',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    if (recorded || widget.live)
                      ActionChip(
                        label: const Text('Replay marker'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          editMarker();
                        },
                      ),
                    ActionChip(
                      label: const Text('Rider locker'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        go(const RiderLocker());
                      },
                    ),
                    if (d.runs.isNotEmpty)
                      ActionChip(
                        label: const Text('Run lab'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          lab();
                        },
                      ),
                  ],
                ),
                ListTile(
                  leading: const Icon(Icons.book_outlined, color: ice),
                  title: Text(
                    a?.baker == true
                        ? 'Forecast, patrol & journal'
                        : 'Journal & point details',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    book(a);
                  },
                ),
                if (a != null)
                  ListTile(
                    leading: const Icon(Icons.layers_outlined, color: ice),
                    title: Text(
                      loadingHistory
                          ? 'Loading recent days…'
                          : 'Combine recent tracks',
                    ),
                    subtitle: const Text(
                      'Lap heat from up to seven other ski days in this view',
                    ),
                    onTap: loadingHistory
                        ? null
                        : () {
                            Navigator.pop(ctx);
                            recent(a);
                          },
                  ),
                if (merged > 0)
                  ListTile(
                    title: const Text('Clear combined heat'),
                    onTap: () {
                      Navigator.pop(ctx);
                      setState(() {
                        density = clock.visits(a!);
                        merged = 0;
                        mode = Surface.snow;
                      });
                    },
                  ),
                if (recorded) ...[
                  ListTile(
                    leading: const Icon(
                      Icons.add_location_alt_outlined,
                      color: ice,
                    ),
                    title: const Text('Pin replay point'),
                    onTap: () {
                      Navigator.pop(ctx);
                      mark();
                    },
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.file_download_outlined,
                      color: ice,
                    ),
                    title: const Text('Export splits to CSV'),
                    subtitle: const Text('No coordinates; contains UTC times'),
                    onTap: () {
                      Navigator.pop(ctx);
                      export();
                    },
                  ),
                  Text(
                    '${d.points.length} fixes   •   ${clock.gaps} breaks   •   ${d.runs.length} runs',
                    style: const TextStyle(color: muted),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Downhill: ${mi(d.runs.fold<double>(0, (sum, r) => sum + r.distanceM))}   •   ${ft(d.runs.fold<double>(0, (sum, r) => sum + r.verticalDropM))}\nLift queues: ${formatDuration(d.lifts.fold<int>(0, (sum, l) => sum + l.queueMs))}   •   Run pauses: ${formatDuration(d.runs.fold<int>(0, (sum, l) => sum + l.pauseMs))}',
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Whole-day highlights compress lifts 5× and stops 25×. Select 1× or a run for original timing. Speed and heights are estimates.',
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                ],
                if (a != null)
                  ListTile(
                    leading: const Icon(Icons.calendar_month, color: ice),
                    title: const Text('Season heat & trail coverage'),
                    subtitle: const Text(
                      'July–June • estimated from recorded descents, not official completion',
                    ),
                    onTap: loadingHistory
                        ? null
                        : () {
                            Navigator.pop(ctx);
                            recent(a, season: true);
                          },
                  ),
                if (recorded)
                  ListTile(
                    leading: const Icon(Icons.route, color: ice),
                    title: const Text('Save run as a private trail'),
                    subtitle: const Text(
                      'Choose a single run first. Stays after deleting a day.',
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      saveRun();
                    },
                  ),
                for (final name in saved.keys)
                  ListTile(
                    leading: const Icon(
                      Icons.timeline,
                      color: Color(0xffd9ff54),
                    ),
                    title: Text(name),
                    subtitle: const Text('Private trail'),
                    trailing: IconButton(
                      tooltip: 'Delete private trail',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        refresh(() {
                          setState(() {
                            saved = {...saved}..remove(name);
                          });
                        });
                        saveLines();
                      },
                    ),
                  ),
                if (RideSensors.instance case final meter?) ...[
                  SwitchListTile(
                    value: meter.enabled,
                    title: const Text('Estimate airtime • beta'),
                    subtitle: const Text(
                      'Stores time and duration locally to match GPS replay. May miss jumps or count a phone drop. Uses extra battery.',
                    ),
                    onChanged: (v) async {
                      await meter.enable(v);
                      if (ctx.mounted) refresh(() {});
                    },
                  ),
                  ListTile(
                    title: Text(
                      meter.unavailable
                          ? 'Sensor unavailable'
                          : '${meter.jumps(widget.day).length} possible jumps  ·  ${(meter.jumps(widget.day).fold<int>(0, (a, b) => a + b) / 1000).toStringAsFixed(2)} s total',
                    ),
                    subtitle: Text(
                      'Longest: ${(meter.jumps(widget.day).fold<int>(0, math.max) / 1000).toStringAsFixed(2)} s • local, separate from recordings',
                    ),
                    trailing: IconButton(
                      tooltip: 'Clear estimated jumps',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await meter.clear(widget.day);
                        if (ctx.mounted) refresh(() {});
                      },
                    ),
                  ),
                ],
                const Text(
                  'Forest mask: © ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium. CC BY 4.0. Tree symbols represent cover, not individual trees. USDA NAIP historical aerial photos / USGS 3DEP. Coral ticks show only mapped cliffs. Unmarked cliffs exist.',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                if (pins.isNotEmpty) ...[
                  const Divider(),
                  const Text('Saved pins • kept separately from days'),
                  ListTile(
                    title: const Text('Export all pins to GeoJSON'),
                    subtitle: const Text(
                      'Includes exact coordinates and names',
                    ),
                    leading: const Icon(Icons.ios_share),
                    onTap: () {
                      Navigator.pop(ctx);
                      savePins();
                    },
                  ),
                  for (final pin in pins)
                    ListTile(
                      title: Text(pin.$1),
                      subtitle: Text(
                        '${pin.$2.toStringAsFixed(5)}, ${pin.$3.toStringAsFixed(5)}',
                      ),
                      trailing: IconButton(
                        tooltip: 'Delete pin',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () {
                          setState(() {
                            pins = [...pins]..remove(pin);
                          });
                          refresh(() {});
                          store();
                        },
                      ),
                    ),
                ],
                const Divider(),
                const Text(
                  'Driftline • Independent Fall Line fork, GPL v3. Original app by Max Kendall.\n\n© ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium. Class 10 canopy mask, resampled; CC BY 4.0. Tree symbols are representative, not surveyed.\n\n$skiCredit\n\nMap data © OpenStreetMap contributors, ODbL • openstreetmap.org/copyright. USDA NAIP via NOAA, USGS 3DEP / Mapzen. Winter relief is simulated with 100 ft contours, not snow coverage. Offline edition: no hosted reports or group service. Buildings © OpenStreetMap contributors, Overture Maps Foundation.\n\nThis map does not establish closures or patrol boundaries. Lines can be incomplete and appear through ridges. Angles are approximate, not an avalanche forecast. Follow resort signs.',
                  style: TextStyle(color: muted, height: 1.4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String title(Segment s) =>
      '${s.type == SegmentType.run ? 'Run ${d.runs.indexOf(s) + 1}' : 'Lift ${d.lifts.indexOf(s) + 1}'}${s.name == null ? '' : ' • ${s.name}'}';
  void legs() {
    stop();
    final all = [...d.runs, ...d.lifts]
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          children: [
            ListTile(
              leading: const Icon(Icons.all_inclusive),
              title: const Text('Whole day'),
              onTap: () {
                setState(() => choose(null));
                Navigator.pop(ctx);
              },
            ),
            for (final s in all)
              ListTile(
                title: Text(title(s)),
                subtitle: Text(
                  '${formatClock(s.durationMs)}  ·  ${mi(s.distanceM)}  ·  ${ft(s.verticalDropM + s.verticalGainM)}',
                ),
                leading: Icon(
                  s.type == SegmentType.run ? rideIcon : Icons.tram,
                  color: s.type == SegmentType.run ? ice : sun,
                ),
                onTap: () {
                  setState(() => choose(s));
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  String facts(Relief a, MapWay w) {
    final p = w.coords;
    double len = 0;
    for (var i = 2; i < p.length; i += 2) {
      len += groundDistanceM(p[i - 2], p[i - 1], p[i], p[i + 1]);
    }
    final drop =
        (a.h(a.x(p[1]), a.y(p[0])) - a.h(a.x(p.last), a.y(p[p.length - 2])))
            .abs();
    return '${grade(w)}   ·   ${mi(len)}   ·   ${ft(drop)} Δ';
  }

  void browse(Relief a, [String filter = '']) {
    stop();
    bool stars = false;
    int group = 0;
    final all = a.ways.where((w) => w.name.isNotEmpty).toList()
      ..sort((u, v) => u.name.compareTo(v.name));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: FractionallySizedBox(
            heightFactor: .75,
            child: StatefulBuilder(
              builder: (ctx, refresh) {
                final rows = all
                    .where(
                      (w) =>
                          (stars
                              ? fav.contains(w.id)
                              : group == 0 ||
                                    group == 1 &&
                                        w is Piste &&
                                        w.countsAsTrail ||
                                    group == 6 && w is Piste && w.unofficial ||
                                    group == 2 && w is Lift) &&
                          simplify(a.region?.trailName(w) ?? w.name)
                              .contains(simplify(filter)),
                    )
                    .toList();
                final extra = stars || group == 1 || group == 2 || group == 6
                    ? <Widget>[]
                    : morePlaces(ctx, a, filter, group);
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              initialValue: filter,
                              decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.search),
                                hintText: 'Run, lift, zone or note',
                              ),
                              onChanged: (v) => refresh(() => filter = v),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Favorites',
                            icon: Icon(
                              stars ? Icons.star : Icons.star_border,
                              color: sun,
                            ),
                            onPressed: () => refresh(() => stars = !stars),
                          ),
                        ],
                      ),
                    ),
                    if (!stars)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            for (final (i, label) in [
                              'All',
                              'Runs',
                              'Lifts',
                              'Zones',
                              'Places',
                              'Mine',
                              'Unofficial',
                            ].indexed)
                              Padding(
                                padding: const EdgeInsets.only(right: 5),
                                child: ChoiceChip(
                                  label: Text(label),
                                  selected: i == group,
                                  showCheckmark: false,
                                  onSelected: (_) => refresh(() => group = i),
                                ),
                              ),
                          ],
                        ),
                      ),
                    const Text(
                      'Unverified terrain · Stay with a partner. Know your exit. Check access and avalanche conditions.',
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                    if (rows.isEmpty && extra.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('No matching lines'),
                      ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: rows.length + extra.length,
                        itemBuilder: (_, i) {
                          if (i >= rows.length) return extra[i - rows.length];
                          final w = rows[i];
                          return ListTile(
                            leading: w is Piste && w.unofficial
                                ? const Icon(Icons.terrain, color: sun)
                                : w is Piste
                                ? DifficultyDot(w.difficulty, size: 15)
                                : const Icon(Icons.tram, color: sun),
                            title: Text(a.region?.trailName(w) ?? w.name),
                            subtitle: Text(facts(a, w)),
                            trailing: IconButton(
                              tooltip: 'Save favorite',
                              icon: Icon(
                                fav.contains(w.id)
                                    ? Icons.star
                                    : Icons.star_border,
                                color: sun,
                              ),
                              onPressed: () {
                                refresh(() {
                                  if (!fav.remove(w.id)) fav.add(w.id);
                                });
                                store();
                              },
                            ),
                            onTap: () async {
                              if (_needsReview(a, w) && !await reviewTerrain(ctx, w.name)) return;
                              if (!mounted || !ctx.mounted) return;
                              setState(() {
                                selectWay(a, w);
                              });
                              Navigator.pop(ctx);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget controls(Relief a) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Row(
      children: [
        if (recorded && end > begin)
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: ActionChip(
              label: const Text('POV'),
              onPressed: () => firstPerson(a),
            ),
          ),
        if (recorded && end > begin)
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: ActionChip(
              label: const Text('Camera'),
              onPressed: () => goPro(a),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 7),
          child: ActionChip(
            label: const Text('Mountain 3D', style: TextStyle(color: ice)),
            onPressed: () => mountain(a),
          ),
        ),
        if (a.region != null)
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: ActionChip(
              avatar: Icon(
                a.detailPhoto || a.detailElevation
                    ? Icons.offline_pin_outlined
                    : Icons.download_outlined,
                size: 17,
                color: ice,
              ),
              label: const Text(
                'HD',
                style: TextStyle(color: ice, fontWeight: FontWeight.w700),
              ),
              onPressed: () => mapDetail(a),
            ),
          ),
        for (final option in [
          Surface.snow,
          Surface.satellite,
          Surface.pitch,
          Surface.aspect,
          Surface.laps,
        ].where((v) => v != Surface.satellite || a.aerial != null))
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: ChoiceChip(
              selected: mode == option,
              showCheckmark: false,
              label: Text(switch (option) {
                Surface.satellite => 'Aerial',
                Surface.snow => 'Snow',
                Surface.pitch => 'Slope °',
                Surface.aspect => 'Aspect',
                Surface.laps => 'Lap heat',
              }),
              onSelected: (_) => setState(() {
                mode = option;
                look = 0;
                if (option == Surface.snow) forest = true;
                if (mode == Surface.laps) density ??= clock.visits(a);
              }),
            ),
          ),
        if (a.forest != null) ...[
          FilterChip(
            selected: forest,
            label: const Text('Trees'),
            onSelected: (v) => setState(() => forest = v),
          ),
          const SizedBox(width: 7),
        ],
        if (a.zones.isNotEmpty) ...[
          FilterChip(
            selected: showZones,
            label: const Text('Zones'),
            onSelected: (v) => change(() => showZones = v),
          ),
          const SizedBox(width: 7),
        ],
        if (a.cliffs.isNotEmpty) ...[
          FilterChip(
            selected: crags,
            label: const Text('Cliffs'),
            onSelected: (v) => setState(() => crags = v),
          ),
          const SizedBox(width: 7),
        ],
        FilterChip(
          selected: lines,
          label: const Text('Trails'),
          onSelected: (v) => setState(() => lines = v),
        ),
        const SizedBox(width: 7),
        FilterChip(
          selected: lifts,
          label: const Text('Lifts'),
          onSelected: (v) => setState(() => lifts = v),
        ),
        const SizedBox(width: 7),
        TextButton.icon(
          onPressed: () => browse(a),
          icon: const Icon(Icons.search),
          label: const Text('Find'),
        ),
      ],
    ),
  );
  Widget map(Relief a) => LayoutBuilder(
    builder: (context, c) {
      final size = c.biggest;
      final oldView = activeView;
      final view =
          oldView != null &&
              oldView.land == a &&
              oldView.tilt == tilt &&
              oldView.yaw == yaw &&
              oldView.size == size &&
              oldView.pan == (follow ? Offset.zero : pan) &&
              oldView.zoom == (follow ? 1 : mapZoom)
          ? oldView
          : DriftView(
              a,
              yaw,
              tilt,
              size,
              zoom: follow ? 1 : mapZoom,
              pan: follow ? Offset.zero : pan,
            );
      activeView = view;
      final fix = widget.live ? app.tracking.lastFix : null;
      final message = widget.live
          ? gpsLabel(
              app.tracking.isRecording,
              fix,
              a,
              DateTime.now().millisecondsSinceEpoch,
            )
          : '';
      final dot = recorded
          ? riderAt(view, clock, index, end, tick, first: begin)
          : message == 'LIVE' && fix != null
          ? liveDot(view, fix)
          : null;
      final style = markerStyle;
      final double factor = math.max(2.2, a.width / 1650).clamp(2.2, 6.0);
      final content = Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: MountainPainter(
                view,
                mode,
                lines,
                lifts,
                choice,
                density ?? const {},
                clock,
                begin,
                end,
                [
                  ...pins,
                  for (final l in logs)
                    (
                      l['tag'] as String,
                      l['lat'] as double,
                      l['lon'] as double,
                    ),
                  ?target,
                ],
                zones: showZones,
                focus: focus,
                trees: forest,
                crags: crags,
                custom: saved.values
                    .where(
                      (v) => v.isNotEmpty && a.inside(v.first.$1, v.first.$2),
                    )
                    .toList(),
              ),
            ),
          ),
          if (widget.live) CustomPaint(painter: LiveTrail(view, path)),
          if (dot != null &&
              !style.shape.model &&
              style.shape != ReplayShape.hidden)
            CustomPaint(
              painter: recorded
                  ? ReplayGlyph.onTrack(
                      style,
                      dot,
                      view,
                      clock,
                      begin,
                      end,
                      tick,
                      compensation: follow ? factor : 1,
                    )
                  : ReplayGlyph.live(
                      style,
                      dot,
                      view,
                      path,
                      fix!,
                      app.tracking.currentSpeed,
                      compensation: follow ? factor : 1,
                    ),
            ),
          if (dot != null && style.shape.model)
            CustomPaint(
              painter: SkierMarker(
                dot,
                recorded
                    ? SkiPose.play(
                        view,
                        clock,
                        begin,
                        end,
                        tick,
                        phase: stridePhase,
                      )
                    : SkiPose.live(
                        view,
                        path,
                        fix!,
                        app.tracking.currentSpeed,
                        app.tracking.activity == Activity.lift,
                      ),
                badge: style.shape == ReplayShape.badge,
                unit: follow ? 14 : 30,
              ),
            ),
        ],
      );
      return ClipRect(
        child: ColoredBox(
          color: ink,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (follow && dot != null)
                Transform(
                  transform: Matrix4.identity()
                    ..translateByDouble(size.width / 2, size.height / 2, 0, 1)
                    ..scaleByDouble(factor, factor, 1, 1)
                    ..translateByDouble(-dot.dx, -dot.dy, 0, 1),
                  child: content,
                )
              else
                GestureDetector(
                  key: const Key('terrain-gestures'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (e) => pickAt(view, e.localPosition),
                  onDoubleTapDown: (e) =>
                      change(() => zoomAt(view, e.localPosition)),
                  onDoubleTap: () {},
                  onLongPressStart: (e) => inspect(view, e.localPosition),
                  onScaleStart: (e) {
                    startZoom = mapZoom;
                    startYaw = yaw;
                    startXY = e.localFocalPoint;
                    initialPan = pan;
                    touchLand = view.probe(startXY);
                  },
                  onScaleUpdate: (e) => moveMap(view, e),
                  child: content,
                ),
              Positioned(
                top: 8,
                left: 10,
                child: badge(
                  '${((360 - yaw * 180 / math.pi) % 360).round()}°   •   ${tilt == 0 ? '2D' : '3D'}',
                ),
              ),
              Positioned(
                right: 8,
                top: 6,
                child: Material(
                  color: ink,
                  borderRadius: BorderRadius.circular(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (recorded || widget.live)
                        IconButton(
                          tooltip: 'Full screen',
                          onPressed: () => change(() {
                            resetLens();
                            clean = false;
                            full = true;
                          }),
                          icon: const Icon(Icons.fullscreen_rounded),
                        ),
                      IconButton(
                        tooltip: 'Search trails',
                        onPressed: () => browse(a),
                        icon: const Icon(Icons.search),
                      ),
                      IconButton(
                        tooltip: 'Tilt map',
                        onPressed: () => setState(
                          () => tilt = tilt == 0
                              ? .9
                              : tilt > .7
                              ? .53
                              : 0,
                        ),
                        icon: const Icon(Icons.layers_outlined),
                      ),
                      IconButton(
                        tooltip: 'Reset north',
                        onPressed: () => setState(() {
                          resetMap();
                          yaw = 0;
                        }),
                        icon: const Icon(Icons.explore_outlined),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.live)
                Positioned(
                  top: 43,
                  left: 10,
                  child: IgnorePointer(
                    child: badge(
                      message == 'LIVE'
                          ? '● LIVE   ${mph(app.tracking.currentSpeed)}    ±${ft(fix!.accuracy)}'
                          : message,
                    ),
                  ),
                ),
              if (recorded && app.tracking.isRecording && choice == null)
                Positioned(
                  left: 8,
                  bottom: a.region?.national == true ? 49 : 34,
                  child: IgnorePointer(
                    child: badge('Replay snapshot • not live'),
                  ),
                ),
              if (!recorded && choice == null && target == null)
                Positioned(
                  left: 8,
                  bottom: a.region?.national == true ? 49 : 34,
                  child: GestureDetector(
                    onTap: () => reviewTerrain(context, 'Terrain precautions'),
                    child: badge('⚠ Unverified terrain · Partner, gear & exit'),
                  ),
                ),
              if (target != null && choice == null)
                bearingCard(a, message == 'LIVE' ? fix : null),
              if (choice != null)
                Positioned(
                  left: 8,
                  bottom: a.region?.national == true ? 47 : 32,
                  right: 8,
                  child: Material(
                    color: ink,
                    borderRadius: BorderRadius.circular(12),
                    child: ListTile(
                      dense: true,
                      leading: choice is Piste && (choice! as Piste).unofficial
                          ? const Icon(Icons.terrain, color: sun)
                          : choice is Piste
                          ? DifficultyDot(
                              (choice! as Piste).difficulty,
                              size: 14,
                            )
                          : const Icon(Icons.tram, color: sun),
                      title: Text(
                        choice!.name.isEmpty ? 'Unnamed section' : choice!.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: ice,
                        ),
                      ),
                      subtitle: Text(_needsReview(a, choice!) ? 'Warning · Reference only · No directions  ›' : '${facts(a, choice!)}  ›'),
                      onTap: () => wayInfo(a, choice!),
                      trailing: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => choice = null),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 8,
                bottom: 5,
                right: 8,
                child: IgnorePointer(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: a.region?.national == true
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: ink,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              '$skiCredit · Mapzen / USGS',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                height: 1.27,
                              ),
                            ),
                          )
                        : badge(
                            '© OpenStreetMap • USGS / USDA${a.forest != null ? ' • ESA 2021' : ''}',
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  Widget badge(String s) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: ink,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      s,
      style: const TextStyle(
        fontSize: 11,
        color: Colors.white,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
  Widget replay() {
    final i = index;
    final f = d.points[i];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            for (final pair in [
              (mph(d.speed[i]), clock.kind[i].name.toUpperCase()),
              (ft(d.altitude[i]), 'ELEVATION'),
              (DateFormat('HH:mm:ss').format(f.time.toLocal()), 'LOCAL'),
            ])
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    children: [
                      Text(
                        pair.$1,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        pair.$2,
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (end > begin)
          Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: const Size(double.infinity, 30),
                    painter: Spark(clock, begin, end),
                  ),
                ),
              ),
              Slider(
                activeColor: ice.withValues(alpha: .5),
                thumbColor: ice,
                inactiveColor: muted.withValues(alpha: .2),
                value: tick,
                min: clock.ticks[begin].toDouble(),
                max: clock.ticks[end].toDouble(),
                onChanged: (v) {
                  stop();
                  setState(() {
                    tick = v;
                    stridePhase = v * .00037;
                  });
                },
              ),
            ],
          ),
        Row(
          children: [
            IconButton.filled(
              tooltip: playing ? 'Pause' : 'Play',
              onPressed: begin == end ? null : play,
              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
            ),
            Expanded(
              child: TextButton(
                onPressed: legs,
                child: Text(
                  segment == null ? 'Whole day' : title(segment!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            PopupMenuButton<double>(
              tooltip: 'Replay speed',
              onSelected: (n) => setState(() => setRate(n)),
              itemBuilder: (_) => [
                for (final n in [1, 4, 8, 16, 32, 64, 128])
                  PopupMenuItem(value: n.toDouble(), child: Text('$n×')),
              ],
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '${rate.toInt()}×',
                  style: const TextStyle(color: ice),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Follow rider',
              icon: Icon(
                follow ? Icons.gps_fixed : Icons.gps_not_fixed,
                color: follow ? ice : muted,
              ),
              onPressed: () => setState(() => follow = !follow),
            ),
            IconButton(
              tooltip: 'Pin track point',
              onPressed: mark,
              icon: const Icon(Icons.add_location_alt_outlined),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Relief>(
    future: land,
    builder: (context, snapshot) {
      final a = snapshot.data;
      if (detailed && !snapshot.hasError) {
        if (a == null || !marksReady) {
          return const Scaffold(
            backgroundColor: ink,
            body: Center(child: CircularProgressIndicator(color: ice)),
          );
        }
        if (a.region != null) {
          return terrainView(a, primary: true);
        }
      }
      if (a != null && full && (recorded || widget.live)) return ride(a);
      return Scaffold(
        backgroundColor: const Color(0xff0c1927),
        appBar: AppBar(
          backgroundColor: ink,
          title: Text(
            a?.region?.name ?? '3D replay',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          actions: [
            if (a != null && recorded && end > begin)
              IconButton(
                tooltip: 'Share replay',
                icon: const Icon(Icons.ios_share, color: ice),
                onPressed: () => go(Studio(a, clock, begin, end, yaw)),
              ),
            if (a != null && (recorded || widget.live))
              IconButton(
                tooltip: 'Log route moment',
                icon: const Icon(Icons.add_location_alt_outlined),
                onPressed: () => logMoment(a),
              ),
            if (a?.region != null)
              IconButton(
                tooltip: 'Snow and operations',
                icon: const Icon(Icons.cloud_outlined),
                onPressed: () => go(Conditions(a!.region!)),
              ),
            IconButton(
              tooltip: 'US & Canada',
              icon: const Icon(Icons.landscape_outlined),
              onPressed: explore,
            ),
            IconButton(
              tooltip: 'Field book',
              icon: const Icon(Icons.book_outlined),
              onPressed: () => book(a),
            ),
            IconButton(
              tooltip: 'Tools',
              icon: const Icon(Icons.more_horiz),
              onPressed: () => tools(a),
            ),
          ],
        ),
        body: SafeArea(
          child: a == null
              ? snapshot.hasError
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(snapshot.error.toString()),
                        ),
                      )
                    : const Center(child: CircularProgressIndicator())
              : LayoutBuilder(
                  builder: (context, c) {
                    final panel = Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        controls(a),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 4,
                            horizontal: 12,
                          ),
                          child: Text(
                            switch (mode) {
                              Surface.satellite =>
                                a.detailPhoto
                                    ? 'USGS aerial • historical, not current snow'
                                    : 'USDA NAIP • ${a.region?.year} aerial, not current snow',
                              Surface.pitch => 'Blue <20°   •   Gold 20–30°   •   Orange 30–40°   •   Pink 40°+',
                              Surface.aspect => 'N blue    /    E violet    /    S orange    /    W green',
                              Surface.laps =>
                                loadingHistory
                                    ? 'Reading recent days…'
                                    : merged > 0
                                    ? '$merged days  •  Mint 1  /  Gold 2  /  Pink 3+\n$coverageInfo'
                                    : !recorded
                                    ? 'Open a day in History to see your lap heat.'
                                    : 'Runs per 20 m cell:   Mint 1   •   Gold 2   •   Pink 3+',
                              _ =>
                                recorded
                                    ? 'Mint 0   •   Blue 20   •   Pink 42+ mph   •   Gold lifts'
                                    : '${a.ways.whereType<Lift>().length} lifts  •  ${a.ways.whereType<Piste>().length} sections  •  Simulated snow',
                            },
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                        Row(
                          children: [
                            const SizedBox(width: 14),
                            const Icon(
                              Icons.rotate_left,
                              color: muted,
                              size: 19,
                            ),
                            Expanded(
                              child: Slider(
                                value: yaw,
                                min: 0,
                                max: 2 * math.pi,
                                activeColor: ice,
                                onChanged: (v) => setState(() => yaw = v),
                              ),
                            ),
                            const Icon(
                              Icons.rotate_right,
                              color: muted,
                              size: 19,
                            ),
                            const SizedBox(width: 14),
                          ],
                        ),
                        if (recorded)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: replay(),
                          )
                        else
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: ice,
                              foregroundColor: ink,
                            ),
                            icon: const Icon(Icons.ac_unit),
                            onPressed: () => a.region != null && !a.baker
                                ? go(Conditions(a.region!))
                                : book(a),
                            label: Text(
                              a.baker
                                  ? 'Forecast, patrol & journal'
                                  : a.region == null
                                  ? 'Journal'
                                  : 'Snow and operations',
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 6, 10, 9),
                          child: Text(
                            a.cliffs.isNotEmpty && crags
                                ? 'Coral ticks: mapped cliffs only • No closures or boundaries'
                                : 'Cliffs, boundaries & closures not shown',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                      ],
                    );
                    if (c.maxWidth > c.maxHeight && c.maxWidth > 560) {
                      return Row(
                        children: [
                          Expanded(child: map(a)),
                          SizedBox(
                            width: 310,
                            child: SingleChildScrollView(child: panel),
                          ),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        Expanded(child: map(a)),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: c.maxHeight * .56,
                          ),
                          child: SingleChildScrollView(child: panel),
                        ),
                      ],
                    );
                  },
                ),
        ),
      );
    },
  );
}
