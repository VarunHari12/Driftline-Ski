#!/usr/bin/env bash
# Use on a clean, separate Mac checkout. Prepare the personal paired build,
# without HealthKit. Signing still happens with the user's team in Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."
flutter pub get
if /usr/libexec/PlistBuddy -c 'Print :com.apple.developer.healthkit' ios/Runner/Runner.entitlements >/dev/null 2>&1;then
  /usr/libexec/PlistBuddy -c 'Delete :com.apple.developer.healthkit' ios/Runner/Runner.entitlements
fi
export WATCH_VERSION="${WATCH_VERSION:-$(sed -n 's/^version: \([^+]*\)+.*/\1/p' pubspec.yaml)}"
export BUILD_NUMBER="${BUILD_NUMBER:-$(sed -n 's/^version: .*+//p' pubspec.yaml)}"
flutter build ios --config-only --release --no-codesign --dart-define=PERSONAL_SIGNING=true --build-name="$WATCH_VERSION" --build-number="$BUILD_NUMBER"
ruby watch/add_watch.rb
ruby watch/verify.rb
