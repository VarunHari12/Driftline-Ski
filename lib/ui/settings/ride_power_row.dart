import 'package:material_ui/material_ui.dart';

import '../../services/ride_power.dart';
import '../widgets.dart';

class RidePowerRow extends StatelessWidget {
  const RidePowerRow({super.key});
  @override
  Widget build(BuildContext context) {
    final p = RidePower.shared;
    return ListenableBuilder(
      listenable: p,
      builder: (_, child) => ListRow(
        leading: Icon(
          p.saving ? Icons.battery_saver_outlined : Icons.bolt_rounded,
        ),
        title: 'Battery & performance',
        subtitle: p.summary,
        onTap: () {
          p.refresh();
          showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (_) => const PowerSheet(),
          );
        },
      ),
    );
  }
}

class PowerSheet extends StatelessWidget {
  const PowerSheet({super.key});
  @override
  Widget build(BuildContext context) {
    final p = RidePower.shared;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 24),
        child: ListenableBuilder(
          listenable: p,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Battery & performance',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                '${p.percent == null ? '' : '${p.percent}%   /   '}${p.summary}',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
              const SizedBox(height: 18),
              for (final (mode, title, description, icon) in [
                (
                  RideMode.automatic,
                  'Automatic',
                  'Use Endurance when your phone reports power saver or 20% battery. Return to normal at 25% with power saver off.',
                  Icons.bolt_rounded,
                ),
                (
                  RideMode.endurance,
                  'Endurance',
                  'Lighter 3D terrain, no map shadows and a 30 fps target for replay. Sample optional airtime less often.',
                  Icons.battery_saver_outlined,
                ),
                (
                  RideMode.detail,
                  'Full detail',
                  'Normal map shading, adaptive POV and full-rate airtime estimates even when the battery is low.',
                  Icons.landscape_outlined,
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: p.mode == mode
                        ? Theme.of(context).colorScheme.primary
                              .withValues(alpha: .12)
                        : Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(16),
                    child: ListTile(
                      selected: p.mode == mode,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      leading: Icon(icon),
                      title: Text(title),
                      subtitle: Text(description),
                      trailing: p.mode == mode
                          ? const Icon(Icons.check_circle)
                          : null,
                      onTap: () => p.choose(mode),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              const Text(
                'GPS precision, lift alerts and exported video quality stay the same. Short jumps can be missed in Endurance.',
              ),
              const SizedBox(height: 12),
              Text(
                p.mapOverride == null ? 'The 3D map follows this setting.' : 'Layers → Save power overrides the map. Tap any mode to reset it.',
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
