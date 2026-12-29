# Driftline 1.20 | Skiing with friends offline

> [!WARNING]
> A friend’s pin can be stale or on the wrong side of a ridge. A meetup pin says nothing about a safe way to get there. Do not use Friends for navigation or rescue. [Safety limits](SAFETY.md)

Use the same 1.20.x build on both phones. The update keeps the ski database in place. It removes old web group credentials, unsent friend fixes, account and Strava sign-ins, custom server addresses and automatic online checks **on this phone**. It cannot delete copies an old server or another member already has. Recreate your group. No email, account, monthly service or hosted relay is used.

## Before you split up

1. Use a shared Wi-Fi network or hotspot that lets devices communicate. Internet is not required. Some phones won't start a hotspot without a carrier plan, and guest networks often block peers. On iPhone allow Local Network access. Keep both apps open. Use automatic time on each phone.
2. One person opens **Friends → Create a group** and taps the person-plus icon. On the second phone use a QR reader that can **copy text** (do not search the web), or transfer the exact text directly. **Friends → Join with a code → Paste** takes the full `DL1.…END` invitation, not the short group ID. Anyone holding it has the group key. Do not post it. The invite itself is not encrypted. Avoid synced clipboards or online sharing targets if staying entirely local.
3. Check both phones show the right group and members. **Waiting** is not confirmation. Set a meet-up point and time; verify each person has received it. Switch sharing on independently and start recording if you want GPS pins and day totals. Recording alone never starts sharing. Look under Friends or at the local pins on the mountain in **Map → Mountain 3D**. In 3D, tap the name label to center. Pins require a recent shared fix inside this map. The 2D view can be sparse if you don't have saved tiles.
4. While the apps are running and connected they exchange encrypted updates about every five seconds. Updates can pause with screen lock, app suspension, camera Wi-Fi, a lost hotspot or a blocked local network. Phone GPS recording is independent. Gray pins are last known, not predictions. Check the age. Reconnect on the same network; if addresses changed, copy a fresh invitation and use **Paste update** in the existing group. Check both phones again.

## With no shared network

Exchange the private invitation once in person. Set a meeting point. Tap **Show check-in** and let the other member scan and copy the entire `DLC1.…END` text → **Paste update**. Or use **Copy check-in** and transfer the text locally. Repeat in reverse. This encrypted snapshot expires for import after 15 minutes; it is not an ongoing connection. You can use it for a meetup without enabling GPS. Read and confirm the pin and time before skiing apart. If a large check-in QR is hard to read, use the text. There is no new information between disconnected phones without another exchange.

## What is shared

- Names, local addresses, the group name, a meetup and optional quick status. Anyone in the group can change the meetup. Latest timestamp wins after reconnect; no delivery receipts. Status normally lasts 30 minutes. A meeting expires after 12 hours or one hour past its set time, whichever is later.
- With **Share my position** on during recording, members can receive recent position, time, accuracy, speed, heading, altitude, activity and day totals. Only new fixes, no old tracks or queued uploads. Recent trails are assembled locally from received points. Sharing resets on stop, restart and new group. Pausing removes your position from subsequent updates. A disconnected phone can retain an old fix. Pins older than 20 seconds are stale and leave the map after four hours; inactive members drop from the list after 24 hours. These are display limits, not guaranteed deletion. Leave to drop the local membership and its cache.
- An invitation is a shared capability, not individual identity verification. A member can retain or forward it or misrepresent data. Start a new private group to exclude someone. The group key is in the app's local preferences, not a hardware keystore. The local peer cache and packets use the `cryptography` package's ChaCha20-Poly1305. Device backups, third-party QR readers and OS sharing choices are separate from Driftline.

## Technical boundary

No application backend at runtime. The two phone entry points install a Dart HTTP deny-by-default policy before creating services. Direct camera control/media use only 10.5.5.9:8080 or 192.168.42.1:80. Friends uses private IPv4 unicast UDP 47361 with TTL 1, no cloud discovery or port forwarding. Android needs the INTERNET permission even for these local sockets. This is not an OS firewall. Paired Watch messages and optional on-device health storage use OS APIs. External links open your browser only by choice. Building, installing, and renewing signatures are separate and may need internet. The repo retains older parsers, clients and their regression tests, not a server to deploy.

The 721 bundled map entries, previous local layers, recording, history, local replay, exports and route tools work without web services. No new hosted tiles or HD downloads, live forecasts, avalanche or resort status checks, opening alerts, Strava uploads or cloud backup. Existing weather/status caches can be old. Check posted access and current official information separately. Earlier release notes and gallery images describe previous builds.
