// Driftline • GPL-3.0. One observation, not permission to enter terrain.
import 'dart:convert';

import 'drift.dart';
import 'ops_directory.dart';
import 'track_point.dart';

const birdKey = '18c2e6b169', whistlerKey = '79f39d52cb';
const pipelineUrl = 'https://www.snowbird.com/community/blog/pipeline-couloir/';
const liveAge = Duration(minutes: 15);
const birdUrl =
    'https://www.snowbird.com/the-mountain/mountain-report/lift-trail-report/';
const whistlerUrl =
    'https://www.whistlerblackcomb.com/the-mountain/mountain-conditions/terrain-and-lift-status.aspx';
const statusUrl = 'https://status.live';
final officialBoards = {birdKey, 'wa0', ...reportFormats.keys};
bool hasBoard(String k) =>
    officialBoards.contains(k) || opsDirectory.containsKey(k);
String operatorUrl(Region r) => switch (r.cacheKey) {
  birdKey => birdUrl,
  whistlerKey => whistlerUrl,
  _ => r.url,
};
String forecastLink(Region r) {
  if (r.canada) return 'https://avalanche.ca/map';
  if (const {
    birdKey,
    '997d7146cf',
    'ee8d8abdc5',
    'f6f61faf7e',
  }.contains(r.cacheKey)) {
    return 'https://utahavalanchecenter.org/forecast/salt-lake';
  }
  if (r.state == 'UT') return 'https://utahavalanchecenter.org/forecast';
  if (r.cacheKey == 'wa0') {
    return 'https://nwac.us/forecasts/avalanche/west-slopes-north';
  }
  if (const {'wa1', 'wa2', 'wa3', 'wa4', 'wa5', 'wa6'}.contains(r.cacheKey)) {
    return 'https://nwac.us/forecasts/avalanche';
  }
  return 'https://avalanche.org/';
}

String opsNorm(String n) =>
    n.toLowerCase().trim().replaceAll('’', "'").replaceAll(RegExp(r'\s+'), ' ');
bool isPipeline(String k, String n) =>
    k == birdKey && const {'pipeline', 'pipeline couloir'}.contains(opsNorm(n));
bool recent(DateTime t, DateTime now, [Duration maxAge = liveAge]) =>
    !t.isAfter(now.add(const Duration(seconds: 30))) &&
    now.difference(t) < maxAge;
bool opsFix(Region r, TrackPoint? p, bool recording, DateTime now) =>
    recording &&
    p != null &&
    p.accuracy > 0 &&
    p.accuracy <= 30 &&
    !p.time.isAfter(now.add(const Duration(seconds: 2))) &&
    now.difference(p.time).inSeconds < 15 &&
    r.contains(p.lat, p.lon);
String opState(dynamic raw) => switch (raw.toString().toLowerCase().trim()) {
  'open' => 'Open',
  'closed' => 'Closed',
  'hold' || 'on hold' || 'on-hold' || 'on_hold' || 'standby' => 'Hold',
  'scheduled' || 'expected' => 'Scheduled',
  'delayed' => 'Delayed',
  _ => 'Unknown',
};

class OpRow {
  final String kind, name, state, note;
  const OpRow(this.kind, this.name, this.state, [this.note = '']);
  String get id => '$kind:${opsNorm(name)}';
  bool get blocked =>
      const {'Closed', 'Hold', 'Delayed', 'Scheduled'}.contains(state);
  List<String> toJson() => [kind, name, state, note];
}

class Board {
  final String key, source, link, plan;
  final bool relay;
  final DateTime checked;
  final DateTime? issued;
  final List<OpRow> rows;
  Board(
    this.key,
    this.source,
    this.link,
    this.checked,
    this.rows, {
    this.issued,
    this.plan = '',
    this.relay = false,
  });
  bool current(DateTime now) =>
      plan.isEmpty &&
      recent(checked, now) &&
      (issued == null || recent(issued!, now));
  DateTime get asOf => issued ?? checked;
  Map<String, dynamic> toJson() => {
    'key': key,
    'source': source,
    'link': link,
    'checked': checked.toIso8601String(),
    'issued': issued?.toIso8601String(),
    'plan': plan,
    'relay': relay,
    'rows': rows,
  };
  factory Board.read(String raw) {
    final j = jsonDecode(raw);
    return Board(
      j['key'],
      j['source'],
      j['link'],
      DateTime.parse(j['checked']),
      [for (final r in j['rows']) OpRow(r[0], r[1], r[2], r[3])],
      issued: DateTime.tryParse(j['issued'] ?? ''),
      plan: j['plan'],
      relay: j['relay'],
    );
  }
  // Never apply inferred access to adjacent areas, unofficial names or a gate's surroundings.
  Set<String> exclusions(DateTime now) =>
      relay ||
          (!current(now) && plan.isEmpty) ||
          (plan.isNotEmpty && !recent(checked, now, const Duration(hours: 12)))
      ? {}
      : {
          for (final r in rows)
            if (r.blocked && (r.kind == 'Lift' || r.kind == 'Run')) r.id,
        };
}

List<OpRow> uniqueRows(String k, Iterable<OpRow> rows) {
  final out = <String, OpRow>{};
  for (final r in rows) {
    if (r.name.trim().isEmpty || r.name.length > 180 || isPipeline(k, r.name)) {
      continue;
    }
    final prior = out[r.id];
    out[r.id] = prior == null
        ? r
        : OpRow(r.kind, r.name, 'Unknown', 'Multiple entries · check resort');
  }
  if (out.isEmpty) throw const FormatException('No named records');
  return out.values.toList();
}

Board parseBird(Map<String, String> bodies, DateTime now) {
  final rows = <OpRow>[];
  for (final name in ['terrains', 'lifts', 'trails']) {
    final list = jsonDecode(bodies[name]!) as List;
    if (list.isEmpty) throw const FormatException();
    for (final r in list) {
      if (name != 'terrains' && !['winter', 'all'].contains(r['season'])) {
        continue;
      }
      if (name == 'trails' && r['include'] != true) continue;
      final n = (r['name'] as String).trim();
      final kind = switch (name) {
        'lifts' => 'Lift',
        'trails' => 'Run',
        _ =>
          const {'Gad 2 Boundary', 'Snowbird/Alta Connection'}.contains(n)
              ? 'Gate'
              : 'Zone',
      };
      rows.add(
        OpRow(
          kind,
          n,
          opState(r['status']),
          [r['sector']?['name'], r['hours'], r['notes']]
              .whereType<String>()
              .map((v) => v.trim())
              .where((v) => v.isNotEmpty)
              .join(' · '),
        ),
      );
    }
  }
  if (!rows.any((x) => x.kind == 'Lift') || !rows.any((x) => x.kind == 'Run')) {
    throw const FormatException();
  }
  return Board(birdKey, 'Snowbird', birdUrl, now, uniqueRows(birdKey, rows));
}

Board parsePlan(String body, DateTime now) {
  String? field(String p, String text) =>
      RegExp(p).firstMatch(text)?[1]?.trim();
  final date = field(r'conditions-update_ops_show_date[^>]*>([^<]+)', body),
      stamp = field(r'Last Updated\s*</span>\s*([^<]+)', body),
      issued = field(r'conditions-reportdate[^>]*>([^<]+)', body);
  if (date == null || issued == null || stamp == null) {
    throw const FormatException();
  }
  final rows = <OpRow>[];
  for (final m in RegExp(
    r'<tr\b[^>]*>(.*?)</tr>',
    dotAll: true,
  ).allMatches(body)) {
    final t = m[1]!,
        chair = field(r'chair-num[^>]*>([1-8])<', t),
        tow = field(r'tow-num[^>]*>(HM|WS)<', t);
    final zone = t.contains('class="fz"') && t.contains('Feature');
    if (chair == null && tow == null && !zone) continue;
    final name = zone
        ? 'The Sticks · Feature Zone'
        : chair != null
        ? 'Chair $chair'
        : tow == 'HM'
        ? 'Heather Meadows tow'
        : 'White Salmon tow';
    rows.add(
      OpRow(
        zone ? 'Zone' : 'Lift',
        name,
        opState(field(r'sr-only[^>]*>([^<]+)', t)),
        field(r'lifts-lifts_\d+_hours[^>]*>([^<]+)', t) ?? '',
      ),
    );
  }
  if (rows
          .where((r) => r.name.startsWith('Chair '))
          .map((r) => r.id)
          .toSet()
          .length !=
      8) {
    throw const FormatException();
  }
  return Board(
    'wa0',
    'Mt. Baker',
    'https://www.mtbaker.us/snow-report/',
    now,
    uniqueRows('wa0', rows),
    plan: '$date • updated $issued, $stamp PT',
  );
}

Board parseRelay(Region r, String body, DateTime now) {
  final j = jsonDecode(body), v = j['lifts'];
  if (j['resort']['id'] != opsDirectory[r.cacheKey] ||
      v['state'] != 'reported' ||
      v['stale'] != false ||
      v['age_s'] is! num ||
      v['age_s'] < 0 ||
      v['age_s'] >= 900) {
    throw const FormatException();
  }
  final link = Uri.parse(v['source']['url']);
  if (link.scheme != 'https' || link.host.isEmpty || link.userInfo.isNotEmpty) {
    throw const FormatException();
  }
  final items = [
    for (final x in v['items'] ?? [])
      OpRow('Lift', x['name'], opState(x['status'])),
    for (final x in v['runs']?['items'] ?? [])
      OpRow('Run', x['name'], opState(x['status'])),
  ];
  return Board(
    r.cacheKey,
    v['source']['name'],
    link.toString(),
    now,
    uniqueRows(r.cacheKey, items),
    issued: DateTime.parse(v['as_of']),
    relay: true,
  );
}

// One vote per observed operating day, not per refresh. Missing is never closed.
class OpeningHistory {
  final Map<String, dynamic> data;
  OpeningHistory([String? s]) : data = jsonDecode(s ?? '{}');
  (int, int) sample(String id, String today) {
    final prior = (data['days'] as Map? ?? {}).entries.where(
      (e) => e.key != today && e.value[id] != null,
    );
    return (prior.where((e) => e.value[id] == true).length, prior.length);
  }

  static String day(DateTime time) =>
      time.toLocal().toIso8601String().substring(0, 10);
  List<String> record(
    Board b,
    DateTime now,
    Set<String> stars, {
    required bool alerts,
  }) {
    if (!b.current(now)) return [];
    final dayKey = day(now), out = <String>[];
    final days = data['days'] ??= <String, dynamic>{};
    final before = data['last'] as Map? ?? {};
    final prev = DateTime.tryParse(data['at'] ?? '');
    if (prev != null && !b.asOf.isAfter(prev)) return [];
    final contiguous = prev != null && recent(prev, now) && day(prev) == dayKey;
    final sent = data['sentDay'] == dayKey
        ? List<String>.from(data['sent'])
        : <String>[];
    final category = b.rows.any((r) => r.kind == 'Lift') ? 'Lift' : 'Run';
    final operating = b.rows.any(
      (r) => r.kind == category && r.state == 'Open',
    );
    for (final r in b.rows) {
      if (isPipeline(b.key, r.name)) continue;
      final (open, n) = sample(r.id, dayKey);
      final uncommon = n >= 10 && open * 5 <= n;
      final change =
          contiguous &&
          ['Closed', 'Hold', 'Delayed', 'Scheduled'].contains(before[r.id]);
      if (alerts &&
          operating &&
          r.state == 'Open' &&
          !sent.contains(r.id) &&
          (uncommon || change && stars.contains(r.id))) {
        out.add('${r.name}${uncommon ? " ($open/$n prior days)" : ""}');
        sent.add(r.id);
      }
      if (operating && ['Open', 'Closed', 'Hold'].contains(r.state)) {
        final today = days[dayKey] ??= <String, bool>{};
        today[r.id] = today[r.id] == true || r.state == 'Open';
      }
    }
    while (days.length > 30) {
      days.remove(days.keys.first);
    }
    data.addAll({
      'last': {for (final r in b.rows) r.id: r.state},
      'at': b.asOf.toIso8601String(),
      'sentDay': dayKey,
      'sent': sent,
    });
    return out;
  }
}
