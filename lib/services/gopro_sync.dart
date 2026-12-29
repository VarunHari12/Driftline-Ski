// Open GoPro + Insta360 OSC. Read-only, foreground transfer on an already connected hotspot.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

int _num(Object? n) => int.tryParse('$n') ?? 0;
const _mb = 1024 * 1024;
final _path = RegExp(
  r'^[0-9]{3}[A-Za-z0-9_]{1,8}/G[XH][0-9]{6}\.MP4$',
  caseSensitive: false,
);
typedef ShotWindow = ({int start, int end});
int _overlap(int a, int b, ShotWindow r) =>
    math.max(0, math.min(b, r.end) - math.max(a, r.start));

// Only ordinary flat MP4s. A panoramic preview can itself be a dual fisheye
// MP4: an LRV, a lens pair or renaming an .insv is not a usable POV clip.
final _oscPath = RegExp(
  r'^Camera[0-9]{2}/VID_([0-9]{8})_([0-9]{6})_([0-9]{2})_([0-9]{3,6})\.mp4$',
  caseSensitive: false,
);
final _oscTime = RegExp(
  r'^(\d{4}):(\d{2}):(\d{2})[ T](\d{2}):(\d{2}):(\d{2})(?:\.\d+)?\s*(Z|[+-]\d{2}:?\d{2})?$',
);
int? oscStamp(String day, String time, String raw) {
  final m = _oscTime.firstMatch(raw.trim());
  final zone = m?[7];
  final h = zone == null || zone == 'Z' ? 0 : int.parse(zone.substring(1, 3));
  final mins = zone == null || zone == 'Z'
      ? 0
      : int.parse(zone.substring(zone.length - 2));
  if (h > 14 || mins >= 60) return null;
  // Filename captures the start; dateTimeZone may be the final write.
  final base = DateTime.tryParse('${day}T${time}Z');
  if (base == null ||
      base.year < 2010 ||
      base.year > 2100 ||
      base
              .toIso8601String()
              .replaceAll('-', '')
              .replaceAll(':', '')
              .substring(0, 15) !=
          '${day}T$time') {
    return null;
  }
  if (zone == null) {
    return DateTime(
      base.year,
      base.month,
      base.day,
      base.hour,
      base.minute,
      base.second,
    ).millisecondsSinceEpoch;
  }
  return base.millisecondsSinceEpoch -
      (zone.startsWith('-') ? -1 : 1) * (h * 60 + mins) * 60000;
}

class OscVideos {
  final _files = <String, CameraFile>{};
  final _lens = <String, String>{};
  final _panorama = <String>{};
  bool unsupported = false;
  String _group(String s) => s
      .replaceFirst(RegExp(r'_\d\d_(?=\d+\.)'), '_')
      .split('.')
      .first
      .toUpperCase();
  void add(Map entry) {
    final name = entry['name'];
    if (name is! String) return;
    if (name.toLowerCase().endsWith('.insv') ||
        name.toLowerCase().endsWith('.360')) {
      unsupported = true;
      _panorama.add(_group(name));
      return;
    }
    final u = Uri.tryParse(
      '${entry['fileUrl'] ?? entry['_localFileUrl'] ?? ''}',
    );
    if (u == null ||
        u.hasQuery ||
        u.hasFragment ||
        u.userInfo.isNotEmpty ||
        !u.path.startsWith('/DCIM/')) {
      return;
    }
    if (u.hasAuthority || u.hasScheme) {
      if (u.scheme != 'http' || u.host != '192.168.42.1' || u.port != 80) {
        return;
      }
    }
    final path = u.path.substring(6), match = _oscPath.firstMatch(path);
    if (match == null || path.split('/').last != name) return;
    final width = _num(entry['width']), height = _num(entry['height']);
    if (match[3] != '00' && match[3] != '10') return;
    final group = _group(name);
    final lens = _lens.putIfAbsent(group, () => match[3]!);
    if (lens != match[3] ||
        entry['isProcessed'] == false ||
        entry['_is360'] == true ||
        entry['is360'] == true ||
        (height > 0 &&
            width > 0 &&
            (height == 2 * width || width == 2 * height)) ||
        [
          '_fileGroup',
          '_localFileGroup',
        ].any((k) => entry[k] is List && (entry[k] as List).length > 1)) {
      unsupported = true;
      _panorama.add(_group(name));
      return;
    }
    final start = oscStamp(
      match[1]!,
      match[2]!,
      '${entry['dateTimeZone'] ?? ''}',
    );
    final size = _num(entry['size']);
    if (start == null || size <= 0) return;
    _files[path] = CameraFile(path, start, size, 0);
  }

  List<CameraFile> get videos =>
      _files.values.where((f) => !_panorama.contains(_group(f.label))).toList()
        ..sort((a, b) => a.created.compareTo(b.created));
}

class CameraFile {
  bool get insta => _oscPath.hasMatch(path);
  String get brand => insta ? 'Insta360' : 'GoPro';
  final String path;
  final int created, bytes, preview;
  const CameraFile(this.path, this.created, this.bytes, this.preview);
  String get proxy =>
      '${path.split('/').first}/GL${path.split('/').last.substring(2, 8)}.LRV';
  String get label => path.split('/').last;
  String id(bool full) =>
      '${path.replaceAll('/', '_')}_${created}_${bytes}_${full ? 'HQ' : 'LR'}.mp4';
  static List<CameraFile> read(Map data) {
    final entries = <String, CameraFile>{};
    final list = data['media'];
    if (list is! List) throw const FormatException('Not a media list');
    for (final folder in list.whereType<Map>()) {
      if (folder['fs'] is! List) continue;
      for (final m in (folder['fs'] as List).whereType<Map>()) {
        final path = "${folder['d']}/${m['n']}", stamp = _num(m['cre']);
        if (!_path.hasMatch(path) || stamp < 1262304000 || stamp > 4102444800) {
          continue;
        }
        entries[path] = CameraFile(
          path,
          stamp * 1000,
          _num(m['s']),
          math.max(_num(m['glrv']), _num(m['ls'])),
        );
      }
    }
    return entries.values.toList()
      ..sort((a, b) => a.created.compareTo(b.created));
  }
}

class CameraTake {
  final CameraFile source;
  final int start, length, size;
  final bool full;
  final String basis;
  const CameraTake(
    this.source,
    this.start,
    this.length,
    this.size,
    this.full,
    this.basis,
  );
  String get key => source.id(full);
  int get end => start + length;
  Map<String, Object> get json => {
    'file': source.path,
    'created': source.created,
    'bytes': source.bytes,
    'preview': source.preview,
    'start': start,
    'length': length,
    'size': size,
    'full': full,
    'basis': basis,
  };
  factory CameraTake.read(Map m) {
    final f = CameraFile(m['file'], m['created'], m['bytes'], m['preview']);
    if (!_path.hasMatch(f.path) && !(f.insta && m['full'] == true)) {
      throw const FormatException();
    }
    return CameraTake(
      f,
      m['start'],
      m['length'],
      m['size'],
      m['full'],
      m['basis'],
    );
  }
}

class ReelPart {
  final CameraTake take;
  final int start, end, offset;
  const ReelPart(this.take, this.start, this.end, this.offset);
  int get duration => end - start;
  int get fileStart => start - take.start - offset;
}

/// One chapter can span two descents. Several chapters can intersect one.
/// Clip by real elapsed time, not by the shorter GPS playback duration.
List<ReelPart> pairFootage(
  ShotWindow lap,
  Iterable<CameraTake> library, {
  int shift = 0,
}) {
  final ordered = library.toList()
    ..sort(
      (a, b) => a.start != b.start
          ? a.start.compareTo(b.start)
          : b.end.compareTo(a.end),
    );
  final result = <ReelPart>[];
  var cursor = lap.start;
  for (final f in ordered) {
    final first = math.max(cursor, f.start + shift),
        last = math.min(lap.end, f.end + shift);
    if (last - first < 500) continue;
    result.add(ReelPart(f, first, last, shift));
    cursor = last;
  }
  return result;
}

// Read only the movie header. Skip mdat (often multiple gigabytes) by offset.
// Returns creation time in Unix ms and real presentation duration in ms.
Future<({int created, int duration})?> movieHeader(File file) async {
  final stream = await file.open();
  try {
    int pos = 0, end = await stream.length();
    bool inside = false;
    for (int count = 0; count < 128 && pos + 8 <= end; count++) {
      await stream.setPosition(pos);
      final bytes = await stream.read(56);
      if (bytes.length < 8) return null;
      final b = ByteData.sublistView(bytes);
      int n = b.getUint32(0), head = 8;
      final type = String.fromCharCodes(bytes, 4, 8);
      if (n == 1) {
        if (bytes.length < 16) return null;
        n = b.getUint64(8);
        head = 16;
      }
      if (n == 0) n = end - pos;
      if (n < head || n > end - pos) return null;
      if (type == 'moov' && !inside) {
        inside = true;
        end = pos + n;
        pos += head;
        continue;
      }
      if (inside &&
          type == 'mvhd' &&
          n >= head + 20 &&
          bytes.length >= head + 20) {
        final v = b.getUint8(head);
        if (v > 1 || (v == 1 && (n < head + 32 || bytes.length < head + 32))) {
          return null;
        }
        final s = v == 1 ? b.getUint64(head + 4) : b.getUint32(head + 4);
        final scale = b.getUint32(head + (v == 1 ? 20 : 12)),
            ticks = v == 1 ? b.getUint64(head + 24) : b.getUint32(head + 16);
        if (scale == 0 || ticks <= 0 || ticks / scale > 86400) return null;
        return (
          created: s > 3400000000 && s < 6200000000
              ? (s - 2082844800) * 1000
              : 0,
          duration: (ticks * 1000 / scale).round(),
        );
      }
      pos += n;
    }
    return null;
  } finally {
    await stream.close();
  }
}

// Some cameras expose dual-fisheye MP4 files. Inspect track headers, not
// just the extension. Only single-stream, non-panoramic video is playable.
Future<bool> singleLensMovie(File file) async {
  final r = await file.open();
  try {
    int boxes = 0, video = 0;
    Future<bool> walk(int pos, int end, String parent) async {
      while (pos + 8 <= end && ++boxes <= 512) {
        await r.setPosition(pos);
        final bytes = await r.read(32);
        if (bytes.length < 8) return false;
        final b = ByteData.sublistView(bytes);
        final type = String.fromCharCodes(bytes, 4, 8);
        int n = b.getUint32(0), h = 8;
        if (n == 1) {
          if (bytes.length < 16) return false;
          n = b.getUint64(8);
          h = 16;
        }
        if (n == 0) n = end - pos;
        if (n < h || n > end - pos) return false;
        if (const {'': 'moov', 'moov': 'trak', 'trak': 'mdia'}[parent] ==
            type) {
          if (!await walk(pos + h, pos + n, type)) return false;
          if (type == 'moov') return video == 1;
        } else if (parent == 'mdia' && type == 'hdlr') {
          if (n < h + 12 || bytes.length < h + 12) return false;
          if (String.fromCharCodes(bytes, h + 8, h + 12) == 'vide' &&
              ++video > 1) {
            return false;
          }
        } else if (parent == 'trak' && type == 'tkhd' && n >= h + 84) {
          await r.setPosition(pos + n - 8);
          final dims = ByteData.sublistView(await r.read(8));
          final w = dims.getUint16(0), height = dims.getUint16(4);
          if (w > 0 &&
              height > 0 &&
              (w == height || w == 2 * height || height == 2 * w)) {
            return false;
          }
        }
        pos += n;
      }
      return pos == end;
    }

    return await walk(0, await r.length(), '') && video == 1;
  } finally {
    await r.close();
  }
}

/// Some firmware returns wall time as if it were UTC in the media list.
/// Use the camera's clock and phone at scan time, not today's phone UTC offset
/// for historical recordings. Never set the camera clock.
int? cameraShift(Map c, int phone) {
  final digits = RegExp(r'\d+')
      .allMatches('${c['date']} ${c['time']}')
      .map((x) => int.parse(x[0]!))
      .toList();
  if (digits.length != 6 || digits.first < 2010) return null;
  final t = DateTime.utc(
    digits[0],
    digits[1],
    digits[2],
    digits[3],
    digits[4],
    digits[5],
  ).millisecondsSinceEpoch;
  final diff = phone - t;
  if (diff.abs() > 15 * 3600000) return null;
  final zone = -_num(c['tzone']) * 60000;
  if ((diff - zone).abs() < 3000) return zone;
  return (diff / 1000).round() * 1000;
}

class ReelCache {
  final Directory folder;
  ReelCache(this.folder);
  static Future<ReelCache> day(int epoch) async => ReelCache(
    Directory(
      '${(await getApplicationCacheDirectory()).path}/drift-gopro/$epoch',
    ),
  );
  final takes = <String, CameraTake>{};
  int shift = 0;
  File file(CameraTake take) => File('${folder.path}/${take.key}');
  File get index => File('${folder.path}/clips.json');
  Future<void> load() async {
    takes.clear();
    shift = 0;
    if (!await folder.exists()) return;
    try {
      final data = jsonDecode(await index.readAsString());
      shift = _num(data['shift']);
      for (final m in (data['takes'] as List).whereType<Map>()) {
        final take = CameraTake.read(m);
        if (take.size > 0 &&
            await file(take).exists() &&
            await file(take).length() == take.size) {
          takes[take.key] = take;
        }
      }
    } on FileSystemException {
      return;
    } on FormatException {
      return;
    } on TypeError {
      return;
    }
  }

  int get used => takes.values.fold(0, (s, t) => s + t.size);
  Future<void> save() async {
    await folder.create(recursive: true);
    final tmp = File('${index.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'shift': shift,
        'takes': takes.values.map((e) => e.json).toList(),
      }),
      flush: true,
    );
    await tmp.rename(index.path);
  }

  Future<void> clear() async {
    if (await folder.exists()) await folder.delete(recursive: true);
    takes.clear();
    shift = 0;
  }
}

class CameraProblem implements Exception {
  final String text;
  const CameraProblem(this.text);
  @override
  String toString() => text;
}

class GoProSync {
  final http.Client client;
  final ReelCache cache;
  final List<ShotWindow> runs;
  final List<int> markers;
  final void Function(String) progress;
  final int Function() now;
  GoProSync(
    this.client,
    this.cache,
    this.runs,
    this.progress, {
    this.markers = const [],
    int Function()? now,
  }) : now = now ?? (() => DateTime.now().millisecondsSinceEpoch);
  bool cancelled = false;
  void cancel() {
    cancelled = true;
    client.close();
  }

  void check() {
    if (cancelled) {
      throw const CameraProblem('Sync stopped. Completed clips are saved.');
    }
  }

  Future<http.StreamedResponse> _request(
    String path, {
    bool osc = false,
    Map? body,
  }) async {
    check();
    final req = http.Request(
      body == null ? 'GET' : 'POST',
      Uri.parse('http://${osc ? '192.168.42.1' : '10.5.5.9:8080'}$path'),
    )..followRedirects = false;
    if (osc) {
      req.headers['X-XSRF-Protected'] = '1';
    }
    if (body != null) {
      req.headers.addAll({
        'Content-Type': 'application/json;charset=utf-8',
        'Accept': 'application/json',
      });
      req.body = jsonEncode(body);
    }
    final res = await client.send(req).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      await res.stream.listen(null).cancel();
      throw const CameraProblem(
        'Camera refused the request. Stop recording, then retry.',
      );
    }
    return res;
  }

  Future<Map> _json(String path, {bool osc = false, Map? body}) async {
    final r = await _request(path, osc: osc, body: body);
    final b = BytesBuilder(copy: false);
    await for (final chunk in r.stream.timeout(const Duration(seconds: 8))) {
      check();
      if (chunk.length + b.length > 8 * _mb) throw const FormatException();
      b.add(chunk);
    }
    final data = jsonDecode(utf8.decode(b.takeBytes()));
    if (data is! Map || data['error'] != null) throw const FormatException();
    return data;
  }

  Future<int> _copy(
    CameraFile source,
    bool full,
    File tmp,
    int remaining,
    String status,
  ) async {
    final exp = full
        ? source.bytes
        : source.preview > 1
        ? source.preview
        : 0;
    if (exp > remaining) {
      throw const CameraProblem(
        'Day cache limit reached. Already synced clips are available.',
      );
    }
    final resp = await _request(
      source.insta
          ? '/DCIM/${source.path}'
          : '/videos/DCIM/${full ? source.path : source.proxy}',
      osc: source.insta,
    );
    final expected = resp.contentLength ?? exp;
    if (expected > remaining) {
      await resp.stream.listen(null).cancel();
      throw const CameraProblem('Day cache limit reached.');
    }
    final sink = await tmp.open(mode: FileMode.write);
    int count = 0, next = 0;
    try {
      await for (final chunk in resp.stream.timeout(
        const Duration(seconds: 14),
      )) {
        check();
        count += chunk.length;
        if (count > remaining) {
          throw const CameraProblem('Day cache limit reached.');
        }
        await sink.writeFrom(chunk);
        if (count >= next) {
          next = count + _mb;
          progress(
            '$status  ·  ${expected > 0 ? '${(100 * count / expected).floor()}%' : '${count ~/ _mb} MB'}',
          );
        }
      }
    } finally {
      await sink.close();
    }
    if (count == 0 ||
        (expected > 0 && count != expected) ||
        (exp > 0 && exp != count)) {
      throw const CameraProblem(
        'Incomplete transfer. Rejoin camera Wi-Fi and sync again.',
      );
    }
    return count;
  }

  int _score(int start, int duration) => runs.fold(
    0,
    (n, r) =>
        n + _overlap(start + cache.shift, start + cache.shift + duration, r),
  );
  Future<OscVideos> _oscFiles() async {
    final result = OscVideos();
    int from = 0;
    final seen = <String>{};
    while (from < 20000) {
      check();
      progress('Insta360 · checking videos…');
      final m = await _json(
        '/osc/commands/execute',
        osc: true,
        body: {
          'name': 'camera.listFiles',
          'parameters': {
            'fileType': 'video',
            'entryCount': 50,
            'startPosition': from,
            'maxThumbSize': 0,
          },
        },
      );
      final data = m['results'];
      if (m['state'] != 'done' || data is! Map || data['entries'] is! List) {
        throw const CameraProblem(
          'Camera list unavailable. Stop filming and retry.',
        );
      }
      final entries = data['entries'] as List;
      if (entries.isEmpty) break;
      final first = entries.first;
      if (first is! Map || !seen.add('${first['name']}')) {
        throw const CameraProblem(
          'Camera returned a repeated page. No new videos copied.',
        );
      }
      for (final e in entries.whereType<Map>()) {
        result.add(e);
      }
      from += entries.length;
      final total = _num(data['totalEntries']);
      if (total > 0 ? from >= total : entries.length < 50) return result;
    }
    if (from >= 20000) {
      throw const CameraProblem('Too many files to check in one sync.');
    }
    return result;
  }

  // An inconsistent file clock can be corrected once for all clips on a day.
  Future<String> sync({bool originals = false, bool insta = false}) async {
    if (runs.isEmpty) throw const CameraProblem('No timed runs.');
    check();
    if (cache.takes.values.any((t) => t.source.insta != insta)) {
      throw const CameraProblem(
        'This day already has footage from another camera brand. Clear only this day’s camera cache to switch.',
      );
    }
    progress('Reading camera videos…');
    int? measured;
    late final List<CameraFile> all;
    if (insta) {
      final catalog = await _oscFiles();
      all = catalog.videos;
      if (all.isEmpty) {
        throw CameraProblem(
          catalog.unsupported
              ? '360° video needs stitching. Use single-lens Video (MP4) for wireless replay.'
              : 'No supported Insta360 single-lens videos found.',
        );
      }
    } else {
      try {
        final before = now();
        final time = await _json('/gopro/camera/get_date_time');
        measured = cameraShift(time, (before + now()) ~/ 2);
      } catch (_) {
        check();
      }
      all = CameraFile.read(await _json('/gopro/media/list'));
      if (all.isEmpty) {
        throw const CameraProblem(
          'No standard GoPro videos found. Use ordinary video mode.',
        );
      }
    }
    final low = runs.first.start - 3600000, high = runs.last.end + 60000;
    bool near(int start) =>
        start + cache.shift >= low && start + cache.shift <= high;
    final files = all
        .where((f) => near(f.created) || near(f.created + (measured ?? 0)))
        .toList();
    if (files.isEmpty) {
      throw const CameraProblem(
        'No clips near this day. Check the date and camera clock.',
      );
    }
    await cache.folder.create(recursive: true);
    // A force-quit may leave one incomplete transfer. Never open it as video.
    await for (final file in cache.folder.list(followLinks: false)) {
      if (file is File && file.path.endsWith('.mp4.part')) await file.delete();
    }
    // Resolve the clock convention for the day, not independently per run.
    final durations = <String, int>{};
    int raw = 0, wall = 0;
    for (final (i, f) in files.indexed) {
      check();
      progress('Checking clip ${i + 1} of ${files.length}');
      int ms =
          cache.takes[f.id(false)]?.length ??
          cache.takes[f.id(true)]?.length ??
          0;
      if (ms == 0 && !insta) {
        try {
          final m = await _json('/gopro/media/info?path=${f.path}');
          final s = double.tryParse('${m['dur']}') ?? 0;
          if (s > 0 && s <= 86400) ms = (s * 1000).round();
        } on CameraProblem {
          check();
        } on FormatException {
          check();
        }
      }
      durations[f.path] = ms;
      raw += _score(f.created, ms > 0 ? ms : 60000);
      wall += _score(f.created + (measured ?? 0), ms > 0 ? ms : 60000);
    }
    final adjust = measured != null && wall >= raw ? measured : 0;
    int missed = 0, downloaded = 0;
    CameraTake? prior;
    for (final (i, f) in files.indexed) {
      check();
      final old = cache.takes[f.id(false)] ?? cache.takes[f.id(true)];
      if (old != null) {
        prior = old;
        continue;
      }
      int start = f.created + adjust;
      final chapter =
          !insta &&
          prior != null &&
          prior.source.path.split('/').first == f.path.split('/').first &&
          prior.source.label.substring(4) == f.label.substring(4) &&
          _num(f.label.substring(2, 4)) ==
              _num(prior.source.label.substring(2, 4)) + 1 &&
          (prior.end - start).abs() < 45000;
      if (chapter) start = prior.end;
      final duration = durations[f.path]!;
      if (_score(
            start - 35000,
            duration == 0 ? (insta ? 1800000 : 3600000) : duration + 70000,
          ) ==
          0) {
        continue;
      }
      var full = insta || (f.preview <= 0 && originals);
      final tmp = File('${cache.folder.path}/${f.id(full)}.part');
      try {
        int count;
        try {
          count = await _copy(
            f,
            full,
            tmp,
            (originals ? 8192 : 2048) * _mb - cache.used,
            '${i + 1}/${files.length}  ${f.label}',
          );
        } on CameraProblem catch (e) {
          if (!originals || full || !e.text.contains('refused')) rethrow;
          full = true;
          count = await _copy(
            f,
            true,
            tmp,
            8192 * _mb - cache.used,
            'Original ${f.label}',
          );
        }
        check();
        final meta = await movieHeader(tmp);
        if (meta == null || (insta && !await singleLensMovie(tmp))) {
          throw const FormatException();
        }
        String basis = adjust == 0 ? 'File time' : 'Camera clock';
        if (chapter) {
          basis = 'Chapter';
        } else {
          // Prefer the real movie header when it corroborates the list clock.
          if (insta) {
            basis = 'Camera time';
          } else if ((meta.created - start).abs() <= 35000) {
            start = meta.created;
            basis = 'Movie time';
          } else if ((meta.created + adjust - start).abs() <= 35000) {
            start = meta.created + adjust;
            basis = 'Movie + clock';
          }
          final candidates = markers
              .where((t) => (t - start).abs() <= 3000)
              .toList();
          if (candidates.length == 1 &&
              (insta || f.label.substring(2, 4) == '01')) {
            start = candidates.single;
            basis = 'Shutter time';
          }
        }
        final take = CameraTake(f, start, meta.duration, count, full, basis);
        prior = take;
        if (_score(start, meta.duration) < 500) continue;
        check();
        await tmp.rename(cache.file(take).path);
        cache.takes[take.key] = take;
        await cache.save();
        downloaded++;
      } on CameraProblem catch (e) {
        check();
        if (e.text.contains('limit')) rethrow;
        missed++;
      } on FormatException {
        missed++;
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
    }
    check();
    final matches = runs
        .where(
          (r) =>
              pairFootage(r, cache.takes.values, shift: cache.shift).isNotEmpty,
        )
        .length;
    final hint = insta
        ? 'Use standard single-lens Video, not 360° or FreeFrame.'
        : 'Check Wi-Fi or allow larger transfers if previews are missing.';
    return '${insta ? "Insta360" : "GoPro"} · $matches of ${runs.length} runs matched  ·  $downloaded new clips.${missed > 0 ? ' $missed unavailable. $hint' : ''}${matches == 0 ? ' Check the camera clock and recording date.' : ''}';
  }
}
