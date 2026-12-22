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
| Torrent library size and 16 KB test | | Done: arm64 18.6 MB, all libraries aligned to 16 KB |
| Torrent engine | `torrent-engine.md` | Merged. Loopback swarm passed on `trawl_a` |
| Torrent screens | `torrent-ui.md` | Merged |
| Onboarding | `onboarding.md` | Merged |
| Settings that did nothing | `settings-gaps.md` | Merged. A test fails when a shown setting is read nowhere |
| Whole-app test on a device, sizes | | Last |

Needs the owner: the icon export (D9).

## Left to do
What is left is testing, and these small gaps:
- Torrents and web downloads each get the whole global speed limit. Tracker rows can't say when the next announce is.
- Seen on a real phone (Android 17, OnePlus) on 22 Dec 2026: first run, share, 7 links at once, scrolling with 3 running (no slow frame), pause and resume motion, page sign-in, long press on an image, dark page, file types editor, crash in the middle of a background download (came back by itself, hash matched). The parts tint and the Parts list with 8 parts, a paused row's tint after a restart (90 frames a second, none dropped). A page sign-in's download, hash matched. Torrents: Debian's image from 54 peers with a pause, a crash and an app update on the way, hash matched; a web seed; all four tabs.
- Seen on `trawl_a` on 22 Dec 2026: the four onboarding steps, a magnet link from another app ("Open with"), its file list from the DHT.
- A magnet whose trackers are down relies on the DHT alone. A first try on a cold DHT can pass the 2 minutes (seen on the phone and the emulator when Debian's tracker was down); the next try took 8 seconds.
- Not seen on a device yet: sharing (seeding) with real peers, weekly backup, link import, usage access, floating window sizes, WorkManager path, `onTimeout`, reboot, storage that refuses `rw`, 32-bit, Android 10, 12 and 13. From the settings work: daily clean-up, the notification of an auto-removed download, close when done, keep screen on, log sharing.
- OnePlus and Oppo phones swap in their own keyboard for passwords, and it missed the request to close, which left a black screen after a page sign-in. `PasswordFocus` asks once more; put it around any new password field.
- `enableSuggestions: false` on a text field makes Android treat it as a password, and OnePlus then opens its secure keyboard. Never use it outside passwords.
- Seen on the phone on 22 Dec 2026, second round: browser bars, Reload, pull to refresh, last tab, address keyboard, engine logos, wallpaper row, selection, Open folder, Share link (up to Android's share sheet), Undo at 6 seconds. 14 HTTP downloads matched their source by SHA-256, one of them paused, resumed and killed on the way. Removing with "Also delete the file" left nothing on the phone or in MediaStore.
- The user agent and the client hints are set together (`Browser.identify`, `hintsFor`), since overriding the user agent alone empties the hints.
- Desktop site matches Chrome's desktop mode on the phone (22 Dec 2026): page 980 wide (`WIDE_PAGE`), client hints with x86, 64 bit and form factor Desktop. Before, the page stayed at phone width and the hints said Mobile.
- "Verify you are human" (Cloudflare) passes on the phone without a tap while Trawl keeps the phone's identity, and loops for ever in the desktop one: a WebView can't pass for a computer, even with Chrome's own desktop values. So a site whose answer carries `cf-mitigated: challenge` keeps the wide page but gets the phone identity (`Browser.phoneOnly`, `onReceivedHttpError`). Seen working on the phone on 22 Dec 2026. A site that picks its layout by the user agent may still send its phone version there. When testing, print the user agent that was sent, and don't enable `Runtime` over DevTools: the check looks for it.
- System bars take the page colour on Android 10 to 14 too (`_SystemBars` in `app.dart`). Checked on Android 11 in light, dark and incognito (22 Dec 2026).
- `X-Requested-With: com.grs.trawl` goes out with every page request: WebView 159 has no way to stop it. The setting that promised to was removed (D35).
- `DownloadEngine.undoMs` must stay longer than the message with Undo (`timed_snackbar.dart`).
- The parts tint on a torrent row is tested in `SwarmTest` but not yet seen on the phone. Whether the 8% tint is strong enough in light mode needs the person's eyes.
- A kill just after an HTTP download creates its partial file can leave a stray `.trawlpart`.
- Move lists no recent folders: the channel has none. Folder picker only.
- Release key and Play listing image: need the person.
- Other apps controlling Trawl (`au.intents`, token): version 1.1 in the study, hidden.

Test emulators, all ours: `trawl_a` and `trawl_b` (Android 16), `trawl_c` (Android 11). Android 11, 22 Dec 2026: background download by the service, killed, restarted by itself, resumed from its pieces, hash matched.

## Where the merged work is
Finished pieces are collected on branch `worktree-agent-aca971a4fa8af9b29` first, then `main` is fast-forwarded to it.

Seen on `trawl_a` with the release build (arm64, 12.1 MB) on 22 Dec 2026: splash in light and dark, launcher icon, Home, Downloads row changes, Details, More, a shared link, an HLS video with quality choice (720p H.264 and AAC, decodes). Not seen yet: grabber, tabs, bookmarks, incognito, DASH, themed icon, Android 10 to 13.

Backup with a password, restore, speed test, widgets, tiles, incognito, tabs, bookmarks, history, grabber and DASH were seen on 22 Dec 2026.

## What the screens expect from Kotlin
- `pickFolder` returns a pick with an empty uri when Android refuses the folder, null when cancelled.
- `move(id, '')` means the default folder.
- `Repair` sends `FixAction.retryMissingPieces`.
- `LaunchAction.kind` values are handled in `lib/app/launch.dart`. For `browser`, `text` is the address.

## Budget (Pro plan)
About one 5-hour window used 9% of the weekly limit on 22 Dec 2026. Order for what is left: engine wiring first (it makes the app work on a phone), then more and settings, streams, browser, extras, whole-app test.
