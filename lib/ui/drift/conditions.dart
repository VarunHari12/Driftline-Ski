import '../../services/local_only.dart';
// Driftline, GPL-3.0. Opened by the rider; one selected mountain at a time.
import 'status.dart';

import 'dart:convert';

import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/drift.dart';
import '../../core/mountain_report.dart';
import '../../core/weather.dart';
import '../../services/mountain_weather.dart';
import 'scene.dart';
import '../app_scope.dart';

String bakerOps(String body) {
  String? get(String pattern, String s) => RegExp(
    pattern,
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(s)?.group(1)?.trim();
  final day = get(r'conditions-update_ops_show_date[^>]*>([^<]+)', body);
  final issued = get(r'conditions-reportdate[^>]*>([^<]+)', body);
  final stamp = get(r'Last Updated\s*</span>\s*([^<]+)', body);
  if (day == null || issued == null || stamp == null) {
    throw const FormatException('Missing report date');
  }
  final rows = <String, String>{};
  for (final match in RegExp(
    r'<tr\b[^>]*>(.*?)</tr>',
    dotAll: true,
  ).allMatches(body)) {
    final row = match[1]!;
    final num = get(r'chair-num[^>]*>([1-8])<', row);
    final status = get(r'sr-only[^>]*>([^<]+)', row);
    final hours = get(r'lifts-lifts_\d+_hours[^>]*>([^<]+)', row);
    if (num == null || status == null) continue;
    if (rows.containsKey(num)) throw const FormatException('Ambiguous status');
    rows[num] = 'Chair $num    ${status.toUpperCase()}    ${hours ?? ''}';
  }
  if (rows.length != 8) throw const FormatException('Incomplete report');
  // These are publisher fields, not estimates from the forecast model. Do
  // not substitute zero if a sensor, measurement or unit is absent.
  String? field(String key) =>
      get('conditions-stat_$key unit-i[^>]*>([^<]+)', body);
  final obs = <String>[];
  for (final (key, label) in [
    ('snow_12', 'New'),
    ('snow_24', '24 hr'),
    ('snow_48', '48 hr'),
  ]) {
    final v = field(key);
    if (v != null && RegExp(r'^[0-9.]+$').hasMatch(v)) obs.add('$label $v″');
  }
  final reported = <String>['RESORT REPORT  /  $issued · $stamp PT'];
  if (obs.isNotEmpty) reported.add(obs.join('   ·   '));
  for (final (key, name) in [('hm', 'Heather Meadows'), ('pan', 'Pan Dome')]) {
    final t = field('temp_$key'), depth = field('base_$key');
    if (t != null &&
        depth != null &&
        num.tryParse(t) != null &&
        num.tryParse(depth) != null) {
      reported.add('$name   $t°F   ·   $depth″ base');
    }
  }
  for (final (key, label) in [
    ('weather', 'Sky'),
    ('wind', 'Wind'),
    ('slopes', 'Surface'),
  ]) {
    final v = get('conditions-conditions_$key [^>]*>([^<]+)', body);
    if (v != null && v.isNotEmpty && v.length < 100) reported.add('$label: $v');
  }
  return '${reported.join('\n')}\n\nANTICIPATED  /  $day\n${rows.values.join('\n')}\n\nPublished plan only. Check signs and staff, especially before descending toward Chair 7.';
}

// Only show individual statuses published by these sources. Never infer
// that a missing chair is open or feed this text into route selection.
String operations(Region r, String body) {
  if (r.id == 0) return bakerOps(body);
  final rows = <String, String>{};
  void add(String? name, String? status) {
    if (name == null || status == null || name.isEmpty || status.isEmpty) {
      return;
    }
    if (rows.containsKey(name) && rows[name] != status) {
      throw const FormatException();
    }
    rows[name] = status;
  }

  if (r.id == 1) {
    final data = jsonDecode(body) as List;
    for (final item in data) {
      final date = DateTime.tryParse(item['UpdateDate'] ?? '');
      final String? st = item['Status'];
      if (st == null) continue;
      add(
        item['Name'],
        date == null
            ? st
            : '$st · ${DateFormat('MMM d HH:mm').format(date.toLocal())}',
      );
    }
    if (!rows.containsKey('Mt. Rainier Gondola')) throw const FormatException();
  } else if (r.id == 2) {
    final p = body.lastIndexOf('"Lifts":[{"Id"');
    if (p < 0) throw const FormatException();
    final from = body.indexOf('[', p), to = body.indexOf(']', from);
    for (final x in jsonDecode(body.substring(from, to + 1)) as List) {
      if (x['Status'] is String) add(x['Name'], x['Status']);
    }
    if (!rows.containsKey('Brooks Express')) throw const FormatException();
  } else if (r.id == 4) {
    for (final m in RegExp(
      r'<tr\b[^>]*>(.*?)</tr>',
      dotAll: true,
    ).allMatches(body)) {
      final cells = RegExp(r'<td\b[^>]*>(.*?)</td>', dotAll: true)
          .allMatches(m[1]!)
          .map((v) => v[1]!.replaceAll(RegExp('<[^>]*>'), '').trim())
          .toList();
      if (cells.length == 5 &&
          RegExp(
            r'^(open|closed|hold|scheduled|delayed)$',
            caseSensitive: false,
          ).hasMatch(cells[1])) {
        add(cells[0], cells[1]);
      }
    }
    if (!rows.containsKey('Great White Express')) throw const FormatException();
  }
  if (rows.length < 3) throw const FormatException();
  return '${r.id == 1 ? 'MTNPOWDER  /  UPDATE TIMES LOCAL' : 'RESORT WEBSITE  /  AGE UNKNOWN'}\n${rows.entries.map((e) => '${e.key}   ·   ${e.value}').join('\n')}\n\nSnapshot only. May be stale or incomplete.';
}

const _card = Color(0xff122840), _line = Color(0x1fffffff);

(IconData, Color) weatherGlyph(WeatherIcon icon) => switch (icon) {
  WeatherIcon.clearDay => (Icons.wb_sunny, sun),
  WeatherIcon.clearNight => (Icons.nightlight_round, const Color(0xffb9cdf5)),
  WeatherIcon.partlyCloudyDay ||
  WeatherIcon.partlyCloudyNight ||
  WeatherIcon.cloudy => (Icons.cloud, const Color(0xffc9d8e6)),
  WeatherIcon.fog => (Icons.foggy, muted),
  WeatherIcon.drizzle || WeatherIcon.sleet => (Icons.grain, const Color(0xff8fc7ff)),
  WeatherIcon.rain => (Icons.water_drop, const Color(0xff6cb6ff)),
  WeatherIcon.snow => (Icons.cloudy_snowing, Colors.white),
  WeatherIcon.heavySnow => (Icons.snowing, Colors.white),
  WeatherIcon.thunder => (Icons.thunderstorm, sun),
  WeatherIcon.unknown => (Icons.remove, muted),
};

/// Points where the wind is blowing to; the label names where it comes from.
class WindArrow extends StatelessWidget {
  final double? from;
  final double size;
  final Color color;
  const WindArrow(this.from, {super.key, this.size = 18, this.color = ice});
  @override
  Widget build(BuildContext context) => from == null
      ? SizedBox(width: size, height: size)
      : Transform.rotate(
          angle: (from! + 180) * math.pi / 180,
          child: Icon(Icons.navigation, size: size, color: color),
        );
}

class _Dial extends CustomPainter {
  final double? from;
  const _Dial(this.from);
  @override
  void paint(Canvas c, Size s) {
    final m = s.center(Offset.zero), r = s.shortestSide / 2 - 9;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = const Color(0x55a3b8cc);
    c.drawCircle(m, r, p);
    for (int i = 0; i < 24; i++) {
      final a = i * math.pi / 12, d = Offset(math.sin(a), -math.cos(a));
      c.drawLine(m + d * (r - (i % 6 == 0 ? 7 : 3)), m + d * r, p);
    }
    for (final (i, n) in ['N', 'E', 'S', 'W'].indexed) {
      final t = TextPainter(
        text: TextSpan(
          text: n,
          style: const TextStyle(
            fontFamily: 'Roboto',
            color: muted,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final a = i * math.pi / 2;
      t.paint(
        c,
        m + Offset(math.sin(a), -math.cos(a)) * (r - 16) - Offset(t.width / 2, t.height / 2),
      );
    }
    if (from == null) return;
    c.save();
    c.translate(m.dx, m.dy);
    c.rotate((from! + 180) * math.pi / 180);
    c.drawPath(
      Path()
        ..moveTo(0, -r + 1)
        ..lineTo(9, -r + 19)
        ..lineTo(0, -r + 14)
        ..lineTo(-9, -r + 19)
        ..close(),
      Paint()..color = ice,
    );
    c.drawLine(
      Offset(0, r - 4),
      Offset(0, r - 13),
      Paint()
        ..color = ice
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_Dial old) => old.from != from;
}

class Conditions extends StatefulWidget {
  final Region area;

  /// Fixed service for tests and previews.
  final MountainWeather? service;
  const Conditions(this.area, {super.key, this.service});
  @override
  State<Conditions> createState() => _ConditionsState();
}

class _ConditionsState extends State<Conditions> {
  late final MountainWeather wx = widget.service ?? MountainWeather(widget.area);
  WeatherUnits u = const WeatherUnits.imperial();

  /// null picks the on-mountain station when there is one.
  int? pick;
  bool auto = true;
  bool summit = true, lifts = false;
  String liftText = '', liftError = '';
  Region get area => widget.area;
  DateTime get now => wx.now();

  @override
  void initState() {
    super.initState();
    wx.addListener(changed);
    // The Settings switch stops automatic requests; Refresh still works.
    auto =
        context
            .getInheritedWidgetOfExactType<AppScope>()
            ?.app
            .settings
            .weatherEnabled ??
        true;
    wx.open(auto: auto);
    _units();
  }

  @override
  void dispose() {
    wx.removeListener(changed);
    if (widget.service == null) wx.dispose();
    super.dispose();
  }

  void changed() {
    if (mounted) setState(() {});
  }

  Future<void> _units() async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('drift.wx.metric') == true && mounted) {
      setState(() => u = const WeatherUnits.metric());
    }
  }

  Future<void> flip() async {
    setState(
      () => u = u.imperial ? const WeatherUnits.metric() : const WeatherUnits.imperial(),
    );
    (await SharedPreferences.getInstance()).setBool('drift.wx.metric', !u.imperial);
  }

  Future<void> go(String url) async {
    bool ok = false;
    try {
      ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Open $url')));
    }
  }

  // ---- words
  String snow(double cm) {
    final v = u.imperial ? cm / 2.54 : cm;
    if (v > 0 && v < .1) return '<0.1${unit(true)}';
    final near = (v - v.round()).abs() < .06;
    return '${v >= 10 || near ? v.round() : v.toStringAsFixed(1)}${unit(true)}';
  }

  String unit(bool tight) => u.imperial ? (tight ? '″' : ' in') : ' cm';
  String height(double m) => '${u.elevation(m)} ${u.heightUnit}';
  String far(double km) => u.imperial
      ? '${(km / 1.609344).toStringAsFixed(1)} mi away'
      : '${km.toStringAsFixed(1)} km away';
  String age(DateTime t) {
    final d = now.difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 48) return '${d.inHours} h ago';
    return '${d.inDays} days ago';
  }

  String stamp(DateTime t) => DateFormat('MMM d, h:mm a').format(t.toLocal());

  // ---- pieces
  Widget card(List<Widget> children, {Color? edge, Key? key}) => Container(
    key: key,
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: edge ?? _line),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
  );
  Widget heading(String text, [Widget? tag]) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        ?tag,
      ],
    ),
  );
  Widget tag(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .15),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w800),
    ),
  );
  Widget small(String text, [Color color = muted]) => Text(
    text,
    style: TextStyle(color: color, fontSize: 12.5, height: 1.35),
  );
  Widget tile(String value, String label, {Color color = Colors.white}) => Container(
    constraints: const BoxConstraints(minWidth: 74),
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
    decoration: BoxDecoration(
      color: const Color(0xff1a344f),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(color: color, fontSize: 19, fontWeight: FontWeight.w800),
        ),
        Text(label, style: const TextStyle(color: muted, fontSize: 12)),
      ],
    ),
  );

  Widget current() {
    final f = wx.forecast, i = f?.indexAt(now), local = wx.local;
    final modeled = f == null || i == null ? null : (summit ? f.top : f.base)[i];
    final measured = pick == null ? local != null : pick == 0 && local != null;
    if (!measured && modeled == null) {
      return card([
        heading('Current weather'),
        Text(
          wx.busy || !wx.ready
              ? 'Loading…'
              : auto
              ? 'No current weather saved.'
              : 'No current weather saved.',
          style: const TextStyle(color: muted),
        ),
      ]);
    }
    // Many snow stations have no wind sensor; the model fills in, labeled.
    final windy = measured && local.windKmh != null;
    final temp = measured ? local.tempC : modeled!.tempC,
        wind = windy ? local.windKmh : modeled?.windKmh,
        gust = windy ? local.gustKmh : modeled?.gustKmh,
        dir = windy ? local.dirDeg : modeled?.windDirDeg,
        damp = measured ? local.humidity : modeled!.humidityPct;
    final calm = wind != null && wind < 1;
    final ridge = i == null ? null : f!.top[i].windKmh;
    final feels = temp == null || wind == null ? null : windChillC(temp, wind);
    final sky = modeled?.sky;
    final (glyph, tint) = weatherGlyph(sky?.icon ?? WeatherIcon.unknown);
    return card([
      heading(
        'Current weather',
        measured ? tag('MEASURED', ice) : tag('MODEL', const Color(0xff9ec9ff)),
      ),
      Wrap(
        spacing: 7,
        children: [
          if (local != null) chip('On mountain', measured, () => pick = 0),
          chip('Summit', !measured && summit, () {
            pick = 1;
            summit = true;
          }),
          chip('Base', !measured && !summit, () {
            pick = 1;
            summit = false;
          }),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      Text(
                        u.temp(temp),
                        style: const TextStyle(
                          fontSize: 58,
                          height: 1.05,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (sky != null) Icon(glyph, color: tint, size: 40),
                    ],
                  ),
                ),
                if (sky != null)
                  Text(
                    measured ? '${sky.word} (model)' : sky.word,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                if (feels != null)
                  Text(
                    'Feels like ${u.temp(feels)}',
                    style: const TextStyle(color: muted),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 128,
            height: 128,
            child: Semantics(
              label: 'Wind ${u.spokenWind(wind, dir)}',
              child: CustomPaint(
                painter: _Dial(calm ? null : dir),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        u.wind(wind),
                        style: const TextStyle(
                          fontSize: 26,
                          height: 1,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        wind == null
                            ? 'no wind data'
                            : calm
                            ? 'calm'
                            : '${u.windUnit} ${u.compass(dir)}',
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (gust != null) tile('${u.wind(gust)} ${u.windUnit}', 'Gusts', color: gust >= 65 ? sun : Colors.white),
          if (damp != null) tile(u.percent(damp), 'Humidity'),
          if (!measured && modeled!.cloudPct != null) tile(u.percent(modeled.cloudPct), 'Cloud'),
          if (modeled?.visibilityM != null) tile(u.visibility(modeled!.visibilityM), 'Visibility'),
          if (f?.freezingLevelAt(i ?? -1) case final double z)
            tile('${u.height(z)} ${u.heightUnit}', 'Freezing level'),
        ],
      ),
      const SizedBox(height: 10),
      if (windy && calm && (ridge ?? 0) >= 20)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: small(
            'This sensor reads calm, but the model has ${u.wind(ridge)} ${u.windUnit} at summit height. It may be sheltered or iced.',
            sun,
          ),
        ),
      small(
        measured
            ? '${local.name} · ${height(local.elevationM)} · ${age(local.time)} · ${local.network}${windy || wind == null ? '' : '. No wind sensor there: wind is the ${summit ? 'summit' : 'base'} model.'}'
            : 'Open-Meteo at ${height(summit ? f!.place.topElevationM : f!.place.baseElevationM)}. ${summit ? 'Ridge wind from the free air at summit height.' : 'Not a station reading.'}',
      ),
    ]);
  }

  Widget chip(String text, bool on, VoidCallback tap) => ChoiceChip(
    label: Text(text),
    selected: on,
    showCheckmark: false,
    selectedColor: ice,
    visualDensity: VisualDensity.compact,
    labelStyle: TextStyle(color: on ? ink : Colors.white, fontWeight: FontWeight.w600),
    onSelected: (_) => setState(tap),
  );

  static const _periods = [
    ('new', 'New'),
    ('12', '12 hr'),
    ('24', '24 hr'),
    ('48', '48 hr'),
    ('72', '3 days'),
    ('7d', '7 days'),
    ('season', 'Season'),
  ];
  String credit(SnowPost p) => p.issued == null
      ? '${p.source} · no time on the page · read ${age(p.checked)}'
      : '${p.source} · ${_when(p.issued!)} · ${age(p.issued!)}';

  /// Some sources give a date without a time.
  String _when(DateTime t) {
    final z = t.toUtc();
    return z.hour + z.minute + z.second + z.millisecond == 0
        ? DateFormat('MMM d').format(z)
        : stamp(t);
  }

  Widget posted() {
    final type = wx.typed, sum = wx.totals;
    final old = type?.old(now) ?? false, stale = sum?.old(now) ?? false;
    return card(key: const ValueKey('posted'), [
      heading(
        'Resort snow report',
        type == null && sum == null
            ? null
            : (type == null || old) && (sum == null || stale)
            ? tag('OLD REPORT', sun)
            : tag('POSTED', ice),
      ),
      if (type != null) ...[
        Text(old ? 'LAST POSTED SNOW TYPE' : 'SNOW TYPE', style: const TextStyle(color: muted, fontSize: 11.5, letterSpacing: 1.1, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(
          type.surface,
          style: TextStyle(
            fontSize: 25,
            height: 1.2,
            fontWeight: FontWeight.w800,
            color: old ? sun : ice,
          ),
        ),
        if (surfaceMeaning(type.surface) case final t when t.isNotEmpty) small(t),
        const SizedBox(height: 4),
        small(credit(type), old ? sun : muted),
      ] else
        Text(
          !wx.ready || wx.busy
              ? 'Checking for a posted snow type…'
              : 'No posted snow type the app can read for this mountain.',
          style: const TextStyle(color: muted),
        ),
      if (sum != null) ...[
        const SizedBox(height: 13),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (key, name) in _periods)
              if (sum.snow[key] case final double v)
                tile(snow(v), name, color: v > 0 && key != 'season' ? ice : Colors.white),
          ],
        ),
        if (sum.depths.isNotEmpty) ...[
          const SizedBox(height: 11),
          for (final e in sum.depths.entries)
            line(
              e.key == 'Base' ? 'Base depth' : '${e.key} depth',
              snow(e.value),
              sum.temps[e.key] == null ? null : u.temp(sum.temps[e.key]),
            ),
        ],
        if ((type?.sky ?? sum.sky).isNotEmpty) line('Sky', type?.sky ?? sum.sky),
        if ((type?.wind ?? sum.wind).isNotEmpty) line('Wind', type?.wind ?? sum.wind),
        if (sum != type) ...[
          const SizedBox(height: 6),
          small('Amounts: ${credit(sum)}', stale ? sun : muted),
        ],
      ],
      if (wx.failed.contains('report'))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: small('Could not reach the report. Anything shown is from an earlier check.', sun),
        ),
      const SizedBox(height: 6),
      TextButton.icon(
        style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: ice),
        onPressed: () => go(type?.link ?? sum?.link ?? area.url),
        icon: const Icon(Icons.open_in_new, size: 17),
        label: Text(
          type == null && sum == null && area.url.contains('openskimap.org')
              ? 'View OpenSkiMap'
              : 'Open the report',
        ),
      ),
    ]);
  }

  Widget line(String a, String b, [String? c]) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text(a, style: const TextStyle(color: muted))),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            c == null ? b : '$b · $c',
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  Widget guess() {
    final f = wx.forecast, i = f?.indexAt(now);
    if (f == null || i == null) return const SizedBox();
    final g = likelySnow(summit ? f.top : f.base, i);
    if (g == null) return const SizedBox();
    return card([
      heading('Likely off-piste snow', tag('ESTIMATE', const Color(0xffc9b5ff))),
      Text(g.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const SizedBox(height: 3),
      small(
        '${g.why}. Model, past 24 h at the ${summit ? 'summit' : 'base'}: ${snow(g.snowCm)} snow, high ${u.temp(g.highC)}. The resort did not post this. It is not an avalanche assessment.',
      ),
    ]);
  }

  List<HourConditions> get _hours => summit ? wx.forecast!.top : wx.forecast!.base;
  Widget level() => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      chip('Summit', summit, () => summit = true),
      chip('Base', !summit, () => summit = false),
    ],
  );

  Widget hourly() {
    final f = wx.forecast!, start = f.indexAt(now);
    if (start == null) return const SizedBox();
    final list = _hours.sublist(start, math.min(start + 36, _hours.length));
    return card([
      heading('Next 36 hours', level()),
      SizedBox(
        height: 158,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          itemCount: list.length,
          itemExtent: 62,
          itemBuilder: (_, i) {
            final h = list[i], t = f.localTime(h.time);
            final (glyph, tint) = weatherGlyph(h.sky.icon);
            final fresh = h.snowfallCm ?? 0;
            return Semantics(
              label:
                  '${DateFormat('EEE h a').format(t)}, ${h.sky.word}, ${u.spokenTemp(h.tempC)}, wind ${u.spokenWind(h.windKmh, h.windDirDeg)}',
              excludeSemantics: true,
              child: Column(
                children: [
                  Text(
                    i == 0 ? 'Now' : DateFormat('h a').format(t),
                    style: TextStyle(
                      color: i == 0 ? ice : muted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    i == 0 || t.hour == 0 ? DateFormat('EEE').format(t) : '',
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
                  const SizedBox(height: 3),
                  Icon(glyph, color: tint, size: 25),
                  const SizedBox(height: 4),
                  Text(
                    u.temp(h.tempC),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    fresh < .1 ? '' : snow(fresh),
                    style: const TextStyle(color: ice, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      WindArrow(h.windDirDeg, size: 14, color: (h.gustKmh ?? h.windKmh ?? 0) >= 65 ? sun : muted),
                      const SizedBox(width: 2),
                      Text(u.wind(h.windKmh), style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                  Text(
                    h.gustKmh == null ? '' : 'G${u.wind(h.gustKmh)}',
                    style: TextStyle(
                      color: (h.gustKmh ?? 0) >= 65 ? sun : muted,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      small('Wind in ${u.windUnit}. Arrows point downwind; G is the gust.'),
    ]);
  }

  Widget week() {
    final f = wx.forecast!, t = f.localTime(now);
    final today = DateTime.utc(t.year, t.month, t.day);
    final all = forecastDays(f, _hours).where((d) => d.hours.length > 6).toList();
    double most = 5;
    for (final d in all) {
      most = math.max(most, d.snowCm ?? 0);
    }
    final coming = all.where((d) => !d.day.isBefore(today));
    final sum = coming.fold<double>(0, (a, d) => a + (d.snowCm ?? 0));
    return card([
      heading('Snow outlook', level()),
      Text.rich(
        TextSpan(
          text: snow(sum),
          style: const TextStyle(color: ice, fontSize: 27, fontWeight: FontWeight.w800),
          children: [
            TextSpan(
              text: '  forecast through ${DateFormat('EEE').format(coming.isEmpty ? today : coming.last.day)}',
              style: const TextStyle(color: muted, fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      for (final d in all) dayRow(d, today, most),
      small(
        'Bars show snow from midnight to midnight at the mountain. Past days are model totals too, not measurements.',
      ),
    ]);
  }

  Widget dayRow(ForecastDay d, DateTime today, double most) {
    final past = d.day.isBefore(today);
    final (glyph, tint) = weatherGlyph(d.sky.icon);
    final w = d.windiest, cm = d.snowCm;
    return Opacity(
      opacity: past ? .55 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Text(
                d.day == today ? 'Today' : DateFormat('EEE d').format(d.day),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: TextStyle(
                  fontSize: 13,
                  color: d.day == today ? ice : Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Icon(glyph, color: tint, size: 21),
            const SizedBox(width: 9),
            Expanded(
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 24,
                    decoration: BoxDecoration(
                      color: const Color(0xff1a344f),
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  if (cm != null && cm > 0)
                    FractionallySizedBox(
                      widthFactor: (cm / most).clamp(.03, 1),
                      child: Container(
                        height: 24,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xff2f7f9e), Color(0xff43b9b9)],
                          ),
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      cm == null ? '–' : snow(cm),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 68,
              child: Text.rich(
                TextSpan(
                  text: u.temp(d.highC),
                  children: [
                    TextSpan(text: ' ${u.temp(d.lowC)}', style: const TextStyle(color: muted)),
                  ],
                ),
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            WindArrow(
              w?.windDirDeg,
              size: 14,
              color: (d.gustKmh ?? 0) >= 65 ? sun : muted,
            ),
            SizedBox(
              width: 25,
              child: Text(
                u.wind(d.gustKmh),
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 13,
                  color: (d.gustKmh ?? 0) >= 65 ? sun : Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget sensors() {
    if (wx.stations.isEmpty) return const SizedBox();
    return card([
      heading('Stations nearby', tag('MEASURED', ice)),
      for (final (i, s) in wx.stations.indexed) ...[
        if (i > 0) const Divider(color: _line, height: 20),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  small('${height(s.elevationM)} · ${far(s.km)} · ${s.network}'),
                  small(
                    '${stamp(s.time)}${s.fresh(now) ? '' : ' · OLD READING'}',
                    s.fresh(now) ? muted : sun,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (s.tempC != null)
                  Text(
                    u.temp(s.tempC),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                if (s.windKmh != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (s.windKmh! >= 1) WindArrow(s.dirDeg, size: 13),
                      Text(
                        ' ${u.wind(s.windKmh)} ${u.windUnit}${s.gustKmh == null ? '' : ', G${u.wind(s.gustKmh)}'}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                if (s.depthCm != null)
                  Text(
                    '${snow(s.depthCm!)} deep',
                    style: const TextStyle(color: ice, fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                if (s.dayChangeCm case final double c)
                  small('${c > 0 ? '+' : c < 0 ? '−' : ''}${snow(c.abs())} in 24 h'),
              ],
            ),
          ],
        ),
      ],
      const SizedBox(height: 10),
      small(
        'Heights and exposure differ from the runs. Depth change includes settling, so it is not snowfall.',
      ),
    ]);
  }

  /// White Pass publishes lifts in a format the status board does not cover.
  Future<void> liftReport() async {
    setState(() {
      lifts = true;
      liftError = '';
    });
    try {
      final res = await http.get(Uri.parse(area.url)).timeout(const Duration(seconds: 14));
      if (res.statusCode != 200) throw const FormatException();
      liftText = operations(area, res.body);
    } catch (_) {
      liftError = 'Could not read the lift report.';
    }
    if (mounted) setState(() => lifts = false);
  }

  @override
  Widget build(BuildContext context) {
    final f = wx.forecast, at = wx.forecastAt;
    final late = at == null || now.difference(at) > const Duration(hours: 6);
    return Scaffold(
      backgroundColor: ink,
      appBar: AppBar(
        backgroundColor: ink,
        title: Text(area.name),
        actions: [
          TextButton(
            onPressed: flip,
            child: Text(
              u.imperial ? '°F · in' : '°C · cm',
              style: const TextStyle(color: ice, fontWeight: FontWeight.w700),
            ),
          ),
          if(!LocalOnly.active)IconButton(
            tooltip: 'Refresh weather',
            onPressed: wx.busy ? null : wx.refresh,
            icon: wx.busy
                ? const SizedBox(
                    width: 19,
                    height: 19,
                    child: CircularProgressIndicator(strokeWidth: 2, color: ice),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: wx.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 30),
          children: [
            if(LocalOnly.active)small('OFFLINE  ·  Saved reports only. No live weather, lift or avalanche updates.',sun),
            if (wx.ready && !wx.busy && wx.failed.contains('forecast'))
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: small(
                  f == null
                      ? 'Weather could not be downloaded. Check your signal and refresh.'
                      : 'Update failed. Showing the forecast saved ${stamp(at!)}.',
                  sun,
                ),
              ),
            current(),
            posted(),
            guess(),
            if (f != null) ...[
              if (f.covers(now)) hourly(),
              week(),
            ],
            sensors(),
            Material(
              color: _card,
              borderRadius: BorderRadius.circular(20),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                leading: const Icon(Icons.sensors, color: ice),
                title: const Text('Lifts, terrain & avalanche'),
                subtitle: const Text('Open status, gates and official bulletins'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showStatus(context, area),
              ),
            ),
            if (area.id == 4) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: LocalOnly.active || lifts ? null : liftReport,
                child: Text(LocalOnly.active?'Lift updates unavailable':'Refresh lift report'),
              ),
              if (liftError.isNotEmpty) small(liftError, sun),
              if (liftText.isNotEmpty) small(liftText, Colors.white),
            ],
            const SizedBox(height: 14),
            if (at != null)
              small(
                'Forecast downloaded ${stamp(at)}${late ? ' · OLD' : ''}. Saved for offline use.',
                late ? sun : muted,
              ),
            Row(
              children: [
                Expanded(
                  child: small(
                    'Forecast by Open-Meteo (CC BY 4.0). Stations: NWS, USDA NRCS, Environment Canada and partners.',
                  ),
                ),
                IconButton(
                  tooltip: 'Open-Meteo',
                  onPressed: () => go('https://open-meteo.com/'),
                  icon: const Icon(Icons.info_outline, color: muted, size: 20),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
