# Driftline · Offline 3D maps for freeride skiers and snowboarders

I built Driftline for my home mountain, **Mt. Baker, Washington**. I wanted a map that could answer the questions I had on the chair: Where’s that cliff band locals call Gunsight? Which side of the ridge did I ski on my last lap through the trees?

Driftline is a free, open-source fork of [Fall Line](https://github.com/madmax755/fall-line) for **iPhone and Android**. Look up local names and unofficial lines, tilt the mountain to see how the pitch changes, then replay your own GPS track in 3D. Maps and recording work offline without an account or a server.

**721 US and Canadian ski area entries** · [Install the beta](INSTALL.md) · [Correct a map](https://github.com/VarunHari12/Driftline-Ski/issues/new?template=map.md) · [Add your mountain](ADD_A_MOUNTAIN.md) · [Privacy](PRIVACY.md)

<p align="center">
  <img src="docs/images/gunsight.jpg" width="30%" alt="Mt. Baker: Gunsight marked as an approximate unofficial area near Chair 1, with alternate local names">
  <img src="docs/images/slope.jpg" width="31.5%" alt="Slope angle overlay around The Canyon at Baker, with unofficial labels and an access reminder">
  <img src="docs/images/replay.jpg" width="30%" alt="A GPS replay in 3D with a heading arrow, playback controls and speed">
</p>

*Gunsight near Chair 1 · Slope angle at The Canyon · 3D replay. App and browser captures from the 1.14–1.20 series with simulated rider data.*

*[Map credits](assets/baker/NOTICE.md): Data from OpenSkiData / OpenSkiMap.org, © OpenStreetMap contributors ([ODbL](https://www.openstreetmap.org/copyright)), Skimap.org, Who's On First, © Mapterhorn. Overture Maps Foundation, USGS, USDA-FSA NAIP, Mapzen. © ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium.*

## Explore Mt. Baker in 3D

1. **Look up a local name.** Open Mt. Baker in 3D, tap the mountain name and search for **Gunsight**. The ring marks a general area, not a drop-in. Try **Pan Face** to see a named face rather than a guessed path down it. Use **Unofficial**, **Local** and **Community** to separate local names and community traces from graded runs.
2. **Read the terrain.** Pinch to zoom, twist to rotate and slide two fingers together to tilt. In **Layers**, switch between **Topo** for 10 m contours, **Slope** for estimated pitch and **Aspect** for the direction a face points. Move the crosshair across a roll to see how quickly the angle changes.
3. **See what you rode.** Record with your phone locked. Bring a saved day back onto the map with **Mine**, or open **History → day → Replay in 3D** to follow a run from above or from a rider’s point of view.

> **A local name is not a route recommendation.** Unofficial lines can cross cliffs, closures or unpatrolled terrain. The map does not verify entrances, boundaries, snow stability or what’s open. Follow posted signs and patrol instructions, and check the current avalanche forecast separately.

## Beyond Baker

**Map → Resorts** includes **495 US and 226 Canadian entries**, from Crystal Mountain and Jackson Hole to Whistler Blackcomb and Revelstoke. Baker has the most local detail, including LiDAR coverage on parts of the mountain. Other areas vary. The community layer includes **318 line traces and 42 area outlines across 94 maps**. Six directory entries have no mapped downhill runs. [How the maps were built](ATLAS.md) · [Baker in 3D](docs/images/baker.jpg)

**Know your mountain?** If a name is off, a line belongs on the other side of a ridge, or a road shows up as a run, [open a map issue](https://github.com/VarunHari12/Driftline-Ski/issues/new?template=map.md) with a public source. No coding needed. Forks and pull requests are welcome.

## Get it on your phone

**1.20.1 · Source beta.** Pick a route below. The ZIP under **Code → Download ZIP** contains source code, not an installable iPhone or Android app. No App Store or Play listing is required. For the GitHub build routes, fork the repo and run a manual workflow in your own fork. Never put personal signing keys in GitHub.

| Device | Start here | What you need |
| --- | --- | --- |
| iPhone from Windows | [Build an IPA and use Sideloadly](INSTALL.md#iphone-from-windows) | GitHub, USB, Apple Account. No Mac of your own. |
| iPhone from Mac | [Install with Xcode](INSTALL.md#iphone-from-mac) | Mac, Flutter, Xcode and a signing team |
| Android from Windows | [Build an Android kit and sign locally](INSTALL.md#android-from-windows) | GitHub, Android Studio tools and your own key |
| Android from Windows, macOS or Linux | [Build a local APK](INSTALL.md#android-from-source) | Flutter, JDK 21 and Android SDK |
| Apple Watch | [Pair with the iPhone build](INSTALL.md#apple-watch) | Mac, Xcode and provisioning for both devices |

Windows, macOS and Linux are build hosts, not app targets. There is no browser tracker, Wear OS app, standalone Watch recorder or Windows-only Watch install in this project.

## Tracking and meetups

- **Track** records GPS fixes and separates runs, lifts and stops. **History** shows runs and lets you replay, mark moments and export. Customize the rider, snowboard or marker. Video export and direct camera Wi‑Fi depend on hardware and codecs. Raw 360° stitching is not supported.
- **Friends** exchanges opt-in positions, statuses and meetup pins directly on a shared local network. No internet is necessary, but GPS alone cannot send a location. Away from that network, only a fresh in-person check-in can update a pin. See [Nearby setup](NEARBY.md) · [Meetup screenshot](docs/images/crew.jpg).

**Limits:** this edition does not fetch weather, avalanche bulletins, openings, new map layers or cloud backups. Test a short locked-screen session before relying on recording. [Test coverage](docs/TESTING.md)

## Contribute

For code fixes and phone bug reports, start with [Contributing](CONTRIBUTING.md). For a new ski area or a substantial map edit, use the [mountain workflow](ADD_A_MOUNTAIN.md). Please keep actual GPS tracks and group invitations out of issues and pull requests.

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```

Use Flutter 3.50.4 stable. The local database, Flutter app, platform bridges, map data and tests are already in this tree. No map generation or service keys are required to build. [Detection](docs/detection.md) · [Atlas reference](ATLAS.md) · [Performance](PERFORMANCE.md)

## License and origins

Driftline is an independent modification of [Fall Line](https://github.com/madmax755/fall-line) by Max Kendall and contributors, not an official release by that project or any resort. This ski project is unaffiliated with Driftline Analytics. **Modified December 25–28, 2026 by Driftline contributors.** [Changes and original notice](UPSTREAM.md).

The software is free to redistribute and modify under the **[GNU GPL version 3 only](LICENSE)**, without warranty. The adapted ski databases are provided under **[ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/)**, not GPL. Independent layers and packages have their own terms. Read [Notices](NOTICE.md) before republishing, especially binary builds.
