// Driftline • GPL-3.0. Posted, measured and modeled weather stay separate types.
import 'dart:convert';

import 'drift.dart';
import 'weather.dart';

const _cm = 2.54;
double? _n(Object? v) => v is num && v.isFinite
    ? v.toDouble()
    : v is String
    ? double.tryParse(v.trim())
    : null;
double? _inch(Object? v) {
  final n = _n(v);
  return n == null || n < 0 || n > 1500 ? null : n * _cm;
}

double? _cmOf(Object? v) {
  final n = _n(v);
  return n == null || n < 0 || n > 3800 ? null : n;
}

String plainText(String html) => html
    .replaceAll(
      RegExp(
        r'<!--.*?-->|<(script|style|noscript|svg)\b.*?</\1>',
        caseSensitive: false,
        dotAll: true,
      ),
      ' ',
    )
    .replaceAll(RegExp('<[^>]*>'), ' ')
    .replaceAll(RegExp('&(nbsp|#160|#xa0);', caseSensitive: false), ' ')
    .replaceAll(RegExp('&(amp|#038|#38);', caseSensitive: false), '&')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Offsets for the abbreviations resorts print next to a time.
const _zones = {
  'NST': -3.5, 'NDT': -2.5, 'AST': -4.0, 'ADT': -3.0, 'EST': -5.0, //
  'EDT': -4.0, 'CST': -6.0, 'CDT': -5.0, 'MST': -7.0, 'MDT': -6.0,
  'PST': -8.0, 'PDT': -7.0, 'AKST': -9.0, 'AKDT': -8.0,
};
const _months = [
  'january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', //
  'september', 'october', 'november', 'december',
];

/// US daylight time: second Sunday in March to first Sunday in November.
bool _daylight(DateTime d) {
  DateTime sunday(int month, int nth) {
    final first = DateTime.utc(d.year, month);
    return DateTime.utc(d.year, month, 1 + (7 - first.weekday) % 7 + 7 * (nth - 1), 2);
  }

  return !d.isBefore(sunday(3, 2)) && d.isBefore(sunday(11, 1));
}

/// "December 27, 2026" and "7:48 AM" with a printed zone, or 'PT'.
DateTime? postedTime(String text, {String zone = ''}) {
  final m = RegExp(
    r'([A-Za-z]{3,9})\.? (\d{1,2}),? (\d{4})\D{1,24}?(\d{1,2}):(\d{2})\s*([AP])\.?M\.?\s*([A-Z]{2,4})?',
    caseSensitive: false,
  ).firstMatch(text);
  if (m == null) return null;
  final month = _months.indexWhere((v) => v.startsWith(m[1]!.toLowerCase()));
  if (month < 0) return null;
  final hour = int.parse(m[4]!) % 12 + (m[6]!.toUpperCase() == 'P' ? 12 : 0);
  final wall = DateTime.utc(
    int.parse(m[3]!),
    month + 1,
    int.parse(m[2]!),
    hour,
    int.parse(m[5]!),
  );
  final name = (m[7] ?? zone).toUpperCase();
  final off = name == 'PT' ? (_daylight(wall) ? -7.0 : -8.0) : _zones[name];
  if (off == null) return null;
  return wall.subtract(Duration(minutes: (off * 60).round()));
}

/// What the resort, or a named third party reading the resort, has published.
/// Nothing here is ever filled in from a forecast.
class SnowPost {
  final String source, link;
  final DateTime checked;

  /// Publisher's own time. Null when the page gives none.
  final DateTime? issued;

  /// Snow type exactly as posted ('' if not posted), sky and wind words.
  final String surface, sky, wind;

  /// Snowfall in cm by period: new, 12, 24, 48, 72, 7d, season.
  final Map<String, double> snow;

  /// Base depths (cm) and temperatures (°C) by place on the mountain.
  final Map<String, double> depths, temps;
  const SnowPost({
    required this.source,
    required this.link,
    required this.checked,
    this.issued,
    this.surface = '',
    this.sky = '',
    this.wind = '',
    this.snow = const {},
    this.depths = const {},
    this.temps = const {},
  });
  bool get empty =>
      surface.isEmpty && snow.isEmpty && depths.isEmpty && temps.isEmpty;

  /// A day and a half covers yesterday morning's report before today's is out.
  bool old(DateTime now) =>
      now.difference(issued ?? checked) > const Duration(hours: 36);
  Map<String, dynamic> toJson() => {
    'source': source,
    'link': link,
    'checked': checked.toIso8601String(),
    'issued': issued?.toIso8601String(),
    'surface': surface,
    'sky': sky,
    'wind': wind,
    'snow': snow,
    'depths': depths,
    'temps': temps,
  };
  factory SnowPost.read(Map j) {
    Map<String, double> nums(Object? m) => {
      if (m is Map)
        for (final e in m.entries)
          if (_n(e.value) != null) '${e.key}': _n(e.value)!,
    };
    return SnowPost(
      source: j['source'],
      link: j['link'],
      checked: DateTime.parse(j['checked']),
      issued: DateTime.tryParse(j['issued'] ?? ''),
      surface: j['surface'],
      sky: j['sky'],
      wind: j['wind'],
      snow: nums(j['snow']),
      depths: nums(j['depths']),
      temps: nums(j['temps']),
    );
  }
}

String _phrase(String? raw) {
  final v = (raw ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (v.isEmpty || v.length > 90 || RegExp(r'^[-–.\s]+$').hasMatch(v)) return '';
  if (RegExp(r'^(n/?a|none|unknown|null|select)$', caseSensitive: false).hasMatch(v)) {
    return '';
  }
  final low = v == v.toUpperCase() ? v.toLowerCase() : v;
  return low[0].toUpperCase() + low.substring(1);
}

SnowPost bakerSnow(String body, DateTime now, String link) {
  String? get(String p) => RegExp(
    p,
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(body)?.group(1)?.trim();
  final day = get(r'conditions-reportdate[^>]*>([^<]+)'),
      stamp = get(r'Last Updated\s*</span>\s*([^<]+)');
  if (day == null || stamp == null) throw const FormatException('No report date');
  double? field(String key) => _n(get('conditions-stat_$key unit-i[^>]*>([^<]+)'));
  final snow = <String, double>{}, depths = <String, double>{}, temps = <String, double>{};
  for (final (key, name) in [('snow_12', 'new'), ('snow_24', '24'), ('snow_48', '48')]) {
    final v = _inch(field(key));
    if (v != null) snow[name] = v;
  }
  for (final (key, name) in [('hm', 'Heather Meadows'), ('pan', 'Pan Dome')]) {
    final d = _inch(field('base_$key')), t = field('temp_$key');
    if (d != null) depths[name] = d;
    if (t != null) temps[name] = (t - 32) / 1.8;
  }
  String words(String key) => _phrase(get('conditions-conditions_$key [^>]*>([^<]+)'));
  return SnowPost(
    source: 'Mt. Baker',
    link: link,
    checked: now,
    issued: postedTime('$day $stamp', zone: 'PT'),
    surface: words('slopes'),
    sky: words('weather'),
    wind: words('wind'),
    snow: snow,
    depths: depths,
    temps: temps,
  );
}

const _surfaceWords =
    'wet packed snow|packed powder|machine groomed|machine made|loose granular|frozen granular|wet granular|spring conditions|variable conditions|skier packed|snow groomed|wind blown|wind packed|wind buffed|hard packed|hard pack|hardpack|wet packed|wet snow|wet powder|corn snow|spring snow|fresh powder|natural snow|man made|manmade|thin cover|granular|variable|powder|groomed|crust|slush|natural|corn|soft|firm|icy|ice';
const _surfaceTag =
    r'(?:(?:current|primary|secondary|snow|slope|trail)\s+)*(?:surfaces?(?:\s+conditions?)?|snow\s+conditions?|slope\s+conditions?)(?:\s*&\s*notes)?';

/// A surface next to its own label on a reviewed page. Free text elsewhere,
/// glossaries and unknown words are ignored.
SnowPost labelledSnow(
  String name,
  String body,
  DateTime now,
  String link, {
  bool before = false,
}) {
  const list = '(?:$_surfaceWords)(?:[\\s,/&+•-]+(?:and |to |with )?(?:$_surfaceWords))*';
  final text = plainText(body);
  final m = RegExp(
    before
        ? '\\b($list)\\s+$_surfaceTag\\b'
        : '\\b$_surfaceTag\\W{0,6}($list)\\b',
    caseSensitive: false,
  ).firstMatch(text);
  if (m == null) throw const FormatException('No labelled surface');
  return SnowPost(
    source: name,
    link: link,
    checked: now,
    surface: _phrase(m[1]),
  );
}

SnowPost relaySnow(String body, DateTime now) {
  final j = jsonDecode(body) as Map;
  final r = j['snow_report'];
  if (r is! Map || r['current'] != true) throw const FormatException('No current report');
  final issued = DateTime.tryParse('${r['updated']}');
  if (issued == null) throw const FormatException('Undated');
  final snow = <String, double>{};
  for (final (key, label) in [
    ('new_24h_cm', '24'),
    ('new_72h_cm', '72'),
    ('new_7d_cm', '7d'),
    ('season_cm', 'season'),
  ]) {
    final v = _cmOf(r[key]);
    if (v != null) snow[label] = v;
  }
  return SnowPost(
    source: '${r['source']['name']} via status.live',
    link: '${r['source']['url']}',
    checked: now,
    issued: issued,
    snow: snow,
    depths: {
      if (r['depths'] is List)
        for (final d in r['depths'])
          if (_cmOf(d['cm']) != null) '${d['where']}': _cmOf(d['cm'])!,
    },
  );
}

SnowPost datedSnow(String slug, String body, DateTime now) {
  final c = (jsonDecode(body) as Map)['data']['conditions'] as Map;
  final issued = DateTime.tryParse('${c['reportDate']}');
  if (issued == null || issued.isAfter(now.add(const Duration(days: 1)))) {
    throw const FormatException('Undated');
  }
  final s = c['snow'] as Map;
  double? depth(String key) => s['depthUnit'] == 'inches' ? _inch(s[key]) : _cmOf(s[key]);
  final snow = <String, double>{}, depths = <String, double>{};
  for (final (key, label) in [('newSnow24h', '24'), ('newSnow48h', '48'), ('newSnow7d', '7d')]) {
    final v = depth(key);
    if (v != null) snow[label] = v;
  }
  for (final (key, label) in [('baseDepth', 'Base'), ('summitDepth', 'Summit')]) {
    final v = depth(key);
    if (v != null) depths[label] = v;
  }
  return SnowPost(
    source: 'iSkiUphill',
    link: 'https://iskiuphill.com/resorts/$slug',
    checked: now,
    issued: issued,
    surface: _phrase(s['condition'] as String?),
    snow: snow,
    depths: depths,
  );
}

/// One instrument near the mountain, with its own height, distance and time.
class StationReading {
  final String id, name, network;
  final double elevationM, km;
  final DateTime time;
  final double? tempC, windKmh, gustKmh, dirDeg, humidity, depthCm, dayChangeCm, waterCm;
  const StationReading({
    required this.id,
    required this.name,
    required this.network,
    required this.elevationM,
    required this.km,
    required this.time,
    this.tempC,
    this.windKmh,
    this.gustKmh,
    this.dirDeg,
    this.humidity,
    this.depthCm,
    this.dayChangeCm,
    this.waterCm,
  });
  bool fresh(DateTime now) =>
      !time.isAfter(now.add(const Duration(minutes: 10))) &&
      now.difference(time) < const Duration(hours: 3);
  bool onMountain(Region r) =>
      km <= 4 && elevationM >= r.low - 150 && elevationM <= r.high + 150;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'network': network,
    'el': elevationM,
    'km': km,
    'time': time.toIso8601String(),
    'v': [tempC, windKmh, gustKmh, dirDeg, humidity, depthCm, dayChangeCm, waterCm],
  };
  factory StationReading.read(Map j) {
    final v = [for (final x in j['v']) _n(x)];
    return StationReading(
      id: j['id'],
      name: j['name'],
      network: j['network'],
      elevationM: _n(j['el'])!,
      km: _n(j['km'])!,
      time: DateTime.parse(j['time']),
      tempC: v[0],
      windKmh: v[1],
      gustKmh: v[2],
      dirDeg: v[3],
      humidity: v[4],
      depthCm: v[5],
      dayChangeCm: v[6],
      waterCm: v[7],
    );
  }
}

double? _between(double? v, double lo, double hi) =>
    v == null || v < lo || v > hi ? null : v;
String _title(String n) => n != n.toUpperCase()
    ? n.trim()
    : n.trim().toLowerCase().replaceAllMapped(
        RegExp(r'(^|[\s\-(/])([a-z])'),
        (m) => '${m[1]}${m[2]!.toUpperCase()}',
      );

/// [spot] is [id, name, elevation m, distance km] from the bundled list.
StationReading nwsReading(List spot, String body) {
  final p = (jsonDecode(body) as Map)['properties'] as Map;
  double? v(String key) {
    final m = p[key];
    if (m is! Map || const {'X', 'B'}.contains(m['qualityControl'])) return null;
    final n = _n(m['value']);
    return n != null && '${m['unitCode']}'.endsWith('m_s-1') ? n * 3.6 : n;
  }

  final wind = _between(v('windSpeed'), 0, 400);
  final out = StationReading(
    id: '${spot[0]}',
    name: _title('${spot[1]}'),
    network: 'NWS',
    elevationM: _n(spot[2])!,
    km: _n(spot[3])!,
    time: DateTime.parse(p['timestamp']),
    tempC: _between(v('temperature'), -60, 50),
    windKmh: wind,
    gustKmh: _between(v('windGust'), wind ?? 0, 400),
    dirDeg: wind == null ? null : _between(v('windDirection'), 0, 360),
    humidity: _between(v('relativeHumidity'), 0, 100),
  );
  if (out.tempC == null && wind == null) throw const FormatException('No reading');
  return out;
}

StationReading canadaReading(List spot, String body) {
  final f = (jsonDecode(body) as Map)['features'] as List;
  if (f.isEmpty) throw const FormatException('No reading');
  final p = f.first['properties'] as Map;
  if (p['stn_nam-value'] != spot[0]) throw const FormatException('Wrong station');
  double? first(List<String> keys, {bool speed = false}) {
    for (final k in keys) {
      final v = _n(p[k]);
      if (v != null) return speed && p['$k-uom'] == 'm/s' ? v * 3.6 : v;
    }
    return null;
  }

  final wind = _between(
    first([
      'avg_wnd_spd_10m_pst10mts',
      'avg_wnd_spd_10m_pst2mts',
      'avg_wnd_spd_pst10mts',
      'avg_wnd_spd_10m_pst1hr',
    ], speed: true),
    0,
    400,
  );
  final out = StationReading(
    id: '${spot[0]}',
    name: _title('${spot[1]}'),
    network: '${p['data_pvdr-value'] ?? 'ECCC'}',
    elevationM: _n(spot[2])!,
    km: _n(spot[3])!,
    time: DateTime.parse(p['date_tm-value']),
    tempC: _between(_n(p['air_temp']), -60, 50),
    windKmh: wind,
    gustKmh: _between(
      first([
        'max_wnd_gst_spd_10m_pst10mts',
        'max_wnd_spd_10m_pst10mts',
        'max_wnd_spd_10m_pst1hr',
        'max_wnd_spd_pst1hr',
      ], speed: true),
      wind ?? 0,
      400,
    ),
    dirDeg: wind == null
        ? null
        : _between(
            first([
              'avg_wnd_dir_10m_pst10mts',
              'avg_wnd_dir_10m_pst2mts',
              'avg_wnd_dir_pst10mts',
              'avg_wnd_dir_10m_pst1hr',
            ]),
            0,
            360,
          ),
    humidity: _between(_n(p['rel_hum']), 0, 100),
    depthCm: _between(_n(p['snw_dpth']), 0, 1500),
  );
  if (out.tempC == null && wind == null) throw const FormatException('No reading');
  return out;
}

/// USDA SNOTEL pillow. Its clock is station standard time, spot[4] hours from UTC.
StationReading snotelReading(List spot, String body) {
  final list = jsonDecode(body) as List;
  if (list.isEmpty) throw const FormatException('No reading');
  final series = <String, Map<DateTime, double>>{};
  for (final d in list.first['data'] as List) {
    series['${d['stationElement']['elementCode']}'] = {
      for (final v in d['values'])
        if (_n(v['value']) != null)
          DateTime.parse('${(v['date'] as String).replaceFirst(' ', 'T')}:00Z')
              .subtract(Duration(minutes: (_n(spot[4])! * 60).round())): _n(v['value'])!,
    };
  }
  final depth = series['SNWD'] ?? {};
  if (depth.isEmpty) throw const FormatException('No depth');
  final time = depth.keys.reduce((a, b) => a.isAfter(b) ? a : b);
  final t = series['TOBS']?[time], w = series['WTEQ']?[time];
  final before = depth[time.subtract(const Duration(hours: 24))];
  final now = _between(depth[time], 0, 600);
  if (now == null) throw const FormatException('Bad depth');
  return StationReading(
    id: '${spot[0]}',
    name: _title('${spot[1]}'),
    network: 'SNOTEL',
    elevationM: _n(spot[2])!,
    km: _n(spot[3])!,
    time: time,
    tempC: t == null ? null : _between((t - 32) / 1.8, -60, 50),
    depthCm: now * _cm,
    dayChangeCm: before == null ? null : (now - before) * _cm,
    waterCm: w == null ? null : w * _cm,
  );
}

/// One local calendar day at one elevation, summed from the hourly forecast.
class ForecastDay {
  final DateTime day; // local midnight, UTC-flagged
  final List<HourConditions> hours;
  final bool complete;
  ForecastDay(this.day, this.hours) : complete = hours.length >= 23;
  Iterable<double> _of(double? Function(HourConditions) f) => hours.map(f).nonNulls;
  double? _max(Iterable<double> v) => v.isEmpty ? null : v.reduce((a, b) => a > b ? a : b);
  double? get snowCm {
    final v = _of((h) => h.snowfallCm);
    return !complete || v.length != hours.length ? null : v.fold<double>(0, (a, b) => a + b);
  }

  double? get highC => _max(_of((h) => h.tempC));
  double? get lowC {
    final v = _of((h) => h.tempC);
    return v.isEmpty ? null : v.reduce((a, b) => a < b ? a : b);
  }

  double? get gustKmh => _max(_of((h) => h.gustKmh ?? h.windKmh));
  double? get chance => _max(_of((h) => h.chancePct));
  HourConditions? get windiest => hours
      .where((h) => h.windKmh != null)
      .fold<HourConditions?>(null, (a, b) => a == null || b.windKmh! > a.windKmh! ? b : a);

  /// Daytime sky: precipitation wins, otherwise the noon hour.
  Sky get sky {
    final day = [for (int i = 0; i < hours.length; i++) if (i >= 7 && i <= 17) hours[i]];
    final wet = day.where((h) => h.sky.isPrecipitation).toList();
    if (wet.length >= 2) {
      wet.sort((a, b) => (b.precipMm ?? 0).compareTo(a.precipMm ?? 0));
      return wet.first.sky;
    }
    return hours[hours.length > 12 ? 12 : hours.length - 1].sky;
  }
}

List<ForecastDay> forecastDays(MountainForecast f, List<HourConditions> hours) {
  final out = <DateTime, List<HourConditions>>{};
  for (final h in hours) {
    final t = f.localTime(h.time);
    out.putIfAbsent(DateTime.utc(t.year, t.month, t.day), () => []).add(h);
  }
  return [for (final e in out.entries) ForecastDay(e.key, e.value)];
}

/// An estimate from the forecast model for ungroomed snow. It must always be
/// displayed as an estimate, apart from a posted snow type.
({String title, String why, double snowCm, double rainMm, double highC})? likelySnow(
  List<HourConditions> hours,
  int now,
) {
  if (now < 24 || now >= hours.length) return null;
  final day = hours.sublist(now - 23, now + 1);
  if (day.any((h) => h.tempC == null || h.snowfallCm == null || h.precipMm == null)) {
    return null;
  }
  double snow = 0, rain = 0, high = -99, wind = 0;
  for (final h in day) {
    snow += h.snowfallCm!;
    if (h.tempC! >= 1 && h.snowfallCm! < .05) rain += h.precipMm!;
    if (h.tempC! > high) high = h.tempC!;
    if ((h.windKmh ?? 0) > wind) wind = h.windKmh!;
  }
  final t = day.last.tempC!;
  final (title, why) = rain >= 1
      ? (t <= -1
            ? ('Refrozen or crusty', 'Rain in the last 24 hours, now below freezing')
            : ('Wet and heavy', 'Rain in the last 24 hours'))
      : snow >= 8
      ? (high > 0
            ? ('Heavy new snow', 'New snow with temperatures above freezing')
            : wind >= 45
            ? ('Wind-affected new snow', 'New snow with strong wind')
            : ('Soft, cold new snow', 'New snow that stayed below freezing'))
      : high >= 2
      ? (t <= -1
            ? ('Firm or refrozen', 'Thawed, now below freezing')
            : ('Softening', 'Above freezing with little new snow'))
      : snow >= 2.5
      ? ('A little new over packed snow', 'Light snow, mostly below freezing')
      : ('Packed or skied out', 'Little new snow in the last 24 hours');
  return (title: title, why: why, snowCm: snow, rainMm: rain, highC: high);
}

/// Plain meaning of common posted terms.
String surfaceMeaning(String posted) {
  final s = posted.toLowerCase();
  if (RegExp(r'(^|[^d] ?)powder\W+packed powder').hasMatch(s)) {
    return 'Some fresh snow, some already packed by grooming or traffic.';
  }
  if (s.contains('powder') && s.contains('groomed') && !s.contains('packed')) {
    return 'Fresh snow on ungroomed terrain, machine-smoothed snow on groomed runs.';
  }
  for (final (word, text) in const [
    ('packed powder', 'New snow pressed smooth by grooming or traffic.'),
    ('frozen granular', 'Hard, refrozen grains. Fast and loud underfoot.'),
    ('loose granular', 'Loose, sugar-like grains, often after thaw and regrooming.'),
    ('wet granular', 'Soaked, heavy grains.'),
    ('corn', 'Melt-freeze grains that soften in the sun.'),
    ('spring', 'Changes through the day: firm early, soft later.'),
    ('powder', 'Fresh snow that has not been packed down.'),
    ('wet', 'Heavy snow with a high water content.'),
    ('hard', 'Very firm snow. Edges matter.'),
    ('ic', 'Slick, hard snow. Edges matter.'),
    ('crust', 'A firm layer over softer snow.'),
    ('wind', 'Surface moved or packed by wind.'),
    ('variable', 'Several surfaces, changing around the mountain.'),
    ('early season', 'Limited cover. Expect obstacles and restricted terrain.'),
    ('low snow', 'Thin cover. Expect restricted terrain.'),
    ('groomed', 'Machine-smoothed snow on groomed runs.'),
    ('man made', 'Snowmaking makes up much of the surface.'),
    ('machine made', 'Snowmaking makes up much of the surface.'),
    ('manmade', 'Snowmaking makes up much of the surface.'),
  ]) {
    if (word == 'ic' ? RegExp(r'\b(icy|ice)\b').hasMatch(s) : s.contains(word)) return text;
  }
  return '';
}
