import 'dart:math' as m;

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../core/drift.dart';
import '../../core/format.dart';
import '../../core/run_metrics.dart';
import 'scene.dart' show ice, sun, muted, ink;

typedef RunCut = ({RunMetrics main, RunMetrics? ghost, int start, int end});
const _pink = Color(0xffff80a5), _surface = Color(0xff12273b);
const _zone = [Color(0xff86a3c4), Color(0xff5eb6ff), ice, sun];

class RunLab extends StatefulWidget {
  final Playback clock;
  final int index;
  const RunLab(this.clock, this.index, {super.key});
  @override
  State<RunLab> createState() => _RunLabState();
}

class _RunLabState extends State<RunLab> {
  late final all = [
    for (final r in widget.clock.day.runs) RunMetrics(widget.clock, r),
  ];
  late RunMetrics a = all.firstWhere(
    (r) => r.first <= widget.index && r.last >= widget.index,
    orElse: () => all.first,
  );
  RunMetrics? ghost;
  late int focus = a.rollingEnd ?? a.peak;
  late int start = a.first, end = a.last;
  int chart = 0;
  String name(RunMetrics r) => 'Run ${all.indexOf(r) + 1}';
  String when(int i) =>
      DateFormat('HH:mm:ss')
          .format(DateTime.fromMillisecondsSinceEpoch(a.day.points[i].t));
  int get total => m.max(a.elapsed, ghost?.elapsed ?? 0);
  Widget section(String s) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 9),
    child: Text(
      s,
      style: const TextStyle(
        color: muted,
        fontWeight: FontWeight.bold,
        letterSpacing: 1.55,
        fontSize: 12,
      ),
    ),
  );
  Widget tile(Widget child) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      color: _surface,
    ),
    child: child,
  );
  Widget stat(String label, String value, {Color c = Colors.white}) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: c,
            ),
          ),
        ),
        Text(label, style: const TextStyle(fontSize: 12, color: muted)),
      ],
    ),
  );
  Widget row(String l, String r) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(l, style: const TextStyle(color: muted)),
        ),
        Text(r, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
  void select(RunMetrics run) => setState(() {
    a = run;
    focus = a.rollingEnd ?? a.peak;
    start = a.first;
    end = a.last;
    if (ghost == run) ghost = null;
  });
  void compare() => showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: const Text('No comparison'),
            onTap: () {
              setState(() => ghost = null);
              Navigator.pop(ctx);
            },
          ),
          for (final r in all)
            if (r != a)
              ListTile(
                title: Text('${name(r)}  ·  ${formatClock(r.elapsed)}'),
                subtitle: Text(
                  a.similar(r)
                      ? 'Similar endpoints, route may differ'
                      : 'Different endpoints',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => ghost = r);
                },
              ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final b = ghost;
    final date = a.day.points[focus];
    final elapsed = a.ms(end) - a.ms(start);
    final ok = a.skipped.every((i) => i <= start || i > end);
    final n = a.count - 1;
    final alt = a.day.altitude;
    return Scaffold(
      backgroundColor: ink,
      appBar: AppBar(
        backgroundColor: ink,
        title: const Text('Run lab'),
        actions: [
          if (all.length > 1)
            TextButton.icon(
              onPressed: compare,
              icon: const Icon(Icons.compare_arrows),
              label: Text(b == null ? 'Compare' : name(b)),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(15, 6, 15, 40),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  for (final r in all)
                    ChoiceChip(
                      selected: r == a,
                      showCheckmark: false,
                      label: Text(name(r)),
                      onSelected: (_) => select(r),
                    ),
                ],
              ),
            ),
            section('DETECTED   /   ${when(a.first)} – ${when(a.last)}'),
            tile(
              Column(
                children: [
                  Row(
                    children: [
                      stat('Elapsed', formatClock(a.elapsed), c: ice),
                      stat('Moving', formatClock(a.run.movingMs)),
                      stat('Non-moving', formatClock(a.still)),
                    ],
                  ),
                  const Divider(height: 27),
                  Row(
                    children: [
                      stat('Vertical', ft(a.run.verticalDropM)),
                      stat('Distance', mi(a.run.distanceM)),
                      stat('Moving avg', mph(a.run.avgSpeed)),
                    ],
                  ),
                ],
              ),
            ),
            if (b != null) ...[
              const SizedBox(height: 10),
              Text(
                '${name(a)} in mint   /   ${name(b)} in pink  ·  ${formatClock(b.elapsed)}',
                style: const TextStyle(color: _pink),
              ),
              Text(
                a.similar(b)
                    ? 'Similar endpoints, not necessarily the same line.'
                    : 'Different endpoints. Both start at zero elapsed.',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              children: [
                for (final (i, s) in [
                  'Speed',
                  'Elevation',
                  'GPS error',
                ].indexed)
                  ChoiceChip(
                    label: Text(s),
                    showCheckmark: false,
                    selected: chart == i,
                    onSelected: (_) => setState(() => chart = i),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            tile(
              Column(
                children: [
                  Row(
                    children: [
                      stat(
                        'At ${when(focus)}',
                        formatClock(a.ms(focus)),
                        c: ice,
                      ),
                      stat('Speed', mph(a.day.speed[focus])),
                      stat('Altitude', ft(alt[focus])),
                    ],
                  ),
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (_, box) {
                      void seek(Offset p) => setState(
                        () => focus = a.at(
                          (p.dx / box.maxWidth * total).round().clamp(
                            0,
                            a.elapsed,
                          ),
                        ),
                      );
                      return GestureDetector(
                        key: const Key('metric-chart'),
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (d) => seek(d.localPosition),
                        onHorizontalDragUpdate: (d) => seek(d.localPosition),
                        child: CustomPaint(
                          size: Size(box.maxWidth, 106),
                          painter: _Plot(a, b, focus, chart, total),
                        ),
                      );
                    },
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('0:00', style: TextStyle(color: muted)),
                      Text(
                        date.accuracy < 0
                            ? 'Accuracy unknown'
                            : 'GPS ±${ft(date.accuracy)}',
                        style: const TextStyle(color: muted),
                      ),
                      Text(
                        formatClock(total),
                        style: const TextStyle(color: muted),
                      ),
                    ],
                  ),
                  if (a.skipped.contains(focus))
                    const Text(
                      'Gap or weak GPS at this step',
                      style: TextStyle(color: sun),
                    ),
                ],
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => setState(() => focus = a.peak),
                    child: Text('Peak  ${mph(a.run.maxSpeed)}'),
                  ),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: a.rolling == null
                        ? null
                        : () => setState(() => focus = a.rollingEnd!),
                    child: Text(
                      a.rolling == null
                          ? '10 s unavailable'
                          : 'Best 10 s  ${mph(a.rolling!)}',
                    ),
                  ),
                ),
              ],
            ),
            FilledButton.icon(
              onPressed: elapsed <= 0
                  ? null
                  : () => Navigator.pop(context, (
                      main: a,
                      ghost: b,
                      start: start,
                      end: end,
                    )),
              icon: const Icon(Icons.play_arrow),
              label: Text(
                b == null
                    ? 'Replay selection at 1×'
                    : 'Replay with ghost at 1×',
              ),
            ),
            section('TIMING GATES   /   ${formatClock(elapsed)}'),
            tile(
              Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(when(start)),
                      Text('${ft(alt[start] - alt[end])} net drop'),
                      Text(when(end)),
                    ],
                  ),
                  if (n > 0)
                    RangeSlider(
                      min: 0,
                      max: n.toDouble(),
                      values: RangeValues(
                        (start - a.first).toDouble(),
                        (end - a.first).toDouble(),
                      ),
                      onChanged: (r) {
                        if (r.end.round() > r.start.round()) {
                          setState(() {
                            start = a.first + r.start.round();
                            end = a.first + r.end.round();
                          });
                        }
                      },
                    ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: focus < end
                            ? () => setState(() => start = focus)
                            : null,
                        child: const Text('Start here'),
                      ),
                      TextButton(
                        onPressed: focus > start
                            ? () => setState(() => end = focus)
                            : null,
                        child: const Text('End here'),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          start = a.first;
                          end = a.last;
                        }),
                        child: const Text('Reset'),
                      ),
                    ],
                  ),
                  Text(
                    ok
                        ? 'Trim the replay only. Original times and stats stay intact.'
                        : 'Includes weak or missing GPS. This elapsed time still counts the gap.',
                    style: TextStyle(color: ok ? muted : sun, fontSize: 12),
                  ),
                ],
              ),
            ),
            section('SPEED ZONES   /   WHOLE RUN'),
            tile(
              Column(
                children: [
                  if (a.valid > 0)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Row(
                        children: [
                          for (int i = 0; i < 4; i++)
                            if (a.zones[i] > 0)
                              Expanded(
                                flex: a.zones[i],
                                child: Container(height: 14, color: _zone[i]),
                              ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  for (final (i, label) in [
                    'Under 5',
                    '5 to 15',
                    '15 to 25',
                    '25+',
                  ].indexed)
                    row('$label mph', formatClock(a.zones[i])),
                  row('Excluded GPS time', formatClock(a.elapsed - a.valid)),
                ],
              ),
            ),
            section('AVERAGE SPEED   /   TIME QUARTERS'),
            tile(
              Column(
                children: [
                  for (int k = 0; k < 4; k++)
                    row(
                      '${formatClock(a.elapsed * k ~/ 4)} – ${formatClock(a.elapsed * (k + 1) ~/ 4)}',
                      a.times[k] == 0 ? '—' : mph(a.sectors[k] / a.times[k]),
                    ),
                ],
              ),
            ),
            section('GPS QUALITY   /   ${a.count} FIXES'),
            tile(
              Column(
                children: [
                  row(
                    'Median accuracy',
                    a.precision == null ? 'Unknown' : '±${ft(a.precision!)}',
                  ),
                  row(
                    'Missing accuracy',
                    '${a.count - a.accuracies.length} fixes',
                  ),
                  row('Over 25 m error', '${a.weak} fixes'),
                  row(
                    'Typical interval',
                    '${(a.cadence / 1000).toStringAsFixed(2)} s',
                  ),
                  row(
                    'Longest interval',
                    '${(a.longest / 1000).toStringAsFixed(2)} s',
                  ),
                  row('Breaks or large gaps', '${a.holes}'),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 14),
              child: Text(
                'Elapsed includes stops between detected endpoints. Moving excludes low motion. Stops before and after a run are outside these times. Times use your phone’s time zone. Speed and altitude are smoothed. Best 10 s is a rolling average ending at a fix. Zones use the mean of successive fixes. These summaries omit breaks, jumps, intervals over 8 s and known GPS error over 25 m. Unknown accuracy is retained.',
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Plot extends CustomPainter {
  final RunMetrics a;
  final RunMetrics? b;
  final int focus, chart, total;
  _Plot(this.a, this.b, this.focus, this.chart, this.total);
  @override
  void paint(Canvas c, Size s) {
    final items = [a, ?b];
    double read(RunMetrics r, int i) => switch (chart) {
      0 => r.day.speed[i],
      1 => r.day.altitude[i],
      _ => r.day.points[i].accuracy,
    };
    double low = chart == 1 ? double.infinity : 0, high = -double.infinity;
    for (final r in items) {
      for (int i = r.first; i <= r.last; i++) {
        final v = read(r, i);
        if (!v.isFinite || (chart == 2 && v < 0)) continue;
        low = m.min(low, v);
        high = m.max(high, v);
      }
    }
    final pen = Paint()..color = Colors.white12;
    for (int j = 0; j <= 4; j++) {
      c.drawLine(
        Offset(0, j * s.height / 4),
        Offset(s.width, j * s.height / 4),
        pen,
      );
    }
    if (!high.isFinite) return;
    double x(RunMetrics r, int i) => r.ms(i) * s.width / m.max(total, 1);
    double y(double v) =>
        s.height - 4 - (v - low) * (s.height - 8) / m.max(1, high - low);
    for (final r in items.reversed) {
      final p = Path();
      bool open = false;
      for (int i = r.first; i <= r.last; i++) {
        final v = read(r, i);
        if (!v.isFinite || (chart == 2 && v < 0)) {
          open = false;
          continue;
        }
        if (!open ||
            r.skipped.contains(i) && chart != 2 ||
            chart == 2 &&
                i > r.first &&
                (r.ms(i) - r.ms(i - 1) > 8000 || r.clock.jump[i])) {
          p.moveTo(x(r, i), y(v));
        } else {
          p.lineTo(x(r, i), y(v));
        }
        open = true;
      }
      c.drawPath(
        p,
        pen
          ..color = r == a ? ice : _pink
          ..strokeWidth = 2.3
          ..style = PaintingStyle.stroke,
      );
    }
    final u = x(a, focus);
    c.drawLine(
      Offset(u, 0),
      Offset(u, s.height),
      pen
        ..strokeWidth = 1
        ..color = Colors.white,
    );
    final value = read(a, focus);
    if (value.isFinite && (chart != 2 || value >= 0)) {
      c.drawCircle(Offset(u, y(value)), 4, pen..style = PaintingStyle.fill);
    }
  }

  @override
  bool shouldRepaint(_Plot old) =>
      a != old.a || b != old.b || focus != old.focus || chart != old.chart;
}
