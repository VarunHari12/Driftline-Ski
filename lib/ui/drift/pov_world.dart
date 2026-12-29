// Driftline | perspective terrain. All geometry local to the displayed atlas.
import 'dart:io';
import 'dart:math' as m;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/drift.dart';
import '../../core/map_way.dart';
import 'pov_path.dart';
import '../../services/kit.dart';
import '../../services/detail_pack.dart' show skiCredit;

class PovWorld {
  final Relief map;
  Relief? skyline;
  Uint8List? canopy, photo;
  ui.Image? spruce, grain;
  PovWorld(this.map);
  Future<void> prepare() async {
    if (map.baker) {
      final b = await rootBundle.load('assets/baker/horizon.bin');
      final diff = ZLibDecoder().convert(Uint8List.sublistView(b)) as Uint8List;
      final raw = ByteData.sublistView(diff), h = Float32List(481 * 481);
      for (int j = 0; j < 481; j++) {
        int z = 0;
        for (int i = 0; i < 481; i++) {
          final k = j * 481 + i;
          z += raw.getInt16(k * 2, Endian.little);
          h[k] = z + (j == 0 ? 0 : h[k - 481]);
        }
      }
      skyline = Relief(map.lat, map.lon, 38400, 481, h, []);
    }
    if (map.aerial != null) {
      final img = map.aerial!, rec = ui.PictureRecorder();
      final c = Canvas(rec);
      c.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        const Rect.fromLTWH(0, 0, 512, 512),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final pic = rec.endRecording();
      final thumb = await pic.toImage(512, 512);
      pic.dispose();
      final rgba = await thumb.toByteData();
      thumb.dispose();
      if (rgba != null) {
        final mask = Uint8List(512 * 512);
        photo = Uint8List(512 * 512);
        for (int k = 0; k < mask.length; k++) {
          final r = rgba.getUint8(4 * k),
              g = rgba.getUint8(4 * k + 1),
              b = rgba.getUint8(4 * k + 2);
          photo![k] = (r + 2 * g + b) ~/ 4;
          if (g + 3 >= r && g > b && g < 106) mask[k] = 1;
        }
        canopy = mask;
      }
    }
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    final random = m.Random(918);
    for (int j = 0; j < 4; j++) {
      canvas.save();
      canvas.translate(j * 160.0 + 80, 0);
      final brush = Paint();
      canvas.drawRect(
        const Rect.fromLTWH(-3, 40, 6, 340),
        brush..color = const Color(0xff4e443e),
      );
      for (int tier = 19; tier >= 0; tier--) {
        final y = tier * 15.3 + 6;
        final w = 7 + tier * 3.4;
        for (final side in [-1, 1]) {
          final x = side * w * (.67 + random.nextDouble() * .32);
          final fall = 24 + random.nextDouble() * 19;
          for (int layer = 0; layer < 3; layer++) {
            final path = Path()..moveTo(-side * 4, y);
            for (int t = 0; t <= 10; t++) {
              final u = t / 10;
              path.lineTo(x * u, y + fall * u + random.nextDouble() * 5);
            }
            for (int t = 10; t >= 0; t--) {
              final u = t / 10;
              path.lineTo(
                x * u,
                y +
                    fall * u +
                    random.nextDouble() * 12 +
                    (1 - u) *
                        (layer == 2
                            ? 7
                            : layer == 1
                            ? 24
                            : 39),
              );
            }
            path.close();
            brush.color = layer == 0
                ? const Color(0xff143624)
                : layer == 1
                ? (side == 1
                      ? const Color(0xff2c5035)
                      : const Color(0xff466548))
                : (side == 1
                      ? const Color(0xffc8d2ce)
                      : const Color(0xffedf6ff));
            canvas.drawPath(path, brush);
          }
        }
      }
      canvas.restore();
    }
    final pic = rec.endRecording();
    spruce = await pic.toImage(640, 384);
    pic.dispose();
    final texture = ui.PictureRecorder(), snow = Paint();
    final s = Canvas(texture);
    s.drawColor(Colors.white, BlendMode.src);
    for (int i = 0; i < 5300; i++) {
      final x = random.nextDouble() * 256, y = random.nextDouble() * 256;
      snow.color = Color.fromARGB(i % 5 == 0 ? 26 : 12, 72, 111, 159);
      snow.strokeWidth = random.nextDouble() * 1.1 + .2;
      s.drawLine(
        Offset(x, y),
        Offset(x + .5 + random.nextDouble() * 4, y - .55),
        snow,
      );
    }
    final paper = texture.endRecording();
    grain = await paper.toImage(256, 256);
    paper.dispose();
  }

  bool woods(double x, double y) {
    if (x < 0 || y < 0 || x >= 1 || y >= 1) return false;
    return map.forest != null
        ? map.woods(x, y)
        : (canopy?[(x * 512).floor() + (y * 512).floor() * 512] ?? 0) > 0;
  }

  void dispose() {
    spruce?.dispose();
    grain?.dispose();
    spruce = null;
    grain = null;
  }
}

class PovFrame extends CustomPainter {
  final PovWorld world;
  final LinePath line;
  final double time, look;
  final bool trail, stable, film;
  final ui.Image? backdrop;
  const PovFrame(
    this.world,
    this.line,
    this.time, {
    this.look = 0,
    this.trail = true,
    this.stable = false,
    this.film = false,
    this.backdrop,
  });
  @override
  bool shouldRepaint(PovFrame old) =>
      old.time != time ||
      old.line != line ||
      old.trail != trail ||
      old.stable != stable ||
      old.look != look ||
      old.backdrop != backdrop ||
      old.film != film;
  @override
  void paint(Canvas canvas, Size size) {
    final eye = line.eye(time);
    final image = backdrop;
    if (image != null) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Offset.zero & size,
        Paint(),
      );
    } else {
      final scene = _Vista(canvas, size, eye, line, world, look, stable);
      scene.draw(time, trail);
    }
    if (film) {
      final rect = Offset.zero & size;
      canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xbb041321),
              Color(0x00051821),
              Color(0x00051821),
              Color(0xf4051222),
            ],
            stops: [0, .24, .61, 1],
          ).createShader(rect),
      );
      void printAt(
        String s,
        double y,
        double font,
        Color color, {
        int lines = 1,
      }) {
        final text = TextPainter(
          text: TextSpan(
            text: s,
            style: TextStyle(
              fontSize: font,
              fontWeight: FontWeight.w800,
              color: color,
              fontFamily: 'Roboto',
              shadows: const [Shadow(color: Color(0x8006172a), blurRadius: 3)],
              height: 1.05,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: lines,
          ellipsis: '…',
        )..layout(maxWidth: size.width - 40);
        text.paint(canvas, Offset(20, y));
        text.dispose();
      }

      printAt('D R I F T L I N E    /    P O V', 38, 11, frost);
      printAt(world.map.region?.name ?? 'GPS replay', 56, 23, Colors.white);
      final e = line.active(time, private: false);
      if (e != null) {
        final r = Rect.fromLTWH(15, size.height - 142, 204, 28);
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(8)),
          Paint()..color = const Color(0xd708192e),
        );
        printAt(e.label, size.height - 135, 14, e.tint);
      }
      printAt(
        '${mph(eye.speed)}   /   ${ft(eye.elevation)}',
        size.height - 104,
        23,
        Colors.white,
      );
      printAt(
        'SIMULATED  •  GPS REPLAY     ${stamp(time)}',
        size.height - 73,
        10,
        frost,
      );
      printAt(
        world.map.region?.national == true ? '$skiCredit · Mapzen / USGS' : '© OpenStreetMap contributors · ESA WorldCover 2021 · Mapzen / USGS · USDA',
        size.height - 49,
        8,
        Colors.white,
        lines: 3,
      );
    }
  }

  Future<Uint8List> pixels({bool png = false, ui.Image? background}) async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(2);
    final layer = background == null
        ? this
        : PovFrame(world, line, time, film: film, backdrop: background);
    layer.paint(c, const Size(360, 640));
    final pic = rec.endRecording();
    final im = await pic.toImage(720, 1280);
    pic.dispose();
    try {
      final b = await im.toByteData(
        format: png ? ui.ImageByteFormat.png : ui.ImageByteFormat.rawRgba,
      );
      return Uint8List.sublistView(b!);
    } finally {
      im.dispose();
    }
  }
}

class _Vista {
  final Canvas c;
  final Size size;
  final Eye eye;
  final LinePath line;
  final PovWorld world;
  final double look;
  final bool stable;
  _Vista(
    this.c,
    this.size,
    this.eye,
    this.line,
    this.world,
    this.look,
    this.stable,
  );
  late final w = size.width,
      h = size.height,
      center = w * .5,
      focal = m.min(w * .88, h * .72),
      angle = eye.heading + look;
  late final front = Offset.fromDirection(angle),
      right = Offset(-front.dy, front.dx),
      span = line.span;
  late final horizon = h * .39 + focal * eye.pitch.clamp(-1.1, .33);
  double height(double x, double y) {
    final rim = m.min(m.min(x, y), m.min(span - x, span - y));
    final far = world.skyline;
    if (rim >= 130 || far == null) return line.land.h(x / span, y / span);
    final f = far.h(
      .5 + (x - span * .5) / far.width,
      .5 + (y - span * .5) / far.width,
    );
    if (rim <= 0) return f;
    final t = rim / 130;
    return t * line.land.h(x / span, y / span) + (1 - t) * f;
  }

  double dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;
  Offset screen(double side, double dist, double z) => Offset(
    center + focal * side / dist,
    horizon + focal * (eye.height - z) / dist,
  );
  void draw(double time, bool trail) {
    c.save();
    c.clipRect(Offset.zero & size);
    c.translate(center, h * .5);
    c.rotate(stable ? 0 : -eye.bank * .72);
    c.translate(-center, -h * .5);
    final rect = Rect.fromLTWH(-w * .5, -h * .5, w * 2, h * 2);
    c.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, -h * .12),
          Offset(0, m.max(h * .14, horizon + h * .09)),
          const [
            Color(0xff1b6eb5),
            Color(0xff89c9f6),
            Color(0xffffedd1),
            Color(0xffe4effa),
          ],
          [0, .63, .93, 1],
        ),
    );
    final sun = Offset(
      center + focal * wrapAngle(-.75 - angle),
      horizon - focal * .19,
    );
    c.drawCircle(
      sun,
      focal * .51,
      Paint()
        ..shader = ui.Gradient.radial(
          sun,
          focal * .51,
          const [Color(0xfffff9cd), Color(0x83fff4cd), Color(0x00ffffff)],
          [0, .18, 1],
        ),
    );
    c.drawCircle(sun, focal * .033, Paint()..color = const Color(0xfffffdeb));
    final n = world.skyline == null ? 108 : 155,
        cols = size.aspectRatio > 1 ? 129 : 95,
        range = world.skyline == null ? span * 1.35 : 18500.0;
    final xy = Float32List(n * cols * 2),
        uv = Float32List(n * cols * 2),
        colors = Int32List(n * cols);
    final half = (w * .56 + h * .1) / focal;
    final distance = List<double>.generate(
      n,
      (j) => .66 * m.pow(range / .66, j / (n - 1)),
    );
    final mud = world.grain;
    for (int j = 0; j < n; j++) {
      final d = distance[j],
          mid = eye.point + front * d,
          step = m.max(line.land.spacing * .68, d * .007);
      for (int i = 0; i < cols; i++) {
        final index = j * cols + i,
            side = d * half * (i * 2 / (cols - 1) - 1),
            x = mid.dx + right.dx * side,
            y = mid.dy + right.dy * side;
        final z = height(x, y),
            dx = (height(x + step, y) - z) / step,
            dy = (height(x, y + step) - z) / step;
        final l = (.65 - .67 * dx + .47 * dy) / m.sqrt(1 + dx * dx + dy * dy),
            slope = m.sqrt(dx * dx + dy * dy);
        final tree = d > 55 && world.woods(x / span, y / span);
        final satellite = world.photo;
        double detail = 0;
        if (satellite != null && x > 0 && y > 0 && x < span && y < span) {
          final ix = x / span * 511,
              iy = y / span * 511,
              jx = ix.floor(),
              jy = iy.floor(),
              fx = ix - jx,
              fy = iy - jy,
              k = jy * 512 + jx;
          final tone =
              (satellite[k] * (1 - fx) + satellite[k + 1] * fx) * (1 - fy) +
              (satellite[k + 512] * (1 - fx) + satellite[k + 513] * fx) * fy;
          detail = (tone - 108) * .21 * (d / 70).clamp(0.0, 1.0);
        }
        final f = tree ? ((d - 55) / 185).clamp(0.0, 1.0) : 0;
        final stone = ((slope - .77) * 2.3).clamp(.0, 1.0);
        final lum = (l * .78 + .18).clamp(.0, 1.0);
        final fog = world.skyline == null
            ? m.max(
                (d / (span * .88)).clamp(0.0, 1.0),
                ((m.max((x / span - .5).abs(), (y / span - .5).abs()) - .43) *
                        14)
                    .clamp(0.0, 1.0),
              )
            : (d / 19000).clamp(.0, .88);
        final depth = 1 - fog, shade = 1 - f * .55;
        int channel(double v, double air) =>
            ((v * shade + detail - stone * 55) * depth + air * fog)
                .round()
                .clamp(0, 255);
        colors[index] =
            0xff000000 |
            channel(157 + 112 * lum - f * 24, 208) << 16 |
            channel(173 + 98 * lum + f * 24, 222) << 8 |
            channel(190 + 84 * lum - f * 15, 238);
        xy[index * 2] = center + focal * side / d;
        xy[index * 2 + 1] = horizon + focal * (eye.height - z) / d;
        uv[index * 2] = x * 47;
        uv[index * 2 + 1] = y * 47;
      }
    }
    final shader = mud == null
        ? null
        : ui.ImageShader(
            mud,
            TileMode.repeated,
            TileMode.repeated,
            Matrix4.identity().storage,
            filterQuality: FilterQuality.low,
          );
    final brush = Paint()..shader = shader;
    final trees = forest();
    int t = 0;
    // Back to front, interleaving ground and anchored objects at depth bands.
    for (int j = n - 1; j > 0;) {
      final end = j;
      j = m.max(
        0,
        j -
            (distance[j] > 300
                ? 14
                : distance[j] > 70
                ? 3
                : 1),
      );
      final order = Uint16List((end - j) * (cols - 1) * 6);
      int k = 0;
      for (int row = end; row > j; row--) {
        for (int i = 0; i < cols - 1; i++) {
          final p = (row - j) * cols + i;
          order[k++] = p;
          order[k++] = p + 1;
          order[k++] = p - cols;
          order[k++] = p - cols;
          order[k++] = p + 1;
          order[k++] = p - cols + 1;
        }
      }
      final mesh = ui.Vertices.raw(
        ui.VertexMode.triangles,
        Float32List.sublistView(xy, j * cols * 2, (end + 1) * cols * 2),
        colors: Int32List.sublistView(colors, j * cols, (end + 1) * cols),
        textureCoordinates: mud == null
            ? null
            : Float32List.sublistView(uv, j * cols * 2, (end + 1) * cols * 2),
        indices: order,
      );
      c.drawVertices(
        mesh,
        shader == null ? BlendMode.dst : BlendMode.modulate,
        brush,
      );
      mesh.dispose();
      while (t < trees.length && trees[t].$1 >= distance[j]) {
        final tree = trees[t++];
        pine(tree.$1, tree.$2, tree.$3, tree.$4);
      }
    }
    shader?.dispose();
    liftLines();
    if (trail) {
      cliffEdges();
      ribbon(time);
    }
    c.restore();
    if (look.abs() < 1.4) skis(time);
  }

  List<(double, double, double, int)> forest() {
    final result = <(double, double, double, int)>[];
    if (world.spruce == null ||
        world.map.forest == null && world.canopy == null) {
      return result;
    }
    final origin = eye.point;
    const cell = 8.0;
    for (int j = origin.dy ~/ cell - 29; j <= origin.dy ~/ cell + 29; j++) {
      for (int i = origin.dx ~/ cell - 29; i <= origin.dx ~/ cell + 29; i++) {
        final seed = (i * 73856093 ^ j * 19349663) & 0x7fffffff;
        final x = (i + .14 + .72 * (seed % 997) / 997) * cell,
            y = (j + .14 + .72 * ((seed ~/ 997) % 991) / 991) * cell;
        final a = x - origin.dx,
            b = y - origin.dy,
            d = a * front.dx + b * front.dy,
            side = a * right.dx + b * right.dy;
        if (d < 2 ||
            d > 215 ||
            side.abs() > (w * .52 + h * .1) * d / focal + 5 ||
            !world.woods(x / span, y / span)) {
          continue;
        }
        bool clear = false;
        for (int u = -1; u <= 1; u++) {
          for (int v = -1; v <= 1; v++) {
            if (line.corridor.contains((x ~/ 5 + u, y ~/ 5 + v))) clear = true;
          }
        }
        if (!clear) result.add((d, side, height(x, y), seed));
      }
    }
    result.sort((a, b) => b.$1.compareTo(a.$1));
    return result;
  }

  void pine(double d, double side, double z, int seed) {
    final p = screen(side, d, z);
    final sz = focal * (6 + seed % 95 / 10) / d;
    if (p.dy < 0 || p.dy - sz > h + 80) return;
    final alpha = (1 - ((d - 105) / 110).clamp(0.0, 1.0));
    final shadow = Paint()
      ..color = const Color(0xff234f83).withValues(alpha: alpha * .21);
    c.drawOval(
      Rect.fromCenter(
        center: p + Offset(sz * .1, 0),
        width: sz * .62,
        height: sz * .075,
      ),
      shadow,
    );
    c.drawImageRect(
      world.spruce!,
      Rect.fromLTWH((seed % 4) * 160.0, 0, 160, 384),
      Rect.fromLTWH(p.dx - sz * .21, p.dy - sz, sz * .42, sz * 1.02),
      Paint()
        ..filterQuality = FilterQuality.low
        ..color = Colors.white.withValues(alpha: alpha),
    );
  }

  // Only draw the portion in sight. Test intervening relief rather than
  // showing the reverse face of a rollover through the snow.
  bool visible(Offset q, double d, double z) {
    final n = (d / 3).ceil().clamp(2, 36);
    for (int i = 1; i < n; i++) {
      final f = i / n;
      final p = eye.point + q * f;
      if (line.terrain(p) > eye.height + (z - eye.height) * f + .15) {
        return false;
      }
    }
    return true;
  }

  void ribbon(double t) {
    final points = <Offset>[];
    final shades = <Color>[];
    final widths = <double>[];
    for (int k = 0; k <= 132; k++) {
      final sec = t + k * .068;
      if (sec > line.duration || !line.samePiece(t, sec)) break;
      final v = line.position(sec),
          delta = v - eye.point,
          d = dot(delta, front);
      if (d < .85) {
        if (points.isNotEmpty) break;
        continue;
      }
      if (d > 104) break;
      final z = line.terrain(v) + .05;
      if (!visible(delta, d, z)) break;
      final p = screen(dot(delta, right), d, z);
      if (points.isNotEmpty && (points.last - p).distance < .4) continue;
      final i = line.index(sec), u = line.fraction(i, sec);
      points.add(p);
      widths.add((focal * .085 / d).clamp(.95, 7.0));
      shades.add(
        traceColor(line.speeds[i] * (1 - u) + line.speeds[i + 1] * u)
            .withValues(alpha: (1 - d / 110).clamp(0.0, 1.0)),
      );
    }
    if (points.length < 2) return;
    for (final edge in [true, false]) {
      final v = <Offset>[], colors = <Color>[];
      for (int k = 0; k < points.length; k++) {
        final tangent =
            points[m.min(k + 1, points.length - 1)] - points[m.max(0, k - 1)];
        final across =
            Offset(-tangent.dy, tangent.dx) *
            ((widths[k] + (edge ? 1.3 : 0)) / m.max(.001, tangent.distance));
        v.add(points[k] - across);
        v.add(points[k] + across);
        final shade = edge
            ? Colors.white.withValues(alpha: shades[k].a * .82)
            : shades[k];
        colors.add(shade);
        colors.add(shade);
      }
      final mesh = ui.Vertices(ui.VertexMode.triangleStrip, v, colors: colors);
      c.drawVertices(mesh, BlendMode.dst, Paint());
      mesh.dispose();
    }
  }

  // Reduced geometry when WebGL is unavailable. Cable alignment comes
  // from the selected map; spacing and height are illustrative.
  void liftLines() {
    final wScreen = w;
    final ink = Paint()
      ..color = const Color(0xff344555)
      ..strokeWidth = 1.6;
    for (final w in line.land.ways.whereType<Lift>()) {
      if (w.type.liftClass == LiftClass.surface) continue;
      Offset? prev, head;
      double travelled = 0, next = 0;
      for (int i = 0; i + 1 < w.coords.length; i += 2) {
        final p = line.xy(w.coords[i], w.coords[i + 1]), a = prev ?? p;
        final length = (p - a).distance, n = (length / 9).ceil().clamp(1, 600);
        prev = p;
        for (int j = 1; j <= n; j++) {
          final v = Offset.lerp(a, p, j / n)!,
              q = v - eye.point,
              d = dot(q, front),
              x = dot(q, right);
          travelled += length / n;
          final tower = travelled >= next;
          if (tower) next = travelled + 70;
          if (d < 3 || d > 225 || x.abs() > d * wScreen / focal) {
            head = null;
            continue;
          }
          final y = line.terrain(v);
          if (!visible(q, d, y + 11)) {
            head = null;
            continue;
          }
          final cap = screen(x, d, y + 11);
          ink.strokeWidth = 1.5;
          if (head != null) c.drawLine(head, cap, ink);
          if (tower) {
            ink.strokeWidth = (focal * .38 / d).clamp(1.5, 7.0);
            c.drawLine(cap, screen(x, d, y), ink);
            c.drawLine(screen(x - 2, d, y + 11), screen(x + 2, d, y + 11), ink);
          }
          head = cap;
        }
      }
    }
  }

  void cliffEdges() {
    final brush = Paint()
      ..color = ember.withValues(alpha: .88)
      ..strokeCap = StrokeCap.round;
    for (final edge in line.cliffs) {
      final q = edge - eye.point, d = dot(q, front);
      if (d < 2 || d > 85) continue;
      final x = dot(q, right);
      if (x.abs() > w * .65 * d / focal) continue;
      final z = line.terrain(edge) + .22;
      if (!visible(q, d, z)) continue;
      final p = screen(x, d, z);
      brush.strokeWidth = (focal * .18 / d).clamp(1.7, 4.0);
      c.drawLine(p, p - Offset(0, (focal * .65 / d).clamp(4.0, 14.0)), brush);
    }
  }

  void skis(double t) {
    final kit = Locker.worn.value;
    final deck = Color(0xff000000 | kit.rgb(3));
    final bank = stable ? 0.0 : eye.bank, unit = m.min(w, h * 1.1) / 395;
    c.save();
    c.translate(center - look * focal * .88, h - eye.lift * 6 * unit);
    c.scale(unit);
    c.rotate(bank * .42);
    if (kit.board) {
      nose(t, bank, unit, kit);
      c.restore();
      return;
    }
    for (final sign in [-1, 1]) {
      c.save();
      c.translate(sign * 55.0, 0);
      c.rotate(-sign * .12 + bank * .62);
      c.translate(0, sign * bank * 24 + 1.4 * m.sin(t * 8 + sign));
      final top = -m.min(206.0, h * .31 / unit) * kit.length;
      final outline = Path()
        ..moveTo(-19, 65)
        ..lineTo(-11, top + 25)
        ..quadraticBezierTo(-11, top, 0, top)
        ..quadraticBezierTo(11, top, 11, top + 25)
        ..lineTo(19, 65)
        ..close();
      final p = Paint();
      c.drawShadow(outline, const Color(0xff1d3753), 7, true);
      c.drawPath(outline, p..color = const Color(0xff172942));
      c.drawPath(
        outline,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = const Color(0xff708497),
      );
      c.clipPath(outline);
      c.drawRect(Rect.fromLTRB(-22, top, 22, top + 21), p..color = deck);
      c.drawRect(Rect.fromLTRB(-11, top + 28, -8, 20), p);
      for (int j = 0; j < 3; j++) {
        final y = top + 53 + j * 10;
        c.drawPath(
          Path()
            ..moveTo(-14, y)
            ..lineTo(14, y - 14)
            ..lineTo(14, y - 9)
            ..lineTo(-14, y + 5)
            ..close(),
          p..color = j == 0 ? Color(0xff000000 | kit.rgb(5)) : deck,
        );
      }
      c.restore();
    }
    c.restore();
  }

  void nose(double t, double bank, double unit, SkiKit kit) {
    final g = kit.goofy ? -1.0 : 1.0;
    final deck = Color(0xff000000 | kit.rgb(3)),
        trim = Color(0xff000000 | kit.rgb(5));
    c.translate(g * 9, 1.4 * m.sin(t * 8));
    c.rotate(g * .045 + bank * .5);
    final top = -m.min(212.0, h * .31 / unit) * kit.boardLength;
    final outline = Path()
      ..moveTo(-46, 65)
      ..cubicTo(-44, top * .35, -52, top * .55, -49, top + 36)
      ..cubicTo(-44, top - 10, 44, top - 10, 49, top + 36)
      ..cubicTo(52, top * .55, 44, top * .35, 46, 65)
      ..close();
    c.drawShadow(outline, const Color(0xff1d3753), 7, true);
    c.drawPath(outline, Paint()..color = deck);
    c.drawPath(
      outline,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..color = const Color(0xff8ea3b4),
    );
    c.clipPath(outline);
    c.drawRect(
      Rect.fromLTRB(-60, top - 20, 60, top + 30),
      Paint()..color = trim,
    );
    c.drawRect(
      Rect.fromLTRB(-9, top + 30, 9, 70),
      Paint()..color = const Color(0xff102338),
    );
    c.rotate(-g * .3);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-42, -14, 42, 36),
        const Radius.circular(9),
      ),
      Paint()..color = const Color(0xff101d2c),
    );
    c.drawRect(Rect.fromLTRB(g * 17 - 6, -14, g * 17 + 6, 36), Paint()..color = trim);
  }
}
