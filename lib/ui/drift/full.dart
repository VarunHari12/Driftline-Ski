// Driftline • full-screen mountain playback. GPL-3.0
part of 'hub.dart';

const _black = Color(0xff111a24), _blue = Color(0xff006ee6);

class _Course extends CustomPainter {
  final DriftView view;
  final Playback clock;
  final int start, end;
  final double width;
  final bool speedInk;
  _Course(
    this.view,
    this.clock,
    this.start,
    this.end,
    this.width,
    this.speedInk,
  );
  @override
  bool shouldRepaint(_Course old) =>
      old.view != view ||
      old.clock != clock ||
      old.start != start ||
      old.end != end ||
      old.width != width ||
      old.speedInk != speedInk;
  @override
  void paint(Canvas c, Size size) {
    final buckets = <int, Path>{};
    for (int i = start + 1; i <= end; i++) {
      if (clock.jump[i] || clock.kind[i] == SpanKind.stop) continue;
      final k = clock.kind[i] == SpanKind.lift
          ? -1
          : speedInk
          ? clock.day.speed[i].round().clamp(0, 19)
          : 0;
      final line = buckets.putIfAbsent(k, Path.new),
          p = view.fix(clock.day.points[i - 1]),
          q = view.fix(clock.day.points[i]);
      line.moveTo(p.dx, p.dy);
      line.lineTo(q.dx, q.dy);
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final e in buckets.entries) {
      c.drawPath(
        e.value,
        pen
          ..strokeWidth = width * (e.key < 0 ? .84 : 1.42)
          ..color = const Color(0xbb263947),
      );
    }
    for (final e in buckets.entries) {
      c.drawPath(
        e.value,
        pen
          ..strokeWidth = width * (e.key < 0 ? .47 : 1)
          ..color = e.key < 0
              ? Colors.white
              : speedInk
              ? paceColor(e.key.toDouble())
              : const Color(0xff1386e4),
      );
    }
  }
}

class _Camera {
  final DriftView v;
  final int start, end;
  final Size size;
  final Rect bounds;
  final double fit;
  _Camera._(this.v, this.start, this.end, this.size, this.bounds, this.fit);
  factory _Camera(
    Relief a,
    double angle,
    double pitch,
    Size size,
    Playback playback,
    int start,
    int end,
    RunMetrics? ghost,
  ) {
    final view = DriftView(a, angle, pitch, const Size.square(1600));
    Rect bounds = Rect.fromCenter(
      center: view.point(.5, .5),
      width: 0,
      height: 0,
    );
    for (int i = start; i <= end; i++) {
      final p = view.fix(playback.day.points[i]);
      bounds = i == start
          ? Rect.fromPoints(p, p)
          : bounds.expandToInclude(Rect.fromPoints(p, p));
    }
    if (ghost != null) {
      for (int i = ghost.first; i <= ghost.last; i++) {
        final p = view.fix(playback.day.points[i]);
        bounds = bounds.expandToInclude(Rect.fromPoints(p, p));
      }
    }
    final scale = math.min(
      size.width *
          (size.width > size.height ? .32 : .72) /
          math.max(1, bounds.width),
      size.height *
          (size.width > size.height ? .50 : .46) /
          math.max(1, bounds.height),
    );
    final fit = end < 0
        ? size.longestSide * 1.82 / view.scale
        : scale.clamp(.055, 2.2);
    return _Camera._(view, start, end, size, bounds, fit);
  }
}

extension _Full on _DriftHubState {
  Widget glass(Widget w, {double radius = 23}) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: const [
        BoxShadow(
          blurRadius: 18,
          offset: Offset(0, 4),
          color: Color(0x24061425),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 17, sigmaY: 17),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xddeff5fb),
            border: Border.all(color: const Color(0xb3ffffff)),
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Material(type: MaterialType.transparency, child: w),
        ),
      ),
    ),
  );
  Widget cmd(
    String tip,
    IconData icon,
    VoidCallback action, {
    bool active = false,
  }) => IconButton(
    onPressed: action,
    tooltip: tip,
    icon: Icon(icon, size: 22, color: active ? _blue : _black),
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
    visualDensity: VisualDensity.standard,
  );
  void resetLens() {
    lens = 1;
    offset = Offset.zero;
    locked = false;
  }

  Widget replaySheet() {
    final i = index, span = d.spanAtIndex(i), moving = span?.segment;
    final seg = segment ?? moving;
    final f = fractionAt(clock, i, end, tick), n = math.min(i + 1, end);
    final time = d.points[i].t + ((d.points[n].t - d.points[i].t) * f).round();
    final speed = d.speed[i] + (d.speed[n] - d.speed[i]) * f;
    final height = d.altitude[i] + (d.altitude[n] - d.altitude[i]) * f;
    final delta = seg == null
        ? 0.0
        : seg.type == SegmentType.lift
        ? seg.verticalGainM
        : seg.verticalDropM;
    Widget stat(String val, String label) => Expanded(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          children: [
            Text(
              val,
              style: const TextStyle(
                color: _black,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: -.5,
              ),
            ),
            Text(
              label,
              style: const TextStyle(
                color: Color(0xff4f5f6c),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
    return glass(
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 4,
              margin: const EdgeInsets.only(top: 3, bottom: 2),
              decoration: BoxDecoration(
                color: const Color(0x440e2433),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Row(
              children: [
                cmd(
                  playing ? 'Pause' : 'Play',
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  play,
                ),
                PopupMenuButton<double>(
                  tooltip: 'Playback rate',
                  onSelected: (v) => change(() => setRate(v)),
                  itemBuilder: (_) => [
                    for (final r in [1, 4, 8, 16, 32, 64, 128])
                      PopupMenuItem(value: r.toDouble(), child: Text('$r×')),
                  ],
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Text(
                        '${rate.toInt()}×',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _black,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: () {
                      resetLens();
                      legs();
                    },
                    child: Column(
                      children: [
                        Text(
                          DateFormat(
                            'HH:mm:ss',
                          ).format(DateTime.fromMillisecondsSinceEpoch(time)),
                          maxLines: 1,
                          style: const TextStyle(
                            color: _black,
                            fontSize: 20,
                            letterSpacing: -.4,
                            fontWeight: FontWeight.w800,
                            fontFeatures: [ui.FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          seg == null
                              ? (clock.realTime
                                    ? 'Whole day • real time'
                                    : 'Day highlights')
                              : '${title(seg)}  ·  ${trimmed ? 'Cut ' : ''}${formatClock(time - (segment == null ? seg.startTime : d.points[begin].t))}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _black, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
                cmd('Select run', Icons.format_list_bulleted_rounded, () {
                  resetLens();
                  legs();
                }),
                cmd(
                  'Hide controls',
                  Icons.close_rounded,
                  () => change(() => clean = true),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                stat(mph(speed), 'speed'),
                stat(ft(height), 'elevation'),
                stat(
                  ft(delta),
                  seg?.type == SegmentType.lift ? 'lift gain' : 'run vertical',
                ),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: LayoutBuilder(
                builder: (ctx, c) {
                  void seek(Offset at) {
                    stop();
                    change(() {
                      tick =
                          clock.ticks[begin] +
                          (clock.ticks[end] - clock.ticks[begin]) *
                              (at.dx / c.maxWidth).clamp(0.0, 1.0);
                      stridePhase = tick * .00037;
                    });
                  }

                  return GestureDetector(
                    key: const ValueKey('ride-time'),
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (e) => seek(e.localPosition),
                    onHorizontalDragUpdate: (e) => seek(e.localPosition),
                    child: CustomPaint(
                      size: Size(c.maxWidth, 38),
                      painter: ActivityStrip(clock, begin, end, tick),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      radius: 28,
    );
  }

  Widget ride(Relief a) => Scaffold(
    backgroundColor: const Color(0xffbed4e5),
    body: LayoutBuilder(
      builder: (ctx, c) {
        final size = c.biggest, landscape = size.width > size.height;
        final old = camera;
        if (old == null ||
            old.v.land != a ||
            old.v.yaw != yaw ||
            old.v.tilt != tilt ||
            old.size != size ||
            old.start != begin ||
            old.end != end) {
          camera = _Camera(a, yaw, tilt, size, clock, begin, end, other);
        }
        final cam = camera!, v = cam.v;
        final gps = widget.live ? app.tracking.lastFix : null;
        final msg = widget.live
            ? gpsLabel(
                app.tracking.isRecording,
                gps,
                a,
                DateTime.now().millisecondsSinceEpoch,
              )
            : '';
        final dot = recorded
            ? riderAt(v, clock, index, end, tick, first: begin)
            : msg == 'LIVE' && gps != null
            ? liveDot(v, gps)
            : null;
        final follow = locked && dot != null;
        final center = Offset(
          size.width * (landscape && recorded && !clean ? .665 : .5),
          size.height * (clean || landscape || !recorded ? .54 : .43),
        );
        final base = follow
            ? math.max(cam.fit * 1.68, size.longestSide * 2.25 / v.scale)
            : cam.fit;
        final mag = base * lens;
        final aim = follow
            ? dot
            : !recorded && dot != null
            ? dot
            : cam.bounds.center;
        final origin = center + offset - aim * mag;
        final anchor = dot == null ? null : origin + dot * mag;
        final terrain = mode == Surface.satellite && a.aerial != null
            ? Surface.satellite
            : Surface.snow;
        final style = markerStyle;
        final portrait = style.shape == ReplayShape.badge;
        final pose = anchor == null || !style.shape.model
            ? null
            : recorded
            ? SkiPose.play(v, clock, begin, end, tick, phase: stridePhase)
            : SkiPose.live(
                v,
                path,
                gps!,
                app.tracking.currentSpeed,
                app.tracking.activity == Activity.lift,
              );
        final double unit =
            (landscape ? 45.0 : 53.0) *
            (follow ? 1.45 : 1.0) *
            math.sqrt(lens).clamp(.86, 1.40);
        final avatar = anchor == null || !style.shape.model
            ? null
            : SkierMarker(anchor, pose!, badge: portrait, unit: unit);
        final glyph =
            anchor == null ||
                style.shape.model ||
                style.shape == ReplayShape.hidden
            ? null
            : recorded
            ? ReplayGlyph.onTrack(
                style,
                anchor,
                v,
                clock,
                begin,
                end,
                tick,
                zoom: mag,
              )
            : ReplayGlyph.live(
                style,
                anchor,
                v,
                path,
                gps!,
                app.tracking.currentSpeed,
              );
        final margin = MediaQuery.paddingOf(ctx);
        final fitBottom = math.max(12.0, margin.bottom + 4);
        final bar = landscape ? 8.0 : margin.top + 12;
        return Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xff9ec4e3),
                    Color(0xffeef6ff),
                    Color(0xffb6cce3),
                  ],
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => change(() => clean = !clean),
              onDoubleTap: () => change(resetLens),
              onScaleStart: (e) {
                startLens = lens;
                fullYaw = yaw;
                startPoint = e.localFocalPoint;
                startPan = offset;
              },
              onScaleUpdate: (e) => change(() {
                lens = (startLens * e.scale).clamp(.55, 9);
                if (e.pointerCount > 1) {
                  yaw = (fullYaw + e.rotation) % (2 * math.pi);
                }
                final shift =
                    e.localFocalPoint -
                    center -
                    (startPoint - center - startPan) * (lens / startLens);
                offset = Offset(
                  shift.dx.clamp(-v.scale * mag * .55, v.scale * mag * .55),
                  shift.dy.clamp(-v.scale * mag * .55, v.scale * mag * .55),
                );
              }),
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      width: v.size.width,
                      height: v.size.height,
                      child: Transform(
                        alignment: Alignment.topLeft,
                        transform: Matrix4.identity()
                          ..translateByDouble(origin.dx, origin.dy, 0, 1)
                          ..scaleByDouble(mag, mag, 1, 1),
                        child: Stack(
                          fit: StackFit.expand,
                          clipBehavior: Clip.none,
                          children: [
                            RepaintBoundary(
                              child: _light(
                                terrain == Surface.satellite ? 0 : look,
                                CustomPaint(
                                  painter: MountainPainter(
                                    v,
                                    terrain,
                                    false,
                                    false,
                                    null,
                                    const {},
                                    clock,
                                    0,
                                    -1,
                                    const [],
                                    trees: forest,
                                    crags: false,
                                    winter: true,
                                  ),
                                ),
                              ),
                            ),
                            if (recorded)
                              RepaintBoundary(
                                child: CustomPaint(
                                  painter: _Course(
                                    v,
                                    clock,
                                    begin,
                                    end,
                                    4.2 / base,
                                    speedInk,
                                  ),
                                ),
                              ),
                            if (widget.live)
                              CustomPaint(painter: LiveTrail(v, path)),
                          ],
                        ),
                      ),
                    ),
                    if (recorded && (comet || other != null))
                      IgnorePointer(
                        child: CustomPaint(
                          painter: _Echo(
                            clock,
                            v,
                            begin,
                            end,
                            tick,
                            mag,
                            origin,
                            other,
                            comet,
                            d.points[begin].t -
                                (segment?.startTime ?? d.points[begin].t),
                          ),
                        ),
                      ),
                    if (glyph != null)
                      IgnorePointer(
                        child: RepaintBoundary(
                          child: CustomPaint(painter: glyph),
                        ),
                      ),
                    if (glyph != null && !clean)
                      Positioned(
                        left: glyph.anchor.dx - 22,
                        top: glyph.anchor.dy - 22,
                        width: 44,
                        height: 44,
                        child: Semantics(
                          button: true,
                          label: 'Edit replay marker',
                          child: GestureDetector(
                            key: const ValueKey('edit-symbol'),
                            behavior: HitTestBehavior.opaque,
                            onTap: editMarker,
                          ),
                        ),
                      ),
                    if (avatar != null)
                      IgnorePointer(
                        child: RepaintBoundary(
                          child: widget.live
                              ? LiveModel(
                                  avatar.anchor,
                                  avatar.pose,
                                  avatar.unit,
                                  avatar.badge,
                                )
                              : CustomPaint(painter: avatar),
                        ),
                      ),
                    if (avatar != null && !clean)
                      Positioned(
                        left: avatar.anchor.dx - 33,
                        top:
                            avatar.anchor.dy -
                            (portrait
                                ? 60
                                : unit * Locker.worn.value.size * 1.58),
                        width: 66,
                        height: portrait
                            ? 64
                            : unit * Locker.worn.value.size * 1.65,
                        child: Semantics(
                          button: true,
                          label: 'Inspect 3D rider',
                          child: GestureDetector(
                            key: const ValueKey('inspect-skier'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => go(InspectSkier(avatar.pose)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (!clean) ...[
              Positioned(
                left: margin.left + 12,
                top: bar + (recorded && end > begin ? 108 : 55),
                child: glass(cmd('Replay tools', Icons.tune, extras)),
              ),
              if (recorded && end > begin)
                Positioned(
                  left: margin.left + 70,
                  top: bar + 55,
                  child: glass(
                    TextButton(
                      onPressed: () => goPro(a),
                      style: TextButton.styleFrom(
                        foregroundColor: _blue,
                        minimumSize: const Size(69, 44),
                      ),
                      child: const Text(
                        'Camera',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
              if (recorded && end > begin)
                Positioned(
                  left: margin.left + 12,
                  top: bar + 55,
                  child: glass(
                    TextButton(
                      onPressed: () => firstPerson(a),
                      style: TextButton.styleFrom(
                        foregroundColor: _black,
                        minimumSize: const Size(50, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                      ),
                      child: const Text(
                        'POV',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: margin.left + 12,
                top: bar,
                child: glass(
                  cmd(
                    'Back',
                    Icons.chevron_left_rounded,
                    () => Navigator.maybePop(context),
                  ),
                ),
              ),
              Positioned(
                left: margin.left + 66,
                right: margin.right + 66,
                top: bar,
                child: Center(
                  child: glass(
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 17,
                        vertical: 11,
                      ),
                      child: Text(
                        a.region?.name ?? 'Mountain replay',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _black,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: margin.right + 12,
                top: bar,
                child: glass(
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      cmd(
                        'Map and tools',
                        Icons.layers_outlined,
                        () => change(() => full = false),
                      ),
                      InkWell(
                        onTap: () => change(() {
                          tilt = tilt == 0 ? .90 : 0;
                          resetLens();
                        }),
                        child: SizedBox(
                          height: 44,
                          width: 44,
                          child: Center(
                            child: Text(
                              tilt == 0 ? '3D' : '2D',
                              style: const TextStyle(
                                color: _black,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      cmd(
                        'Follow rider',
                        locked ? Icons.gps_fixed : Icons.near_me_outlined,
                        () => change(() {
                          locked = !locked;
                          lens = 1;
                          offset = Offset.zero;
                        }),
                        active: locked,
                      ),
                      if (size.height > 415)
                        cmd(
                          'Log route moment',
                          Icons.add_location_alt_outlined,
                          () => logMoment(a),
                        ),
                      cmd('Replay marker', shapeIcon(style.shape), editMarker),
                      if (a.aerial != null && size.height > 370)
                        cmd(
                          'Change imagery',
                          Icons.satellite_alt_outlined,
                          () => change(() {
                            look = 0;
                            mode = terrain == Surface.snow
                                ? Surface.satellite
                                : Surface.snow;
                          }),
                        ),
                      if (recorded && end > begin)
                        cmd(
                          'Share replay',
                          Icons.ios_share,
                          () => go(Studio(a, clock, begin, end, yaw)),
                        ),
                    ],
                  ),
                ),
              ),
              if (widget.live)
                Positioned(
                  left: margin.left + 12,
                  top: bar + 105,
                  child: glass(
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      child: Text(
                        msg == 'LIVE'
                            ? '●  LIVE    ${mph(app.tracking.currentSpeed)}   ±${ft(gps!.accuracy)}'
                            : msg,
                        style: const TextStyle(
                          color: _black,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
            Positioned(
              bottom: fitBottom,
              left: margin.left + 12,
              right: landscape && recorded && !clean
                  ? math.max(
                      68.0,
                      size.width -
                          margin.left -
                          12 -
                          math.max(288.0, size.width * .41),
                    )
                  : margin.right + 12,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 510),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IgnorePointer(
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                a.region?.national == true
                                    ? '$skiCredit · Mapzen / USGS'
                                    : 'USGS / USDA${a.forest == null ? '' : '  ·  ESA 2021'}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  shadows: [
                                    Shadow(color: Colors.black, blurRadius: 3),
                                    Shadow(color: Colors.black, blurRadius: 3),
                                  ],
                                ),
                              ),
                            ),
                            if (recorded && !clean && speedInk)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xeefaffff),
                                  borderRadius: BorderRadius.circular(17),
                                ),
                                child: Row(
                                  children: [
                                    const Text(
                                      'Slow',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xffd83222),
                                      ),
                                    ),
                                    Container(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      width: 52,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(8),
                                        gradient: LinearGradient(
                                          colors: [
                                            paceColor(0),
                                            paceColor(8),
                                            paceColor(18),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const Text(
                                      'Fast',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xff038552),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (recorded && !clean) ...[
                        const SizedBox(height: 8),
                        replaySheet(),
                      ],
                      if (!recorded && !clean)
                        glass(
                          cmd(
                            'Hide controls',
                            Icons.fullscreen_rounded,
                            () => change(() => clean = true),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

Widget _light(int style, Widget land) {
  if (style == 0) return land;
  return ColorFiltered(
    colorFilter: ColorFilter.matrix(switch (style) {
      1 => const [
        1.04,
        .11,
        0,
        0,
        11,
        0,
        .69,
        .08,
        0,
        6,
        .08,
        0,
        .68,
        0,
        21,
        0,
        0,
        0,
        1,
        0,
      ],
      2 => const [
        .16,
        .04,
        0,
        0,
        3,
        .03,
        .33,
        .08,
        0,
        8,
        .04,
        .07,
        .53,
        0,
        19,
        0,
        0,
        0,
        1,
        0,
      ],
      _ => const [
        .26,
        .63,
        .11,
        0,
        -6,
        .26,
        .63,
        .11,
        0,
        -6,
        .26,
        .63,
        .11,
        0,
        -6,
        0,
        0,
        0,
        1,
        0,
      ],
    }),
    child: land,
  );
}

class _Echo extends CustomPainter {
  final Playback clock;
  final DriftView v;
  final int first, last;
  final double tick, mag;
  final Offset origin;
  final RunMetrics? ghost;
  final bool comet;
  final int delay;
  _Echo(
    this.clock,
    this.v,
    this.first,
    this.last,
    this.tick,
    this.mag,
    this.origin,
    this.ghost,
    this.comet,
    this.delay,
  );
  @override
  void paint(Canvas canvas, Size size) {
    final i = clock.at(tick).clamp(first, last);
    final points = clock.day.points;
    final pos = riderAt(v, clock, i, last, tick, first: first) * mag + origin;
    final elapsed =
        points[i].t -
        points[first].t +
        (i < last
            ? fractionAt(clock, i, last, tick) * (points[i + 1].t - points[i].t)
            : 0.0);
    final brush = Paint()..strokeCap = StrokeCap.round;
    if (comet && clock.kind[i] == SpanKind.run) {
      Offset prev = pos;
      for (int k = i; k >= first; k--) {
        final age = elapsed - (points[k].t - points[first].t);
        if (age > 8000 ||
            clock.kind[k] != SpanKind.run ||
            k < i && clock.jump[k + 1]) {
          break;
        }
        final p = v.fix(points[k]) * mag + origin;
        final strength = (1 - age / 8000).clamp(.0, 1.0);
        canvas.drawLine(
          prev,
          p,
          brush
            ..strokeWidth = 3 + 12 * strength
            ..color = ice.withValues(alpha: .55 * strength),
        );
        canvas.drawLine(
          prev,
          p,
          brush
            ..strokeWidth = 1 + 4 * strength
            ..color = Colors.white.withValues(alpha: strength),
        );
        prev = p;
      }
    }
    final g = ghost;
    if (g == null) return;
    final path = Path();
    for (int j = g.first + 1; j <= g.last; j++) {
      if (g.skipped.contains(j)) continue;
      final p = v.fix(points[j - 1]) * mag + origin,
          q = v.fix(points[j]) * mag + origin;
      path.moveTo(p.dx, p.dy);
      path.lineTo(q.dx, q.dy);
    }
    canvas.drawPath(
      path,
      brush
        ..style = PaintingStyle.stroke
        ..color = const Color(0xb22c163b)
        ..strokeWidth = 6,
    );
    canvas.drawPath(
      path,
      brush
        ..color = const Color(0xffff6698)
        ..strokeWidth = 3,
    );
    final t = clock.ticks[g.first] + elapsed + delay;
    final at = t.clamp(
      clock.ticks[g.first].toDouble(),
      clock.ticks[g.last].toDouble(),
    );
    final j = clock.at(at).clamp(g.first, g.last);
    if (j < g.last && g.skipped.contains(j + 1)) return;
    final dot = riderAt(v, clock, j, g.last, at, first: g.first) * mag + origin;
    canvas.drawCircle(
      dot,
      9,
      brush
        ..style = PaintingStyle.fill
        ..color = Colors.white,
    );
    canvas.drawCircle(dot, 6, brush..color = const Color(0xffff447d));
    final label = TextPainter(
      text: TextSpan(
        text: '  ${t >= clock.ticks[g.last] ? 'Finish' : 'Ghost'}  ',
        style: const TextStyle(
          fontFamily: 'Roboto',
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    final box = Rect.fromCenter(
      center: dot - const Offset(0, 24),
      width: label.width,
      height: 21,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(8)),
      brush..color = const Color(0xffa9235d),
    );
    label.paint(canvas, box.topLeft + const Offset(0, 2));
    label.dispose();
  }

  @override
  bool shouldRepaint(_Echo old) => true;
}
