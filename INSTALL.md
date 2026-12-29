# Install Driftline 1.20.3

> [!WARNING]
> **This is a work in progress, not a navigation guide.** A successful build doesn’t verify any trail, boundary or route. Maps may omit cliffs or show connections that don’t exist. Don’t rely on Driftline for access, safety or emergency location. [Read the limits before installing](SAFETY.md).

[Windows → iPhone](#iphone-from-windows) | [Mac → iPhone](#iphone-from-mac) | [Windows → Android](#android-from-windows) | [Local Android build](#android-from-source) | [Apple Watch](#apple-watch) | [Updates](#updates-and-backups) | [Troubleshooting](#troubleshooting)

**Before installing:** this version is for recording, map review and replay. Directions are paused. Earlier builds and shared screenshots may show disputed terrain; [read the map advisory](SAFETY.md#map-advisory). The software is supplied as is, subject to [GPL warranty and liability limits](NOTICE.md#warranty-and-liability). There is no remote recall or automatic update.

**Updating?** [Back up first](#updates-and-backups). Keep your old app installed. This is a source project, not a signed store release. Building uses internet and may use GitHub Actions minutes. The installed tracker needs no Driftline server. The repository already contains the unpacked project. Do **not** upload `Driftline.zip`, create another workflow, or put your Apple login in GitHub.

## Run a GitHub build

Use this for Windows → iPhone or the Android kit. If you own this repo, skip the fork step.

1. Sign into GitHub. On the repository page choose **Fork → Create fork** under your own account. On your copy open **Actions**. If disabled, review `.github/workflows/` first, then enable Actions in your fork. You need write access; you cannot run builds in someone else's repo just by visiting it.
2. Choose **Personal iPhone build** or **Personal Android build** on the left. Select **Run workflow** at the right, choose the default branch, then confirm **Run workflow**. These jobs run by request only. No signing secrets are needed. Check your [Actions usage](https://docs.github.com/en/billing/concepts/product-billing/github-actions) if relevant, especially with private forks and macOS.
3. Refresh and open the new run. Click the job to see its steps. When the run is green, click **Summary** and scroll to **Artifacts**. Download the artifact with the name below. The download is a ZIP. Extract it **once**. `Driftline-source.zip` inside is a copy of the project for that exact build, not the install file. Artifacts expire and may be visible to others with repo access. Keep personal data out of builds.
4. For a later update use **Sync fork → Update branch** on your fork, review any changes, then run the same workflow again. Resolve any divergence first; don't discard your changes.

## iPhone from Windows

For iOS 15 or later, phone only. This build removes the HealthKit entitlement for personal signing. It does not embed the Watch. GitHub supplies the Mac that compiles it. Sideloadly signs the result locally using your account; review that tool's Apple ID and anisette options before use.

1. [Run the iPhone workflow](#run-a-github-build) above. Download **Driftline-personal**. In Windows Downloads, right-click `Driftline-personal.zip` → **Extract All**. Find **`Driftline-unsigned.ipa`**. Do not unzip the IPA or rename a source ZIP to `.ipa`.
2. Get [Sideloadly for Windows](https://sideloadly.io/) and the Apple drivers it specifies. Follow the [current Windows setup](https://sideloadly.io/faq.html) for iTunes/iCloud, including its guidance on Microsoft Store versions. Connect the unlocked iPhone by USB, tap **Trust** on the phone, and check that Sideloadly lists the right device.
3. Drag the IPA **from the extracted folder** onto Sideloadly. Use your Apple Account in that tool, not in this repo. For an update, keep the same signer, account, team and effective bundle ID including any suffix that the signer adds. Click **Start** and complete Apple's prompts. If it wants to delete the installed copy, cancel.
4. On the phone, if asked, go to **Settings → General → VPN & Device Management** and trust your own developer profile. On iOS 16+ enable **Settings → Privacy & Security → Developer Mode** when required, restart, then confirm. Find **Driftline** in App Library or Spotlight.
5. [Test recording](#first-run). Free personal signing usually expires after seven days. Refresh or install over the existing app using the same identity before that date. Re-signing the same IPA does not require rebuilding it.

## iPhone from Mac

You can also use the GitHub IPA route with the Mac version of Sideloadly. For a local build:

1. Install [Flutter 3.50.4 stable](https://docs.flutter.dev/install/archive), Git, [Xcode with iOS support](https://docs.flutter.dev/platform-integration/ios/setup) and CocoaPods if required by your plugins. Launch Xcode once, finish setup and add your Apple Account under **Xcode → Settings → Accounts**. Connect the iPhone, trust the Mac and enable [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) if prompted.
2. Clone your fork or extract **Code → Download ZIP**. Open Terminal in the folder containing `pubspec.yaml`. Use a clean checkout for the commands below, which change entitlements in that checkout. If you want the Watch, use [Apple Watch](#apple-watch) instead.

```sh
flutter doctor -v
flutter pub get
/usr/libexec/PlistBuddy -c 'Delete :com.apple.developer.healthkit' ios/Runner/Runner.entitlements
flutter build ios --config-only --release --no-codesign --dart-define=PERSONAL_SIGNING=true
open ios/Runner.xcworkspace
```

3. If the entitlement was already removed, skip just the `Delete` command. In **Runner → Targets → Runner → Signing & Capabilities** choose automatic signing and your team. For a new install use a unique bundle ID you can provision, for example `com.yourname.driftline`. For an update, match the **actual** installed ID, App ID prefix and team. The source default is `org.driftline.baker26`. Do not commit team or profile changes.
4. Choose the physical iPhone and **Runner** scheme. Set **Product → Scheme → Edit Scheme → Run → Build Configuration → Release** so the app can launch without a debugger. Press **Run**. Trust your profile if requested. Check [First run](#first-run). Renew personal profiles as needed.

## Android from Windows

Android 8.0/API 26 or newer. This route keeps your update key on your own computer. If your phone or location restricts sideloading, use an installation route supported by the device.

1. [Run the Android workflow](#run-a-github-build). Extract **Android-install-kit.zip** to a normal folder. The kit contains `Driftline-Android-base.apk`, `Sign-Android.cmd`, license, instructions and project source. The base APK uses a temporary build certificate, so **do not install it directly** if you want future in-place updates.
2. Install [Android Studio](https://developer.android.com/studio) and use **SDK Manager → SDK Tools** to install Android SDK Build-Tools 37.0.0. The script looks for the Studio JDK under Program Files and the default Android SDK under `%LOCALAPPDATA%\Android\Sdk`. For custom installs set `JAVA_HOME` to JDK 21 and `ANDROID_HOME` to your SDK, then open a new terminal.
3. Inspect `Sign-Android.cmd` before running it. Run it from the extracted folder. On your **first** install, create a key when prompted and keep the password private. Make a separate secure backup of `%USERPROFILE%\.driftline\android.p12` and your password. On an update restore that same key first. Never upload it.
4. After verification succeeds, copy **`Driftline-Install.apk`** to the phone via USB. Open it from Files, permit installation from that source if required, tap **Install**, then turn that permission off. See [First run](#first-run).

## Android from source

Windows, Linux or macOS. Use [Flutter 3.50.4 stable](https://docs.flutter.dev/install/archive), JDK **21** and [Android Studio / SDK tools](https://docs.flutter.dev/platform-integration/android/setup). Install Android SDK Command-line Tools and Platform-Tools. In SDK Manager enable package details: install the API 37 platform, Build-Tools 37.0.0 and NDK 28.2.13676358. If using the CLI with `sdkmanager` on PATH:

```sh
sdkmanager "platforms;android-37.0" "build-tools;37.0.0" "ndk;28.2.13676358" "platform-tools"
flutter doctor --android-licenses
flutter doctor -v
```

Use `flutter config --jdk-dir="PATH_TO_YOUR_JDK_21"` if Flutter found the wrong Java. Clone your fork or extract the source ZIP; in the folder with `pubspec.yaml` run:

```sh
flutter pub get
flutter analyze --no-pub
flutter build apk --release
```

Transfer `build/app/outputs/flutter-apk/app-release.apk` to the phone and install as in step 4 above, or enable USB debugging on your test device and use `adb install -r build/app/outputs/flutter-apk/app-release.apk`. Only use USB debugging on a trusted computer. Start with `flutter build`, not a standalone Gradle invocation; Flutter populates its wrapper files.

**Signing:** without `android/key.properties` the release uses your local debug key. That is for local testing, not a public signing identity. For a lasting install, create your private [Android signing key](https://developer.android.com/studio/publish/app-signing) before the first build. Set `storeFile` (absolute path, forward slashes on Windows), `storePassword`, `keyAlias` and `keyPassword` in a local `android/key.properties` file, one `name=value` per line. Keep the file out of Git and the keystore outside the project. Rebuild with the same key and app ID on updates.

## Apple Watch

The companion requires **watchOS 10+**, a paired iPhone and a Mac with Xcode iOS/watchOS platform support. The phone records the track. Watch controls, stats, refresh and marks are supported in source, not a standalone workout, 3D viewer or Android companion. You need a team that can sign both targets. Free provisioning may not suffice.

1. Follow step 1 of [iPhone from Mac](#iphone-from-mac) for both devices. Pair, unlock and allow Developer Mode on each. Use a separate fresh checkout, not a modified signing tree.
2. From its root, install Ruby’s `xcodeproj` gem if missing. Substitute your actual phone identifier and Apple team ID in the command below. If updating, keep the existing effective identifier. The script configures Flutter, removes HealthKit in this checkout, generates the target and validates embedding.

```sh
gem install xcodeproj --user-install --no-document
PHONE_ID=com.yourname.driftline TEAM_ID=YOURTEAMID bash tool/prepare_watch.sh
open ios/Runner.xcworkspace
```

3. Set automatic signing and the same team for **Runner** and **DriftWrist**. The Watch identifier must be the iPhone identifier plus `.watchkitapp`. Set the Run configurations to **Release**. Run **Runner** on the paired iPhone, then **DriftWrist** on the paired Watch. Check the iPhone Watch app → **My Watch → Available Apps** if necessary. Renew both profiles together.
4. On iPhone allow location first, open Driftline → **Settings → Watch connection**, then tap **Refresh** on Watch. Test start with the phone app visible. Check one mark, a stop, History and reconnection. A timeout does not establish whether the phone acted; check it directly.

## First run

The first screen in 1.20.3 is a safety notice, even if you used an earlier version. Read it while stopped. **I understand** opens the app; it does not grant GPS permission. Reopening a running app normally does not interrupt a recording with another launch notice. The optional Watch companion has a shorter notice. Old builds do not update automatically.

- Grant precise location and notifications. Start a recording outdoors with the app open. If prompted for background location, allow it for locked-screen tracking. On Android check for the recording notification. On iPhone leave Precise Location on. Record for several minutes with the screen locked, reopen, hold Stop, check the date and track in History, then relaunch. Walking may produce a track but no downhill run.
- Open **Map → Resorts → Mt. Baker** in airplane mode. Check that you can rotate and zoom. On Android update System WebView if WebGL 2 is unavailable. Try the simpler view on older hardware.
- Optional: [Friends and meetups](NEARBY.md). Each phone must opt in. Allow iOS Local Network access. A shared hotspot must permit phone-to-phone traffic. GPS recording does not require Friends or internet.

## Updates and backups

**Never uninstall just to update.** Finish recording, use **Settings → Your Data → Export all days** and copy the GPX archive off the device first. Check that your newest day is present. GPX is a fallback for tracks, not a full restore of preferences, media, notes or every sensor value. There is no cloud restore. Keep your current copy until the replacement is verified.

- iPhone: re-sign over the existing app with the same signer, Apple Account, effective bundle ID and team. A new fork, profile or signing option can create a second app. If asked to delete, cancel. After installing check History before skiing again.
- Android: use the same application ID, signing certificate and a nondecreasing version code. The old `.preview` test APK and this default `org.driftline.baker26` build are separate installs; they cannot automatically share storage. Export and import tracks first if switching. The original Fall Line app also has separate storage.
- Moving from a hosted edition: web groups and login state are retired. Create a new local group. Export any server-only days from the original app **before** changing versions.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| No **Run workflow** | Use your fork, enable Actions and check the default branch includes `.github/workflows/`. |
| “Job was not acquired by Runner” | GitHub did not assign a machine. Use **Re-run jobs → Re-run all jobs**. If it repeats, check [GitHub status](https://www.githubstatus.com/) and retry later. A red run has no usable new IPA. |
| No artifact or file missing in Sideloadly | Sign in, open the successful run’s **Summary → Artifacts**, extract `Driftline-personal.zip` once in Explorer and drag `Driftline-unsigned.ipa` itself onto Sideloadly. |
| Windows anisette or device detection errors | Check the [Sideloadly FAQ](https://sideloadly.io/faq.html), Apple software, USB trust and whether iTunes sees your device. Never post credentials or pairing files. |
| Can't install over the existing app | Stop. Confirm previous signing identity, ID and version, and preserve the old install. |
| Black map or missing GPS | Check WebView, precise location and background permissions. On Android test **Apps → Driftline → Battery → Unrestricted** if the OS suspends recording. |

For a reproducible failure see [testing](docs/TESTING.md) and [what to include](CONTRIBUTING.md). Remove GPS, credentials and other personal information before posting.
