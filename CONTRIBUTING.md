# Contributing to Driftline

## If a feature could lead someone into danger

Report the affected version, mountain, feature and risk in a [map safety report](https://github.com/VarunHari12/Driftline-Ski/issues/new?template=map.md). Do not post entry instructions, personal tracks, contact details or identifying incident information. This repository is not monitored for emergencies.

For maintainers: preserve the report and affected version. Check the problem from a desk, not by skiing the line. When placement or access is disputed, withhold the feature rather than guess. Check aliases, cached way IDs, search, 2D/3D, replay, statistics and meetup suggestions. Record what changed and what remains uncertain in [the advisory](SAFETY.md#map-advisory). Notify people who might still have an old build where practical. Do not promise a remote fix.

For reinstatement, supply dated independent evidence and reuse rights, document uncertainty, get a separate review and add a regression test. A popular track, an upvote, an old screenshot or a passing software test cannot establish safe access. Keep routing disabled in the public build.

## Start with your own mountain

[Make a fork](https://github.com/VarunHari12/Driftline-Ski/fork) and use the [mountain guide](ADD_A_MOUNTAIN.md) to improve a local pack. You can maintain your own version or send a small pull request. If you don’t code, [report one error](https://github.com/VarunHari12/Driftline-Ski/issues/new?template=map.md). This project has no regular review schedule.

**If a mistake might send someone into dangerous terrain, say so first.** Document what could go wrong. A comment or screenshot is a lead, not proof of access. Check current public sources, preserve uncertainty and keep disputed links out of routing. Don’t enter terrain to validate a report. [Safety limits](SAFETY.md)

## Before submitting

Small corrections are welcome. A single well-sourced trail edit is easier to validate than a resort-wide rewrite. You can fork this project without asking. No commitment to maintain a fork is required.

1. Fork and clone the repo. Make a branch for one change. The app uses Flutter 3.50.4 stable. Run `flutter pub get` and check the [platform setup](INSTALL.md).
2. For a mountain, follow [Add a mountain](ADD_A_MOUNTAIN.md). Include the source URL, date and reuse terms, stable resort/way IDs, current versus expected result, grade system and uncertainty. Distinguish an operator designation from a community name or a guess. Don't turn a reference pin into a navigable entry, infer open status, or map roads as runs. Keep offline packs and name indices consistent. Update [data notices](assets/baker/NOTICE.md). Do not submit third-party map art, personal tracks, scraped reports or inputs without documented redistribution rights.
3. For a bug, include app version and commit, OS, device model, network and battery state, steps, expected result, actual result and a redacted screenshot if helpful. For GPS or Friends issues use a synthetic track and fake peers. Never include a real invite QR, exact personal coordinates, passwords, Apple IDs, signing files or diagnostic dumps with identifiers. If reporting a security issue, see [SECURITY.md](SECURITY.md).
4. Add a regression test, run `flutter analyze --no-pub` and `flutter test --no-pub`, then check the affected platform per [Testing](docs/TESTING.md). Say what you didn't test. Keep runtime sharing opt-in and offline. Don't introduce a hosted service, telemetry, or a dependency with incompatible terms.
5. Review `git diff --staged` and `git status` before pushing. Exclude generated builds and local provisioning changes. Open a pull request against **this fork**, not upstream. Explain what changed, why, how to reproduce it, licenses, tests and device limitations. Never request or provide maintainer secrets for a PR.

By contributing you confirm you have the right to offer the contribution under the repository's applicable terms: GPL-3.0-only for code, ODbL 1.0 for derivative ski databases and compatible documented terms for independently sourced layers. Keep all previous notices.
