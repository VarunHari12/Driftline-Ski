# Testing the source beta

> **Software checks are not terrain validation.** Passing tests do not establish that a route is passable, a marker is correctly placed or a location is current. [Safety limits](../SAFETY.md)

## Public safety checks · 1.20.3

On December 29, 2026, Flutter analysis passed and 1,424 tests passed with 150 skipped. An Android release-mode test APK (12003) passed v2 signature verification. All 110 bundled map and license files matched the test inputs. Chromium and WebKit ran the viewer with new payloads for Baker, Stevens, Crystal, Alpental, Whistler, Breckenridge, Alta and Jackson Hole. The Baker checks also exercised the Safety panel, a normal lift card and rejected preview requests. These are software checks, not a field test, a physical device check, a signed Apple build or a legal opinion.

Run `flutter test test/public_safety_test.dart test/terrain_safety_test.dart test/atlas_test.dart`. The public tests activate the same local-edition policy as the mobile entry point. Legacy router tests exercise retained code, not an enabled feature. Check that an upgrade cannot resume a previous route. Verify the Safety button on the 3D map, no directions to pins or friends, no generated route or endpoint bearing on a lift card, and no withdrawn labels in the affected atlas entries. Check the license disclosure offline before entering the app. Test while stationary.

## Earlier builds

For 1.20.2 on December 29, 2026, Flutter analysis passed and **1,420 Flutter tests passed, 150 skipped, none failed**. The Android release-mode test APK (12002) passed v2 signature verification and contained the tested map viewer. The Watch source parsed and the paired project generator and verifier passed. This was not an Xcode compile or a physical phone or Watch test.

Chromium and WebKit exercised the bundled viewer against test payloads for Mt. Baker, Stevens Pass, Alpental, Crystal Mountain, Whistler Blackcomb, Jackson Hole, Breckenridge and Alta. The checks covered opening and cancelling flagged references, warnings after reopening and absence of route actions. Baker checks also exercised the Canyon close-up, ski tour and unofficial layers, route previews and a simulated point beyond the outline. These were browser tests, not live GPS, all-resort coverage or on-snow tests.

For 1.20.1 on December 28, 2026, an isolated Linux checkout passed `flutter analyze --no-pub`, **1,414 Flutter tests with 150 skipped and no failures**, and a separate synthetic same-install database carry check (two days, 480 points, breaks, pressure and altitude offset). Packages were resolved using the offline cache. The GitHub-hosted jobs were not needed for these results.

A local Android release-mode test build produced version 12001 under `org.driftline.baker26`. The APK passed v2 signature verification, listed ARMv7, ARM64 and x86-64, and matched the bundled map assets and GPL file. This is a packaging check, not a public binary release. The paired project generator and its verifier passed for default and sample custom IDs. No Xcode compilation, signed iPhone launch, Watch pairing, real phone battery/GPS test or physical camera test is represented by these results.

Earlier 1.19 and 1.20 previews had additional Android 11 emulator checks, including an in-place update. They are not the same signed product. Automated captures use synthetic positions. The real upstream GPS sample is not included. Server integration tests and opt-in screenshots can be skipped. Some historical tests use injected network clients to check parsing; they do not turn on hosted services in a normal install.

## Historical safety regression checks · 1.20.2 (before routing was paused)

Run `flutter test test/terrain_safety_test.dart test/map_directions_test.dart`. On a stationary test device with networking off:

1. Check a new install and an upgrade. A cold launch must show the notice before onboarding or home. A normal background and resume must not reset it. Check large text and landscape scrolling. Verify the separate Watch notice on a paired build.
2. Open Baker in detailed 3D. Search Gunsight. Cancel, then reopen and acknowledge. Verify there is a repeatable warning on the card, no directions, no endpoint bearings and no **Navigate nearby**. Repeat for a local name with no coordinates and for a community line at a different mountain.
3. Check Unofficial, Area pins, Community and Ski tours start off. Cancel before enabling, then enable and reset. Test the Canyon close-up, an out-of-outline preview, a dropped pin, the simple map and an ordinary lift. Do not ski a route to test the warnings.

## Reproduce

Use Flutter 3.50.4 stable from a fresh checkout. Run `flutter pub get`, `flutter analyze --no-pub`, then `flutter test --no-pub -r expanded`. For a focused check use `flutter test --no-pub test/nearby_test.dart test/nearby_ui_test.dart test/atlas_test.dart test/recorder_test.dart test/wrist_test.dart`. Check any skips separately. For Android and Apple build steps see [Install](../INSTALL.md).

The optional **Actions → Driftline device checks → Run workflow** runs an Android API 35 emulator probe, unsigned Apple build and iPhone simulator launch, or both. It runs only when requested. Use a fork, no credentials. The Android job installs an emulator-only probe with a separate application ID. A simulator cannot test real GPS accuracy or Watch radio reachability. Don't run emulator-reset tools on a personal phone. In a failed run read the first red step, not just the summary.

## Before calling a build field-tested

1. Record OS, hardware, app version and power mode. Start outside with precise location. Lock for 15 minutes, reopen, stop, inspect date, track gaps, saved history and export. Compare battery on the same device over comparable routes; don't infer battery hours from frame counts.
2. With data off, check Baker and one non-Washington atlas entry, label selection, gestures, route gaps, filters, first-person replay and a short exported movie. Check an intentionally unplaced name doesn't offer a false line.
3. With two consenting phones try join, sharing off, sharing on, stop, blocked hotspot, stale pins and reconnection. Check that no report implies live awareness while disconnected. Repeat with a locked screen.
4. On a paired Apple setup verify both profiles, controls, locked-phone summaries and stale-state handling. If testing camera sync, note model, firmware, time zone, codec and whether the recording matches an entire descent.
5. Before an upgrade export tracks. Use the same identity and confirm existing days and settings survive. Report only redacted results, never the private files.
