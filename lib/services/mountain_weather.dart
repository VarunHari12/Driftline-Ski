import 'local_only.dart';
// Driftline • GPL-3.0. Fetches one selected resort at a time, straight from the
// phone. Sends fixed resort or station identifiers, never a GPS position.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/drift.dart';
import '../core/mountain_report.dart';
import '../core/ops_directory.dart';
import '../core/snow_directory.dart';
import '../core/weather.dart';
import 'access_inventory.dart';

WeatherPlace weatherPlace(Region r) => WeatherPlace(
  lat: r.lat,
  lon: r.lon,
  baseElevationM: r.low.toDouble(),
  topElevationM: r.high.toDouble(),
).rounded();

/// Whether any readable posted snow report is known for this map.
bool hasSnowPost(String k) =>
    k == 'wa0' ||
    surfaceLabels.containsKey(k) ||
    snowRelayExtra.containsKey(k) ||
    opsDirectory.containsKey(k) ||
    snowDatedExtra.containsKey(k) ||
    countsDirectory.containsKey(k);

class MountainWeather extends ChangeNotifier {
  final http.Client? client;
  final DateTime Function() now;
  final Region area;
  MountainWeather(this.area, {this.client, this.now = DateTime.now});
  static const kept = 6, fresh = Duration(minutes: 20);
  static http.Client? testClient;

  MountainForecast? forecast;
  DateTime? forecastAt;
  List<SnowPost> posts = [];
  List<StationReading> stations = [];
  DateTime? checkedAt;
  bool busy = false, ready = false, disposed = false;

  /// Parts that failed in the last refresh; older saved values stay visible.
  Set<String> failed = {};
  String get key => 'drift.wx1.${area.cacheKey}';

  /// Best post for the snow type: a dated current one first, then the newest.
  SnowPost? get typed {
    final list = posts.where((p) => p.surface.isNotEmpty).toList();
    if (list.isEmpty) return null;
    return list.where((p) => !p.old(now())).firstOrNull ?? list.first;
  }

  /// Best post for amounts, preferring a current resort report.
  SnowPost? get totals {
    final list = posts.where((p) => p.snow.isNotEmpty || p.depths.isNotEmpty).toList();
    if (list.isEmpty) return null;
    return list.where((p) => !p.old(now())).firstOrNull ?? list.first;
  }

  /// The closest fresh instrument on the hill itself, if there is one.
  StationReading? get local => stations
      .where((s) => s.fresh(now()) && s.tempC != null && s.onMountain(area))
      .fold<StationReading?>(
        null,
        (a, b) => a == null || (b.windKmh != null && a.windKmh == null) ? b : a,
      );

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  void _tell() {
    if (!disposed) notifyListeners();
  }

  Future<void> open({bool auto = true}) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(key);
      if (raw != null) _restore(jsonDecode(raw) as Map);
    } catch (_) {}
    ready = true;
    _tell();
    final at = checkedAt;
    if (!auto) return;
    if (at == null || now().difference(at) > fresh || at.isAfter(now())) {
      await refresh();
    }
  }

  void _restore(Map j) {
    if (j['forecast'] is String) {
      forecast = MountainForecast.fromOpenMeteo(
        jsonDecode(j['forecast']),
        weatherPlace(area),
      );
      _rawForecast = j['forecast'];
      forecastAt = DateTime.parse(j['forecastAt']);
    }
    posts = [for (final p in j['posts']) SnowPost.read(p)];
    stations = [for (final s in j['stations']) StationReading.read(s)];
    checkedAt = DateTime.tryParse(j['checked'] ?? '');
  }

  String? _rawForecast;

  Future<String> _get(Uri uri) async => (await _page(uri)).$1;
  Future<(String, Duration)> _page(Uri uri) async {
    const headers = {
      'User-Agent': 'Driftline/1.12 (open source personal ski tracker)',
      'Accept': 'application/geo+json, application/json, text/html;q=0.9, */*;q=0.5',
    };
    final c = client ?? testClient;
    final res = await (c?.get(uri, headers: headers) ?? http.get(uri, headers: headers))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200 || res.bodyBytes.length > 5000000) {
      throw http.ClientException('${res.statusCode}', uri);
    }
    final age = (int.tryParse(res.headers['age'] ?? '') ?? 0).clamp(0, 31536000);
    return (utf8.decode(res.bodyBytes, allowMalformed: true), Duration(seconds: age));
  }

  Future<void> refresh() async {
    if(LocalOnly.active) return;
    if (busy) return;
    busy = true;
    failed = {};
    _tell();
    final results = await Future.wait([_forecast(), _posts(), _stations()]);
    if (results.contains(true)) checkedAt = now();
    busy = false;
    _tell();
    if (results.contains(true)) await _save();
  }

  Future<bool> _forecast() async {
    try {
      final place = weatherPlace(area);
      final raw = await _get(openMeteoUri(place, week: true));
      final f = MountainForecast.fromOpenMeteo(jsonDecode(raw), place);
      if (!f.covers(now())) throw const FormatException();
      forecast = f;
      _rawForecast = raw;
      forecastAt = now();
      _tell();
      return true;
    } catch (_) {
      failed.add('forecast');
      return false;
    }
  }

  Future<bool> _posts() async {
    final k = area.cacheKey, got = <SnowPost>[];
    if (!hasSnowPost(k)) return false;
    bool unreachable = false;
    Future<void> take(Future<SnowPost> Function() f) async {
      try {
        final p = await f();
        if (!p.empty) got.add(p);
      } on FormatException {
        // Reached, but nothing dated or labelled to show.
      } on Error {
        // Reached, but the layout changed.
      } catch (_) {
        unreachable = true;
      }
    }

    if (k == 'wa0') {
      await take(() async => bakerSnow(await _get(Uri.parse(area.url)), now(), area.url));
    } else if (surfaceLabels[k] case final bool before) {
      await take(() async {
        final link = (await sourceLinks(area))['report']!;
        final (body, age) = await _page(Uri.parse(link).removeFragment());
        // A cached copy is as old as its Age header says.
        return labelledSnow(area.name, body, now().subtract(age), link, before: before);
      });
    }
    bool type() => got.any((p) => p.surface.isNotEmpty && !p.old(now()));
    bool amount() => got.any((p) => p.snow.isNotEmpty && !p.old(now()));
    final relay = opsDirectory[k] ?? snowRelayExtra[k];
    if (relay != null && !amount()) {
      await take(
        () async => relaySnow(
          await _get(Uri.parse('https://status.live/api/v1/ski/resorts/$relay')),
          now(),
        ),
      );
    }
    final slug = countsDirectory[k] ?? snowDatedExtra[k];
    if (slug != null && (!type() || !amount())) {
      await take(
        () async => datedSnow(
          slug,
          await _get(Uri.parse('https://iskiuphill.com/api/v1/resorts/$slug/conditions')),
          now(),
        ),
      );
    }
    if (got.isEmpty) {
      if (unreachable) failed.add('report');
      return false;
    }
    posts = got;
    _tell();
    return true;
  }

  static Map<String, dynamic>? _list;
  Future<bool> _stations() async {
    try {
      final all = _list ??= jsonDecode(
        await rootBundle.loadString('assets/baker/stations.json'),
      );
      final near = all[area.cacheKey];
      if (near == null) return false;
      final got = <StationReading>[];
      Future<void> take(Future<StationReading> Function() f) async {
        try {
          got.add(await f());
        } catch (_) {}
      }

      final t = now().toUtc();
      final date = DateFormat('yyyy-MM-dd');
      await Future.wait([
        for (final s in near['nws'] ?? [])
          take(
            () async => nwsReading(
              s,
              await _get(
                Uri.parse('https://api.weather.gov/stations/${s[0]}/observations/latest'),
              ),
            ),
          ),
        for (final s in near['swob'] ?? [])
          take(
            () async => canadaReading(
              s,
              await _get(
                Uri.https('api.weather.gc.ca', '/collections/swob-realtime/items', {
                  'stn_nam-value': '${s[0]}',
                  'sortby': '-date_tm-value',
                  'limit': '1',
                  'f': 'json',
                }),
              ),
            ),
          ),
        if (near['snotel'] case final List s)
          take(
            () async => snotelReading(
              s,
              await _get(
                Uri.https('wcc.sc.egov.usda.gov', '/awdbRestApi/services/v1/data', {
                  'stationTriplets': '${s[0]}',
                  'elements': 'SNWD,WTEQ,TOBS',
                  'duration': 'HOURLY',
                  'beginDate': date.format(t.subtract(const Duration(days: 2))),
                  'endDate': date.format(t.add(const Duration(days: 1))),
                }),
              ),
            ),
          ),
      ]);
      if (got.isEmpty) {
        failed.add('stations');
        return false;
      }
      got.sort((a, b) => a.km.compareTo(b.km));
      stations = got;
      _tell();
      return true;
    } catch (_) {
      failed.add('stations');
      return false;
    }
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        key,
        jsonEncode({
          'forecast': _rawForecast,
          'forecastAt': forecastAt?.toIso8601String(),
          'posts': posts,
          'stations': stations,
          'checked': checkedAt?.toIso8601String(),
        }),
      );
      final list = p.getStringList('drift.wx1') ?? [];
      list
        ..remove(area.cacheKey)
        ..add(area.cacheKey);
      while (list.length > kept) {
        await p.remove('drift.wx1.${list.removeAt(0)}');
      }
      await p.setStringList('drift.wx1', list);
    } catch (_) {}
  }
}
