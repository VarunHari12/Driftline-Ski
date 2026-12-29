import 'local_only.dart';
// User-initiated refresh or one opt-in recording watch. No custom server.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/drift.dart';
import '../core/report_adapters.dart';
import 'access_inventory.dart';
import '../core/geo.dart';
import '../core/operations.dart';
import '../core/ops_directory.dart';
import '../core/track_point.dart';
import 'drift_relief.dart';
import 'lift_alert_notifier.dart';
import 'tracking_service.dart';

class NwsBulletins {
  final DateTime checked;
  final List<(String, DateTime, DateTime)> messages;
  NwsBulletins(this.checked, this.messages);
  List<String> active(DateTime now) => [
    for (final (headline, from, end) in messages)
      if (!from.isAfter(now) && end.isAfter(now))
        '$headline • expires ${end.toLocal().toString().substring(0, 16)}',
  ];
  factory NwsBulletins.parse(String raw, DateTime checked) {
    final j = jsonDecode(raw);
    if (j['type'] != 'FeatureCollection') throw const FormatException();
    final out = <(String, DateTime, DateTime)>[];
    for (final f in j['features'] as List) {
      final p = f['properties'];
      if (!(p['event'] as String).toLowerCase().contains('avalanche') ||
          p['status'] != 'Actual' ||
          p['messageType'] == 'Cancel') {
        continue;
      }
      final from = DateTime.parse(p['effective']),
          expires = DateTime.parse(p['expires']),
          ends = DateTime.tryParse(p['ends'] ?? '');
      out.add((
        p['headline'] as String? ?? p['event'] as String,
        from,
        ends != null && ends.isBefore(expires) ? ends : expires,
      ));
    }
    return NwsBulletins(checked, out);
  }
}

// Also require proximity to mapped geometry: just being in a square atlas
// cutout is not good enough near a different resort, pass or town.
bool nearSkiLine(TrackPoint p, Relief land) {
  for (final w in land.ways) {
    final c = w.coords;
    for (int i = 0; i < c.length; i += 2) {
      if (groundDistanceM(p.lat, p.lon, c[i], c[i + 1]) <= 180) return true;
    }
  }
  return false;
}

class OperationsService extends ChangeNotifier {
  OperationsService(
    this.tracking,
    this.notifier, {
    this.client,
    this.now = DateTime.now,
  });
  final TrackingService tracking;
  final LiftAlertNotifier notifier;
  final http.Client? client;
  final DateTime Function() now;
  SharedPreferences? prefs;
  final boards = <String, Board>{};
  final warnings = <String, NwsBulletins>{};
  final errors = <String, String>{};
  final busy = <String>{}, checking = <String>{};
  final failures = <String>{};
  final lastRequest = <String, DateTime>{};
  final lastWarning = <String, DateTime>{};
  DateTime? lastRelay;
  DateTime? nextWatch;
  String? get watch => prefs?.getString('ops.watch');
  bool watching(String k) => watch == k || watch == '*';
  final summaries = <String, DayCounts>{};
  final reading = <String>{}, noSummary = <String>{};
  DateTime? lastCount;
  Future<void> checkTotals(Region r) async {
    if(LocalOnly.active) return;
    final k = r.cacheKey, slug = countsDirectory[r.cacheKey];
    if (slug == null || reading.contains(k)) return;
    if (lastCount != null &&
        recent(lastCount!, now(), const Duration(seconds: 15))) {
      errors[k] = 'Wait 15 seconds between daily checks.';
      notifyListeners();
      return;
    }
    lastCount = now();
    reading.add(k);
    errors.remove(k);
    notifyListeners();
    try {
      final body = await _get(
        'https://iskiuphill.com/api/v1/resorts/$slug/conditions',
      );
      summaries[k] = DayCounts.parse(r, body, now());
      noSummary.remove(k);
    } catch (_) {
      noSummary.add(k);
      summaries.remove(k);
    } finally {
      reading.remove(k);
      notifyListeners();
    }
  }

  Set<String> stars(String k) =>
      prefs?.getStringList('ops.stars.$k')?.toSet() ?? {};
  OpeningHistory history(String k) {
    try {
      return OpeningHistory(prefs?.getString('ops.sample.$k'));
    } catch (_) {
      return OpeningHistory();
    }
  }

  Future<void> restore(String k) async {
    prefs ??= await SharedPreferences.getInstance();
    if (boards.containsKey(k)) return;
    try {
      final raw = prefs!.getString('ops.cache.$k');
      if (raw == null) return;
      final b = Board.read(raw);
      if (b.key == k) {
        boards[k] = b;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> star(String k, String id) async {
    final s = stars(k);
    if (!s.add(id)) s.remove(id);
    await prefs!.setStringList('ops.stars.$k', s.toList());
    notifyListeners();
  }

  Future<bool> arm(Region r, bool on, {bool any = false}) async {
    if(LocalOnly.active) return false;
    await restore(r.cacheKey);
    if (on) {
      if ((!any && (!hasBoard(r.cacheKey) || r.cacheKey == 'wa0')) ||
          !await notifier.ask()) {
        return false;
      }
      await prefs!.setString('ops.watch', any ? '*' : r.cacheKey);
    } else {
      await prefs!.remove('ops.watch');
      await notifier.cancelOpening();
    }
    nextWatch = null;
    notifyListeners();
    tick();
    return true;
  }

  Future<void> start() async {
    if(LocalOnly.active) return;
    try {
      prefs ??= await SharedPreferences.getInstance();
      tracking.addListener(tick);
      tick();
    } catch (_) {}
  }

  @override
  void dispose() {
    tracking.removeListener(tick);
    super.dispose();
  }

  void tick() {
    final k = watch;
    if (!tracking.isRecording) {
      nextWatch = null;
      return;
    }
    if (k == null ||
        tracking.lastFix == null ||
        (nextWatch?.isAfter(now()) ?? false)) {
      return;
    }
    nextWatch = now().add(const Duration(seconds: 45));
    unawaited(_check(k));
  }

  Future<void> _check(String k) async {
    try {
      final fix = tracking.lastFix;
      if (fix == null ||
          fix.accuracy <= 0 ||
          fix.accuracy > 30 ||
          !recent(fix.time, now(), const Duration(seconds: 15))) {
        return;
      }
      final r = k == '*'
          ? await matchRegion([fix])
          : (await regions()).firstWhere((v) => v.cacheKey == k);
      if (r == null ||
          !hasBoard(r.cacheKey) ||
          r.cacheKey == 'wa0' ||
          !await onsite(r) ||
          watch != k) {
        return;
      }
      nextWatch = now().add(const Duration(minutes: 5));
      await refresh(r, automatic: true);
    } catch (_) {}
  }

  Future<bool> onsite(Region r) async {
    final p = tracking.lastFix;
    if (p == null || !opsFix(r, p, tracking.isRecording, now())) return false;
    final area = await matchRegion([p]);
    if (area?.cacheKey != r.cacheKey) return false;
    final land = r.national ? await nationalBase(r) : await atlasPack(r);
    return opsFix(r, p, tracking.isRecording, now()) && nearSkiLine(p, land);
  }

  Future<String> _get(String url) async => (await _page(url)).$1;
  Future<(String, Duration)> _page(String url, {int maxAge = 300}) async {
    final uri = Uri.parse(url).removeFragment();
    const headers = {
      'User-Agent': 'Driftline/1.12 (personal ski tracker)',
      'Cache-Control': 'no-cache',
    };
    final res =
        await (client?.get(uri, headers: headers) ??
                http.get(uri, headers: headers))
            .timeout(const Duration(seconds: 14));
    if (res.statusCode != 200 || res.bodyBytes.length > 5000000) {
      throw const FormatException();
    }
    final date = res.headers['date'];
    final age = int.tryParse(res.headers['age'] ?? '0') ?? 9999;
    if (date == null ||
        !recent(HttpDate.parse(date), now(), const Duration(minutes: 5)) ||
        age < 0 ||
        age > maxAge) {
      throw const FormatException();
    }
    return (utf8.decode(res.bodyBytes), Duration(seconds: age));
  }

  Future<void> checkNws(Region r) async {
    if(LocalOnly.active) return;
    final k = r.cacheKey;
    if (r.canada ||
        checking.contains(k) ||
        recent(
          lastWarning[k] ?? DateTime(1970),
          now(),
          const Duration(minutes: 1),
        )) {
      return;
    }
    checking.add(k);
    lastWarning[k] = now();
    notifyListeners();
    try {
      final text = await _get(
        'https://api.weather.gov/alerts/active?point=${r.lat.toStringAsFixed(4)},${r.lon.toStringAsFixed(4)}',
      );
      warnings[k] = NwsBulletins.parse(text, now());
      failures.remove(k);
    } catch (_) {
      failures.add(k);
      warnings.remove(k);
    } finally {
      checking.remove(k);
      notifyListeners();
    }
  }

  Future<Board> pull(Region r) async {
    final k = r.cacheKey;
    if (k == birdKey) {
      final data = <String, String>{};
      await Future.wait([
        for (final part in ['lifts', 'trails', 'terrains'])
          () async {
            data[part] = await _get(
              'https://api.snowbird.com/api/v1/dor/drupal/$part',
            );
          }(),
      ]);
      return parseBird(data, now());
    }
    if (k == 'wa0') return parsePlan(await _get(r.url), now());
    if (officialBoards.contains(k)) {
      final link = (await sourceLinks(r))['report']!;
      // A site's own cache may be some minutes old. Count that as elapsed time.
      final (src, age) = await _page(link, maxAge: liveAge.inSeconds - 60);
      final mapped = reportFormats[k] == 'table'
          ? await inventory(r)
          : <OpRow>[];
      return parseReport(r, link, src, now().subtract(age), mapped);
    }
    final slug = opsDirectory[k];
    if (slug == null) throw const FormatException();
    if (lastRelay != null &&
        recent(lastRelay!, now(), const Duration(seconds: 2))) {
      throw const FormatException();
    }
    lastRelay = now();
    return parseRelay(
      r,
      await _get('$statusUrl/api/v1/ski/resorts/$slug'),
      now(),
    );
  }

  Future<void> refresh(Region r, {bool automatic = false}) async {
    if(LocalOnly.active) return;
    final k = r.cacheKey;
    if (!hasBoard(k) || busy.contains(k)) return;
    if (recent(
      lastRequest[k] ?? DateTime(1970),
      now(),
      const Duration(minutes: 1),
    )) {
      if (!automatic) {
        errors[k] = 'Wait a minute between refreshes.';
        notifyListeners();
      }
      return;
    }
    busy.add(k);
    errors.remove(k);
    lastRequest[k] = now();
    notifyListeners();
    try {
      await restore(k);
      if (automatic && !watching(k)) return;
      final b = await pull(r);
      if ((b.plan.isEmpty && !b.current(now())) ||
          (boards[k]?.asOf.isAfter(b.asOf) ?? false)) {
        throw const FormatException();
      }
      boards[k] = b;
      invalid.remove(k);
      final keys = prefs!.getStringList('ops.saved') ?? [];
      keys.remove(k);
      keys.add(k);
      while (keys.length > 8) {
        final old = keys.removeAt(0);
        await prefs!.remove('ops.cache.$old');
      }
      await prefs!.setStringList('ops.saved', keys);
      await prefs!.setString('ops.cache.$k', jsonEncode(b));
      if (b.plan.isEmpty) {
        final h = history(k);
        final active = watching(k) && await onsite(r);
        final opened = h.record(b, now(), stars(k), alerts: active);
        await prefs!.setString('ops.sample.$k', jsonEncode(h.data));
        if (opened.isNotEmpty &&
            watching(k) &&
            tracking.isRecording &&
            b.current(now())) {
          final names = opened.take(2).join(', '),
              extra = opened.length > 2 ? ' +${opened.length - 2}' : '';
          await notifier.opening(
            '${r.name} • reported open',
            '$names$extra • ${b.relay ? "status.live / " : ""}${b.source} ${b.asOf.toLocal().toString().substring(11, 16)}. Confirm signs & patrol.',
          );
        }
      }
    } catch (_) {
      errors[k] = 'Could not verify a fresh report. Check the resort.';
      if (boards[k] != null) failBoard(k);
    } finally {
      busy.remove(k);
      notifyListeners();
    }
  }

  final invalid = <String>{};
  void failBoard(String k) {
    invalid.add(k);
    unawaited(prefs!.remove('ops.cache.$k'));
  }

  Board? activeBoard(String k) => invalid.contains(k) ? null : boards[k];
}
