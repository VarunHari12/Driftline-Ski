# Where Driftline started

Driftline is an independent fork of [Fall Line by Max Kendall and contributors](https://github.com/madmax755/fall-line). The base snapshot is [e91fce6](https://github.com/madmax755/fall-line/tree/e91fce69cd05a0f763a7f6d760eea3bda846170f). See the [original README](https://github.com/madmax755/fall-line/blob/e91fce69cd05a0f763a7f6d760eea3bda846170f/README.md). Its store, server, support and privacy information describes the original project, not Driftline.

## Modification notice — December 25–29, 2026

Driftline contributors modified the app entry points, local storage integration, recording and fix handling, UI, replay, sharing, platform integrations and tests. Added offline North American maps and review tools, WebGL terrain and replay, nearby groups and QR check-ins, camera integration, phone media export and a paired watchOS companion. Replaced upstream branding, signing and deployment configuration. Excluded the original server, store materials and website. Server client parsers retained in source are not active services. See [Privacy](PRIVACY.md).

The December 28 public-source patch (1.20.1) adds bundled legal notices, synthetic replacements for five resort/operations fixtures, and documentation for building directly from a fork. It omits a real upstream GPS example, proprietary report snapshots and 650 supplemental resort-listing search terms. It keeps the 721 directory entries and the app IDs used by 1.20.0. This is a fresh source import, not a claim that the upstream code was written here.

The December 29 safety patch (1.20.2) adds launch notices to the phone and optional Watch, repeats precautions on map selections, changes default map layers, removes nearby routing shortcuts, and restricts route and meetup suggestions. It changes no surveyed geometry and adds no service or sign-in.

The December 29 public risk-reduction patch (1.20.3) suspends automatic route guidance in the public app, adds offline warranty and safety information, and removes disputed map features at three Washington ski areas. Source data, search entries, review exclusions and pitch comparisons were updated together. See the [advisory](SAFETY.md#map-advisory). No license change.

## Original upstream license notice

Fall Line is free software: you can redistribute it and/or modify it under the terms of the GNU
General Public License, version 3, as published by the Free Software Foundation. It is distributed
in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. The full text is in [`LICENSE`](LICENSE).

This covers the app, the friend server and the website in this repository. Map data is
© OpenStreetMap contributors under the Open Database Licence; the other data the app uses is
credited in the app under Settings → About → *Map and data credits*.
