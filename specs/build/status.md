# Build status

Read this first when picking the work up again. Briefs are in this folder; `common.md` applies to all.

| Piece | Brief | State |
|---|---|---|
| Dart data layer | | Merged |
| UI kit | | Merged |
| Storage | | Merged |
| HTTP engine | | Merged, gaps go to `system.md` step 0 |
| Store documents | | Done |
| Engine gaps | `system.md` A | Merged |
| Store, `Graph`, channel | `system.md` B | Merged, a real download worked on the emulator |
| Keep-alive, schedule, notifications, intents | `system.md` C | Merged, seen on the emulator (API 36). Not seen: WorkManager path, `onTimeout`, the service below Android 14, boot notice |
| Streams | `streams.md` | Merged and wired. Ignores the Replace choice for an existing file (`Placing.finish`) |
| Browser | `browser.md` | Merged, wired, seen on the emulator: page, video, finder, add, download |
| Home and Downloads list | `ui-downloads.md` A | Merged, see polish list |
| Add, details, fixes, queue, first run | `ui-downloads.md` B | Merged and wired (`lib/app/launch.dart`) |
| Browser screens | `ui-browser.md` | Merged, seen on the emulator |
| Settings screens | `ui-more.md` S | Done, reviewed |
| More, backup, analytics, speed test, about | `ui-more.md` M | Merged |
| Backup, speed test, widgets | `extras.md` | Waits for engine wiring |
| Torrent library size and 16 KB test | | Separate throwaway build |
| Whole-app test on a device, sizes | | Last |

Needs the owner: the icon export (D9), and a public GitHub repo before the Play release, for the privacy policy link (D17).

## Polish list (one motion and polish pass after the screens are in)
- A row's sentence ends with a full stop before the dot: "Waiting for Wi-Fi. · 158 of 880 MB".
- H2 (Home scrolled) has no real golden.
- Move lists no recent folders: the channel has none. Folder picker only.
- An `.iso` shows one icon in the list and another on its details page. Use one.
- A page subtitle sits under the back button ("Theme, Appearance"). The boards put it under the title. Fix in the shared app bar.
- Nothing opens `showSeedLimitsSheet` yet. File types, access token and "reset tips" have no channel call and say "Not available yet".
- Check the tile and shortcut names in `setting_actions.dart` against Kotlin when `extras.md` is built.
- Speed test, running: the Ping tick is larger than the other dots, so the names don't line up. The board shows ping in ms and seconds left; `SpeedEvent` has neither. Add both with `extras.md`.
- "Storage used" refreshes only after a restart of the app.
- Engine leftovers: a kill in the middle of a copy can leave a partial or second file; stream `import` has no kill recovery; storage that refuses `rw` fails.
- Streams: the disk filling up during a merge has no test (ST-16); "Stop" on a missing piece still asks; the E-10 comment for protected media in `pigeons/api.dart` is stale (it is E-11, live is E-52).
- Browser, to finish: a page sign-in uses a plain Android dialog; `br.stripHeaders`, `ad.lists` and `br.pullRefresh` do nothing yet; `darkMode=on` follows the theme; `externalApps=allow` still asks.
- Browser screens: incognito colours don't reach the status bar strip painted in `lib/app/app.dart`; no share-link call in the contract, so "Share link" is missing; `br.skipEditorFor` for images does nothing.
- Download rows (D18) are merged. Left: the wave should flatten on pause and the bar should morph into the check (both need `DownloadBar` in shared widgets), sort moves don't animate, Home rows have no transitions, `finishHold` belongs in `TrawlMotion`.

## Where the merged work is
Finished pieces are collected on branch `worktree-agent-aca971a4fa8af9b29` first, then `main` is fast-forwarded to it.

Seen on `trawl_a` with the release build (arm64, 12.1 MB) on 22 Dec 2026: splash in light and dark, launcher icon, Home, Downloads row changes, Details, More, a shared link, an HLS video with quality choice (720p H.264 and AAC, decodes). Not seen yet: grabber, tabs, bookmarks, incognito, DASH, themed icon, Android 10 to 13.

Next: `extras.md`, fast-forward `main` when the person says so, then the polish list.

## What the screens expect from Kotlin
- `pickFolder` returns a pick with an empty uri when Android refuses the folder, null when cancelled.
- `move(id, '')` means the default folder.
- `Repair` sends `FixAction.retryMissingPieces`.
- `LaunchAction.kind` values are handled in `lib/app/launch.dart`. For `browser`, `text` is the address.

## Budget (Pro plan)
About one 5-hour window used 9% of the weekly limit on 22 Dec 2026. Order for what is left: engine wiring first (it makes the app work on a phone), then more and settings, streams, browser, extras, whole-app test.
