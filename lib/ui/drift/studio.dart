// Driftline 2026 • GPL-3.0 • Portrait movie and still renderer.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/drift.dart';
import '../../core/day_profile.dart';
import 'scene.dart';
import 'skier3d.dart';
import 'rider.dart';
import 'replay_marker.dart';
import '../../services/replay_style.dart';

/// The postcard and MP4 use the exact same composition. No timestamps,
/// private labels, contacts, pins, private trails, or raw location metadata.
class Reel {
  final style = ReplayStyles.current.value.copy();
  final Relief land;
  final Playback data;
  final int first, last;
  final double yaw;
  static const size = Size(360, 640);
  late final DriftView view = DriftView(land, yaw, .76, size);
  late final List<Offset> dots = [
    for (int i = first; i <= last; i++) view.fix(data.day.points[i]),
  ];
  late final Rect bounds = dots.fold<Rect>(
    Rect.fromPoints(dots.first, dots.first),
    (r, p) => r.expandToInclude(Rect.fromPoints(p, p)),
  );
  late final double fit = math
      .min(295 / math.max(1, bounds.width), 248 / math.max(1, bounds.height))
      .clamp(.45, 3.2);
  late final double drop = data.day.runs
      .where(
        (s) =>
            s.startTime >= data.day.points[first].t &&
            s.endTime <= data.day.points[last].t,
      )
      .fold(0.0, (v, s) => v + s.verticalDropM);
  late final double peak = data.day.speed
      .sublist(first, last + 1)
      .reduce(math.max);
  late final int runs = data.day.runs
      .where(
        (s) =>
            s.startTime >= data.day.points[first].t &&
            s.endTime <= data.day.points[last].t,
      )
      .length;
  late final ui.Picture terrain = makeTerrain();
  Reel(this.land, this.data, this.first, this.last, this.yaw);
  ui.Picture makeTerrain() {
    final b = ui.PictureRecorder();
    final c = Canvas(b);
    MountainPainter(
      view,
      Surface.snow,
      false,
      false,
      null,
      const {},
      data,
      0,
      -1,
      const [],
      trees: true,
      winter: true,
      crags: false,
    ).paint(c, size);
    return b.endRecording();
  }

  bool _made = false;
  void dispose() {
    if (_made) terrain.dispose();
  }

  void paint(
    Canvas c,
    double progress, {
    bool stats = false,
    bool coral = false,
  }) {
    final glow = coral ? const Color(0xffff835f) : ice;
    final u = progress.clamp(0.0, 1.0);
    final tick = data.ticks[first] + u * (data.ticks[last] - data.ticks[first]);
    final i = data.at(tick).clamp(first, last), next = math.min(i + 1, last);
    final blend = data.jump[next]
        ? 0.0
        : ((tick - data.ticks[i]) /
                  math.max(1, data.ticks[next] - data.ticks[i]))
              .clamp(0.0, 1.0);
    final pos = riderAt(view, data, i, last, tick, first: first);
    final screen = Offset.zero & size;
    c.drawRect(
      screen,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xff173847),
            ink,
            coral ? const Color(0xff401d38) : const Color(0xff0a3942),
          ],
        ).createShader(screen),
    );
    if (!stats) {
      c.save();
      c.clipRect(screen);
      const center = Offset(180, 293);
      final push = math.pow(math.sin(u * math.pi), 2).toDouble();
      final zoom = fit * (1 + push * .70);
      final target = Offset.lerp(bounds.center, pos, 0.24 + push * .56)!;
      c.translate(center.dx, center.dy);
      c.scale(zoom);
      c.translate(-target.dx, -target.dy);
      _made = true;
      c.drawPicture(terrain);
      final base = Path(), done = Path();
      for (int j = first + 1; j <= last; j++) {
        if (data.jump[j] || data.kind[j] == SpanKind.stop) continue;
        final a = dots[j - 1 - first], b = dots[j - first];
        base.moveTo(a.dx, a.dy);
        base.lineTo(b.dx, b.dy);
        if (j <= next) {
          final e = j > i ? pos : b;
          done.moveTo(a.dx, a.dy);
          done.lineTo(e.dx, e.dy);
        }
      }
      final pen = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      c.drawPath(
        base,
        pen
          ..color = ink
          ..strokeWidth = 5 / zoom,
      );
      c.drawPath(
        base,
        pen
          ..color = const Color(0xff9fb3d0)
          ..strokeWidth = 1.5 / zoom,
      );
      c.drawPath(
        done,
        pen
          ..color = glow
          ..strokeWidth = 3.1 / zoom,
      );
      c.restore();
      c.drawRect(
        screen,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              ink,
              Color(0xeb081523),
              Color(0x11081523),
              Color(0x19081523),
              ink,
              ink,
            ],
            stops: [0, .20, .33, .56, .73, 1],
          ).createShader(screen),
      );
      final actual = center + (pos - target) * zoom;
      if (style.shape.model) {
        final pose = SkiPose.play(
          view,
          data,
          first,
          last,
          tick,
          phase: u * math.pi * 12,
        );
        SkierMarker(
          actual,
          pose,
          unit: 37 + push * 8,
          badge: style.shape == ReplayShape.badge,
        ).paint(c, size);
      } else if (style.shape != ReplayShape.hidden) {
        ReplayGlyph.onTrack(
          style,
          actual,
          view,
          data,
          first,
          last,
          tick,
          zoom: zoom,
        ).paint(c, size);
      }
    } else {
      c.save();
      c.translate(32, 220);
      Spark(data, first, last).paint(c, const Size(296, 134));
      c.drawCircle(
        Offset(
          u * 296,
          134 *
              (1 -
                  (data.day.altitude[i] - data.day.minAltitude) /
                      math.max(1, data.day.maxAltitude - data.day.minAltitude)),
        ),
        6,
        Paint()..color = glow,
      );
      c.restore();
    }
    void text(
      String s,
      double x,
      double y,
      double px,
      Color color, {
      double max = 308,
      double tracking = 0,
    }) {
      final t = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            color: color,
            fontSize: px,
            height: 1,
            fontFamily: 'Roboto',
            fontWeight: FontWeight.w800,
            letterSpacing: tracking,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: max);
      t.paint(c, Offset(x, y));
      t.dispose();
    }

    text('D R I F T L I N E', 25, 75, 12, glow);
    text(stats ? 'ALTITUDE' : '3D   /   REPLAY', 245, 76, 10, Colors.white);
    text(
      stats ? 'On snow' : land.region?.name ?? 'On snow',
      24,
      99,
      34,
      Colors.white,
      tracking: -1,
    );
    final speed =
        data.day.speed[i] * (1 - blend) + data.day.speed[next] * blend;
    text(mph(speed), 24, 415, 32, glow);
    text(ft(data.day.altitude[i]), 223, 428, 17, Colors.white, max: 115);
    c.save();
    c.translate(26, 463);
    Spark(data, first, last).paint(c, const Size(308, 24));
    c.restore();
    c.drawLine(
      const Offset(26, 494),
      const Offset(334, 494),
      Paint()
        ..color = muted.withValues(alpha: .45)
        ..strokeWidth = 2,
    );
    c.drawLine(
      const Offset(26, 494),
      Offset(26 + u * 308, 494),
      Paint()
        ..color = glow
        ..strokeWidth = 2,
    );
    c.drawCircle(Offset(26 + u * 308, 494), 3, Paint()..color = glow);
    text('$runs', 26, 510, 19, Colors.white);
    text(ft(drop), 113, 510, 19, Colors.white, max: 115);
    text(mph(peak), 239, 510, 19, Colors.white, max: 110);
    text('RUNS', 26, 536, 10, muted);
    text('VERTICAL', 113, 536, 10, muted);
    text('PEAK', 239, 536, 10, muted);
    if (!stats) {
      text(
        land.region?.national == true
            ? 'OpenSkiData / OpenSkiMap.org · © OpenStreetMap contributors (ODbL)'
            : 'USGS / USDA  •  ESA WorldCover 2021',
        26,
        565,
        land.region?.national == true ? 8 : 9,
        muted,
      );
      if (land.region?.national == true) {
        text(
          'Skimap.org · Who’s On First · © Mapterhorn · Mapzen / USGS',
          26,
          577,
          8,
          muted,
        );
      }
    }
  }

  Future<Uint8List> render(
    double u, {
    bool png = false,
    bool stats = false,
    bool coral = false,
  }) async {
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder);
    final scale = png ? 3.0 : 2.0;
    c.scale(scale);
    paint(c, u, stats: stats, coral: coral);
    final picture = recorder.endRecording();
    final frame = await picture.toImage(
      (360 * scale).round(),
      (640 * scale).round(),
    );
    picture.dispose();
    try {
      final data = await frame.toByteData(
        format: png ? ui.ImageByteFormat.png : ui.ImageByteFormat.rawRgba,
      );
      return Uint8List.sublistView(data!);
    } finally {
      frame.dispose();
    }
  }
}

class _PostPainter extends CustomPainter {
  final Reel reel;
  final double u;
  final bool stats, coral;
  _PostPainter(this.reel, this.u, this.stats, this.coral);
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 360);
    reel.paint(c, u, stats: stats, coral: coral);
  }

  @override
  bool shouldRepaint(_PostPainter old) =>
      u != old.u ||
      stats != old.stats ||
      coral != old.coral ||
      reel != old.reel;
}

class Studio extends StatefulWidget {
  final Relief land;
  final Playback data;
  final int first, last;
  final double yaw;
  const Studio(
    this.land,
    this.data,
    this.first,
    this.last,
    this.yaw, {
    super.key,
  });
  @override
  State<Studio> createState() => _StudioState();
}

class _StudioState extends State<Studio> with SingleTickerProviderStateMixin {
  static const channel = MethodChannel('driftline/movie');
  late final Reel reel = Reel(
    widget.land,
    widget.data,
    widget.first,
    widget.last,
    widget.yaw,
  );
  late final AnimationController play = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
    value: .64,
  );
  bool stats = false, coral = false, busy = false, cancel = false;
  double amount = 0;
  String? error;
  @override
  void dispose() {
    cancel = true;
    play.dispose();
    reel.dispose();
    super.dispose();
  }

  Future<void> share(bool movie) async {
    if (busy) return;
    play.stop();
    setState(() {
      busy = true;
      amount = 0;
      cancel = false;
      error = null;
    });
    bool opened = false;
    try {
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/DRIFT-${DateTime.now().microsecondsSinceEpoch}.${movie ? 'mp4' : 'png'}';
      if (movie) {
        await channel.invokeMethod<void>('begin', path);
        opened = true;
        const count = 360;
        for (int i = 0; i < count; i++) {
          if (cancel || !mounted) return;
          final bytes = await reel.render(
            i / (count - 1),
            stats: stats,
            coral: coral,
          );
          if (cancel || !mounted) return;
          await channel.invokeMethod<void>('frame', bytes);
          if (mounted) setState(() => amount = (i + 1) / count);
        }
        await channel.invokeMethod<void>('end');
        opened = false;
      } else {
        await File(path).writeAsBytes(
          await reel.render(play.value, png: true, stats: stats, coral: coral),
          flush: true,
        );
      }
      if (cancel || !mounted) return;
      final box = context.findRenderObject() as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: movie ? 'video/mp4' : 'image/png')],
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = 'Could not share: $e');
    } finally {
      if (opened) {
        try {
          await channel.invokeMethod<void>('cancel');
        } catch (_) {}
      }
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    appBar: AppBar(title: const Text('Replay studio')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        children: [
          Center(
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * .48,
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: AnimatedBuilder(
                    animation: play,
                    builder: (_, _) => CustomPaint(
                      painter: _PostPainter(reel, play.value, stats, coral),
                    ),
                  ),
                ),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: play,
            builder: (_, _) => Row(
              children: [
                IconButton(
                  tooltip: 'Preview',
                  onPressed: busy
                      ? null
                      : () {
                          setState(() {
                            if (play.isAnimating) {
                              play.stop();
                            } else {
                              play.repeat();
                            }
                          });
                        },
                  icon: Icon(
                    play.isAnimating ? Icons.pause : Icons.play_arrow,
                    color: ice,
                  ),
                ),
                Expanded(
                  child: Slider(
                    activeColor: ice,
                    value: play.value,
                    onChanged: busy
                        ? null
                        : (v) {
                            play.stop();
                            play.value = v;
                          },
                  ),
                ),
                const Text('12 s'),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              ChoiceChip(
                label: const Text('Hide map & place'),
                selected: stats,
                onSelected: busy ? null : (v) => setState(() => stats = v),
              ),
              ChoiceChip(
                label: const Text('Sunset'),
                selectedColor: sun.withValues(alpha: .3),
                selected: coral,
                onSelected: busy ? null : (v) => setState(() => coral = v),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              stats ? 'Stats and profile only. No map or place name.' : 'The route and mountain will be visible. Private pins, dates and coordinates are omitted.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: muted),
            ),
          ),
          if (busy) ...[
            LinearProgressIndicator(value: amount, color: ice),
            TextButton(
              onPressed: () => setState(() => cancel = true),
              child: Text('Cancel  •  ${(amount * 100).round()}%'),
            ),
          ] else ...[
            if (defaultTargetPlatform == TargetPlatform.iOS ||
                defaultTargetPlatform == TargetPlatform.android)
              FilledButton.icon(
                onPressed: () => share(true),
                icon: const Icon(Icons.movie_outlined),
                label: const Text('Share 9:16 video'),
              ),
            OutlinedButton.icon(
              onPressed: () => share(false),
              icon: const Icon(Icons.ios_share),
              label: const Text('Share story image'),
            ),
          ],
          if (error != null) Text(error!, style: const TextStyle(color: sun)),
          const SizedBox(height: 10),
          const Text(
            'For Instagram: save the file from the share sheet, then choose the clip in Reels or Stories.',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 32),
        ],
      ),
    ),
  );
}
