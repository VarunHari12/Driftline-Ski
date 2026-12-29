// Driftline • interactive model inspection. GPL-3.0.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'skier3d.dart';
import '../../services/kit.dart';

import 'package:flutter/foundation.dart' show listEquals;

import 'rider.dart';
import 'scene.dart';
part 'locker.dart';

// Live limb motion only runs with an active, valid location; it never
// extrapolates the position. Stop repainting if GPS samples stop arriving.
class LiveModel extends StatefulWidget {
  final Offset anchor;
  final SkiPose pose;
  final double unit;
  final bool badge;
  const LiveModel(this.anchor, this.pose, this.unit, this.badge, {super.key});
  @override
  State<LiveModel> createState() => _LiveModelState();
}

class _LiveModelState extends State<LiveModel>
    with SingleTickerProviderStateMixin {
  late final AnimationController motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );
  @override
  void initState() {
    super.initState();
    run();
  }

  void run() {
    if (widget.pose.speed > 1 || widget.pose.chair) {
      if (!motion.isAnimating) motion.forward(from: 0);
    } else {
      motion.stop();
    }
  }

  @override
  void didUpdateWidget(LiveModel oldWidget) {
    super.didUpdateWidget(oldWidget);
    run();
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: motion,
    builder: (_, _) => CustomPaint(
      painter: SkierMarker(
        widget.anchor,
        widget.pose.animate(motion.value * math.pi * 2),
        unit: widget.unit,
        badge: widget.badge,
      ),
    ),
  );
}

class InspectSkier extends StatefulWidget {
  final SkiPose pose;
  const InspectSkier(this.pose, {super.key});
  @override
  State<InspectSkier> createState() => _InspectSkierState();
}

class _InspectSkierState extends State<InspectSkier>
    with SingleTickerProviderStateMixin {
  late final AnimationController loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();
  late bool chair = widget.pose.chair;
  double angle = 1.02, height = .27;
  @override
  void dispose() {
    loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    body: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff101f32), Color(0xff305471), Color(0xff172d45)],
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close model',
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: Colors.white,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const Expanded(
                    child: Center(
                      child: Text(
                        'Rider preview',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Rider locker',
                    icon: const Icon(Icons.checkroom, color: ice),
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const RiderLocker(),
                        ),
                      );
                      if (mounted) setState(() {});
                    },
                  ),
                  IconButton(
                    tooltip: 'Reset angle',
                    icon: const Icon(Icons.restart_alt, color: Colors.white),
                    onPressed: () => setState(() {
                      angle = 1.02;
                      height = .27;
                    }),
                  ),
                ],
              ),
            ),
            Expanded(
              child: GestureDetector(
                key: const ValueKey('orbit-model'),
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (e) => setState(() {
                  angle += e.delta.dx * .012;
                  height = (height - e.delta.dy * .005).clamp(.06, 1.15);
                }),
                child: AnimatedBuilder(
                  animation: loop,
                  builder: (_, _) => CustomPaint(
                    size: Size.infinite,
                    painter: InspectionPainter(
                      SkiPose(
                        azimuth: angle,
                        elevation: height,
                        phase: loop.value * 2 * math.pi,
                        chair: chair,
                        speed: chair ? 0 : 11,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const Text(
              'Drag to rotate',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filled(
                    tooltip: loop.isAnimating ? 'Pause motion' : 'Start motion',
                    style: IconButton.styleFrom(
                      backgroundColor: ice,
                      foregroundColor: ink,
                    ),
                    icon: Icon(
                      loop.isAnimating ? Icons.pause : Icons.play_arrow,
                    ),
                    onPressed: () => setState(() {
                      if (loop.isAnimating) {
                        loop.stop();
                      } else {
                        loop.repeat();
                      }
                    }),
                  ),
                  const SizedBox(width: 10),
                  ChoiceChip(
                    label: const Text('Carve'),
                    selected: !chair,
                    onSelected: (_) => setState(() => chair = false),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Chairlift'),
                    selected: chair,
                    onSelected: (_) => setState(() => chair = true),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class InspectionPainter extends CustomPainter {
  final SkiPose pose;
  final SkiKit? kit;
  const InspectionPainter(this.pose, {this.kit});
  @override
  void paint(Canvas c, Size size) {
    final unit = math.min(size.width / 2.6, size.height / 3.20);
    final origin = Offset(
      size.width * .5,
      size.height * .50 + unit * .73 * math.cos(pose.elevation),
    );
    c.save();
    c.translate(origin.dx, origin.dy);
    c.scale(1, .18 + math.sin(pose.elevation) * .82);
    for (final mult in [.84, 1.07, 1.13]) {
      c.drawCircle(
        Offset.zero,
        unit * mult,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.45
          ..color = const Color(0x558beceb),
      );
    }
    for (int j = 0; j < 36; j++) {
      c.rotate(math.pi / 18);
      c.drawLine(
        Offset(0, unit * 1.07),
        Offset(0, unit * (j % 3 == 0 ? 1.13 : 1.095)),
        Paint()
          ..strokeWidth = 1.6
          ..color = const Color(0xaa9ddfe5),
      );
    }
    c.restore();
    drawSkier(c, origin, pose, unit, outfit: kit, resize: false);
  }

  @override
  bool shouldRepaint(InspectionPainter old) => old.pose != pose;
}
