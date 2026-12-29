# Driftline

An offline ski and snowboard tracker for iPhone and Android, built around freeride terrain. Explore the mountain in 3D, record a day with your phone locked, then replay a descent from above or from a rider’s point of view. No Driftline account or hosted app server. Built around Mt. Baker but supports most major North American ski resorts.

**1.20.1 · Source beta** — [Install](INSTALL.md) · [Add a mountain](ADD_A_MOUNTAIN.md) · [Report or fix a map issue](CONTRIBUTING.md) · [Privacy](PRIVACY.md)

<p align="center">
  <img src="docs/images/baker.jpg" width="30%" alt="Mt. Baker in 3D with Chair 1, The Chute and nearby unofficial terrain">
  <img src="docs/images/replay.jpg" width="30%" alt="A recorded-line replay with an arrow, playback controls and speed">
  <img src="docs/images/crew.jpg" width="30%" alt="Nearby Friends pins showing a recent position, an older position and the meeting place">
</p>

*Mt. Baker, replay and a meetup. App and browser captures from the 1.16–1.20 series with simulated rider and friend data. [Map credits](assets/baker/NOTICE.md): Data from OpenSkiData / OpenSkiMap.org, © OpenStreetMap contributors ([ODbL](https://www.openstreetmap.org/copyright)), Skimap.org, Who's On First, © Mapterhorn. Overture Maps Foundation, USGS, USDA-FSA NAIP, Mapzen. © ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium.*

## Get it on your phone

Pick a route below. The ZIP under **Code → Download ZIP** contains source code, not an installable iPhone or Android app. No App Store or Play listing is required. For the GitHub build routes, fork the repo and run a manual workflow in your own fork. Never put personal signing keys in GitHub.

| Device | Start here | What you need |
| --- | --- | --- |
| iPhone from Windows | [Build an IPA and use Sideloadly](INSTALL.md#iphone-from-windows) | GitHub, USB, Apple Account. No Mac of your own. |
| iPhone from Mac | [Install with Xcode](INSTALL.md#iphone-from-mac) | Mac, Flutter, Xcode and a signing team |
| Android from Windows | [Build an Android kit and sign locally](INSTALL.md#android-from-windows) | GitHub, Android Studio tools and your own key |
| Android from Windows, macOS or Linux | [Build a local APK](INSTALL.md#android-from-source) | Flutter, JDK 21 and Android SDK |
| Apple Watch | [Pair with the iPhone build](INSTALL.md#apple-watch) | Mac, Xcode and provisioning for both devices |

Windows, macOS and Linux are build hosts, not app targets. There is no browser tracker, Wear OS app, standalone Watch recorder or Windows-only Watch install in this project.

## What to try

- **Map → Resorts** searches 721 bundled entries: 495 US and 226 Canadian. Pinch to zoom, twist to rotate, slide two fingers together to tilt. Tap a run or lift. Look under Layers for slope angle, contours, aspect and local names. Coverage varies: six entries have no downhill centerlines. Baker has extra, partial LiDAR coverage; not every hill has that detail.
- **Track** records GPS fixes and separates runs, lifts and stops. **History** shows runs and lets you replay, mark moments and export. Customize the rider, snowboard or marker. Video export and direct camera Wi‑Fi depend on hardware and codecs. Raw 360° stitching is not supported.
- **Friends** exchanges opt-in positions, statuses and meetup pins directly on a shared local network. No internet is necessary, but GPS alone cannot send a location. Away from that network, only a fresh in-person check-in can update a pin. See [Nearby setup](NEARBY.md).

**Limits:** this edition does not fetch weather, avalanche bulletins, openings, new map layers or cloud backups. Mapped lines, textures, gate labels, angle estimates and community boundaries do not establish access or safe travel. Follow signs, closures and patrol. Test a short locked-screen session before relying on recording. [Test coverage](docs/TESTING.md)

## Contribute

Small fixes are welcome, especially mismatched lift names, a bad trail connection, or a reproducible phone issue. Start with [Contributing](CONTRIBUTING.md). For a new ski area or a substantial map edit, use the [mountain workflow](ADD_A_MOUNTAIN.md). Please keep actual GPS tracks and group invitations out of issues and pull requests.

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```

Use Flutter 3.50.4 stable. The local database, Flutter app, platform bridges, map data and tests are already in this tree. No map generation or service keys are required to build. [Detection](docs/detection.md) · [Atlas reference](ATLAS.md) · [Performance](PERFORMANCE.md)

## License and origins

Driftline is an independent modification of [Fall Line](https://github.com/madmax755/fall-line) by Max Kendall and contributors, not an official release by that project or any resort. **Modified December 25–28, 2026 by Driftline contributors.** [Changes and original notice](UPSTREAM.md).

The software is free to redistribute and modify under the **[GNU GPL version 3 only](LICENSE)**, without warranty. The adapted ski databases are provided under **[ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/)**, not GPL. Independent layers and packages have their own terms. Read [Notices](NOTICE.md) before republishing, especially binary builds.
