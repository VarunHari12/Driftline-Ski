import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// In-memory only, above the navigator and independent of tutorial state.
/// The recorder can reconnect while the notice is on screen.
class LaunchSafetyGate extends StatefulWidget {
  final Widget child;
  const LaunchSafetyGate({super.key, required this.child});

  @override
  State<LaunchSafetyGate> createState() => _LaunchSafetyGateState();
}

class _LaunchSafetyGateState extends State<LaunchSafetyGate> {
  bool _seen = false;
  @override
  Widget build(BuildContext context) => _seen
      ? widget.child
      : _Notice(onRead: () => setState(() => _seen = true));
}

/// No saved preference: cancel, back and a new selection never count as consent.
Future<bool> reviewTerrain(BuildContext context, String name) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        fullscreenDialog: true,
        builder: (ctx) => _Notice(
          name: name.isEmpty ? 'Unverified terrain' : name,
          onRead: () => Navigator.pop(ctx, true),
        ),
      ),
    ) ??
    false;

const terrainReminder =
    'Reference only. Stay with a trained partner. Know your route and exit. In avalanche terrain, each person needs a transceiver, shovel, probe and rescue training.';

class _Notice extends StatelessWidget {
  final String? name;
  final VoidCallback onRead;
  const _Notice({this.name, required this.onRead});

  static const _launch = [
    (
      'Maps can be wrong',
      'For recording and replay only. GPS can drift and maps can hide cliffs or show false connections. Following them can cause serious injury or death. Directions are disabled.',
    ),
    (
      'A line does not mean it’s open',
      'Never follow a label, track or friend marker to choose a descent or exit. Obey signs, ropes, closures and patrol. If unsure, stay out.',
    ),
    (
      'Beyond marked trails',
      'Know your exit. Go with a trained partner. In avalanche terrain each person needs a transceiver, shovel, probe and rescue skills. Check the official forecast separately.',
    ),
  ];
  static const _terrain = [
    (
      'Stop if you’re unsure',
      'Names, tracks, GPS and boundaries can be wrong. Cliffs, tree wells, creeks and avalanches can kill. Follow signs and patrol. Never enter closed terrain.',
    ),
    (
      'Never go alone',
      'Go with a trained partner. Keep each other in sight in deep snow. Expose only one person at a time to avalanche terrain.',
    ),
    (
      'Carry rescue gear',
      'In avalanche terrain, each person needs a working avalanche transceiver, shovel and probe. Check transceivers together. Get avalanche training and practice companion rescue.',
    ),
    (
      'Know your way out',
      'Verify access, route, exit and a backup plan independently. Share your plan and return time. Check current weather, snow and the official avalanche forecast. Turn back if uncertain.',
    ),
    (
      'Out of bounds is backcountry',
      'Even near lifts, don’t count on patrol, avalanche control, phone service or rescue. Gear and tracks do not make a slope safe.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final detail = name != null;
    return Scaffold(
      backgroundColor: AppColors.surfaceLow,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 490),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: AppColors.warning,
                        size: Sizes.iconLg,
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Text(
                          detail ? 'TERRAIN WARNING' : 'DRIFTLINE  /  BETA',
                          style: AppType.overline.copyWith(
                            color: AppColors.warning,
                          ),
                        ),
                      ),
                      if (detail)
                        IconButton(
                          tooltip: 'Cancel',
                          onPressed: () => Navigator.pop(context, false),
                          icon: const Icon(Icons.close),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  Semantics(
                    header: true,
                    child: Text(
                      detail
                          ? name!
                          : 'Do not use Driftline for navigation or safety',
                      style: AppType.title.copyWith(fontSize: 29),
                    ),
                  ),
                  if (detail)
                    const Padding(
                      padding: EdgeInsets.only(top: Space.sm),
                      child: Text(
                        'Reference only. Not a route or permission to enter.',
                        style: AppType.body,
                      ),
                    ),
                  for (final (title, text) in detail ? _terrain : _launch) ...[
                    const SizedBox(height: Space.xl),
                    Text(title, style: AppType.heading),
                    const SizedBox(height: Space.xs),
                    Text(
                      text,
                      style: AppType.body.copyWith(color: AppColors.queue),
                    ),
                  ],
                  if (!detail) ...[
                    const SizedBox(height: Space.lg),
                    const Text(
                      'No warranty to the extent permitted by law. Driftline cannot call for rescue.',
                      style: AppType.body,
                    ),
                    const _LimitsDisclosure(),
                  ],
                  const SizedBox(height: Space.lg),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.warning,
                      foregroundColor: AppColors.onBright,
                      minimumSize: const Size(0, Sizes.glove),
                      padding: const EdgeInsets.all(Space.lg),
                      textStyle: Theme.of(context).textTheme.bodyMedium!
                          .merge(AppType.button),
                    ),
                    onPressed: onRead,
                    child: Text(
                      detail ? 'I understand · View only' : 'I understand',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const safetySummary =
    'This experimental map may omit cliffs, misplace labels or falsely suggest a passage. It is not checked by patrol. No live closures, hazard alerts, avalanche bulletins or boundary alarms. Friends may be stale or disconnected. Contact patrol or local emergency services directly for help.';
const advisory =
    'Earlier versions and screenshots may show disputed markers at Mt. Baker, a Stevens Pass exit and Alpental connections. Do not follow them. This version withholds those features, not every possible error. No area has been certified safe.';
const warrantySummary =
    'The software is supplied as is. GPLv3 sections 15–17 disclaim warranties and limit liability only to the extent permitted by applicable law. No accuracy, availability, fitness for navigation, support or updates are promised. Reading this notice is not a release of legal claims or a restriction on your open-source rights.';

Future<void> showSafetyLimits(BuildContext context) => Navigator.of(context)
    .push<void>(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Safety & map limits')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(Space.xl),
              children: const [
                Text(
                  'Do not use for navigation or rescue',
                  style: AppType.title,
                ),
                SizedBox(height: Space.lg),
                Text(terrainReminder, style: AppType.body),
                _LimitsDisclosure(initiallyOpen: true),
              ],
            ),
          ),
        ),
      ),
    );

class _LimitsDisclosure extends StatefulWidget {
  const _LimitsDisclosure({this.initiallyOpen = false});
  final bool initiallyOpen;
  @override
  State<_LimitsDisclosure> createState() => _LimitsDisclosureState();
}

class _LimitsDisclosureState extends State<_LimitsDisclosure> {
  late bool open = widget.initiallyOpen;
  late final Future<String> terms = rootBundle.loadString('LICENSE').then((
    text,
  ) {
    final start = text.indexOf('15. Disclaimer of Warranty.');
    final stop = text.indexOf(
      'END OF TERMS AND CONDITIONS',
      start < 0 ? 0 : start,
    );
    return start >= 0 && stop > start
        ? text.substring(start, stop).trim()
        : text;
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextButton.icon(
        onPressed: () => setState(() => open = !open),
        icon: Icon(open ? Icons.expand_less : Icons.expand_more),
        label: const Text('Known issues & warranty limits'),
      ),
      if (open) ...[
        const Text(advisory, style: AppType.body),
        const SizedBox(height: Space.lg),
        const Text(safetySummary, style: AppType.body),
        const SizedBox(height: Space.lg),
        const Text(warrantySummary, style: AppType.body),
        const SizedBox(height: Space.lg),
        const Text(
          'GNU GPL v3 · Full text in Settings → Open-source licences',
          style: AppType.caption,
        ),
        const SizedBox(height: Space.md),
        FutureBuilder<String>(
          future: terms,
          builder: (_, snap) => Text(
            snap.data ??
                (snap.hasError
                    ? 'See Settings → Open-source licences.'
                    : 'Reading the bundled license…'),
            style: AppType.caption,
          ),
        ),
        TextButton(
          onPressed: () => setState(() => open = false),
          child: const Text('Close details'),
        ),
      ],
    ],
  );
}
