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
      'Driftline is a work in progress. GPS can drift, boundaries can be misplaced and 3D terrain can hide cliffs. A route may show a connection where there is no way through.',
    ),
    (
      'A line does not mean it’s open',
      'Local names and tracks are unverified. Never use this app to choose a descent or find an exit. Obey signs, ropes, closures and patrol. If unsure, stay out.',
    ),
    (
      'Beyond marked trails',
      'Go with a trained partner. Know your exit. In avalanche terrain each person needs a transceiver, shovel, probe and rescue training. Check current weather and the official avalanche forecast separately. Driftline has no live safety reports.',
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
                  const SizedBox(height: Space.xxl),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.warning,
                      foregroundColor: AppColors.onBright,
                      minimumSize: const Size(0, Sizes.glove),
                      padding: const EdgeInsets.all(Space.lg),
                      textStyle: Theme.of(context).textTheme.bodyMedium!.merge(AppType.button),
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
