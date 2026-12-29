// Driftline North America, GPL-3.0
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;

import 'package:material_ui/material_ui.dart';

import '../../core/drift.dart';
import '../../core/map_way.dart';
import '../../core/geo.dart';
import '../../services/drift_relief.dart';
import 'scene.dart';
import '../../services/detail_pack.dart';

/// Densify lines at ~12m intervals. Credit a named route only when >=70%
/// of its sample positions are within 22 m of a visited 20m cell centre.
(int, int) covered(Relief a, Map<(int, int), int> cells) {
  final names = <String, List<int>>{};
  for (final w in a.ways.whereType<Piste>()) {
    if (w.name.trim().isEmpty || !w.countsAsTrail) continue;
    final c = w.coords;
    for (int i = 2; i < c.length; i += 2) {
      final n = (groundDistanceM(c[i - 2], c[i - 1], c[i], c[i + 1]) / 12)
          .ceil()
          .clamp(1, 500);
      for (int j = 0; j < n; j++) {
        final f = (j + .5) / n,
            lat = c[i - 2] + (c[i] - c[i - 2]) * f,
            lon = c[i - 1] + (c[i + 1] - c[i - 1]) * f;
        if (!a.inside(lat, lon)) continue;
        final x = a.x(lon) * a.width / 20,
            y = a.y(lat) * a.width / 20,
            r = names.putIfAbsent(w.name, () => [0, 0]);
        r[0]++;
        bool hit = false;
        for (int dx = -1; dx <= 1; dx++) {
          for (int dy = -1; dy <= 1; dy++) {
            final k = (x.floor() + dx, y.floor() + dy);
            if (cells.containsKey(k) &&
                math.pow(x - k.$1 - .5, 2) + math.pow(y - k.$2 - .5, 2) <=
                    1.21) {
              hit = true;
            }
          }
        }
        if (hit) r[1]++;
      }
    }
  }
  return (names.values.where((r) => r[1] / r[0] >= .70).length, names.length);
}

String simplify(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[àâ]'), 'a')
    .replaceAll('ô', 'o')
    .replaceAll('ç', 'c')
    .replaceAll('î', 'i')
    .replaceAll('mount ', 'mt ')
    .replaceAll(RegExp('[^a-z0-9]'), '');
String areaAlias(int id) => const [
  'glacier heather meadows white salmon mbsa',
  'crystal enumclaw',
  'stevens skykomish',
  'mission wenatchee',
  'whitepass naches',
  'alpental snoqualmie',
  'hyak summit west summit central summit east silver fir snoqualmie',
  'spokane',
  '49n chewelah 49° north',
  'skitheloup twisp',
  'dayton bluewood',
  'port angeles hurricane',
  'leavenworth',
  'chelan echo valley',
  'waterville badger',
][id];

// Fold the alias and place directory once off the UI isolate. A query then
// scans compact per-mountain strings, preserving the original hint ordering.
class ResortSearch {
  final String name, state, places, haystack;
  final List<String> labels;
  ResortSearch._(this.name, this.state, this.places, this.labels)
    : haystack = labels.map(simplify).join('\u0000');
  factory ResortSearch(Region r) => ResortSearch._(
    simplify(r.name),
    simplify(r.stateName),
    simplify(
      '${r.town} ${r.stateName} ${r.alias} ${r.national ? '' : areaAlias(r.id)}',
    ),
    r.searchableNames.toList(growable: false),
  );
  List<String> matches(String needle) {
    if (!haystack.contains(needle)) return const [];
    final found = <String>[];
    int i = 0, j = 0;
    while (i < labels.length) {
      final pos = haystack.indexOf(needle, j);
      if (pos < 0) break;
      int end = haystack.indexOf('\u0000', j);
      while (end >= 0 && end < pos) {
        i++;
        j = end + 1;
        end = haystack.indexOf('\u0000', j);
      }
      found.add(labels[i++]);
      if (found.length == 2 || end < 0) break;
      j = end + 1;
    }
    return found;
  }
}

List<ResortSearch> buildResortIndex(List<Region> all) => [
  for (final r in all) ResortSearch(r),
];
List<ResortSearch>? _searchIndex;
Future<List<Region>> _indexedAtlas() async {
  final list = await regions();
  _searchIndex ??= await compute(
    buildResortIndex,
    list,
    debugLabel: 'Atlas • names and aliases',
  );
  return list;
}

class Atlas extends StatefulWidget {
  final ValueChanged<String>? onQuery;
  const Atlas({super.key, this.onQuery});
  @override
  State<Atlas> createState() => _AtlasState();
}

class _AtlasState extends State<Atlas> {
  late final data = _indexedAtlas();
  String query = '', state = 'All';
  String country = 'All';
  bool savedOnly = false;
  final search = TextEditingController();
  final scroll = ScrollController();
  Set<String> saved = {};
  @override
  void initState() {
    super.initState();
    readSaved();
  }

  Future<void> readSaved() async {
    try {
      final store = await DetailStore.local();
      final list = await data;
      final files = await store.dir
          .list()
          .map((e) => e.path.split('/').last)
          .toSet();
      if (mounted) {
        setState(
          () => saved = {
            for (final r in list)
              if (files.contains(
                    store.file(r, 'height').path.split('/').last,
                  ) ||
                  [
                    for (int i = 0; i < 4; i++)
                      store.file(r, 'air$i').path.split('/').last,
                  ].every(files.contains))
                r.cacheKey,
          },
        );
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    scroll.dispose();
    search.dispose();
    super.dispose();
  }

  void change(VoidCallback f) {
    setState(f);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    appBar: AppBar(
      title: const Text('US & Canada'),
      actions: [
        IconButton(
          tooltip: 'Map data',
          icon: const Icon(Icons.info_outline),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Offline coverage'),
              content: const SingleChildScrollView(
                child: Text(
                  'Terrain, mapped lifts and runs are built in. Use the country and region filters, or search by resort or trail. Open Layers to check the terrain grid and optional US downloads. Canadian maps include offline relief, not aerial imagery. The original 15 Washington maps include aerial photos. Some areas are private. Maps are not evidence of access or operations.\n\n$skiCredit\n\nTerrain: Mapzen / USGS. Canada contains information licensed under the Open Government Licence – Canada. Forest: ESA WorldCover 2021. Aerial: USDA / USGS The National Map.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder<List<Region>>(
        future: data,
        builder: (context, s) {
          if (s.hasError) {
            return const Center(child: Text('Could not open the atlas.'));
          }
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final all = s.data!,
              codes = all.expand((r) => r.states).toSet().toList()..sort();
          final needle = simplify(query);
          final exact = <Region>[], mountains = <Region>[], other = <Region>[];
          final hints = <Region, String>{};
          for (final r in all) {
            if (country == 'Canada' && !r.canada ||
                country == 'US' && r.canada ||
                state != 'All' && !r.states.contains(state) ||
                savedOnly && r.national && !saved.contains(r.cacheKey)) {
              continue;
            }
            if (needle.isEmpty ||
                needle == 'canada' && r.canada ||
                needle == 'usa' && !r.canada) {
              mountains.add(r);
              continue;
            }
            if (needle.length == 2 && codes.contains(needle.toUpperCase())) {
              if (r.states.contains(needle.toUpperCase())) exact.add(r);
              continue;
            }
            final row = _searchIndex![r.id];
            if (row.name.startsWith(needle) || row.state == needle) {
              exact.add(r);
              continue;
            }
            if (row.name.contains(needle) || row.places.contains(needle)) {
              mountains.add(r);
              continue;
            }
            final matches = row.matches(needle);
            if (matches.isNotEmpty) {
              hints[r] = matches.join(' · ');
              other.add(r);
            }
          }
          final list = [...exact, ...mountains, ...other];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 5),
                child: TextField(
                  controller: search,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Resort, state, province or run',
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () => change(() {
                              search.clear();
                              query = '';
                            }),
                            icon: const Icon(Icons.close),
                          ),
                  ),
                  onChanged: (v) => change(() => query = v.trim()),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    DropdownButton<String>(
                      value: country,
                      isDense: true,
                      items: [
                        for (final c in ['All', 'US', 'Canada'])
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) => change(() {
                        country = v ?? 'All';
                        state = 'All';
                      }),
                    ),
                    const Spacer(),
                    DropdownButton<String>(
                      value: state,
                      items: [
                        for (final code in [
                          'All',
                          ...codes.where(
                            (c) =>
                                country == 'All' ||
                                all.any(
                                  (r) =>
                                      r.canada == (country == 'Canada') &&
                                      r.states.contains(c),
                                ),
                          ),
                        ])
                          DropdownMenuItem(
                            value: code,
                            child: Text(code == 'All' ? 'Region' : code),
                          ),
                      ],
                      onChanged: (v) => change(() => state = v ?? 'All'),
                    ),
                    const Spacer(),
                    FilterChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('Saved detail'),
                      selected: savedOnly,
                      onSelected: (v) => change(() => savedOnly = v),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: Text(
                  '${list.length} ${list.length == 1 ? 'MAP' : 'MAPS'}  /  OFFLINE   •   US + CANADA',
                  style: const TextStyle(
                    color: ice,
                    fontSize: 12,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? const Center(
                        child: Text('No matches. Try another region or name.'),
                      )
                    : ListView.builder(
                        controller: scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: list.length,
                        itemBuilder: (context, i) {
                          final r = list[i];
                          final hd = !r.national || saved.contains(r.cacheKey);
                          return ListTile(
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: r.national
                                  ? Container(
                                      width: 48,
                                      height: 48,
                                      color: const Color(0xff15334a),
                                      alignment: Alignment.center,
                                      child: Text(
                                        r.state,
                                        style: const TextStyle(
                                          color: ice,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    )
                                  : Image.asset(
                                      'assets/baker/air${r.id}.webp',
                                      width: 48,
                                      height: 48,
                                      cacheWidth: 105,
                                      fit: BoxFit.cover,
                                    ),
                            ),
                            title: Text(
                              r.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              hints[r] ??
                                  '${r.canada ? 'CA' : 'US'} · ${r.states.join('/')}  ·  ${r.count} lines${r.zoneCount > 0 ? '  ·  ${r.zoneCount} ${r.zoneCount == 1 ? 'area' : 'areas'}' : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Icon(
                              hd
                                  ? Icons.offline_pin_outlined
                                  : Icons.chevron_right,
                              color: hd ? ice : muted,
                            ),
                            onTap: () {
                              widget.onQuery?.call(
                                hints.containsKey(r) ? query : '',
                              );
                              Navigator.pop(context, r);
                            },
                          );
                        },
                      ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(
                  skiCredit,
                  style: TextStyle(fontSize: 10, color: muted),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
