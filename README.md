# Driftline · Offline 3D maps for freeride skiers and snowboarders

> [!WARNING]
> **Work in progress. Do not rely on Driftline for navigation or safety.**
>
> I can’t promise the maps are accurate, even at Mt. Baker. A run can be in the wrong place, a cliff can be missing, and a route can appear to connect where there’s no way through. A line or pin does **not** mean terrain is open, in bounds, patrolled or safe. Follow posted signs, closures and ski patrol. [What the map can get wrong](SAFETY.md)

> **Safety update · December 29, 2026.** Do not follow directions, tracks or screenshots from earlier versions. In 1.20.3 I paused automatic directions and withheld disputed map features at Mt. Baker, Stevens Pass and Alpental. Other errors can remain. [Affected features and older builds](SAFETY.md#map-advisory) · [Warranty and liability limits](NOTICE.md#warranty-and-liability)

I started Driftline because I ski **Mt. Baker, Washington**, and wanted to look back at the lines I skied between marked runs. I wanted to tilt the mountain, see the terrain around my GPS track and put local names to the places I’d been.

This is a free, open-source fork of [Fall Line](https://github.com/madmax755/fall-line) for **iPhone and Android**. I’ve only tested it on snow for a few days. I work on it when I need something for my own skiing, so don’t count on regular updates or quick fixes.

**Know your mountain better than I do?** I’m sharing this as a starting point. [Fork the project](https://github.com/VarunHari12/Driftline-Ski/fork), [check your local map](ADD_A_MOUNTAIN.md) and build on it. If you don’t code, [report a map error](https://github.com/VarunHari12/Driftline-Ski/issues/new?template=map.md). One well-sourced correction helps.

**721 US and Canadian ski area entries, not 721 verified maps.** [Install the beta](INSTALL.md) · [Safety limits](SAFETY.md) · [Privacy](PRIVACY.md)

<p align="center">
  <img src="docs/images/gunsight.jpg" width="30%" alt="Mt. Baker: Gunsight marked as an approximate unofficial area near Chair 1, with alternate local names">
  <img src="docs/images/slope.jpg" width="31.5%" alt="Slope angle overlay around The Canyon at Baker, with unofficial labels and an access reminder">
  <img src="docs/images/replay.jpg" width="30%" alt="A GPS replay in 3D with a heading arrow, playback controls and speed">
</p>

*Gunsight near Chair 1 · Slope angle at The Canyon · 3D replay. App and browser captures from the 1.14–1.20 series with simulated rider data.*

*[Map credits](assets/baker/NOTICE.md): Data from OpenSkiData / OpenSkiMap.org, © OpenStreetMap contributors ([ODbL](https://www.openstreetmap.org/copyright)), Skimap.org, Who's On First, © Mapterhorn. Overture Maps Foundation, USGS, USDA-FSA NAIP, Mapzen. © ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium.*

## Review a day at Mt. Baker in 3D

1. **Look up a local name.** Open Mt. Baker in 3D, tap the mountain name and search for **Gunsight**. The ring marks a general area, not a drop-in. Try **Pan Face** to see a named face rather than a guessed path down it. Use **Unofficial**, **Local** and **Community** to separate local names and community traces from graded runs.
2. **Compare terrain layers.** Pinch to zoom, twist to rotate and slide two fingers together to tilt. In **Layers**, switch between **Topo** for 10 m contours, **Slope** for estimated pitch and **Aspect** for the direction a face points. The angles come from a model, not the current snow surface.
3. **Replay a recorded track.** GPS can drift or drop out. Bring a saved day back onto the map with **Mine**, or open **History → day → Replay in 3D** to follow a run from above or from a rider’s point of view.

> **These are references, not routes.** Version 1.20.3 warns at launch and again when you open a flagged feature. Unofficial lines, area pins, community traces and ski tours start hidden in detailed 3D. A nearby trail can be on the other side of a cliff. The public build does not offer route previews or guidance to runs, friends or pins. A missing warning does **not** mean the terrain is safe. [Read the limits and precautions](SAFETY.md).

## Beyond Baker

**Map → Resorts** includes **495 US and 226 Canadian entries**, from Crystal Mountain and Jackson Hole to Whistler Blackcomb and Revelstoke. Baker has the most local detail, including LiDAR coverage on parts of the mountain. Other areas vary. The community layer includes **318 line traces and 42 area outlines across 94 maps**. Six directory entries have no mapped downhill runs. [How the maps were built](ATLAS.md) · [Baker in 3D](docs/images/baker.jpg)

## Get it on your phone

**1.20.3 · Experimental source beta for recording and review.** [Read the safety limits](SAFETY.md) before building. The ZIP under **Code → Download ZIP** contains source code, not an installable iPhone or Android app. No App Store or Play listing is required. For the GitHub build routes, fork the repo and run a manual workflow in your own fork. Never put personal signing keys in GitHub.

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

A local name can be useful even when an exact location isn’t known. Leave it unplaced rather than guessing a route. For code fixes and phone bug reports, start with [Contributing](CONTRIBUTING.md). For a new ski area or a substantial map edit, use the [mountain workflow](ADD_A_MOUNTAIN.md). Please keep actual GPS tracks and group invitations out of issues and pull requests.

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```

Use Flutter 3.50.4 stable. The local database, Flutter app, platform bridges, map data and tests are already in this tree. No map generation or service keys are required to build. [Detection](docs/detection.md) · [Atlas reference](ATLAS.md) · [Performance](PERFORMANCE.md)

## License and origins

Driftline is an independent modification of [Fall Line](https://github.com/madmax755/fall-line) by Max Kendall and contributors, not an official release by that project or any resort. This ski project is unaffiliated with Driftline Analytics. **Modified December 25–29, 2026 by Driftline contributors.** [Changes and original notice](UPSTREAM.md).

The software is free to redistribute and modify under the **[GNU GPL version 3 only](LICENSE)**, without warranty. The adapted ski databases are provided under **[ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/)**, not GPL. Independent layers and packages have their own terms. Read [Notices](NOTICE.md) before republishing, especially binary builds.
