# Driftline safety and map limits

> [!WARNING]
> **Do not use Driftline to choose a descent, follow a route, find an exit or decide whether terrain is safe or open.** If the map conflicts with a sign, rope, closure or patrol instruction, ignore the map. If you’re unsure whether you can enter an area, stay out and ask patrol.

I made this for recording days and looking back at freeride laps. It’s an experimental community project with limited on-snow testing. I can’t guarantee accuracy, completeness, current conditions or future updates. No resort or patrol endorsement is implied.

## Map advisory

**December 29, 2026 · Public source 1.20.3.** Do not follow earlier routes, screenshots or suggested connections. A nearby line can be separated from you by a cliff, creek, closure or uncontrolled terrain. These are reports of possible errors, not verified replacements or findings about what is open.

| Area | What was withheld pending independent review |
| --- | --- |
| Mt. Baker | Four approximate labels: Chicken Ridge, Gunner’s Ridge, The Pillows and Willows. The names and placements were disputed. No substitute coordinates were guessed. |
| Stevens Pass | Tye Bowl Exit. Its depiction could imply a distinct trail or a way out. Cliff detail in the surrounding terrain may be incomplete. |
| Alpental | Two Edelweiss Bowl sections and the Gunmount section. Their displayed relationship was questioned. The lift is a separate feature. Modeled tree cover may be misleading. |

The public app no longer generates route previews, turn cues or directions to people, pins, lifts, runs or meetups. Recording, map browsing, GPS display and replay remain. **There is no live or guaranteed safety service.** A visible trace is not an instruction to follow it. Pausing directions does not fix underlying geometry, tree cover or cliffs. These are not the only places where data may be wrong.

Older installed apps, screenshots, saved personal data, independent forks and previous commits are not recalled or updated remotely. Do not rely on their map content. To get this change, check the source version, [back up your data and install the updated build](INSTALL.md#updates-and-backups). Builds from other sources may behave differently.

**How to review these limits:** read the launch notice, expand **Known issues & warranty limits**, use **Safety** in detailed 3D, or open **Settings → Safety & map limits**. See [warranty and liability](NOTICE.md#warranty-and-liability). Acknowledgment is not a liability waiver.

## Local lines, unofficial areas and backcountry

**Stop somewhere safe before using the screen.** Treat an unverified name as a label, not an invitation to ski there. Unofficial does not necessarily mean out of bounds. Out of bounds **is** backcountry, even if a chairlift is visible. Tracks and an open gate do not establish a safe return.

- Go with a capable, trained partner. In deep snow keep each other in sight. Avoid tree wells. Expose only one person at a time to avalanche terrain, and regroup away from avalanche paths and runouts.
- Everyone in avalanche terrain needs a working avalanche transceiver, shovel and probe. Check transceivers as a group. Get avalanche education and practice companion rescue. Gear alone does not make a route safe.
- Know the terrain, route, exit, alternatives and turnaround plan independently of the app. Check current access rules, weather, snow and the official regional avalanche forecast. Leave your plan and return time with someone. Do not count on cell service, patrol, avalanche control or rescue outside the ski area. If unsure, stay out.

Read the original guidance: [Avalanche Canada](https://avalanche.ca/pages/avalanche-risk-reduction-procedures) · [Avalanche.org: lift-access backcountry](https://avalanche.org/avalanche-encyclopedia/terrain/lift-access-backcountry-sidecountry/) · [Baker boundary crossing policy](https://www.mtbaker.us/safety-education/mountain-safety/backcountry-policy/) · [Baker Canyon, Gunners and Extreme Danger rules](https://www.mtbaker.us/safety-education/mountain-safety/extreme-danger-gunners-canyon-zones/) · [Tree wells and deep snow](https://www.mtbaker.us/safety-education/mountain-safety/tree-well-deep-snow-safety/). Check the current rules where you ride. These are not universal resort policies.

## When the app warns

The phone shows a notice on each cold launch. The optional Watch shows a short version. In detailed 3D the app asks again before opening flagged references or enabling unofficial or touring overlays. **Cancel** leaves the selection unopened. Tap the warning on its card to read it again. There is no “never show again.”

**This is not a boundary alarm.** The checks use tags, names, available outlines and sampled points. A line can cross a hazard between samples. The map cannot reliably tell if you are crossing a rope or whether a recorded track, pin, meeting spot or unlabeled area is hazardous. You can still see features while panning or replaying without a separate full-screen prompt for each one. Never assume a lack of warnings means anything is open, patrolled, in bounds or safe.

## What can go wrong

| What you see | What it can’t tell you |
| --- | --- |
| A named run, local label or dotted ring | A familiar name may be misplaced. A ring is not a surveyed boundary or an entrance. Gunsight at Baker is an approximate area, not a drop-in. |
| A route, turn prompt or **Navigate nearby** in older builds | A suggested connection may be wrong. A nearby trail can be separated from the target by cliffs, gullies or a closure. A past GPS track is not a recommended route. |
| A boundary, gate, grade or **Check access** label | Lines may be missing, outdated or unofficial. The app does not confirm permission, patrol coverage, current openings or a safe way back. A missing warning does not mean access is allowed. |
| A 3D view, slope color or first-person replay | Elevation samples can smooth over cliffs and cannot reliably show overhangs. Trees and snow are modeled. A camera path cannot establish a clear landing or a passable gap. Slope colors are not avalanche forecasts. |
| Your dot, a friend’s pin or a meetup | GPS may drift, jump across a ridge or stop updating. A last known position may be stale. Friends is not a rescue system and does not alert patrol. |

## Use current information

Check the operator’s current map and notices, on-mountain signs and patrol instructions. Check the official avalanche forecast for the right area and date separately. A regional forecast does not certify an individual slope. The public offline edition does **not** fetch live openings, weather or avalanche bulletins. In an emergency, contact ski patrol or local emergency services directly.

## If you spot a dangerous error

Don’t ski the line to test the app. For an immediate on-mountain hazard, contact patrol, not GitHub. For a map problem, [report the error](https://github.com/VarunHari12/Driftline-Ski/issues/new?template=map.md) with the mountain, feature, app version, what might mislead someone and a dated public source if available. Leave out personal tracks, exact private locations and access shortcuts. Issues are public and are not monitored in real time.

## If you fork this project

Start with [one mountain you know](ADD_A_MOUNTAIN.md). Keep a record of what each source actually supports, its date and its reuse terms. Treat community comments as leads. If you can verify only a name, keep it searchable without inventing a pin, grade, route or entry. When a connection is disputed, leave it out of routing while you check it. Describe any unresolved hazards and gaps in your fork. [Contribution checklist](CONTRIBUTING.md) · [What was tested](docs/TESTING.md) · [Licenses and notices](NOTICE.md)
