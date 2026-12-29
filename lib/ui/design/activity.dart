import 'package:material_ui/material_ui.dart';

import '../../core/motion_classifier.dart';
import '../../services/kit.dart';
import 'tokens.dart';

/// Colour, label and icon of an [Activity]: the same everywhere a state is
/// shown (Track, map markers, friends, the live strip).
Color activityColor(Activity a) => switch (a) {
      Activity.skiing => AppColors.skiing,
      Activity.lift => AppColors.lift,
      Activity.idle => AppColors.idle,
    };

bool get _board => Locker.worn.value.board;

/// The rider's own sport, from the locker.
IconData get rideIcon => _board ? Icons.snowboarding : Icons.downhill_skiing;

/// Capitals, for badges.
String activityLabel(Activity a) => switch (a) {
      Activity.skiing => _board ? 'RIDING' : 'SKIING',
      Activity.lift => 'ON A LIFT',
      Activity.idle => 'STOPPED',
    };

/// Sentence case, for running text and screen readers.
String activityText(Activity a) => switch (a) {
      Activity.skiing => _board ? 'Riding' : 'Skiing',
      Activity.lift => 'On a lift',
      Activity.idle => 'Stopped',
    };

IconData activityIcon(Activity a) => switch (a) {
      Activity.skiing => rideIcon,
      Activity.lift => AppIcons.lift,
      Activity.idle => Icons.pause_circle_outline,
    };
