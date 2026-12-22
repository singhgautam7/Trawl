# Build status

Read this first when picking the work up again. Briefs are in this folder; `common.md` applies to all.

| Piece | Brief | State |
|---|---|---|
| Dart data layer | | Merged |
| UI kit | | Merged |
| Storage | | Merged |
| HTTP engine | | Merged, gaps go to `system.md` step 0 |
| Store documents | | Done |
| Engine gaps | `system.md` A | Started 22 Dec |
| Store, `Graph`, channel | `system.md` B | Started 22 Dec |
| Keep-alive, schedule, notifications, intents | `system.md` C | After B |
| Streams | `streams.md` | Waits for engine |
| Browser | `browser.md` | Waits for engine and storage |
| Home and Downloads list | `ui-downloads.md` A | Merged, see polish list |
| Add, details, fixes, queue, first run | `ui-downloads.md` B | Merged and wired (`lib/app/launch.dart`) |
| Browser screens | `ui-browser.md` | Waits for UI kit |
| Settings screens | `ui-more.md` S | Done, reviewed |
| More, backup, analytics, speed test, about | `ui-more.md` M | Started 22 Dec |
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

## Where the merged work is
Finished pieces are collected on branch `worktree-agent-a7571da8de08a6be0` first, then `main` is fast-forwarded to it.

## What the screens expect from Kotlin
- `pickFolder` returns a pick with an empty uri when Android refuses the folder, null when cancelled.
- `move(id, '')` means the default folder.
- `Repair` sends `FixAction.retryMissingPieces`.
- `LaunchAction.kind` values are handled in `lib/app/launch.dart`. For `browser`, `text` is the address.

## Budget (Pro plan)
About one 5-hour window used 9% of the weekly limit on 22 Dec 2026. Order for what is left: engine wiring first (it makes the app work on a phone), then more and settings, streams, browser, extras, whole-app test.
