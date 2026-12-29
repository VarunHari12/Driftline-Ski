import '../../services/local_only.dart';
// Driftline • GPL-3.0
import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/drift.dart';
import '../../core/ops_directory.dart';
import '../../services/access_inventory.dart';
import '../../core/operations.dart';
import '../../services/operations_service.dart';
import '../app_scope.dart';
import '../terrain_safety.dart';
import '../../core/map_way.dart' show terrainRiskName;
import 'scene.dart';

Future<String?> showStatus(
  BuildContext context,
  Region area, {
  String search = '',
  bool map = false,
}) => Navigator.push<String>(
  context,
  MaterialPageRoute(
    builder: (_) => StatusScreen(area, search: search, map: map),
  ),
);

class StatusScreen extends StatefulWidget {
  final Region area;
  final String search;
  final bool map;
  const StatusScreen(
    this.area, {
    super.key,
    this.search = '',
    this.map = false,
  });
  @override
  State<StatusScreen> createState() => _StatusState();
}

const _slate = Color(0xff12283d), _warn = Color(0xffff9883);
const _sub = TextStyle(color: muted, fontSize: 13, height: 1.42);
const _label = TextStyle(
  color: ice,
  fontSize: 11,
  fontWeight: FontWeight.w800,
  letterSpacing: 1.4,
);
const _title = TextStyle(
  fontSize: 21,
  fontWeight: FontWeight.w800,
  letterSpacing: -.5,
);

class _StatusState extends State<StatusScreen>
    with AppState<StatusScreen>, WidgetsBindingObserver {
  Region get area => widget.area;
  String get k => area.cacheKey;
  bool get plan => k == 'wa0';
  bool get relay => hasBoard(k) && !officialBoards.contains(k);
  late final OperationsService svc = app.operations;
  late final TextEditingController text = TextEditingController(
    text: widget.search,
  );
  Timer? timer;
  bool foreground = true, covered = false;
  void clock() {
    timer?.cancel();
    timer = null;
    if (foreground && !covered) {
      timer = Timer.periodic(const Duration(seconds: 10), (_) => update());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    clock();
    if (foreground) update();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final hidden = !TickerMode.valuesOf(context).enabled;
    if (covered != hidden) {
      covered = hidden;
      clock();
    }
  }

  bool opened = false, ready = false, changing = false;
  String group = 'All';
  int tab = 0;
  List<OpRow> mapped = [];
  Map<String, String> links = {};
  bool loaded = false;
  @override
  void initState() {
    super.initState();
    svc.addListener(update);
    WidgetsBinding.instance.addObserver(this);
    clock();
    init();
  }

  Future<void> init() async {
    try {
      await svc.restore(k);
      links = await sourceLinks(area);
      mapped = await inventory(area);
      loaded = true;
    } catch (_) {}
    ready = true;
    update();
  }

  void update() {
    if (mounted && foreground && !covered) setState(() {});
  }

  @override
  void dispose() {
    svc.removeListener(update);
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    text.dispose();
    super.dispose();
  }

  void say(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<void> visit(String url) async {
    try {
      final uri = Uri.parse(url);
      if (uri.scheme == 'https' &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    say('Could not open $url');
  }

  Widget link(String name, String url) => TextButton.icon(
    onPressed: () => visit(url),
    style: TextButton.styleFrom(
      foregroundColor: ice,
      padding: const EdgeInsets.symmetric(horizontal: 6),
    ),
    label: Text(name),
    icon: const Icon(Icons.open_in_new, size: 16),
  );
  Widget panel(List<Widget> body, {Color bg = _slate}) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(19),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: body,
      ),
    ),
  );
  Widget gap([double h = 8]) => SizedBox(height: h);
  String stamp(DateTime d) => DateFormat('MMM d, HH:mm').format(d.toLocal());
  Future<void> toggle(bool v, {bool any = false}) async {
    setState(() => changing = true);
    try {
      if (!await svc.arm(area, v, any: any)) {
        say('Allow notifications for Driftline in phone settings.');
      }
    } catch (_) {
      say('Could not save alert preference.');
    } finally {
      changing = false;
      update();
    }
  }

  Widget alerts(Board? b, Set<String> stars) {
    final active = svc.watch == k;
    final any = svc.watch == '*';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        panel([
          const Text('ON THE MOUNTAIN', style: _label),
          gap(),
          const Text('Opening alerts', style: _title),
          gap(),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Follow my mountain'),
            value: any,
            onChanged: !ready || changing ? null : (v) => toggle(v, any: true),
          ),
          const Text(
            'Automatically switch to the matched resort while recording. Checks the resort or status.live, for personal use only. Only a fresh, named feed can trigger a notice.',
            style: _sub,
          ),
          if (any) link('status.live', statusUrl),
          gap(),
          if (!hasBoard(k) || plan)
            Text(
              plan
                  ? 'Baker publishes a plan, not a live switch. No alerts for anticipated openings.'
                  : 'No named status feed here. Alerts are off.',
              style: _sub,
            )
          else ...[
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(
                active ? 'Watching ${area.name}' : 'Watch ${area.name}',
              ),
              value: active,
              onChanged: !ready || changing ? null : toggle,
            ),
            if (svc.watch != null && !active && !any)
              const Text(
                'Turning this on replaces your other mountain watch.',
                style: TextStyle(color: sun),
              ),
            Text(
              'While recording here, Driftline checks ${relay ? "status.live" : "the resort"} about every 5 minutes. One resort at a time. Needs signal, accurate GPS and a running app. No guaranteed checks while suspended.',
              style: _sub,
            ),
            gap(),
            if (relay)
              Wrap(
                children: [
                  link('status.live • personal use', statusUrl),
                  if (b != null) link(b.source, b.link),
                ],
              ),
            if (active)
              Text(
                app.tracking.isRecording
                    ? 'Recording • location checked before polling'
                    : 'Waiting for a recording here',
                style: const TextStyle(color: ice),
              ),
          ],
        ]),
        if (hasBoard(k) && !plan) ...[
          panel([
            const Text('01   /   STARRED', style: _label),
            gap(),
            Text('${stars.length} watched on change', style: _title),
            gap(),
            const Text(
              'Star a reported item on the board. Alerts need a recent closed, hold, delayed or scheduled report followed by open. No alert for a missing status.',
              style: _sub,
            ),
            gap(),
            for (final id in stars)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  b?.rows.where((v) => v.id == id).firstOrNull?.name ?? id,
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.star, color: sun),
                  onPressed: () => svc.star(k, id),
                ),
              ),
            TextButton(
              onPressed: () => setState(() => tab = 0),
              child: const Text('Choose on board'),
            ),
          ]),
          panel([
            const Text('02   /   UNUSUAL OPENINGS', style: _label),
            gap(),
            const Text('Based on your checks', style: _title),
            gap(),
            const Text(
              'Also flag open items seen open on 20% or fewer of at least 10 prior sampled days. Up to 30 operating days, one vote per item per day. This is your phone’s sample, not resort history. One notice per item per day.',
              style: _sub,
            ),
            gap(),
            Text(
              '${(svc.history(k).data['days'] as Map?)?.length ?? 0} operating days saved here',
              style: const TextStyle(color: ice),
            ),
          ]),
        ],
        if (svc.watch != null && !active && !any)
          OutlinedButton(
            onPressed: () => toggle(false),
            child: const Text('Stop the other mountain watch'),
          ),
        const Text(
          'An opening report is not clearance. Signs, ropes and patrol take priority.',
          style: _sub,
        ),
      ],
    );
  }

  Widget danger() {
    final url = forecastLink(area), w = svc.warnings[k], now = svc.now();
    final current = w != null && recent(w.checked, now),
        items = current ? w.active(now) : <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        panel([
          const Text('BACKCOUNTRY   /   REGIONAL', style: _label),
          gap(),
          const Text('Avalanche danger', style: _title),
          gap(),
          Text(switch (Uri.parse(url).host) {
            'nwac.us' =>
              k == 'wa0'
                  ? 'NWAC • West Slopes North'
                  : 'Northwest Avalanche Center',
            'utahavalanchecenter.org' =>
              url.endsWith('salt-lake')
                  ? 'Utah Avalanche Center • Salt Lake'
                  : 'Utah Avalanche Center',
            'avalanche.ca' => 'Avalanche Canada',
            _ => 'Avalanche.org • US forecast centers',
          }, style: const TextStyle(color: ice)),
          gap(),
          const Text(
            'Open the official bulletin for danger by elevation, avalanche problems and validity times. Select the correct zone. These forecasts do not establish in-bounds safety or gate access.',
            style: _sub,
          ),
          gap(16),
          FilledButton.icon(
            onPressed: () => visit(url),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Open danger forecast'),
          ),
        ]),
        if (!area.canada)
          panel([
            const Text('NATIONAL WEATHER SERVICE', style: _label),
            gap(),
            const Text('Avalanche alerts', style: _title),
            gap(),
            if (svc.checking.contains(k))
              const LinearProgressIndicator()
            else if (svc.failures.contains(k))
              const Text(
                'NWS unavailable • check official sources.',
                style: TextStyle(color: sun),
              )
            else if (!current)
              Text(
                w == null ? 'Not checked' : 'Expired • refresh for alerts',
                style: _sub,
              )
            else ...[
              Text(
                'At resort center • ${stamp(w.checked)} phone time',
                style: _sub,
              ),
              gap(),
              if (items.isEmpty)
                const Text('No active avalanche alerts returned.')
              else
                for (final v in items)
                  Text(
                    v,
                    style: const TextStyle(
                      color: _warn,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
            ],
            gap(),
            const Text(
              'No warning does not mean low danger. This checks one fixed point, not your GPS track or the whole mountain.',
              style: _sub,
            ),
            gap(),
            OutlinedButton(
              onPressed:
                  LocalOnly.active || svc.checking.contains(k) ||
                      recent(
                        svc.lastWarning[k] ?? DateTime(1970),
                        now,
                        const Duration(minutes: 1),
                      )
                  ? null
                  : () => svc.checkNws(area),
              child: const Text('Check NWS warnings'),
            ),
          ]),
        if (k == birdKey) pipeline(),
        if (plan)
          panel([
            const Text('BAKER   /   BOUNDARIES', style: _label),
            gap(),
            const Text(
              'No live boundary gate feed. Check posted closures and patrol before leaving controlled terrain.',
              style: _sub,
            ),
            link(
              'Baker ropelines',
              'https://www.mtbaker.us/safety-education/mountain-safety/closed-areas-ropelines/',
            ),
          ]),
      ],
    );
  }

  Widget pipeline() => panel([
    const Text(
      'PATROL CHECK ONLY',
      style: TextStyle(
        color: sun,
        fontWeight: FontWeight.bold,
        letterSpacing: 1,
      ),
    ),
    gap(4),
    const Text('Pipeline Couloir', style: _title),
    gap(4),
    const Text(
      'Not posted online. Check with Ski Patrol at The Summit. No automatic alert or inferred access.',
      style: _sub,
    ),
    link('Snowbird entry requirements', pipelineUrl),
  ], bg: const Color(0xff292939));
  Widget entry(OpRow r, bool current, Set<String> stars, OpeningHistory h) {
    final reported = !['Unreported', 'Patrol'].contains(r.state);
    final value = !reported
        ? (r.state == 'Patrol' ? 'Check patrol' : 'No report')
        : plan
        ? 'Plan: ${r.state}'
        : current
        ? r.state
        : 'Last: ${r.state}';
    final color = !reported
        ? (r.state == 'Patrol' ? sun : muted)
        : plan || !current
        ? muted
        : switch (r.state) {
            'Open' => ice,
            'Closed' => _warn,
            _ => sun,
          };
    final star = stars.contains(r.id);
    final mappedKey = plan && r.name == 'Canyon Zone'
        ? 'Run:the canyon'
        : plan && r.name == 'Gunners Zone'
        ? 'Run:gunners bowl'
        : r.kind == 'Glade'
        ? 'Run:${opsNorm(r.name)}'
        : r.id;
    final locate =
        widget.map &&
        !r.name.contains(' unnamed ') &&
        ([
              'Lift',
              'Run',
              'Glade',
              'Zone',
              'Park',
              'Unpatrolled',
              'Community',
              'Trail area',
              'Unofficial',
            ].contains(r.kind) ||
            r.kind == 'Local' && area.local.contains(r.name)) &&
        (mappedKey != r.id && plan ||
            mapped.any((x) => x.id == r.id && x.state != 'Patrol'));
    final (o, n) = h.sample(r.id, OpeningHistory.day(svc.now()));
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xff23374b))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                Text(
                  [r.kind, if (r.note.isNotEmpty) r.note].join(' · '),
                  style: _sub,
                ),
                if (['Gate', 'Zone', 'Local', 'Unofficial', 'Community', 'Unpatrolled', 'Trail area'].contains(r.kind) || terrainRiskName(r.name))
                  TextButton(
                    onPressed: () => reviewTerrain(context, r.name),
                    child: const Text('Check partner, gear & exit · Unverified', style: TextStyle(color: sun)),
                  ),
                if (n >= 10 && o * 5 <= n)
                  Text(
                    'Unusual • $o of $n prior days',
                    style: const TextStyle(color: sun, fontSize: 12),
                  ),
              ],
            ),
          ),
          if (locate)
            IconButton(
              onPressed: () => Navigator.pop(context, mappedKey),
              tooltip: 'Find on map',
              icon: const Icon(Icons.map_outlined, color: muted, size: 18),
            ),
          const SizedBox(width: 7),
          Flexible(
            flex: 0,
            child: Text(
              value,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          if (!plan && reported && r.state != 'Unknown')
            IconButton(
              onPressed: () => svc.star(k, r.id),
              tooltip: star ? 'Unstar ${r.name}' : 'Star ${r.name}',
              icon: Icon(
                star ? Icons.star : Icons.star_border,
                color: star ? sun : muted,
                size: 21,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = svc.boards[k],
        now = svc.now(),
        stars = svc.stars(k),
        current = svc.activeBoard(k)?.current(now) ?? false;
    final all = b?.rows ?? <OpRow>[],
        combined = combineBoard(mapped, b),
        totals = svc.summaries[k],
        q = opsNorm(text.text),
        h = svc.history(k);
    final showPipe =
        k == birdKey &&
        ['All', 'Access'].contains(group) &&
        !opened &&
        'pipeline couloir'.contains(q);
    bool matches(OpRow r) =>
        (group == 'All' ||
            group == 'Starred' && stars.contains(r.id) ||
            group == 'Access' && inAccess(r) ||
            group == 'Gates' && r.kind == 'Gate' ||
            group == 'Local' &&
                [
                  'Unofficial',
                  'Local',
                  'Unpatrolled',
                  'Community',
                  'Reference',
                ].contains(r.kind) ||
            group == 'Parks' && r.kind == 'Park' ||
            group == 'Lifts' && r.kind == 'Lift' ||
            group == 'Runs' && ['Run', 'Trail area'].contains(r.kind)) &&
        (!opened || current && r.state == 'Open') &&
        opsNorm('${r.name} ${r.note}').contains(q);
    final filtered = combined.where(matches).toList();
    final reported = filtered
        .where((r) => !['Patrol', 'Unreported'].contains(r.state))
        .length;
    if (group == 'Access' || group == 'Gates') {
      filtered.sort((a, b) {
        int weight(OpRow r) => r.kind == 'Gate'
            ? 0
            : r.state == 'Patrol'
            ? 1
            : r.state != 'Unreported'
            ? 2
            : 3;
        final order = weight(a) - weight(b);
        return order == 0 ? a.name.compareTo(b.name) : order;
      });
    }
    Widget chip(String name) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        showCheckmark: false,
        label: Text(name),
        selected: group == name,
        onSelected: (_) => setState(() => group = name),
      ),
    );
    return Scaffold(
      backgroundColor: ink,
      appBar: AppBar(
        title: Text(area.name),
        backgroundColor: ink,
        actions: [
          if (!LocalOnly.active && hasBoard(k))
            IconButton(
              tooltip: 'Refresh report',
              onPressed: svc.busy.contains(k) ? null : () => svc.refresh(area),
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              if(LocalOnly.active)const Padding(padding:EdgeInsets.only(bottom:10),child:Text('Offline inventory · no live opening or avalanche reports. Check signs and patrol.',style:TextStyle(color:sun))),
              Container(
                decoration: BoxDecoration(
                  color: _slate,
                  borderRadius: BorderRadius.circular(15),
                ),
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: [
                    for (final (i, label) in [
                      'Board',
                      'Avalanche',
                      if(!LocalOnly.active)'Alerts',
                    ].indexed)
                      Expanded(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            backgroundColor: i == tab
                                ? ice
                                : Colors.transparent,
                            foregroundColor: i == tab ? ink : muted,
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          onPressed: () => setState(() => tab = i),
                          child: Text(
                            label,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              gap(14),
              Expanded(
                child: tab != 0
                    ? ListView(
                        key: ValueKey(tab),
                        children: [tab == 1 ? danger() : alerts(b, stars)],
                      )
                    : CustomScrollView(
                        slivers: [
                          SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                panel([
                                  Text(
                                    !hasBoard(k)
                                        ? 'NO NAMED FEED'
                                        : plan
                                        ? 'ANTICIPATED   /   NOT LIVE'
                                        : relay
                                        ? 'STATUS.LIVE   /   THIRD PARTY'
                                        : 'RESORT REPORT',
                                    style: _label,
                                  ),
                                  gap(),
                                  if (b != null) ...[
                                    if (plan)
                                      Text(
                                        b.plan,
                                        style: const TextStyle(
                                          color: sun,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      )
                                    else if (!current)
                                      const Text(
                                        'Saved only • not current',
                                        style: TextStyle(
                                          color: sun,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      )
                                    else
                                      Wrap(
                                        spacing: 18,
                                        runSpacing: 8,
                                        children: [
                                          for (final (name, list) in [
                                            (
                                              'Lifts',
                                              all.where(
                                                (r) => r.kind == 'Lift',
                                              ),
                                            ),
                                            (
                                              'Runs',
                                              all.where((r) => r.kind == 'Run'),
                                            ),
                                            (
                                              'Access',
                                              all.where(
                                                (r) => [
                                                  'Zone',
                                                  'Gate',
                                                ].contains(r.kind),
                                              ),
                                            ),
                                          ])
                                            if (list.isNotEmpty)
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '${list.where((r) => r.state == 'Open').length}/${list.length}',
                                                    style: _title,
                                                  ),
                                                  Text(
                                                    '$name open',
                                                    style: _sub,
                                                  ),
                                                ],
                                              ),
                                        ],
                                      ),
                                    gap(),
                                    Text(
                                      '${b.issued == null ? 'Checked' : 'Source'} ${stamp(b.asOf)} • phone time${b.issued == null && !plan ? ' • no issue time' : ''}',
                                      style: _sub,
                                    ),
                                    if (all.every((r) => r.kind == 'Lift'))
                                      const Text(
                                        'Lift feed only • runs not reported.',
                                        style: _sub,
                                      ),
                                  ] else
                                    Text(
                                      !hasBoard(k)
                                          ? 'No live list. Check the resort and posted signs for openings.'
                                          : plan
                                          ? 'Download the chair, tow and feature zone plan.'
                                          : 'Check reported openings',
                                      style: hasBoard(k) ? _title : _sub,
                                    ),
                                  if (countsDirectory.containsKey(k)) ...[
                                    if (totals != null) ...[
                                      gap(),
                                      Text(
                                        'Report dated ${DateFormat('MMM d, yyyy').format(totals.date.toUtc())} • not live',
                                        style: const TextStyle(color: sun),
                                      ),
                                      Text(
                                        '${totals.totals} reported open',
                                        style: _sub,
                                      ),
                                    ],
                                    if (svc.noSummary.contains(k))
                                      const Text(
                                        'No usable totals from the last week.',
                                        style: _sub,
                                      ),
                                    if (svc.reading.contains(k))
                                      const LinearProgressIndicator()
                                    else if(!LocalOnly.active)
                                      OutlinedButton(
                                        onPressed: () => svc.checkTotals(area),
                                        child: const Text(
                                          'Check dated totals • iSkiUphill',
                                        ),
                                      ),
                                  ],
                                  if (relay)
                                    const Text(
                                      'Personal use only. Reports can lag. Not for navigation.',
                                      style: _sub,
                                    ),
                                  if (svc.errors.containsKey(k))
                                    Text(
                                      svc.errors[k]!,
                                      style: const TextStyle(color: sun),
                                    ),
                                  if (svc.busy.contains(k))
                                    const LinearProgressIndicator()
                                  else if (!LocalOnly.active && hasBoard(k) &&
                                      (!current && !plan ||
                                          b == null ||
                                          svc.invalid.contains(k)))
                                    FilledButton(
                                      onPressed: () => svc.refresh(area),
                                      child: Text(
                                        relay
                                            ? 'Check via status.live'
                                            : plan
                                            ? 'Download plan'
                                            : 'Check resort report',
                                      ),
                                    ),
                                  Wrap(
                                    spacing: 4,
                                    children: [
                                      if (relay) link('status.live', statusUrl),
                                      if (b != null)
                                        link(b.source, b.link)
                                      else
                                        link(
                                          links.containsKey('report')
                                              ? 'Resort report'
                                              : area.url.contains('openskimap')
                                              ? 'OpenSkiMap'
                                              : 'Resort site',
                                          links['report'] ?? operatorUrl(area),
                                        ),
                                      if (links['safety'] != null)
                                        link('Safety', links['safety']!),
                                      if (links['boundary'] != null)
                                        link('Backcountry', links['boundary']!),
                                    ],
                                  ),
                                  Text(
                                    plan
                                        ? 'No live chair or gate confirmation. Check Chair 7 before dropping down.'
                                        : 'Missing ≠ open. Signs and patrol override reports.',
                                    style: _sub,
                                  ),
                                ]),
                                if (!ready)
                                  const LinearProgressIndicator()
                                else if (!loaded)
                                  const Text('Map list unavailable')
                                else ...[
                                  TextField(
                                    controller: text,
                                    onChanged: (_) => update(),
                                    decoration: InputDecoration(
                                      hintText:
                                          'Search lifts, trails and access',
                                      prefixIcon: const Icon(Icons.search),
                                      suffixIcon: q.isEmpty
                                          ? null
                                          : IconButton(
                                              icon: const Icon(Icons.close),
                                              onPressed: () {
                                                text.clear();
                                                update();
                                              },
                                            ),
                                      isDense: true,
                                      filled: true,
                                      fillColor: _slate,
                                      border: OutlineInputBorder(
                                        borderSide: BorderSide.none,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                    ),
                                  ),
                                  gap(5),
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        chip('All'),
                                        chip('Access'),
                                        if (combined.any(
                                          (x) => x.kind == 'Gate',
                                        ))
                                          chip('Gates'),
                                        chip('Lifts'),
                                        chip('Runs'),
                                        if (combined.any(
                                          (r) => r.kind == 'Park',
                                        ))
                                          chip('Parks'),
                                        if (combined.any(
                                          (r) => [
                                            'Unofficial',
                                            'Local',
                                          ].contains(r.kind),
                                        ))
                                          chip('Local'),
                                        if (!plan && hasBoard(k))
                                          chip('Starred'),
                                      ],
                                    ),
                                  ),
                                  if (!plan)
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '$reported reported • ${filtered.length - reported} unconfirmed',
                                            style: _sub,
                                          ),
                                        ),
                                        const Text('Open only', style: _sub),
                                        Switch.adaptive(
                                          value: opened,
                                          onChanged: current || opened
                                              ? (x) =>
                                                    setState(() => opened = x)
                                              : null,
                                        ),
                                      ],
                                    ),
                                  if (showPipe) pipeline(),
                                  if (plan &&
                                      (group == 'Access' ||
                                          q.contains('canyon') ||
                                          q.contains('gunner')))
                                    panel([
                                      const Text(
                                        'CANYON  /  GUNNERS',
                                        style: _label,
                                      ),
                                      gap(),
                                      const Text(
                                        'No gate status in the chair plan. Follow ropes and signs. Baker requires a partner in sight, route and snow knowledge, a transceiver and shovel.',
                                        style: _sub,
                                      ),
                                      link('Zone policy', bakerRules),
                                    ]),
                                  if (filtered.isEmpty && !showPipe)
                                    const Text(
                                      'No matching items. Check other filters, the resort or patrol.',
                                      style: _sub,
                                    ),
                                ],
                              ],
                            ),
                          ),
                          SliverList.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, i) =>
                                entry(filtered[i], current, stars, h),
                          ),
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.symmetric(vertical: 24),
                              child: Text(
                                'Access includes mapped areas, parks and terrain names such as bowls and chutes, not just gates. Map names: OpenSkiData / OpenSkiMap.org, © OpenStreetMap contributors (ODbL), Skimap.org, Who’s On First, © Mapterhorn.',
                                style: _sub,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
