// Driftline • small real-time articulated mesh, GPL-3.0
part of 'skier3d.dart';

class _P {
  final double x, y, z;
  const _P(this.x, this.y, this.z);
  _P operator +(_P p) => _P(x + p.x, y + p.y, z + p.z);
  _P operator -(_P p) => _P(x - p.x, y - p.y, z - p.z);
  _P operator *(double q) => _P(x * q, y * q, z * q);
  _P cross(_P a) => _P(y * a.z - z * a.y, z * a.x - x * a.z, x * a.y - y * a.x);
  double get length => m.sqrt(x * x + y * y + z * z);
  _P get unit => this * (1 / m.max(1e-12, length));
  _P mix(_P p, double f) => this + (p - this) * f;
}

class _Face {
  final _P a, b, c;
  final int argb;
  _Face(this.a, this.b, this.c, this.argb);
}

// Rotate into camera space, project the actual 3D vertices, and submit a
// depth-tested mesh using the same painter for the map and exported frames.
class _Mesh {
  final double sin, cos, up, forward;
  final List<_Face> faces = [];
  final double stature;
  _Mesh(SkiPose pose, this.stature)
    : sin = m.sin(pose.azimuth),
      cos = m.cos(pose.azimuth),
      up = m.sin(pose.elevation),
      forward = m.cos(pose.elevation);
  _P? helmetCenter;
  _P project(_P v) {
    if (helmetCenter case final c?) v = c + (v - c) * .84;
    v = _P(v.x, v.y, v.z * stature);
    final x = v.x * sin + v.y * cos, d = -v.x * cos + v.y * sin;
    final depth = d * forward + v.z * up, f = 7.2 / (7.2 - depth);
    return _P(x * f, (d * up - v.z * forward) * f, depth);
  }

  int color(_P n, int base, bool gloss) {
    // Two sided surface lighting: primitives can have either winding.
    if (n.z < 0) n = n * (-1);
    final diffuse = (-.49 * n.x - .74 * n.y + .45 * n.z).clamp(0.0, 1.0);
    final rim = m.pow(1 - n.z.clamp(0.0, 1.0), 3).toDouble();
    final spec = m
        .pow(
          (-.26 * n.x - .43 * n.y + .864 * n.z).clamp(0.0, 1.0),
          gloss ? 10 : 35,
        )
        .toDouble();
    final l = .55 + .61 * diffuse + .12 * rim;
    int channel(int shift, int ambient) =>
        (((base >> shift) & 255) * l +
                (1 - diffuse) * ambient +
                spec * (gloss ? 148 : 23))
            .round()
            .clamp(0, 255);
    return 0xff000000 |
        (channel(16, 1) << 16) |
        (channel(8, 6) << 8) |
        channel(0, 16);
  }

  void quad(_P a, _P b, _P c, _P d, int rgb, {bool gloss = false}) {
    final aa = project(a), bb = project(b), cc = project(c), dd = project(d);
    final n = (cc - aa).cross(dd - bb).unit;
    final argb = color(n, rgb, gloss);
    faces.add(_Face(aa, bb, cc, argb));
    faces.add(_Face(aa, cc, dd, argb));
  }

  void join(List<_P> a, List<_P> b, int color) {
    for (int j = 0; j < a.length; j++) {
      final k = (j + 1) % a.length;
      quad(a[j], a[k], b[k], b[j], color);
    }
  }

  static final _rings = <int, List<_P>>{};
  static List<_P> circle(int n) => _rings.putIfAbsent(
    n,
    () => [
      for (int j = 0; j < n; j++)
        _P(m.cos(2 * m.pi * j / n), m.sin(2 * m.pi * j / n), 0),
    ],
  );
  void oval(
    _P center,
    double x,
    double y,
    double z,
    int rgb, {
    int detail = 10,
  }) {
    final ring = circle(detail);
    final rows = detail ~/ 2 + 1;
    List<_P>? before;
    for (int j = 0; j <= rows; j++) {
      final t = (j / rows - .5) * m.pi, u = m.cos(t), v = m.sin(t);
      final next = [
        for (final p in ring) center + _P(u * p.x * x, u * p.y * y, v * z),
      ];
      if (before != null) join(before, next, rgb);
      before = next;
    }
  }

  void tube(_P a, _P b, double start, double end, int rgb, {int n = 8}) {
    final dir = (b - a).unit;
    final i = dir
        .cross(dir.z.abs() < .91 ? const _P(0, 0, 1) : const _P(1, 0, 0))
        .unit;
    final j = dir.cross(i);
    final ring = circle(n);
    final sides = [for (final v in ring) i * v.x + j * v.y];
    final bottom = [for (final p in sides) a + p * start],
        top = [for (final p in sides) b + p * end];
    join(bottom, top, rgb);
    for (final lid in [bottom, top]) {
      final zero = project(lid[0]);
      for (int j = 2; j < n; j++) {
        final p = project(lid[j - 1]), q = project(lid[j]);
        faces.add(
          _Face(zero, p, q, color((p - zero).cross(q - zero).unit, rgb, false)),
        );
      }
    }
  }

  void rod(_P a, _P b, double w, int rgb) {
    final n = ((b - a).length * 7).ceil().clamp(1, 14);
    for (int j = 0; j < n; j++) {
      tube(a.mix(b, j / n), a.mix(b, (j + 1) / n), w, w, rgb, n: 4);
    }
  }

  // Local depth tile. Only occupied scanlines get sent to Flutter; the
  // mountain itself never passes through this buffer. Sample at pixel centres.
  void draw(Canvas canvas, double unit) {
    final resolution = (unit * 2.5).round().clamp(76, 315);
    final w = (resolution * 3.45).ceil(), h = (resolution * 3.95).ceil();
    final ox = w ~/ 2, oy = (resolution * 2.42).ceil();
    final z = Float32List(w * h), rgba = Int32List(w * h);
    final first = Int32List(h)..fillRange(0, h, w), last = Int32List(h);
    int top = h, bottom = 0;
    for (final f in faces) {
      final ax = ox + f.a.x * resolution - .5,
          ay = oy + f.a.y * resolution - .5;
      final bx = ox + f.b.x * resolution - .5,
          by = oy + f.b.y * resolution - .5;
      final cx = ox + f.c.x * resolution - .5,
          cy = oy + f.c.y * resolution - .5;
      final dx = bx - ax, dy = by - ay, ex = cx - ax, ey = cy - ay;
      final det = dx * ey - dy * ex;
      if (det.abs() < 1e-8) continue;
      final loX = m.max(0, m.min(ax, m.min(bx, cx)).ceil()),
          hiX = m.min(w - 1, m.max(ax, m.max(bx, cx)).floor());
      final loY = m.max(0, m.min(ay, m.min(by, cy)).ceil()),
          hiY = m.min(h - 1, m.max(ay, m.max(by, cy)).floor());
      if (loX > hiX || loY > hiY) continue;
      // Reciprocal camera distance is affine in screen space.
      final za = 1 / (7.2 - f.a.z),
          zb = 1 / (7.2 - f.b.z) - za,
          zc = 1 / (7.2 - f.c.z) - za;
      final u = ey / det, v = -dy / det;
      for (int j = loY; j <= hiY; j++) {
        double b = ((loX - ax) * ey - (j - ay) * ex) / det,
            c = ((j - ay) * dx - (loX - ax) * dy) / det;
        int k = j * w + loX;
        for (int i = loX; i <= hiX; i++, k++, b += u, c += v) {
          if (b < -1e-7 || c < -1e-7 || b + c > 1.0000001) continue;
          final q = za + b * zb + c * zc;
          if (q <= z[k]) continue;
          z[k] = q;
          rgba[k] = f.argb;
          if (i < first[j]) first[j] = i;
          if (i > last[j]) last[j] = i;
          if (j < top) top = j;
          if (j > bottom) bottom = j;
        }
      }
    }
    // Coalesce identical pixels to keep the draw count and vertex allocation
    // bounded even in the large inspection view.
    const maxStrips = 4096;
    final xy = Float32List(maxStrips * 12), colors = Int32List(maxStrips * 6);
    int n = 0;
    void flush() {
      if (n == 0) return;
      final data = ui.Vertices.raw(
        ui.VertexMode.triangles,
        Float32List.sublistView(xy, 0, n * 12),
        colors: Int32List.sublistView(colors, 0, n * 6),
      );
      canvas.drawVertices(data, BlendMode.src, Paint()..color = Colors.white);
      data.dispose();
      n = 0;
    }

    canvas.scale(1 / resolution);
    canvas.translate(-ox.toDouble(), -oy.toDouble());
    for (int j = top; j <= bottom; j++) {
      final row = j * w;
      int i = first[j];
      while (i <= last[j]) {
        final x0 = i.toDouble(), col = rgba[row + i++];
        while (i <= last[j] && rgba[row + i] == col) {
          i++;
        }
        if (col == 0) continue;
        final y0 = j.toDouble(), x1 = i.toDouble(), y1 = y0 + 1;
        int p = n * 12;
        xy[p++] = x0;
        xy[p++] = y0;
        xy[p++] = x1;
        xy[p++] = y0;
        xy[p++] = x1;
        xy[p++] = y1;
        xy[p++] = x0;
        xy[p++] = y0;
        xy[p++] = x1;
        xy[p++] = y1;
        xy[p++] = x0;
        xy[p++] = y1;
        colors.fillRange(n * 6, n * 6 + 6, col);
        n++;
        if (n == maxStrips) flush();
      }
    }
    flush();
  }
}

/// Magnified for map readability; the bindings remain on the actual fix.
void drawSkier(
  Canvas canvas,
  Offset anchor,
  SkiPose pose,
  double unit, {
  bool shadow = true,
  SkiKit? outfit,
  bool resize = true,
}) {
  final kit = outfit ?? Locker.worn.value;
  if (resize) unit *= kit.markerFactor;
  final mesh = _Mesh(pose, kit.stature);
  _rig(mesh, pose, kit);
  canvas.save();
  canvas.translate(anchor.dx, anchor.dy);
  if (shadow) {
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(unit * .058, unit * .024),
        width: unit * 1.03,
        height: unit * .21,
      ),
      Paint()
        ..color = const Color(0x55051a35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * .055),
    );
  }
  canvas.scale(unit);
  mesh.draw(canvas, unit);
  canvas.restore();
}
