// Local-only GPU surface. No remote navigation, browser GPS or web storage
// is needed. The native recorder owns GPS, history and all persistence.
part of 'hub.dart';

class MountainView extends StatefulWidget {
  final Relief land;
  final Map<String, List<(double, double)>> saved;
  final List<(String, double, double)> pins;
  final List<Map<String, dynamic>> notes;
  final Future<bool> Function((String, double, double)) savePin;
  final Offset? center;
  final String? localName;
  final VoidCallback simple, changeArea, weather, details;
  final String query;
  final int day;
  final DayProfile profile;
  final int? selection, run;
  const MountainView(
    this.land, {
    super.key,
    required this.saved,
    required this.pins,
    required this.notes,
    required this.savePin,
    required this.profile,
    required this.day,
    required this.simple,
    required this.changeArea,
    required this.weather,
    required this.details,
    required this.query,
    this.selection,
    this.center,
    this.localName,
    this.run,
  });
  @override
  State<MountainView> createState() => _MountainViewState();
}

class _MountainViewState extends State<MountainView>
    with AppState<MountainView>, WidgetsBindingObserver {
  StreamSubscription<dynamic>? locSub;
  TrackPoint? foreground;
  bool covered = false, restartGps = false, queued = false;
  bool isTop = true;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final top = ModalRoute.isCurrentOf(context) ?? true;
    final returned = top && !isTop;
    isTop = top;
    final hidden = !TickerMode.valuesOf(context).enabled;
    if (hidden == covered && !returned) return;
    covered = hidden;
    if (covered) {
      timer?.cancel();
      restartGps = watching;
      clearForeground();
    } else if (visible && ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || covered || !visible) return;
        lastLive = '';
        powerChanged();
        final restart = restartGps;
        restartGps = false;
        if (restart && !app.tracking.isRecording) {
          locate();
        } else {
          updateFix();
        }
      });
    }
  }

  bool visible = true, centerNext = false, watching = false;
  String? positionMessage;
  int? lastSentT;
  int lastCount = -1;
  final trail = TrailDelta();
  int? pathEnd;
  bool? sentRecording;
  String lastStatus = '';
  void clearForeground() {
    locSub?.cancel();
    locSub = null;
    foreground = null;
    watching = false;
    centerNext = false;
    positionMessage = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    visible = state == AppLifecycleState.resumed;
    if (!visible) {
      restartGps = false;
      timer?.cancel();
      clearForeground();
    } else if (ready) {
      lastLive = '';
      powerChanged();
      updateFix();
    }
  }

  bool? ecoSent;
  void powerChanged() {
    final value = RidePower.shared.mapSaving;
    if (!mounted ||
        !visible ||
        covered ||
        !ready ||
        failed ||
        value == ecoSent) {
      return;
    }
    ecoSent = value;
    unawaited(
      js('setEco($value)').catchError((Object _) {
        ecoSent = null;
      }),
    );
  }

  void trackingChanged() {
    if (ready && visible && !covered) {
      updateFix();
    }
  }

  Future<void> locate() async {
    centerNext = true;
    if (app.tracking.isRecording || locSub != null) {
      await updateFix();
      return;
    }
    try {
      var perm = await geo.Geolocator.checkPermission();
      if (perm == geo.LocationPermission.denied) {
        perm = await geo.Geolocator.requestPermission();
      }
      if (!mounted) return;
      if ((perm != geo.LocationPermission.whileInUse &&
              perm != geo.LocationPermission.always) ||
          !await geo.Geolocator.isLocationServiceEnabled()) {
        if (mounted) {
          await js(
            'live({center:true,status:"Allow location while using Driftline and enable Location Services."})',
          );
        }
        return;
      }
      if (!mounted ||
          !visible ||
          covered ||
          app.tracking.isRecording ||
          locSub != null) {
        return;
      }
      watching = true;
      centerNext = true;
      positionMessage = 'Waiting for GPS';
      locSub = foregroundLocationSource().listen(
        (f) {
          if (!mounted || !visible || !watching) return;
          foreground = TrackPoint(
            t: f.t,
            lat: f.lat,
            lon: f.lon,
            alt: f.alt,
            speed: f.speed,
            accuracy: f.accuracy,
            heading: f.heading,
          );
          positionMessage = null;
          updateFix();
        },
        onDone: () {
          if (mounted && watching) {
            clearForeground();
            positionMessage = 'Map GPS ended. Tap Find me to try again.';
            centerNext = true;
            updateFix();
          }
        },
        onError: (Object e) {
          clearForeground();
          positionMessage = 'Unable to get a fix. Check Location Services.';
          centerNext = true;
          updateFix();
        },
      );
      await updateFix();
    } catch (_) {
      if (mounted) {
        await js(
          'live({center:true,status:"Could not start GPS. Check location access."})',
        );
      }
    }
  }

  void schedule() {
    timer?.cancel();
    if (!mounted || !ready || !visible || covered || failed) return;
    if (!isTop) return;
    final t = app.tracking;
    final fix = t.isRecording ? t.lastFix : foreground;
    final wait = mapDeadline(DateTime.now(), fix?.t, board);
    if (wait != null) timer = Timer(wait, updateFix);
  }

  WebViewController? web;
  bool failed = false, ready = false, sent = false, busy = false;
  Timer? timer, watchdog;
  final days = <int>{};
  Relief get land => widget.land;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    app.tracking.addListener(trackingChanged);
    app.operations.addListener(trackingChanged);
    app.friends.addListener(trackingChanged);
    RidePower.shared.addListener(powerChanged);
    unawaited(RidePower.shared.refresh());
    if (land.region != null) {
      unawaited(app.operations.restore(land.region!.cacheKey));
    }
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    app.tracking.removeListener(trackingChanged);
    app.operations.removeListener(trackingChanged);
    app.friends.removeListener(trackingChanged);
    RidePower.shared.removeListener(powerChanged);
    clearForeground();
    timer?.cancel();
    watchdog?.cancel();
    super.dispose();
  }

  void error() {
    clearForeground();
    if (mounted) setState(() => failed = true);
    timer?.cancel();
    watchdog?.cancel();
  }

  Future<void> load() async {
    try {
      watchdog = Timer(const Duration(seconds: 100), () {
        if (!ready) error();
      });
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.addJavaScriptChannel(
        'Peak',
        onMessageReceived: (m) => handle(m.message),
      );
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (r) =>
              !sent &&
                  (r.url == 'about:blank' || r.url.startsWith('data:text/html'))
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageFinished: (_) => transfer(),
        ),
      );
      final html = await rootBundle.loadString('assets/baker/summit.html');
      if (!mounted) return;
      setState(() => web = controller);
      await controller.loadHtmlString(html);
    } catch (_) {
      error();
    }
  }

  Future<void> js(String code) async {
    if (mounted && !failed) await web?.runJavaScript('$code;void 0;');
  }

  Future<void> transfer() async {
    if (!mounted || sent || web == null) return;
    try {
      if ((await web!.runJavaScriptReturningResult(
            "typeof unpack==='function'",
          )).toString() !=
          'true') {
        return;
      }
      if (!mounted || sent) return;
      sent = true;
      final data = await mountainData(
        land,
        pins: widget.pins,
        saved: widget.saved,
      );
      data['query'] = widget.query;
      data['eco'] = ecoSent = RidePower.shared.mapSaving;
      data['board'] = Locker.worn.value.board;
      (data['items'] as List).addAll(mountainNotes(land, widget.notes));
      final p = widget.center;
      if (p != null) {
        data['center'] = [(p.dx - .5) * land.width, (p.dy - .5) * land.width];
      }
      data['localName'] = widget.localName;
      data['selection'] = widget.selection;
      data['run'] = widget.run;
      data['query'] = widget.query;
      (data['items'] as List).addAll(
        mountainRuns(land, widget.day, widget.profile),
      );
      if (!mounted || failed) return;
      for (final literal in await bridgePayload(data)) {
        if (!mounted || failed) return;
        await js('chunks.push($literal)');
      }
      await js('unpack(true)');
    } catch (_) {
      error();
    }
  }

  Board? get board => LocalOnly.active?null:app.operations.activeBoard(land.region?.cacheKey ?? '');
  String lastBoard = '';
  Board? previousBoard;
  Future<void> syncBoard() async {
    final b = board, now = DateTime.now();
    final fresh = b?.current(now) ?? false;
    final plan = b != null && b.plan.isNotEmpty;
    final state =
        '$fresh/${plan && recent(b.checked, now, const Duration(hours: 12))}';
    if (identical(previousBoard, b) && lastBoard == state) return;
    previousBoard = b;
    final data = {
      'available': land.region != null,
      'baker': land.region?.cacheKey == 'wa0',
      'bird': land.region?.cacheKey == birdKey,
      'fresh': fresh,
      'plan': plan,
      'label': b == null
          ? ''
          : plan
          ? 'Plan • ${b.plan.split(' • ').first}'
          : '${b.relay ? "status.live / " : ""}${b.source} • ${DateFormat('MMM d HH:mm').format(b.asOf.toLocal())}',
      'excluded': b?.exclusions(now).toList() ?? [],
      'rows': {
        if (b != null && (fresh || plan))
          for (final r in b.rows) r.id: r.state,
      },
    };
    await js('updateBoard(${jsonEncode(data)})');
    lastBoard = state;
  }

  String lastCircle='';
  Future<void> syncCircle()async{
    final friends=app.friends.engine;
    if(!friends.inGroup && lastCircle.isEmpty)return;
    final pins=<Map<String,Object>>[];
    void pin(String name,double lat,double lon,int? t){
      final xy=localXY(land,lat,lon);
      if(xy.any((v)=>v.abs()>land.width*.5))return;
      pins.add({'name':name,'xy':xy,'t':?t});
    }
    final meet=friends.meetup;
    if(meet!=null)pin(meet.label??'Meet here',meet.lat,meet.lon,null);
    for(final f in friends.members){
      final pos=f.position;
      if(f.id!=friends.credentials?.memberId && pos!=null)pin(f.name,pos.lat,pos.lon,pos.t);
    }
    final data=jsonEncode(pins);
    if(data==lastCircle)return;
    await js('localCircle($data)');lastCircle=data;
  }

  Future<void> updateFix() async {
    if (!mounted || !visible || covered || !ready || failed || !isTop) return;
    if (busy) {
      queued = true;
      return;
    }
    busy = true;
    try {
      await syncBoard();
      await syncCircle();
      if (!mounted) return;
      final t = app.tracking;
      if (t.isRecording && watching) clearForeground();
      final f = t.isRecording ? t.lastFix : foreground;
      final status =
          positionMessage ??
          gpsLabel(
            t.isRecording || watching,
            f,
            land,
            DateTime.now().millisecondsSinceEpoch,
          );
      final points = t.live.points;
      final end = points.lastOrNull?.t;
      // The analyzer publishes the track at a lower rate than the marker.
      // Send that geometry once per actual change, not on every heading.
      final changed =
          lastCount != points.length ||
          pathEnd != end ||
          sentRecording != t.isRecording ||
          lastLive.isEmpty;
      if (status == 'LIVE' &&
          follower != null &&
          f != null &&
          f.t != lastFixTime) {
        progress = follower!.update(f.lat, f.lon);
        lastFixTime = f.t;
      }
      if (!centerNext &&
          lastSentT == f?.t &&
          lastStatus == status &&
          !changed &&
          lastLive.isNotEmpty) {
        return;
      }
      final data = {
        'status': status,
        'watching': watching,
        'center': centerNext && status != 'Waiting for GPS',
        if (status == 'LIVE' && f != null) ...{
          'accuracy': f.accuracy.round(),
          'heading': f.speed >= 1.5 && f.heading.isFinite ? f.heading : -1,
        },
        if (follower != null && progress != null && status == 'LIVE')
          'progress': {
            'index': progress!.step,
            'left': math
                .max(
                  0,
                  follower!.route.stepEndM(progress!.step) - progress!.alongM,
                )
                .round(),
            'off': progress!.offM > 50 || progress!.offRoute,
            'done': progress!.arrived,
            'minutes': (progress!.remainingS / 60).ceil(),
          },
        'user': status == 'LIVE' && f != null
            ? localXY(land, f.lat, f.lon)
            : null,
        if (changed)
          ...trail.packet(
            land,
            t.isRecording ? points : const <TrackPoint>[],
            reset: lastLive.isEmpty || sentRecording != t.isRecording,
          ),
      };
      if (status != 'Waiting for GPS') centerNext = false;
      lastSentT = f?.t;
      lastStatus = status;
      lastCount = points.length;
      pathEnd = end;
      sentRecording = t.isRecording;
      final payload = jsonEncode(data);
      if (changed || payload != lastLive) {
        await js('live($payload)');
        lastLive = payload;
      }
    } catch (_) {
      error();
    } finally {
      busy = false;
      if (queued) {
        queued = false;
        unawaited(updateFix());
      } else {
        schedule();
      }
    }
  }

  int routing = 0;
  RouteFollower? follower;
  RouteProgress? progress;
  int? lastFixTime;
  void clearPlan() {
    routing++;
    follower = null;
    lastFixTime = null;
    progress = null;
    lastLive = '';
  }

  Future<void> directions(String message) async {
    clearPlan();
    // Reject stale or unexpected WebView messages independently of its UI.
    if (LocalOnly.active) {
      await js('clearRoute()');
      return;
    }
    final token = routing;
    final v = jsonDecode(message.substring(6));
    if (v is! List ||
        v.length != 6 ||
        v
            .take(4)
            .any(
              (t) => t is! num || !t.isFinite || t.abs() > land.width * .5 + 1,
            ) ||
        v[4] is! bool ||
        v[5] is! bool) {
      return;
    }
    final points = v.take(4).cast<num>().map((t) => t.toDouble()).toList();
    try {
      final request = mountainRequest(
        land,
        points[0],
        points[1],
        points[2],
        points[3],
        v[4],
        blocked: board?.exclusions(DateTime.now()) ?? const {},
      );
      final p = await compute(mountainPlan, request);
      if (!mounted || routing != token) return;
      if (p == null) {
        await js('showRoute(null)');
        return;
      }
      if (v[5]) {
        follower = RouteFollower(p);
      }
      await js('showRoute(${jsonEncode(planPayload(land, p))})');
      if (mounted && routing == token) {
        lastLive = '';
        await updateFix();
      }
    } catch (_) {
      if (mounted && routing == token) {
        await js('showRoute(null)');
      }
    }
  }

  String lastLive = '';
  Future<void> handle(String msg) async {
    if (!mounted || failed) return;
    try {
      if (msg == 'failed') {
        error();
        return;
      }
      if (msg.startsWith('maps:')) {
        final r = land.region;
        if (r == null) return;
        final id = int.tryParse(msg.substring(5));
        if (id == null || (id != 0 && !r.paper.contains(id))) return;
        final url = id == 0
            ? Uri.https(
                'www.openstreetmap.org',
                '/',
              ).replace(fragment: 'map=14/${r.lat}/${r.lon}')
            : Uri.https('skimap.org', '/skiareas/view/$id');
        bool ok = false;
        try {
          ok = await launchUrl(url, mode: LaunchMode.externalApplication);
        } catch (_) {}
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not open the external map.')),
          );
        }
        return;
      }
      if (msg == 'back') {
        Navigator.pop(context);
        return;
      }
      if (msg == 'ready' && !ready) {
        watchdog?.cancel();
        setState(() => ready = true);
        powerChanged();
        updateFix();

        try {
          days.addAll((await app.db.listDays()).map((r) => r.day));
          await js('days=${jsonEncode(days.toList())}');
        } catch (_) {
          await js("historyState='Could not read history'");
        }
        return;
      }
      if (!ready) return;
      if (msg == 'shutter') {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const CameraRemote()),
        );
        if (mounted) await updateFix();
        return;
      }
      if (msg == 'findMe') {
        await locate();
        return;
      }
      if (msg == 'stopGPS') {
        clearForeground();
        lastLive = '';
        await updateFix();
        return;
      }
      if (msg == 'eco:1' || msg == 'eco:0') {
        ecoSent = msg == 'eco:1';
        await RidePower.shared.mapChoice(ecoSent!);
        return;
      }
      if (msg.startsWith('status:') &&
          land.region != null &&
          msg.length < 210) {
        final locate = await showStatus(
          context,
          land.region!,
          search: msg.substring(7),
          map: true,
        );
        if (!mounted) return;
        await updateFix();
        if (locate != null) await js('findOnMap(${jsonEncode(locate)})');
        return;
      }
      if (msg == 'simple') {
        widget.simple();
        return;
      }
      if (msg == 'atlas') {
        widget.changeArea();
        return;
      }
      if (msg == 'weather' && land.region != null) {
        widget.weather();
        return;
      }
      if (msg == 'detail' && land.region != null) {
        widget.details();
        return;
      }
      if (msg == 'endRoute') {
        clearPlan();
        return;
      }
      if (msg.startsWith('route:') && msg.length < 256) {
        await directions(msg);
        return;
      }
      if (msg == 'eu' || msg == 'us') {
        europeanGrades = msg == 'eu';
        await (await SharedPreferences.getInstance()).setBool(
          'drift.eu',
          europeanGrades,
        );
        return;
      }
      if (msg.startsWith('mark:') && msg.length < 512) {
        final raw = jsonDecode(msg.substring(5));
        if (raw is! List ||
            raw.length != 3 ||
            raw[0] is! String ||
            raw[1] is! num ||
            raw[2] is! num) {
          return;
        }
        final title = (raw[0] as String).trim();
        final x = (raw[1] as num).toDouble(), z = (raw[2] as num).toDouble();
        if (title.isEmpty ||
            title.length > 32 ||
            x.abs() > land.width / 2 ||
            z.abs() > land.width / 2) {
          return;
        }
        bool ok = false;
        try {
          ok = await widget.savePin((
            title,
            land.latitude(z / land.width + .5),
            land.lng(x / land.width + .5),
          ));
        } finally {
          await js('confirmMark($ok)');
        }
        return;
      }
      final args = msg.split(':');
      if (args.length < 2) return;
      final key = int.tryParse(args[1]);
      if (key == null || (!days.contains(key) && key != widget.day)) return;
      final d = key == widget.day && !widget.profile.isEmpty
          ? widget.profile
          : DayProfile.of((await app.tracking.analyseDay(key)).sessions);
      if (!mounted) return;
      if (args.first == 'day') {
        final encoded = base64Encode(
          utf8.encode(jsonEncode(mountainRuns(land, key, d))),
        );
        await js(
          "addDay($key,JSON.parse(new TextDecoder().decode(bytes('$encoded'))))",
        );
      } else if (args.first == 'replay' && args.length == 3) {
        final index = int.tryParse(args.last);
        if (index == null || index < 1 || index > d.runs.length) return;
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                DriftHub(day: key, profile: d, selected: d.runs[index - 1]),
          ),
        );
      }
    } catch (_) {
      if (mounted) showSnack(context, 'Could not open this selection.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    body: SafeArea(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (web != null && !failed)
            WebViewWidget(
              controller: web!,
              gestureRecognizers: {
                Factory<EagerGestureRecognizer>(() => EagerGestureRecognizer()),
              },
            ),
          if (!ready || failed)
            ColoredBox(
              color: ink,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!failed) const CircularProgressIndicator(color: ice),
                    const SizedBox(height: 18),
                    Text(
                      failed
                          ? '3D unavailable. Use the standard map.'
                          : 'Building the mountain…',
                      style: const TextStyle(color: Colors.white),
                    ),
                    TextButton(
                      onPressed: widget.simple,
                      child: const Text('Open simplified map'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
