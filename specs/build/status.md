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
| Keep-alive, schedule, notifications, intents | `system.md` C | Started 22 Dec |
| Streams | `streams.md` | Merged. `installStreams(Graph)` still has to be called in `TrawlApp` (agent C does it) |
| Browser | `browser.md` | Merged, not wired, never run on a device |
| Home and Downloads list | `ui-downloads.md` A | Merged, see polish list |
| Add, details, fixes, queue, first run | `ui-downloads.md` B | Merged and wired (`lib/app/launch.dart`) |
| Browser screens | `ui-browser.md` | Started 22 Dec |
| Settings screens | `ui-more.md` S | Done, reviewed |
| More, backup, analytics, speed test, about | `ui-more.md` M | Merged |
| Backup, speed test, widgets | `extras.md` | Waits for engine wiring |
| Torrent library size and 16 KB test | | Separate throwaway build |
| Whole-app test on a device, sizes | | Last |

Needs the owner: the icon export (D9), and a public GitHub repo before the Play release, for the privacy policy link (D17).

## Polish list (one motion and polish pass after the screens are in)
- Row motion from HANDOFF section 9 is missing: new row scales in, finished row leaves, part and merge transitions. Use `lib/core/motion/animated_list.dart`.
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
- Browser, to wire once C is merged: `installBrowser(Graph)` in `TrawlApp.onCreate` before `Graph.start`; `registerBrowserViews(this, flutterEngine)` in `MainActivity.configureFlutterEngine` after `super`; for `Browser.ACTION_BROWSE`, `LaunchAction("browser", intent.getStringExtra(Browser.EXTRA_URL))`, through `pendingLaunch` on a cold start; manifest `CAMERA`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `ACCESS_COARSE_LOCATION`, with camera and microphone `uses-feature required="false"`.
- Browser, to finish: a page sign-in uses a plain Android dialog; `br.stripHeaders`, `ad.lists` and `br.pullRefresh` do nothing yet; `darkMode=on` follows the theme; `externalApps=allow` still asks. `lib/app/launch.dart` must use E-35's scheme wording when `scheme` is given.
- Download row: owner likes compact rows (Open, then menu, side by side) only where there is no bar, stacked buttons where there is one, and an animated height on a state change. Waiting for their go-ahead. An uncommitted trial for all rows sits in the `agent-a7571da8de08a6be0` worktree; don't merge it.

## Where the merged work is
Finished pieces are collected on branch `worktree-agent-aca971a4fa8af9b29` first, then `main` is fast-forwarded to it.

## What the screens expect from Kotlin
- `pickFolder` returns a pick with an empty uri when Android refuses the folder, null when cancelled.
- `move(id, '')` means the default folder.
- `Repair` sends `FixAction.retryMissingPieces`.
- `LaunchAction.kind` values are handled in `lib/app/launch.dart`. For `browser`, `text` is the address.

## Budget (Pro plan)
About one 5-hour window used 9% of the weekly limit on 22 Dec 2026. Order for what is left: engine wiring first (it makes the app work on a phone), then more and settings, streams, browser, extras, whole-app test.
