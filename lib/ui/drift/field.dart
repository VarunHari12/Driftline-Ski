import '../../services/local_only.dart';
// Driftline 2026-12 • GPL-3.0
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../core/format.dart';
import '../../core/track_point.dart';
import '../../core/drift.dart';
import '../widgets.dart';
import 'scene.dart';

const _weather = 'drift.baker.forecast.v1';
String summary(String body) {
  final d = jsonDecode(body)['daily'];
  return [
    for (int i = 0; i < (d['time'] as List).length; i++)
      '${DateFormat('EEE d').format(DateTime.parse(d['time'][i]))}   •   ${d['snowfall_sum'][i] ?? '–'}″ snow   •   ${d['temperature_2m_max'][i] ?? '–'}°F\nGusts ${d['wind_gusts_10m_max'][i] ?? '–'} mph   ·   Low ${d['temperature_2m_min'][i] ?? '–'}°F',
  ].join('\n\n');
}

class FieldBook extends StatefulWidget {
  final int day;
  final TrackPoint? fix;
  final bool baker;
  const FieldBook({
    super.key,
    required this.day,
    required this.fix,
    required this.baker,
  });
  @override
  State<FieldBook> createState() => _FieldBookState();
}

class _FieldBookState extends State<FieldBook> {
  final note = TextEditingController();
  SharedPreferences? prefs;
  String get key => 'drift.${widget.day}';
  String snow = '', sky = '', forecast = '', stamp = '';
  bool busy = false, failed = false;
  int stars = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    prefs = p;
    note.text = p.getString('$key.note') ?? '';
    snow = p.getString('$key.snow') ?? '';
    sky = p.getString('$key.sky') ?? '';
    stars = p.getInt('$key.stars') ?? 0;
    forecast = p.getString(_weather) ?? '';
    stamp = p.getString('$_weather.time') ?? '';
    setState(() {});
  }

  Future<void> refresh() async {
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final u = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '48.8555',
        'longitude': '-121.665',
        'elevation': '1400',
        'timezone': 'America/Los_Angeles',
        'daily': 'snowfall_sum,temperature_2m_max,temperature_2m_min,wind_gusts_10m_max',
        'forecast_days': '4',
        'temperature_unit': 'fahrenheit',
        'precipitation_unit': 'inch',
        'wind_speed_unit': 'mph',
      });
      final r = await http.get(u).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) throw const FormatException();
      forecast = summary(r.body);
      stamp = DateFormat('MMM d, y • h:mm a').format(DateTime.now());
      await prefs!.setString(_weather, forecast);
      await prefs!.setString('$_weather.time', stamp);
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> save() async {
    final p = prefs!;
    await p.setString('$key.snow', snow);
    await p.setString('$key.sky', sky);
    await p.setInt('$key.stars', stars);
    await p.setString('$key.note', note.text.trim());
    if (mounted) {
      showSnack(context, 'Journal saved on this phone');
      Navigator.pop(context);
    }
  }

  Future<void> open(String url) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (mounted) showSnack(context, 'Could not open $url');
  }

  Widget link(IconData i, String title, String url) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(i, color: ice),
    title: Text(title),
    trailing: const Icon(Icons.north_east, size: 17),
    onTap: () => open(url),
  );
  Widget choices(
    List<String> values,
    String value,
    ValueChanged<String> change,
  ) => Wrap(
    spacing: 6,
    children: [
      for (final s in values)
        ChoiceChip(
          label: Text(s),
          selected: s == value,
          onSelected: (b) => setState(() => change(b ? s : '')),
        ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final f = widget.fix;
    final where = f == null
        ? ''
        : '${f.lat.toStringAsFixed(6)}, ${f.lon.toStringAsFixed(6)}';
    return Scaffold(
      appBar: AppBar(title: const Text('Field book')),
      body: prefs == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 48),
              children: [
                if (f != null) ...[
                  const Text(
                    'SELECTED TRACK POINT  /  NOT LIVE',
                    style: TextStyle(color: sun, fontSize: 12),
                  ),
                  Text(
                    where,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${DateFormat('MMM d • HH:mm:ss').format(f.time.toLocal())}   ·   ${ft(f.alt)}   ·   ${f.accuracy < 0 ? 'Accuracy unknown' : '±${ft(f.accuracy)}'}',
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(
                          text: '$where • recorded ${f.time.toIso8601String()}',
                        ),
                      );
                      if (context.mounted) {
                        showSnack(context, 'Copied with timestamp');
                      }
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy point and time'),
                  ),
                  const Divider(),
                ],
                if (widget.baker) ...[
                  const Text(
                    'MT. BAKER   /   4,593 FT',
                    style: TextStyle(
                      fontSize: 13,
                      color: ice,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (forecast.isNotEmpty) ...[
                    Text(
                      forecast,
                      style: const TextStyle(
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Downloaded $stamp (phone time) • not issue time',
                      style: const TextStyle(color: sun),
                    ),
                  ],
                  const Text(
                    'Open-Meteo • 4,593 ft. Full Pacific days, not observations. New snow, high and low, strongest gust. This outlook is not historical weather for the selected ride.',
                    style: TextStyle(color: muted, fontSize: 13),
                  ),
                  if (failed)
                    const Text(
                      'Could not update. Any saved forecast above may be stale.',
                      style: TextStyle(color: sun),
                    ),
                  OutlinedButton.icon(
                    onPressed: LocalOnly.active || busy ? null : refresh,
                    icon: const Icon(Icons.cloud_outlined),
                    label: Text(LocalOnly.active?'Saved forecasts only':busy ? 'Fetching…' : 'Refresh 4-day forecast'),
                  ),
                  link(
                    Icons.ac_unit,
                    'Baker snow & lift report',
                    'https://www.mtbaker.us/snow-report/',
                  ),
                  link(
                    Icons.map_outlined,
                    'Official trail map',
                    'https://www.mtbaker.us/the-mountain/trail-map/',
                  ),
                  link(
                    Icons.warning_amber,
                    'NWAC • West Slopes North',
                    'https://nwac.us/forecasts/avalanche/west-slopes-north',
                  ),
                  link(
                    Icons.local_hospital_outlined,
                    'Baker patrol • 360-300-7070',
                    'tel:+13603007070',
                  ),
                  const Divider(),
                ],
                Text(
                  DateFormat('EEEE, MMMM d').format(dayFromKey(widget.day)),
                  style: const TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Row(
                  children: [
                    for (int i = 1; i <= 5; i++)
                      IconButton(
                        tooltip: '$i stars',
                        icon: Icon(
                          i <= stars ? Icons.star : Icons.star_border,
                          color: sun,
                        ),
                        onPressed: () =>
                            setState(() => stars = stars == i ? 0 : i),
                      ),
                  ],
                ),
                choices(
                  ['Powder', 'Packed', 'Groomed', 'Ice', 'Spring', 'Mixed'],
                  snow,
                  (s) => snow = s,
                ),
                choices(
                  ['Sunny', 'Cloudy', 'Snow', 'Wind', 'Rain', 'Fog'],
                  sky,
                  (s) => sky = s,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  maxLength: 1200,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'Best line, gear, lift issues, missed turns…',
                  ),
                ),
                const Text(
                  'Local journal, separate from recordings and GPX. To erase this entry, clear it and save.',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
                FilledButton(
                  onPressed: save,
                  child: const Text('Save journal'),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    note.clear();
                    stars = 0;
                    snow = '';
                    sky = '';
                  }),
                  child: const Text('Clear entry'),
                ),
              ],
            ),
    );
  }
}
