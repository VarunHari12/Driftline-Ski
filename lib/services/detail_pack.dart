// Driftline • optional public-domain US orthoimagery and elevation downloads.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as m;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/drift.dart';

const skiCredit =
    "OpenSkiData / OpenSkiMap.org · © OpenStreetMap contributors (ODbL) · Skimap.org · Who’s On First · © Mapterhorn";

/// The MapServer has a square Web Mercator export. Split at the center
/// and match the cached native zoom rather than enlarging blank pixels.
double _step(Region r) => r.width / 2 / m.cos(r.lat * m.pi / 180);
int tileSize(Region r) => (_step(r) / 2.4).round().clamp(256, 2048);
Uri photoRequest(Region r, int i) {
  final d = _step(r),
      x = 6378137 * r.lon * m.pi / 180 + (i % 2 - 1) * d,
      y = 6378137 * m.log(m.tan(m.pi / 4 + r.lat * m.pi / 360)) - (i ~/ 2) * d,
      n = tileSize(r);
  final bbox = [x, y, x + d, y + d].map((q) => q.toStringAsFixed(2)).join(',');
  return Uri.parse(
    'https://basemap.nationalmap.gov/arcgis/rest/services/USGSImageryOnly/MapServer/export?bbox=$bbox&bboxSR=3857&imageSR=3857&size=$n,$n&format=jpg&f=image',
  );
}

Uri demRequest(Region r, int n) {
  final d = _step(r) / 111320 * n / (n - 1);
  final b = [
    r.lon - d,
    r.lat - d,
    r.lon + d,
    r.lat + d,
  ].map((v) => v.toStringAsFixed(7)).join(',');
  return Uri.parse(
    'https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage?bbox=$b&bboxSR=4326&imageSR=4326&size=$n,$n&format=tiff&pixelType=F32&f=image',
  );
}

/// Decode only the specific USGS georeferenced float32 TIFF. Unsupported
/// layouts fail closed; the local atlas remains usable. Sample geographic
/// pixel centres so a square in local metres isn't stretched north/south.
Float32List read3dep(
  Uint8List bytes,
  int n,
  double lat,
  double lon,
  double width,
) {
  const le = Endian.little;
  final b = ByteData.sublistView(bytes);
  int u16(int o) => b.getUint16(o, le);
  int u32(int o) => b.getUint32(o, le);
  void require(bool ok) {
    if (!ok) throw const FormatException('Invalid USGS grid');
  }

  require(n >= 2 && n <= 2401 && u32(0) == 0x002a4949);
  final ifd = u32(4), tags = <int, int>{};
  require(u16(ifd) < 128);
  for (int i = 0; i < u16(ifd); i++) {
    final k = ifd + 2 + i * 12;
    tags[u16(k)] = k;
  }
  int field(int id, [int j = 0]) {
    final k = tags[id]!;
    final size = u16(k + 2) == 3 ? 2 : 4, count = u32(k + 4);
    require(j < count);
    final off = (count * size > 4 ? u32(k + 8) : k + 8) + j * size;
    return size == 2 ? u16(off) : u32(off);
  }

  double real(int id, int j) => b.getFloat64(u32(tags[id]! + 8) + 8 * j, le);
  require(
    field(256) == n &&
        field(257) == n &&
        field(258) == 32 &&
        field(259) == 1 &&
        field(339) == 3 &&
        field(277) == 1,
  );
  final tw = field(322), th = field(323);
  require(tw > 0 && th > 0 && tw <= 512 && th <= 512);
  final ox = real(33922, 3),
      oy = real(33922, 4),
      sx = real(33550, 0),
      sy = real(33550, 1);
  require(
    sx > 0 &&
        sy > 0 &&
        (ox + sx * n / 2 - lon).abs() < sx &&
        (oy - sy * n / 2 - lat).abs() < sy,
  );
  final raw = Float32List(n * n);
  int tile = 0;
  for (int y = 0; y < n; y += th) {
    for (int x = 0; x < n; x += tw) {
      final off = field(324, tile);
      require(field(325, tile++) == tw * th * 4);
      for (int j = 0; j < th && j + y < n; j++) {
        for (int i = 0; i < tw && x + i < n; i++) {
          raw[(y + j) * n + x + i] = b.getFloat32(off + (j * tw + i) * 4, le);
        }
      }
    }
  }
  final w = width / 111320,
      dx = w / m.cos(lat * m.pi / 180),
      out = Float32List(n * n);
  require((dx / sx - (n - 1)).abs() < 1 && w / sy <= n);
  for (int j = 0; j < n; j++) {
    final y = ((oy - lat + (j / (n - 1) - .5) * w) / sy - .5).clamp(
          0.0,
          n - 1.0,
        ),
        iy = m.min(n - 2, y.floor()),
        t = y - iy;
    for (int i = 0; i < n; i++) {
      final k = iy * n + i, h = raw[k] * (1 - t) + raw[k + n] * t;
      require(h.isFinite && h >= -420 && h <= 6300);
      out[j * n + i] = h;
    }
  }
  return out;
}

bool canAddPhoto(Region r) => !r.canada && r.state != 'AK' && r.id != 0;

class DetailStore {
  static DetailStore? testStore;
  bool hasAny(Region r) =>
      heightReady(r) ||
      [for (int i = 0; i < 4; i++) file(r, 'air$i')].any((f) => f.existsSync());
  final Directory dir;
  DetailStore(this.dir);
  static Future<DetailStore> local() async =>
      testStore ??
      DetailStore(
        Directory(
          '${(await getApplicationSupportDirectory()).path}/drift-detail-v1',
        ),
      );
  File file(Region r, String layer) =>
      File('${dir.path}/${r.cacheKey}_${r.width.round()}_$layer');
  bool photoReady(Region r) =>
      [for (int i = 0; i < 4; i++) file(r, 'air$i')]
          .every((f) => f.existsSync() && f.lengthSync() > 1024);
  bool heightReady(Region r) => file(r, 'height').existsSync();
  Future<void> remove(Region r) async {
    for (final k in ['height', 'air0', 'air1', 'air2', 'air3']) {
      final f = file(r, k);
      if (await f.exists()) await f.delete();
    }
  }

  Future<void> save(Region r, String layer, Uint8List bytes) async {
    await dir.create(recursive: true);
    final output = file(r, layer), tmp = File('${output.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(output.path);
  }

  Future<void> download(
    Region r,
    http.Client client,
    void Function(String) message,
  ) async {
    Future<Uint8List> request(Uri url) async {
      final response = await client
          .get(url)
          .timeout(const Duration(seconds: 140));
      if (response.statusCode != 200 || response.bodyBytes.length > 26000000) {
        throw const FormatException('Download unavailable');
      }
      return response.bodyBytes;
    }

    if (r.canada) return;
    if (canAddPhoto(r) && !photoReady(r)) {
      for (int i = 0; i < 4; i++) {
        if (client is CancelClient && client.stopped) return;
        final existing = file(r, 'air$i');
        if (await existing.exists() && await existing.length() > 1024) continue;
        message('Aerial photo ${i + 1} of 4');
        try {
          final jpeg = await request(photoRequest(r, i));
          if (jpeg.length < 1024 || jpeg[0] != 255 || jpeg[1] != 216) {
            throw const FormatException();
          }
          final thumb = await _decode(jpeg, size: 48);
          try {
            final bytes = (await thumb.toByteData())!;
            int lo = 255, hi = 0;
            for (int j = 1; j < bytes.lengthInBytes; j += 4) {
              lo = m.min(lo, bytes.getUint8(j));
              hi = m.max(hi, bytes.getUint8(j));
            }
            if (hi - lo < 5) throw const FormatException('Empty photograph');
          } finally {
            thumb.dispose();
          }
          await save(r, 'air$i', jpeg);
        } catch (_) {
          if (client is CancelClient && client.stopped) return;
        }
      }
    }
    if (!heightReady(r)) {
      for (final n in [2001, 1025]) {
        if (client is CancelClient && client.stopped) return;
        if (r.id == 0 && n < 1201 || n <= r.side) continue;
        message('USGS elevation  ·  $n × $n');
        try {
          final data = await request(demRequest(r, n));
          final grid = await _parse(data, n, r.lat, r.lon, r.width);
          await save(r, 'height', grid.buffer.asUint8List());
          break;
        } catch (_) {
          if (client is CancelClient && client.stopped) return;
        }
      }
    }
  }
}

class CancelClient extends http.BaseClient {
  final _client = http.Client();
  bool stopped = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) => stopped
      ? Future.error(const SocketException('Cancelled'))
      : _client.send(r);
  @override
  void close() {
    if (stopped) return;
    stopped = true;
    _client.close();
  }
}

Future<Float32List> _parse(
  Uint8List data,
  int n,
  double lat,
  double lon,
  double width,
) => Isolate.run(() => read3dep(data, n, lat, lon, width));
Future<ui.Image> _decode(Uint8List bytes, {int? size}) async {
  final c = await ui.instantiateImageCodec(bytes, targetWidth: size);
  try {
    return (await c.getNextFrame()).image;
  } finally {
    c.dispose();
  }
}

Future<ui.Image> _photo(DetailStore store, Region r) async {
  final n = tileSize(r), rec = ui.PictureRecorder(), canvas = ui.Canvas(rec);
  try {
    for (int i = 0; i < 4; i++) {
      final image = await _decode(await store.file(r, 'air$i').readAsBytes());
      try {
        if (image.width != n || image.height != n) {
          throw const FormatException();
        }
        canvas.drawImage(
          image,
          ui.Offset((i % 2) * n.toDouble(), (i ~/ 2) * n.toDouble()),
          ui.Paint(),
        );
      } finally {
        image.dispose();
      }
    }
    final picture = rec.endRecording();
    try {
      return await picture.toImage(2 * n, 2 * n);
    } finally {
      picture.dispose();
    }
  } finally {
    if (rec.isRecording) rec.endRecording().dispose();
  }
}

/// Shaded relief uses local normals, canopy contrast from historical imagery
/// and 100 ft contours. This is visualization, not a snow-cover measurement.
Uint8List winterPixels(
  Float32List grid,
  int n,
  double width,
  int side,
  Uint8List? rgba, [
  Uint8List? forest,
]) {
  final out = Uint8List(side * side * 4), stride = width / (n - 1);
  // Centered gradients are shared across cells. A single nearest mask bit
  // previously painted hard square edges, even with smooth GPU normals.
  double woods(int i, int j) {
    final x = (i + .5) * 480 / side,
        y = (j + .5) * 480 / side,
        u = x.floor(),
        v = y.floor(),
        k = v * 481 + u;
    int bit(int n) => (forest![n >> 3] >> (n & 7)) & 1;
    final a = bit(k), b = bit(k + 1), c = bit(k + 481), d = bit(k + 482);
    return (a + (b - a) * (x - u)) * (1 - (y - v)) +
        (c + (d - c) * (x - u)) * (y - v);
  }

  double delta(int k, int step, int q) => q == 0
      ? grid[k + step] - grid[k]
      : q == n - 1
      ? grid[k] - grid[k - step]
      : (grid[k + step] - grid[k - step]) * .5;
  for (int j = 0; j < side; j++) {
    final y = (j + .5) * (n - 1) / side, iy = y.floor(), v = y - iy;
    for (int i = 0; i < side; i++) {
      final x = (i + .5) * (n - 1) / side,
          ix = x.floor(),
          u = x - ix,
          k = iy * n + ix;
      final a = grid[k], b = grid[k + 1], c = grid[k + n], d = grid[k + n + 1];
      double gradient(int step, int q, int plusX, int plusY) {
        final w = delta(k, step, q),
            e = delta(k + 1, step, q + plusX),
            b = delta(k + n, step, q + plusY),
            t = delta(k + n + 1, step, q + 1);
        return ((w + (e - w) * u) * (1 - v) + (b + (t - b) * u) * v) / stride;
      }

      final dx = gradient(1, ix, 1, 0), dy = gradient(n, iy, 0, 1);
      final h = (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v,
          s = m.sqrt(dx * dx + dy * dy);
      final light = (.32 + .57 * (.6 + .88 * dx + .62 * dy) / m.sqrt(1 + s * s))
          .clamp(.0, 1.0);
      final contour =
          (1 -
                  ((h + 15.24) % 30.48 - 15.24).abs() /
                      (.25 + s * width / side * .85))
              .clamp(.0, 1.0);
      final p = 4 * (j * side + i);
      // Snow, neutral rock and evergreen. The photo only supplies fine
      // luminance and a vegetation cue; the aerial layer itself is untouched.
      double f = 0, detail = 0;
      if (rgba != null) {
        final r = rgba[p], g = rgba[p + 1], b = rgba[p + 2];
        final lum = (r + g * 2 + b) * .25;
        final foliage = ((g - r + 2) / 22).clamp(0.0, 1.0),
            dark = ((138 - lum) / 119).clamp(0.0, 1.0);
        if (forest != null) {
          f =
              (woods(i, j) * .84 +
                      foliage * .09 +
                      dark * .18 -
                      .14 +
                      dark * foliage * .12)
                  .clamp(.0, 1.0);
        } else {
          f = ((dark * .64 + foliage * .58 - .20) * 1.22).clamp(0.0, 1.0);
        }
        detail = (lum - 110) * (.17 + .19 * f);
      }
      if (rgba == null && forest != null) {
        f = woods(i, j) * .57;
      }
      final shade = detail - 17 * contour - ((s - .70) * 62).clamp(0, 34);
      final shadow = (1 - light) * (1 - .4 * light);
      out[p] = ((1 - f) * (253 - 97 * shadow) + f * (18 + 75 * light) + shade)
          .round()
          .clamp(0, 255);
      out[p +
          1] = ((1 - f) * (254 - 83 * shadow) + f * (46 + 76 * light) + shade)
          .round()
          .clamp(0, 255);
      out[p +
          2] = ((1 - f) * (254 - 65 * shadow) + f * (34 + 60 * light) + shade)
          .round()
          .clamp(0, 255);
      out[p + 3] = 255;
    }
  }
  return out;
}

Future<Uint8List> _shade(
  Float32List h,
  int n,
  double width,
  int s,
  Uint8List? pix,
  Uint8List? forest,
) => Isolate.run(() => winterPixels(h, n, width, s, pix, forest));
Future<ui.Image> _makeWinter(Relief a) async {
  final size = a.aerial != null || a.detailElevation ? 2048 : 768;
  Uint8List? rgb;
  if (a.aerial case final image?) {
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec);
    c.drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.low,
    );
    final pic = rec.endRecording();
    try {
      final small = await pic.toImage(size, size);
      try {
        rgb = Uint8List.sublistView((await small.toByteData())!);
      } finally {
        small.dispose();
      }
    } finally {
      pic.dispose();
    }
  }
  final bytes = await _shade(a.grid, a.n, a.width, size, rgb, a.forest);
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    bytes,
    size,
    size,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}

Future<Relief> enhance(Relief base, {DetailStore? store}) async {
  final r = base.region!;
  Relief land = base;
  try {
    final disk = store ?? await DetailStore.local();
    if (disk.heightReady(r)) {
      final bytes = await disk.file(r, 'height').readAsBytes();
      final n = m.sqrt(bytes.length / 4).round();
      if (n > base.n &&
          (n == 1025 && r.id != 0 || n == 2001) &&
          bytes.length == n * n * 4) {
        final h = Float32List.view(bytes.buffer, bytes.offsetInBytes, n * n);
        if (h.every((v) => v.isFinite && v >= -420 && v <= 6300)) {
          land =
              Relief(r.lat, r.lon, r.width, n, h, base.ways, baker: base.baker)
                ..region = r
                ..places = base.places
                ..zones = base.zones
                ..cliffs = base.cliffs
                ..forest = base.forest
                ..winter = base.winter
                ..aerial = base.aerial
                ..detailElevation = true;
        }
      }
      if (!land.detailElevation) await disk.file(r, 'height').delete();
    }
    if (canAddPhoto(r) && disk.photoReady(r)) {
      ui.Image im;
      try {
        im = await _photo(disk, r);
      } catch (_) {
        for (int i = 0; i < 4; i++) {
          await disk.file(r, 'air$i').delete();
        }
        rethrow;
      }
      land.aerial?.dispose();
      land.aerial = im;
      land.detailPhoto = true;
    }
  } catch (_) {
    /* The built-in cutout works independently of saved upgrades. */
  }
  if (r.national || land.detailPhoto || land.detailElevation) {
    try {
      final im = await _makeWinter(land);
      land.winter?.dispose();
      land.winter = im;
    } catch (_) {
      /* Fall back to native mesh shading. */
    }
  }
  return land;
}
