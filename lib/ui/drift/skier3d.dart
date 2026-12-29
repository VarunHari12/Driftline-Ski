// Driftline • procedural 3D skier, GPL-3.0. No external assets or network.
import 'dart:math' as m;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/day_profile.dart';
import '../../core/drift.dart';
import '../../core/track_point.dart';
import 'scene.dart';
import '../../services/kit.dart';
part 'mesh.dart';

// Coordinates are metres, relative to the midpoint of the bindings. Positive
// local y is the direction of travel; positive z points out of the snow.
class SkiPose {
  final double azimuth, elevation, grade, turn, speed, phase;
  final bool chair;
  const SkiPose({
    required this.azimuth,
    this.elevation = .38,
    this.grade = 0,
    this.turn = 0,
    this.speed = 0,
    this.phase = 0,
    this.chair = false,
  });
  SkiPose animate(double t) => SkiPose(
    azimuth: azimuth,
    elevation: elevation,
    grade: grade,
    turn: turn,
    speed: speed,
    phase: t,
    chair: chair,
  );
  static double delta(double angle) => m.atan2(m.sin(angle), m.cos(angle));
  static double _heading(TrackPoint a, TrackPoint b, Relief land) {
    final x = (b.lon - a.lon) * land.lonScale, y = (a.lat - b.lat) * 111320;
    return x * x + y * y < .04
        ? (b.heading >= 0 ? (b.heading - 90) * m.pi / 180 : .9)
        : m.atan2(y, x);
  }

  static double _pitch(TrackPoint p, double direction, Relief land) {
    final x = land.x(p.lon), y = land.y(p.lat), r = 13 / land.width;
    final dx = r * m.cos(direction), dy = r * m.sin(direction);
    return m
        .atan2(land.h(x + dx, y + dy) - land.h(x - dx, y - dy), 26)
        .clamp(-.50, .35);
  }

  factory SkiPose.play(
    DriftView v,
    Playback clock,
    int first,
    int last,
    double time, {
    double? phase,
  }) {
    final pts = clock.day.points, i = clock.at(time).clamp(first, last);
    final next = i == last || clock.jump[i + 1] ? i : i + 1;
    final f =
        ((time - clock.ticks[i]) / m.max(1, clock.ticks[next] - clock.ticks[i]))
            .clamp(0.0, 1.0);
    // Short centred tangents damp fix jitter. No heading or interpolation ever
    // borrows a point from across a GPS break or a different selected leg.
    double angle(int j) {
      int start = j, stop = j;
      for (int q = 0; q < 3; q++) {
        if (start > first &&
            !clock.jump[start] &&
            pts[j].t - pts[start - 1].t <= 4500) {
          start--;
        }
        if (stop < last &&
            !clock.jump[stop + 1] &&
            pts[stop + 1].t - pts[j].t <= 4500) {
          stop++;
        }
      }
      return _heading(pts[start], pts[stop], v.land);
    }

    final a = angle(i), b = angle(next), direction = a + delta(b - a) * f;
    final earlier = i > first && !clock.jump[i] ? angle(i - 1) : a;
    final later = next < last && !clock.jump[next + 1] ? angle(next + 1) : b;
    final bend =
        delta(b - earlier).clamp(-.85, .85) * (1 - f) +
        delta(later - a).clamp(-.85, .85) * f;
    final kind = clock.kind[next];
    final speed = kind == SpanKind.run
        ? clock.day.speed[i] * (1 - f) + clock.day.speed[next] * f
        : 0.0;
    final slope =
        _pitch(pts[i], a, v.land) * (1 - f) + _pitch(pts[next], b, v.land) * f;
    return SkiPose(
      azimuth: v.yaw + direction,
      elevation: v.tilt == 0 ? 1.07 : .47 - (v.tilt - .9) * .4,
      grade: kind == SpanKind.lift ? 0 : slope,
      chair: kind == SpanKind.lift,
      turn: bend,
      speed: speed,
      phase: phase ?? time * .00037,
    );
  }
  factory SkiPose.live(
    DriftView v,
    List<TrackPoint> path,
    TrackPoint fix,
    double speed,
    bool chair,
  ) {
    double heading = fix.heading >= 0
        ? (fix.heading - 90) * m.pi / 180
        : .85 - v.yaw;
    if (fix.heading < 0 || speed < 1) {
      for (final p in path.reversed.take(6)) {
        if (fix.t - p.t > 6000 || fix.t < p.t || fix.breakBefore) break;
        if ((fix.lat - p.lat).abs() + (fix.lon - p.lon).abs() > .000025) {
          heading = _heading(p, fix, v.land);
          break;
        }
        if (p.breakBefore) break;
      }
    }
    return SkiPose(
      azimuth: heading + v.yaw,
      elevation: v.tilt == 0 ? 1.07 : .45,
      grade: chair ? 0 : _pitch(fix, heading, v.land),
      speed: speed,
      chair: chair,
    );
  }
}

/// Skier or snowboarder with two segment legs and arms and independent wrists.
/// Turns, hand positions and knee compression are illustrative, not measured.
int _mix(int a, int b, double v) =>
    Color.lerp(Color(a | 0xff000000), Color(b | 0xff000000), v)!.toARGB32() &
    0xffffff;
void _rig(_Mesh mesh, SkiPose pose, SkiKit kit) {
  const black = 0x101d30, steel = 0x91a8ba;
  final shell = kit.rgb(0),
      navy = kit.rgb(1),
      helmet = kit.rgb(2),
      aqua = kit.rgb(3),
      lensColor = kit.rgb(4),
      white = kit.rgb(5),
      glove = kit.rgb(6),
      blue = kit.rgb(8),
      hair = kit.rgb(9),
      gold = kit.rgb(5),
      vermilion = _mix(shell, 0xffffff, .16);
  final chair = pose.chair;
  final t = pose.phase,
      active = chair ? 0.0 : (pose.speed / 3.5).clamp(0.0, 1.0),
      fast = chair ? 0.0 : (pose.speed / 15).clamp(0.0, 1.0);
  final sway = m.sin(t),
      edge = (active * (sway * .58 - pose.turn * .97)).clamp(-1.0, 1.0);
  final flex = active * (.38 + .31 * m.cos(t * 2 - .5)) + fast * .24;
  final stride = active * m.sin(t + .68) * .105;
  final pitch = chair ? 0.0 : pose.grade;
  final sign = m.sin(pitch), cos = m.cos(pitch);
  _P snow(double x, double y, double z) =>
      _P(x, y * cos - z * sign, y * sign + z * cos);
  final base = chair
      ? const _P(0, -.54, .62)
      : snow(edge * .245, -.068 - flex * .21, .91 - flex * .205);
  // On a board the body stands side-on: regular leads with the left foot and
  // faces the rider's right, goofy the reverse. Lift seats still face uphill.
  final side = kit.board && !chair, g = kit.goofy ? -1.0 : 1.0;
  final torso = chair
      ? const _P(0, -.025, .47)
      : side
      ? _P(
          g * (.07 + .17 * flex) - .13 * edge,
          .035 + .03 * fast,
          .485 - .085 * flex,
        )
      : _P(-.10 * edge, .10 + .215 * flex, .47 - .095 * flex);
  final twist = chair ? 0.0 : edge * .35;
  // Shoulders open a little towards travel as speed builds.
  final open = .30 + .16 * fast + .12 * sway * active;
  final across = side
      ? _P(g * m.sin(open), -g * m.cos(open), .03 * edge)
      : _P(m.cos(twist), m.sin(twist), -.095 * edge);
  final up = torso.unit;
  final front = up.cross(across).unit;
  _P body(double x, double y, double z) =>
      base + across * (x * kit.build) + front * y + up * z;
  final pipe = mesh.tube;
  void blob(_P p, double x, double y, double z, int rgb, {int detail = 10}) =>
      side
      ? mesh.oval(p, y, x, z, rgb, detail: detail)
      : mesh.oval(p, x, y, z, rgb, detail: detail);
  // Offsets given in the rider's own right/forward frame.
  _P own(double x, double y, double z) =>
      side ? _P(g * y, -g * x, z) : _P(x, y, z);
  if (chair) {
    // Open chair, with the skier's lower legs and both skis suspended.
    pipe(
      const _P(-.49, -.51, .49),
      const _P(.49, -.51, .49),
      .078,
      .078,
      black,
    );
    pipe(const _P(-.49, -.35, .50), const _P(.49, -.35, .50), .07, .07, navy);
    for (final s in [-1.0, 1.0]) {
      pipe(_P(s * .46, -.42, .47), _P(s * .46, -.82, 1.20), .024, .024, steel);
      pipe(_P(s * .46, -.82, 1.2), const _P(0, -.76, 1.67), .023, .023, black);
    }
    pipe(const _P(0, -.76, 1.65), const _P(0, -.76, 1.85), .035, .035, black);
    pipe(const _P(-.46, -.74, .92), const _P(.46, -.74, .92), .064, .064, navy);
  }
  if (kit.board) {
    _board(mesh, kit, snow, base, across, (
      edge: edge,
      flex: flex,
      phase: t,
      chair: chair,
    ));
  }
  for (final s in kit.board ? const <double>[] : [-1.0, 1.0]) {
    final x = s * (.172 + .035 * flex),
        y = chair ? s * .032 * m.sin(t) : s * stride;
    final boot = snow(x, y, .112);
    final hip = base + across * (s * .118 * kit.hip * kit.build);
    final knee = chair
        ? _P(x, -.055, .54)
        : snow(
            x + edge * .147,
            y * .54 + .125 + .115 * flex,
            .518 - .067 * flex + s * edge * .035,
          );
    // Curved tips, dark bases and alternating bands on the twin skis.
    _P deck(double width, double along, double rise) => snow(
      x + width,
      y + along * kit.length,
      rise + width * edge * .64 + (chair ? along * .15 : 0),
    );
    const sections = [
      (-.91, .054, .047),
      (-.835, .073, .007),
      (-.69, .068, 0.0),
      (-.56, .064, 0.0),
      (-.36, .058, 0.0),
      (-.18, .056, 0.0),
      (0.0, .052, 0.0),
      (.2, .057, 0.0),
      (.36, .06, 0.0),
      (.52, .063, 0.0),
      (.63, .068, .0),
      (.82, .075, .005),
      (.95, .077, .035),
      (1.035, .057, .095),
      (1.065, .018, .13),
    ];
    final paints = [
      aqua,
      navy,
      aqua,
      black,
      navy,
      aqua,
      aqua,
      navy,
      black,
      white,
      aqua,
      aqua,
      shell,
      shell,
    ];
    for (int i = 1; i < sections.length; i++) {
      List<_P> cross((double, double, double) q) => [
        deck(-q.$2, q.$1, q.$3 + .035),
        deck(q.$2, q.$1, q.$3 + .035),
        deck(q.$2, q.$1, q.$3),
        deck(-q.$2, q.$1, q.$3),
      ];
      final a = cross(sections[i - 1]), b = cross(sections[i]);
      for (int j = 0; j < 4; j++) {
        final k = (j + 1) % 4;
        mesh.quad(a[j], a[k], b[k], b[j], j == 0 ? paints[i - 1] : black);
      }
    }
    pipe(hip, knee, .124, .104, navy);
    blob(knee, .108, .117, .117, navy);
    pipe(knee, boot, .103, .079, _mix(navy, black, .32));
    _foot(mesh, kit, boot, knee, const _P(0, 1, 0));
  }
  // Down jacket cross-sections follow the spine and counter-rotate at the waist.
  blob(base, .246 * kit.build * kit.hip, .164, .16, navy);
  final top = torso.length;
  const cut = [
    (-.105, .236, .172),
    (-.052, .257, .176),
    (.02, .25, .177),
    (.33, .226, .165),
    (.61, .243, .178),
    (.72, .25, .182),
    (.9, .265, .175),
    (1.0, .253, .164),
    (1.15, .166, .127),
  ];
  final palette = switch (kit.pattern) {
    1 => List.filled(8, shell),
    2 => [black, white, white, shell, shell, shell, white, white],
    3 => [shell, white, shell, white, shell, white, shell, white],
    _ => [black, shell, vermilion, shell, white, shell, vermilion, shell],
  };
  List<_P> band((double, double, double) r) => [
    for (int i = 0; i < 14; i++)
      body(
        m.cos(i * m.pi / 7) *
            r.$2 *
            (r.$1 < .1
                ? kit.hip
                : r.$1 < .65
                ? kit.waist
                : kit.shoulder),
        m.sin(i * m.pi / 7) * r.$3,
        r.$1 * top,
      ),
  ];
  for (int j = 1; j < cut.length; j++) {
    mesh.join(band(cut[j - 1]), band(cut[j]), palette[j - 1]);
  }
  pipe(body(0, .179, .025), body(0, .181, top * .8), .012, .012, black);
  // Ski pack, straps and reflective panel.
  if (!chair && kit.pack) {
    pipe(body(0, -.185, .11), body(0, -.19, top * .94), .138, .145, black);
    blob(body(0, -.2, .11), .138, .137, .108, black);
    blob(body(0, -.19, top * .94), .142, .132, .09, black);
    pipe(body(0, -.263, .148), body(0, -.26, top * .82), .09, .093, blue);
    pipe(body(-.071, -.353, .24), body(.071, -.353, .24), .014, .014, aqua);
  }
  for (final s in [-1.0, 1.0]) {
    final shoulder = body(s * .226 * kit.shoulder, 0, top * .91);
    if (!chair && kit.pack) {
      pipe(
        body(s * .148, .135, top),
        body(s * .164, .135, .105),
        .023,
        .024,
        black,
      );
    }
    final swing = s * active * m.sin(t + .92);
    final elbow =
        shoulder +
        (side
            ? _P(
                g * (.05 + .05 * flex),
                -g * s * (.20 + .05 * active),
                -.17 + .10 * fast + .05 * s * sway * active,
              )
            : _P(
                s * (.127 + .041 * active),
                -.058 + swing * .101,
                -.236 + .041 * swing,
              ));
    final hand =
        elbow +
        (side
            ? _P(
                g * (.13 + .04 * flex),
                -g * s * (.17 + .03 * active),
                -.10 + .06 * fast - .05 * s * sway * active,
              )
            : _P(s * .058, .252 + .085 * swing, -.104 + swing * .094));
    blob(shoulder, .113, .12, .118, vermilion);
    pipe(shoulder, elbow, .115, .084, shell);
    pipe(
      shoulder.mix(elbow, .33),
      shoulder.mix(elbow, .47),
      .112,
      .105,
      kit.pattern == 1 ? shell : white,
    );
    blob(elbow, .09, .089, .087, shell);
    pipe(elbow, hand, .094, .067, vermilion);
    pipe(hand.mix(elbow, .04), hand.mix(elbow, .24), .074, .081, black);
    blob(hand, .078, .082, .084, glove);
    if (!chair && kit.poles && !kit.board) {
      final end = snow(
        s * (.61 + .105 * active),
        -.52 - .30 * active + .52 * swing,
        .046 + .23 * (1 - swing) * active,
      );
      pipe(hand.mix(end, -.093), hand.mix(end, .12), .024, .021, black);
      mesh.rod(hand.mix(end, .52), end, .011, black);
      mesh.rod(hand.mix(end, .12), hand.mix(end, .52), .012, aqua);
      pipe(hand.mix(end, .90), hand.mix(end, .918), .048, .048, black);
    }
  }
  final neck = base + torso;
  blob(neck, .207, .189, .13, black);
  if (kit.scarf) {
    blob(neck + const _P(0, 0, .03), .217, .21, .085, white);
    final a = neck + const _P(.08, -.143, .04),
        b = a + _P(.16, -.26, .045 * sway);
    pipe(a, b, .05, .053, white);
    pipe(b, b + _P(.18, -.19, .07 * m.cos(t)), .054, .036, white);
  }

  // Snowboarders look over the leading shoulder, not at their toes.
  final gaze = side ? g * .52 : 0.0;
  final head = neck + own(0, .074 + .05 * flex, .212);
  _P face(double x, double y, double z) => side
      ? _P(
          x * m.cos(gaze) + y * m.sin(gaze),
          y * m.cos(gaze) - x * m.sin(gaze),
          z,
        )
      : _P(x, y, z);
  mesh.helmetCenter = head;
  blob(head + const _P(0, 0, -.046), .177, .179, .189, black);
  // Hard-shell helmet and a wraparound, faceted mirror visor, not a texture.
  blob(head + const _P(0, 0, .046), .204, .213, .188, helmet, detail: 16);
  blob(head + const _P(0, 0, .015), .211, .221, .079, navy, detail: 16);
  for (final s in [-1.0, 1.0]) {
    blob(head + face(s * .166, -.01, -.073), .042, .084, .094, black);
    blob(head + face(s * .192, .044, .012), .019, .056, .033, gold);
    pipe(
      head + face(s * .075, -.07, .211),
      head + face(s * .075, .048, .217),
      .012,
      .012,
      blue,
    );
  }
  if (kit.cam) {
    final mount = head + const _P(0, 0, .25);
    pipe(head, mount, .029, .026, black);
    pipe(
      mount - face(.065, 0, 0),
      mount + face(.065, 0, 0),
      .053,
      .053,
      black,
      n: 6,
    );
    blob(mount + face(.028, .043, 0), .026, .016, .026, lensColor);
  }
  if (kit.hair > 0) {
    for (final lock in kit.hair == 1 ? [0.0] : [-1.0, 1.0]) {
      var p = head + face(.14 * lock, -.118, -.05);
      final count = kit.hair == 3 ? 3 : 7;
      for (int i = 0; i < count; i++) {
        final q =
            p +
            face(
              .014 * lock + .014 * active * m.sin(t + i * .54),
              -.039 - .016 * m.cos(i * .55),
              -.052 + .018 * active * m.cos(t + i * .4),
            );
        final w = .052 - .003 * i;
        pipe(p, q, w, w - .003, i == 1 ? white : hair);
        blob(q, w, w, w, hair);
        p = q;
      }
    }
  }
  final look = gaze + active * edge * (side ? .2 : .40);
  _P glass(double a, double h, double r) =>
      head + _P(m.sin(a + look) * r, m.cos(a + look) * r, h);
  const heights = [-.101, -.083, -.041, -.006, .027, .044, .060];
  final visor = [
    black,
    _mix(black, lensColor, .6),
    lensColor,
    _mix(lensColor, 0xffffff, .34),
    _mix(lensColor, 0xffffff, .76),
    black,
  ];
  for (int j = 0; j < 6; j++) {
    for (int k = 0; k < 12; k++) {
      final a = (k - 6) * .174, b = a + .174;
      _P lens(double angle, int n) => glass(
        angle,
        heights[n] +
            (n < 2 ? .034 * (1 - angle.abs() * 3.4).clamp(0.0, 1.0) : 0),
        .232 - (n == 6 || n == 0 ? .009 : 0),
      );
      mesh.quad(
        lens(a, j),
        lens(b, j),
        lens(b, j + 1),
        lens(a, j + 1),
        k == 0 || k == 11 ? black : visor[j],
        gloss: true,
      );
    }
  }
  mesh.helmetCenter = null;
}

/// One foot: a buckled boot, or bare toes in strapped sandals over the same sole.
void _foot(_Mesh mesh, SkiKit kit, _P boot, _P knee, _P toe) {
  const black = 0x101d30, skin = 0xd9a07c;
  final trim = kit.rgb(3), shell = kit.rgb(7);
  final low = boot + const _P(0, 0, -.01);
  if (kit.sandals) {
    final wide = _P(toe.y, -toe.x, 0);
    mesh.tube(
      boot + const _P(0, 0, .02),
      knee.mix(boot, .60),
      .055,
      .070,
      skin,
    );
    mesh.tube(low + toe * -.10, low + toe * .19, .070, .062, black);
    mesh.tube(
      boot + toe * -.08 + const _P(0, 0, .035),
      boot + toe * .15 + const _P(0, 0, .02),
      .058,
      .052,
      skin,
    );
    for (int i = -2; i <= 2; i++) {
      final p = boot + toe * (.185 - i.abs() * .011) + wide * (i * .024);
      mesh.oval(p + const _P(0, 0, .022), .017, .017, .016, skin, detail: 6);
    }
    for (final at in [.015, .105]) {
      final p = boot + toe * at + const _P(0, 0, .050);
      mesh.tube(p - wide * .066, p + wide * .066, .025, .025, trim, n: 6);
    }
    return;
  }
  mesh.tube(boot, knee.mix(boot, .56), .092, .095, shell);
  mesh.tube(boot.mix(knee, .32), boot.mix(knee, .41), .098, .098, trim);
  mesh.tube(low + toe * -.105, low + toe * .184, .082, .065, black);
  mesh.tube(
    boot + toe * .06 + const _P(0, 0, .004),
    boot + toe * .167 + const _P(0, 0, .004),
    .075,
    .059,
    shell,
  );
}

/// A single twin-tip board, bindings and both legs. The deck keeps its
/// midpoint on the same anchor the skis use, so GPS placement is unchanged.
void _board(
  _Mesh mesh,
  SkiKit kit,
  _P Function(double, double, double) snow,
  _P base,
  _P across,
  ({double edge, double flex, double phase, bool chair}) pose,
) {
  const black = 0x101d30, steel = 0x91a8ba;
  final deckColor = kit.rgb(3), trim = kit.rgb(5), pants = kit.rgb(1);
  final chair = pose.chair, g = kit.goofy ? -1.0 : 1.0;
  final sway = chair ? .05 * m.sin(pose.phase) : 0.0;
  // Hanging from one strapped foot on a chair, the board turns across travel.
  final yaw = chair ? -g * (.62 + sway) : 0.0;
  final sin = m.sin(yaw), cos = m.cos(yaw);
  final tilt = pose.edge * .66;
  _P at(double wide, double along, double rise) {
    final x = wide * cos + along * sin, y = along * cos - wide * sin;
    return chair
        ? _P(x, y + .10, rise + along * .10 + .02)
        : snow(x, y, rise + (wide * tilt).abs() * .30 + wide * tilt);
  }

  const outline = [
    (-.86, .028, .150),
    (-.835, .083, .118),
    (-.79, .117, .074),
    (-.72, .139, .030),
    (-.62, .147, .004),
    (-.44, .135, .0),
    (-.22, .125, .0),
    (0.0, .121, .0),
    (.22, .125, .0),
    (.44, .135, .0),
    (.62, .147, .004),
    (.72, .139, .030),
    (.79, .117, .074),
    (.835, .083, .118),
    (.86, .028, .150),
  ];
  final n = kit.boardLength;
  for (int i = 1; i < outline.length; i++) {
    final a = outline[i - 1], b = outline[i];
    final top = switch (kit.pattern) {
      1 => deckColor,
      2 => i.isEven ? deckColor : trim,
      3 => i < 5 || i > 10 ? trim : deckColor,
      _ => i < 4 || i > 11 ? trim : deckColor,
    };
    // Two top panels show the stripe; the narrow sides show the steel edge.
    _P p((double, double, double) q, double w, double z) =>
        at(w * q.$2, q.$1 * n, q.$3 + z);
    mesh.quad(
      p(a, -1, .03),
      p(a, -.2, .032),
      p(b, -.2, .032),
      p(b, -1, .03),
      top,
    );
    mesh.quad(
      p(a, -.2, .032),
      p(a, .2, .032),
      p(b, .2, .032),
      p(b, -.2, .032),
      kit.pattern == 1 ? top : black,
    );
    mesh.quad(p(a, .2, .032), p(a, 1, .03), p(b, 1, .03), p(b, .2, .032), top);
    mesh.quad(p(a, -1, .03), p(b, -1, .03), p(b, -1, 0), p(a, -1, 0), steel);
    mesh.quad(p(a, 1, .03), p(b, 1, .03), p(b, 1, 0), p(a, 1, 0), steel);
    mesh.quad(p(a, -1, 0), p(b, -1, 0), p(b, 1, 0), p(a, 1, 0), trim);
  }
  for (final s in [-1.0, 1.0]) {
    // s is the rider's own left/right; the leading foot sits towards the nose.
    final lead = -s * g;
    final along = lead * .255 * n;
    // Duck stance: toes open away from each other.
    final splay = lead * (lead > 0 ? .31 : .17);
    final ankle = at(0, along, .135);
    final ahead = at(g * m.cos(splay), along + m.sin(splay), .135);
    final toe = (ahead - ankle).unit;
    final hip = base + across * (s * .118 * kit.hip * kit.build);
    final knee = chair
        ? _P(s * .15, -.02, .55)
        : hip.mix(ankle, .50) +
              _P(
                g * (.135 + .125 * pose.flex),
                lead * (.055 + .03 * pose.flex),
                .015,
              );
    mesh.tube(hip, knee, .124, .104, pants);
    mesh.oval(knee, .117, .108, .117, pants);
    mesh.tube(knee, ankle, .103, .079, _mix(pants, black, .32));
    // Baseplate, highback behind the calf and two ratchet straps.
    final plate = ankle + const _P(0, 0, -.085);
    mesh.tube(plate - toe * .12, plate + toe * .15, .078, .072, black);
    _foot(mesh, kit, ankle, knee, toe);
    final heel = ankle - toe * .108;
    mesh.tube(
      heel + const _P(0, 0, -.04),
      heel + const _P(0, 0, .20),
      .072,
      .055,
      black,
    );
    if (!kit.sandals) {
      final wide = _P(toe.y, -toe.x, 0);
      for (final (fore, rise) in [(.045, .068), (.135, .034)]) {
        final p = ankle + toe * fore + _P(0, 0, rise);
        mesh.tube(p - wide * .088, p + wide * .088, .026, .026, trim, n: 6);
      }
    }
  }
}
