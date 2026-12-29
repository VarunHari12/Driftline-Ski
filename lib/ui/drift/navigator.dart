// Driftline • offline bearings, searchable places and private track notes
part of 'hub.dart';

extension _OfflineNavigation on _DriftHubState {
  void moveMap(DriftView view, ScaleUpdateDetails e) {
    change(() {
      mapZoom = (startZoom * e.scale).clamp(.58, 16);
      yaw = (startYaw + e.rotation) % (2 * math.pi);
      final ref = DriftView(view.land, yaw, tilt, view.size, zoom: mapZoom);
      final xy = touchLand;
      final shift = xy == null
          ? initialPan + e.localFocalPoint - startXY
          : e.localFocalPoint - ref.point(xy.dx, xy.dy);
      final edge = ref.scale * .69;
      pan = Offset(shift.dx.clamp(-edge, edge), shift.dy.clamp(-edge, edge));
    });
  }

  void zoomAt(DriftView v, Offset tap) {
    final xy = v.probe(tap);
    if (xy == null) return;
    if (mapZoom >= 13) {
      resetMap();
      return;
    }
    mapZoom = math.min(16, mapZoom * 2);
    final fresh = DriftView(v.land, yaw, tilt, v.size, zoom: mapZoom);
    pan = fresh.center - fresh.point(xy.dx, xy.dy);
  }

  void centerOn(Relief a, double lat, double lon, double zoom) {
    final size = activeView?.size;
    if (size == null) return;
    follow = false;
    mapZoom = zoom;
    final v = DriftView(a, yaw, tilt, size, zoom: zoom);
    pan = v.center - v.at(lat, lon);
  }

  void selectWay(Relief a, MapWay w) {
    resetMap();
    choice = w;
    final j = w.pointCount ~/ 2 * 2;
    centerOn(a, w.coords[j], w.coords[j + 1], 1.8);
  }

  bool _needsReview(Relief a, MapWay w) =>
      w.referenceOnly ||
      w.isArea ||
      a.region?.local.contains(w.name) == true ||
      a.region?.noGuideIds.contains(w.id) == true ||
      a.region?.trailName(w).contains('Local name:') == true;

  Future<void> pickAt(DriftView v, Offset tap) async {
    final w = v.pick(tap, lines: lines, lifts: lifts, chosen: choice);
    if (w != null) {
      if (_needsReview(v.land, w) && !await reviewTerrain(context, w.name)) {
        return;
      }
      if (!mounted) return;
      change(() {
        choice = w;
        focus = null;
        target = null;
      });
      return;
    }
    final a = v.land;
    for (final p in [...pins, ...a.places]) {
      if (a.inside(p.$2, p.$3) && (v.at(p.$2, p.$3) - tap).distance < 15) {
        if (!await reviewTerrain(context, p.$1) || !mounted) return;
        change(() {
          choice = null;
          target = LocalOnly.active || terrainRiskName(p.$1) || a.places.contains(p) ? null : p;
          focus = p.$1;
        });
        return;
      }
    }
    if (showZones) {
      for (final (name, line) in a.zones) {
        final outline = Path()
          ..addPolygon([for (final p in line) v.at(p.$1, p.$2)], true);
        if (outline.contains(tap)) {
          if (!await reviewTerrain(context, name) || !mounted) return;
          change(() {
            choice = null;
            target = null;
            focus = name;
          });
          showSnack(context, '$name • approximate zone, not a trail');
          return;
        }
      }
    }
    change(() {
      choice = null;
      focus = null;
      target = null;
    });
  }

  Future<void> wayInfo(Relief a, MapWay w) async {
    final caution = _needsReview(a, w);
    if (caution && !await reviewTerrain(context, w.name)) return;
    if (!mounted) return;
    final p = w.coords;
    final ends = [(p.first, p[1]), (p[p.length - 2], p.last)]
      ..sort(
        (l, r) =>
            a.h(a.x(l.$2), a.y(l.$1)).compareTo(a.h(a.x(r.$2), a.y(r.$1))),
      );
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                w.name.isEmpty
                    ? 'Unnamed section'
                    : a.region?.trailName(w) ?? w.name,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 24,
                ),
              ),
              if (caution)
                const Text(terrainReminder, style: TextStyle(color: sun)),
              Text(facts(a, w)),
              const SizedBox(height: 12),
              const Text(
                'Reference only. The map does not verify an entrance, exit, closure or patrol boundary.',
                style: TextStyle(color: muted),
              ),
              for (int j = 0; j < 2; j++)
                if (!LocalOnly.active && !caution &&
                    (w is! Piste || w.routable) &&
                    a.inside(ends[j].$1, ends[j].$2))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.explore_outlined, color: ice),
                    title: Text(j == 0 ? 'Lower endpoint' : 'Upper endpoint'),
                    subtitle: Text(ft(a.h(a.x(ends[j].$2), a.y(ends[j].$1)))),
                    onTap: () {
                      Navigator.pop(ctx);
                      change(() {
                        target = (
                          '${w.name} • ${j == 0 ? 'low' : 'high'}',
                          ends[j].$1,
                          ends[j].$2,
                        );
                        choice = null;
                        centerOn(a, ends[j].$1, ends[j].$2, 3);
                      });
                    },
                  ),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  change(() {
                    if (!fav.remove(w.id)) fav.add(w.id);
                  });
                  store();
                },
                icon: const Icon(Icons.star),
                label: Text(
                  fav.contains(w.id) ? 'Remove favorite' : 'Save favorite',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget bearingCard(Relief a, TrackPoint? fix) {
    final m = target!;
    String detail = 'Start recording for GPS distance & bearing';
    if (widget.live) detail = 'Waiting for an accurate fix on this map';
    if (fix != null) {
      final d = groundDistanceM(fix.lat, fix.lon, m.$2, m.$3);
      final deg =
          (math.atan2(
                    (m.$3 - fix.lon) * a.lonScale,
                    (m.$2 - fix.lat) * 111320,
                  ) *
                  180 /
                  math.pi +
              360) %
          360;
      detail = d < math.max(8, fix.accuracy)
          ? 'Within GPS uncertainty'
          : '${d > 400 ? mi(d) : ft(d)}  •  ${deg.round() % 360}° true  •  straight line only';
    }
    return Positioned(
      left: 8,
      right: 8,
      bottom: 32,
      child: Material(
        color: ink,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          dense: true,
          title: Text(
            m.$1,
            style: const TextStyle(color: ice),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(detail),
          onTap: () => change(() => centerOn(a, m.$2, m.$3, 4)),
          trailing: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => change(() {
              target = null;
              focus = null;
            }),
          ),
        ),
      ),
    );
  }

  List<Widget> morePlaces(BuildContext ctx, Relief a, String q, int group) {
    final items = <Widget>[];
    bool match(String s) => simplify(s).contains(simplify(q));
    void place(
      (String, double, double) p,
      String sub,
      IconData icon, {
      Widget? trailing,
    }) {
      if (!match('${p.$1} $sub') || !a.inside(p.$2, p.$3)) return;
      items.add(
        ListTile(
          leading: Icon(icon, color: ice),
          title: Text(p.$1),
          subtitle: Text(sub),
          trailing: trailing,
          onTap: () async {
            if (!await reviewTerrain(ctx, p.$1) || !ctx.mounted || !mounted) {
              return;
            }
            Navigator.pop(ctx);
            change(() {
              resetMap();
              target = LocalOnly.active || terrainRiskName(p.$1) || a.places.contains(p) ? null : p;
              focus = p.$1;
              centerOn(a, p.$2, p.$3, 3.5);
            });
          },
        ),
      );
    }

    if (group == 0 || group == 5) {
      for (final m in logs.reversed) {
        final stamp = DateFormat('MMM d, yyyy · h:mm a')
            .format(DateTime.fromMillisecondsSinceEpoch(m['t']));
        place(
          (m['tag'], m['lat'], m['lon']),
          '${m['note']}\n$stamp · phone time',
          Icons.bookmark_outline,
          trailing: IconButton(
            tooltip: 'Delete moment',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: ctx,
                builder: (c) => AlertDialog(
                  title: const Text('Delete this note?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Cancel'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (ok == true && ctx.mounted) {
                Navigator.pop(ctx);
                change(() => logs.remove(m));
                await persistMoments();
              }
            },
          ),
        );
      }
      for (final p in pins) {
        place(p, 'Private pin', Icons.place_outlined);
      }
      for (final e in saved.entries) {
        if (e.value.isNotEmpty) {
          final x = e.value[e.value.length ~/ 2];
          place((e.key, x.$1, x.$2), 'Private GPS line', Icons.timeline);
        }
      }
    }
    if (group == 5) return items;
    final public = <Widget>[];
    for (final (name, poly) in a.zones.where((_) => group != 4)) {
      if (!match(name) || poly.isEmpty) continue;
      public.add(
        ListTile(
          leading: const Icon(Icons.layers_outlined, color: Color(0xffb8a4ff)),
          title: Text(name),
          subtitle: const Text('Mapped zone • not a route'),
          onTap: () async {
            if (!await reviewTerrain(ctx, name) || !ctx.mounted || !mounted) {
              return;
            }
            Navigator.pop(ctx);
            change(() {
              resetMap();
              focus = name;
              showZones = true;
              final p =
                  poly.fold(Offset.zero, (v, x) => v + Offset(x.$1, x.$2)) /
                  poly.length.toDouble();
              centerOn(a, p.dx, p.dy, 3.2);
            });
          },
        ),
      );
    }
    if (q.isNotEmpty) {
      items.addAll(public);
    }
    for (final p in a.places.where((_) => group != 3)) {
      place(p, 'Mapped landmark', Icons.place_outlined);
    }
    if (q.isEmpty) {
      items.addAll(public);
    }
    if (group == 4) return items;
    for (final name in a.region?.references ?? <String>[]) {
      if (!match(name) && !match(a.region?.placeAliases[name] ?? '')) continue;
      if (a.region?.local.contains(name) == true) {
        items.add(
          ListTile(
            leading: const Icon(Icons.terrain, color: sun),
            title: Text(name),
            subtitle: const Text('Unverified · view only in Mountain 3D'),
            onTap: () async {
              if (!await reviewTerrain(ctx, name) || !ctx.mounted || !mounted) {
                return;
              }
              Navigator.pop(ctx);
              mountain(a, null, name);
            },
          ),
        );
        continue;
      }
      items.add(
        ListTile(
          leading: const Icon(Icons.info_outline, color: sun),
          title: Text(name),
          subtitle: Text(
            ['Hemispheres', 'Shuksan Arm'].contains(name)
                ? 'Backcountry • no route shown'
                : a.region?.communityRef(name) == true
                ? 'Unofficial • no verified geometry'
                : 'Name only • no verified geometry',
          ),
          onTap: () async {
            if (!await reviewTerrain(ctx, name) || !ctx.mounted) return;
            await showDialog<void>(
              context: ctx,
              builder: (c) => AlertDialog(
                scrollable: true,
                title: Text(name),
                content: Text(
                  '${a.region?.refNotes[name] ?? "Map reference."} Not a verified GPS line. It may be outside the ski area. Check signs and patrol. Use your own recording to save a private trail.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Close'),
                  ),
                ],
              ),
            );
          },
        ),
      );
    }
    return items;
  }

  Future<void> persistMoments() async {
    final pref = await SharedPreferences.getInstance();
    await pref.setStringList('drift.moments', [
      for (final l in logs) jsonEncode(l),
    ]);
  }

  Future<void> logMoment(Relief a) async {
    stop();
    final fix = recorded ? d.points[index] : app.tracking.lastFix;
    if (fix == null ||
        (!recorded &&
            gpsLabel(
                  app.tracking.isRecording,
                  fix,
                  a,
                  DateTime.now().millisecondsSinceEpoch,
                ) !=
                'LIVE')) {
      showSnack(context, 'Wait for an accurate GPS fix here.');
      return;
    }
    String tag = 'Powder', text = '';
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            18,
            16,
            18,
            18 + MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: StatefulBuilder(
            builder: (c, update) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Log a moment',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                Text(
                  '${recorded ? 'Replay point' : 'GPS fix'} • ${DateFormat('MMM d, h:mm:ss a').format(DateTime.fromMillisecondsSinceEpoch(fix.t))} • phone time',
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final s in [
                      'Powder',
                      'Trees',
                      'Side hit',
                      'Jump',
                      'Drop',
                      'Cliff',
                      'View',
                      'Hazard',
                      'Other',
                    ])
                      ChoiceChip(
                        label: Text(s),
                        selected: s == tag,
                        onSelected: (_) => update(() => tag = s),
                      ),
                  ],
                ),
                TextField(
                  maxLength: 240,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'What happened here?',
                  ),
                  onChanged: (v) => text = v,
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Save on this phone'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || ok != true) return;
    change(
      () => logs.add({
        'lat': fix.lat,
        'lon': fix.lon,
        't': fix.t,
        'day': widget.day,
        'tag': tag,
        'note': text.trim(),
      }),
    );
    await persistMoments();
    if (mounted) showSnack(context, 'Saved • find it in trail search');
  }
}
