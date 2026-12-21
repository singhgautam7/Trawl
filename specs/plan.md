# Trawl build plan

Status: **approved on 21 Dec 2026, with changes.** Where this file and `decisions.md` differ, `decisions.md` wins: the speed test ships, motion and components follow Kuber, torrents are "Coming soon", and there is no stop after each phase. Read with `design-inventory.md` (what the design covers) and `kuber-patterns.md` (what is copied from Kuber).

## 1. Decisions needed

Each has a recommendation. "Go with your recommendations" is enough to settle 2 to 10. Number 1 needs files from you.

| # | Question | Recommendation | Needed by |
|---|---|---|---|
| 1 | **Icon.** The `app-icon/` export is missing and B1 is not confirmed. Can you export it? | B1, the version used on the splash board. Phase 1 can start with a plain placeholder | End of Phase 1 |
| 2 | **Speed test.** It is in the design but not in the study or your prompt. It needs an outside server, uses up to 200 MB a run, and weakens "nothing leaves your phone" | Leave it out. Put **Paste link** back on Home, as the study had it | Phase 3 |
| 3 | **Screens with no board** (13 in v1, 15 in v1.1). Draw them, or let me build them? | Build them from existing Trawl list pages, sheets and fields, with no new visual style. You review each one at the end of its phase. The hide-element picker and wide-screen layouts do need drawing | Phase 3 |
| 4 | **Reduce animations.** The polish prompt says no motion setting. The design has a switch, and Kuber and Mull both ship a setting today | Keep the design's one switch. The phone's own setting always wins | Phase 1 |
| 5 | **Settings count.** You asked for all 231 rows and also for "later" to stay out. Seven rows are "later" | Ship 224 rows. Hide the seven, including the four that are drawn | Phase 1 |
| 6 | **Crash reports.** The design has a switch; your prompt bans crash SDKs | Remove the row. "Share the log" covers it. That makes 223 rows | Phase 1 |
| 7 | **Block list.** The catalogue bundles one; your prompt says download on opt-in. With nothing bundled, blocking is on but does nothing | Ask once, the first time the browser opens: "Download a block list?" Bundle one only if its licence clearly allows it | Phase 5 |
| 8 | **Packages.** Your prompt lists freezed, json_serializable and flutter_launcher_icons. Kuber uses none of them | Leave them out. Pigeon already generates the typed models, and Kuber dropped the icon tool because it broke themed icons | Phase 1 |
| 9 | **Night schedule.** With "exact minute" off, the default, Android 12 and later may refuse to start downloads while Trawl is closed (§8, R1) | When someone turns the scheduler on, ask for exact alarms or unrestricted battery, and explain why. If both are refused, show "Tap to start" at the set time | Phase 2 |
| 10 | **Theme default.** Catalogue: wallpaper colours on. Design: off | Off, so Trawl looks like Trawl | Phase 1 |

## 2. Architecture

```
Flutter UI (Riverpod, go_router)
   │  commands (Pigeon)          ▲  one event stream, batched
   ▼                             │
Channel layer (Kotlin) ──────────┘
   ▼
DownloadEngine, one per process, starts in Application.onCreate
   ├── Queue and constraints
   ├── HTTP parts        (OkHttp, HTTP/1.1 only for parts)
   ├── Streams           (Media3 parsers, own segment downloader, Transformer)
   ├── Torrents          (libtorrent4j)
   ├── Files             (MediaStore and SAF, positional writes)
   ├── Room  ← the only copy of the list
   └── DataStore         (engine settings)
   ▲
Keep-alive: transfer job (Android 14+) or dataSync service (10 to 13, and fallback)
Native callers: notifications, widgets, tiles, share and link intents, browser
```

- **The engine never depends on Flutter.** Notifications, tiles, widgets and share intents call it directly, and it keeps running after the UI is swiped away.
- **One Kotlin app module**, split by package: `engine`, `streams`, `torrent`, `browser`, `files`, `system`, `channel`.
- **One Room database.** It also holds bookmarks, history and tabs, because the browser is native. There is no database on the Flutter side.
- **Dart is feature-first:** `lib/core`, `lib/features/<name>/{data,providers,screens,widgets}`, `lib/shared/widgets`.
- **State changes happen in one place**, a transition function built from the 37-row table in `04` §1.1. An illegal change is a test failure.

### Browser: native WebView, not flutter_inappwebview

| | Native WebView in a platform view | flutter_inappwebview |
|---|---|---|
| Request interception | Stays in Kotlin, on WebView's own thread | Each intercepted request would cross into Dart and wait |
| Maintenance | Android's WebView and `androidx.webkit` 1.18.0 | Last stable release was October 2024 |
| Separate incognito cookies | `androidx.webkit` profiles, where the WebView supports them | Not needed once the code is native |
| Size | Almost nothing | Adds a plugin |
| Cost | We write tabs, permissions, uploads and find ourselves | Most of that is ready |

Native wins because the media finder and the ad blocker must see every request without waiting for Dart. The risk is smoothness when Flutter sheets slide over the page, so Phase 1 tests that early.

## 3. Packages

Versions were checked against Maven Central, Google Maven and pub.dev on 21 Dec 2026.

### Kotlin

| Package | Version | Licence | Used for |
|---|---|---|---|
| okhttp, okhttp-dnsoverhttps | 5.5.1 | Apache-2.0 | Downloads, private DNS |
| kotlinx-coroutines | 1.11.0 | Apache-2.0 | Engine |
| Room (with KSP 2.3.16) | 2.8.5 | Apache-2.0 | List, browser data |
| DataStore | 1.3.0 | Apache-2.0 | Engine settings |
| WorkManager | 2.12.0 | Apache-2.0 | Schedule, weekly backup, list updates |
| Media3 hls, dash, transformer, muxer | 1.11.2 | Apache-2.0 | Stream parsing and merging |
| libtorrent4j | 2.1.0-39 | MIT | Torrents |
| androidx.webkit | 1.18.0 | Apache-2.0 | Browser |
| documentfile | 1.1.0 | Apache-2.0 | Chosen folders |
| *Tests:* mockwebserver3 5.5.1, Robolectric 4.18.1, JUnit | | Apache-2.0, MIT, EPL | |

### Flutter

Kuber's versions are the ones its lockfile resolves to.

| Package | Version | Licence |
|---|---|---|
| flutter_riverpod | 2.6.1, as Kuber | MIT |
| go_router | 14.8.1, as Kuber | BSD-3 |
| flutter_svg | 2.3.0, as Kuber | MIT |
| fl_chart | 1.2.0, as Kuber | MIT |
| dynamic_color | 1.9.0, as Kuber | Apache-2.0 |
| shared_preferences | 2.5.6, as Kuber | BSD-3 |
| flutter_native_splash (build only) | 2.4.8 | MIT |
| pigeon (build only) | 31.1.0 | BSD-3 |
| mocktail (tests) | 1.0.4, as Kuber | MIT |

**Toolchain:** Flutter 3.47.6 and Dart 3.13.5, Android Gradle plugin 9.0.1, Gradle 9.1.0, Kotlin 2.3.20, Java 17 and NDK 28.2, all as Kuber. Min SDK 29, target 36.

Licences not already confirmed from a source file get checked against each package's own licence when `LICENSES.md` is written in Phase 1.

**Size.** Kuber's arm64 release is about 16.5 MB. libtorrent4j's arm64 library adds about 6.2 MB compressed, the largest single cost. My estimate for Trawl is 24 to 28 MB for arm64. Phase 1 replaces it with a measured number before any feature depends on these libraries.

**Code reuse rules.** AB Download Manager, Fetch, Media3 (Apache-2.0) and libtorrent4j (MIT) may be adapted with a notice. LibreTorrent (GPL-3.0) and Lightning (MPL-2.0) are for ideas only. No code from them is copied, and nobody writing Trawl's version should have those files open.

## 4. Data model

The study's tables (`04` §13) are used as written: Download, Part, Segment, StreamKey, StreamPlan, HostPolicy, DownloadHeader, DownloadCookie, Credential, TorrentResume, TorrentSession, EventLog.

Added for features the study's engine section doesn't cover:

| Table | Holds |
|---|---|
| Schedule, ScheduleItem | Named windows, days and which downloads belong to them |
| Bookmark, HistoryEntry, Tab | Browser. Incognito tabs are never written |
| SiteRule | One row per site: permissions, desktop mode, blocking off, parts, downloads at once |
| BlockList, UserBlockRule | List address, version, last update; the person's own rules |
| DailyStat | Bytes, counts and seconds per day, site and type. Feeds Analytics; never sent |

- The schema is exported and every version gets a tested migration. A failed open sets the file aside and shows the "list was reset" page. It never wipes silently.
- Passwords are encrypted with an Android Keystore key.
- Progress is saved every second or every 4 MiB, in the study's order: note offsets, flush the file, then commit to Room. Disk is therefore always at or ahead of the database.

## 5. Settings

One table, `assets/settings.json`, is made from the catalogue: key, label, type, default, limits, choices, page and where the value lives. Both sides read it. It drives the pages, the search, Kotlin's defaults and limits, and the test for each row, so nothing is typed twice.

| Lives in | Keys |
|---|---|
| SharedPreferences (Flutter only) | `ui.*`: theme, accent, wallpaper colours, black, header, list density, name lines, progress text, part map, tabs, filters, sort, group, Add button, reduce animations, haptics |
| DataStore (Kotlin) | Everything else, plus `ui.speedUnit`, `ui.language` and `ui.appIcon`, which notifications and the launcher need |

**Backup** is one zip written by Kotlin: `manifest.json` (app version, schema version, date), settings, download list, bookmarks and history, blocker settings, site rules and schedules. Flutter passes in its own settings when a backup starts. Restore checks the manifest first, refuses a newer schema with a clear message, then offers merge or replace. Choosing a Drive folder in the system picker replaces Drive sync. History appears in your prompt's contents list but not on the backup board, so it gets its own checkbox.

## 6. Channel between Flutter and Kotlin

`channel-api.md` is written in full before any of this is built. The outline:

| API | Commands |
|---|---|
| `DownloadsApi` | probe, add, addMany, pause, resume, retry, remove, undoRemove, rename, move, reorder, setLimit, refreshLink, verify, repair, applyFix |
| `QueryApi` | list page, details, parts, counts, storage use, stats |
| `StreamsApi` | options for a stream, start with a choice |
| `TorrentsApi` | open file or magnet, choose files, peers, trackers, recheck, seeding limits |
| `BrowserApi` | tabs, navigation, found files, page tools, bookmarks, history, site rules, clear data |
| `ScheduleApi`, `SettingsApi`, `BackupApi`, `SystemApi` | windows; read, write, reset; export, preview, restore; permissions, folders, battery page |

- **One event stream** carries list changes, progress, found files, browser state and messages.
- **Progress is batched.** One event holds all moving downloads, changed fields only: 4 times a second for visible rows, once a second for the rest, nothing when the UI is hidden.
- **Commands are safe to repeat.** Pausing a paused download succeeds and does nothing.
- **Errors carry the id from `05`** (E-01 to E-61) and its values. Flutter picks the words and buttons from one table, and notifications use the same table.

## 7. Phases

Every phase ends the same way: run on a device, run the tests and the test server, report the APK size per ABI, summarise, and stop for you.

| Phase | Builds | Done when |
|---|---|---|
| **1. Foundation** | Git, project, `CLAUDE.md` and the remaining spec files, theme, motion, copied components, nav shell, settings table, first run, licences screen. Also the four early tests below | Goldens pass in light and dark. First frame under 150 ms. The early tests have answers |
| **2. Engine** | States, probe, parts, resume, retry, files, names, checksums, queue, schedule, keep-alive, recovery, notifications | Every automatable HTTP case in `06` passes, and the manual script has been run |
| **3. Downloads UI** | Home, Downloads, Add, editor, details, Fix sheets, queue and schedule, permissions | All D, A, I, Q and E boards match. No slow frames with 3 running |
| **4. Streams** | HLS, DASH, quality picker, merging, missing pieces | Stream cases pass on a real phone |
| **5. Browser** | Tabs, incognito, media finder, download hand-off, blocker, site rules, page tools | AV and MD cases pass. A blocked page works after the blocker is turned off |
| **6. Torrents** | Magnet and file, choosing files, peers, trackers, seeding, resume | TR cases pass, plus the 16 KB page emulator |
| **7. Extras** | Site grabber, patterns, widgets, tiles, shortcuts, share, floating window, proxy, DNS, data limit, clipboard watcher, analytics, backup | Backup round trip passes. Each surface works without starting Flutter |
| **8. Polish and release** | Polish prompt walkthrough with its 20 known faults, accessibility, Play documents, privacy policy | Walkthrough done on a real phone. Signed bundle ready |

Phase 3 ends with a usable download manager.

### Early tests in Phase 1

These four could change the plan, so they come before the code that relies on them. Each is a small throwaway build.

1. **Size and 16 KB pages.** A release build with every native library. Play requires 16 KB support, and I haven't been able to confirm it for libtorrent4j.
2. **Merging.** `.ts` to MP4, and separate DASH audio and video to MP4, on a real phone.
3. **Browser.** A native page with a Flutter sheet sliding over it, checked for smoothness and keyboard behaviour.
4. **Starting in the background.** A night start on Android 12, 14 and 16 with exact alarms on, off, and battery unrestricted.

### Who does the work

I plan, brief, integrate and check. Sonnet agents write code and tests, Haiku agents do read-only checks, and Opus is used only where Sonnet has failed once. Agents run at the same time only on separate files: in Phase 2, for example, parts, files and names, and queue can go side by side once the database and state machine are in.

## 8. Risks

| # | Risk | What we do |
|---|---|---|
| R1 | **Night downloads may not start.** Android 14's transfer jobs must be scheduled while the app is visible or allowed to open screens. Starting a service in the background needs an exact alarm or unrestricted battery. Neither is on by default | Decision 9 and early test 4. Never fail silently |
| R2 | **Long downloads on Android 15+.** The fallback service gets 6 hours in 24. Opening the app resets it | Transfer jobs first. On timeout, pause cleanly and show "Continue" |
| R3 | **Merging limits.** Media3's MP4 writer takes H.264, HEVC, AV1, VP9, AAC and Opus, but AC-3 and MP3 are not on its list. It has no MKV writer, though `st.container` offers MKV | Keep the `.ts` when MP4 can't hold the sound. Drop the MKV choice unless you want a bigger library |
| R4 | **Size** from libtorrent4j and Media3 | Early test 1. Report every phase |
| R5 | **Kotlin versions.** Some libraries are built with a newer Kotlin than Kuber's 2.3.20 | Early test 1 shows it at once. Raise Kotlin only if the build refuses |
| R6 | **Play review.** The background service needs a declaration and a video. Torrents and ad blocking invite questions | `play-console-steps.md` with current policy links. No YouTube, no site-specific extractors, protected video refused |
| R7 | **Local network from Android 17.** Apps targeting API 37 will need a permission to reach devices on the same Wi-Fi | Target 36 now. Add the permission when 37 is required, expected August 2027 |
| R8 | **Flutter over a native page** can drop frames | Early test 3 |
| R9 | **No phone is connected.** Only an emulator is available, and it can't judge smoothness, battery limits by phone makers or video merging | A real phone is needed for early tests 2 and 3 and for each phase end |

## 9. Where the study disagrees with itself

I'll use these unless you object. They go into `decisions.md`.

| Subject | Ruling | Reason |
|---|---|---|
| Retry spread | Full jitter with a 500 ms floor (`04`), not ±25% | The engine spec is the detailed source |
| Wrong checksum | Ends as Failed with E-15 (`05`) | The file is kept and marked. The person picks Download again, Keep file anyway or Remove |
| Lowering parts after refusals | Learn a working number per site and keep it 6 hours (`04`) | Halving forgets what worked |
| Downloads at once | 1 to 20 | Catalogue and board agree |
| Parts per download, per site | Up to 32, but never more than `q.hostLimit` | The limit protects the site |
| File name length | 200 bytes including extension | Safe on every SD card format |
| Duplicate name | `(1)` | Engine spec and board agree |
| Download that can't resume | Ask, as `dl.nonResumable` says, not restart by itself | A silent restart can waste gigabytes |
| Free space | Size plus 5% plus 16 MiB before starting; `fs.lowSpace` while running | They cover different moments |
| Merge progress | Percent of bytes written | Shown on the boards |

## 10. Testing

| Layer | Covers |
|---|---|
| Kotlin unit | State table, splitting, names, retry timing, playlist parsing, block rules |
| Kotlin with MockWebServer and Robolectric | Probe, resume, refusals, redirects, sign-in, checkpoints |
| Test server | Every automatable case in `06`, run by script against a debug build |
| Device or emulator | Kill, reboot, network changes, full storage, SD card, background limits (LC, SAF) |
| Dart | Repositories, settings row by row, error table, goldens in light and dark, large text |
| Manual script | T01 to T85 at the end of each engine phase |

The test server is copied into `tool/test-server/`, because it needs one addition (a file with no version tag) and writes logs into its own folder. The study copy stays untouched.

### Tests for each place Trawl should beat 1DM

| 1DM's weakness | Trawl's rule | Test |
|---|---|---|
| Corrupts a file that changed while paused | R-RES-1, 2, 5 | `changing.bin`, `changing-size.bin`, `changing-auto.bin` |
| Gets stuck when a site allows one connection | R-PROBE-2, R-SPLIT-3 | `maxconn1.bin` |
| Ignores "try later" times | R-SPLIT-3 | `e503.bin`, checked in the server log |
| Never lowers its part count | R-SPLIT-3 | `maxconn2.bin`, `maxconn2-503.bin` |
| Doesn't notice full storage | R-FILE-6, 6b | Fill the emulator's storage |
| Saves compressed replies undecoded | R-PROBE-8 | `gzip.bin` |
| Trusts a wrong file type | R-PROBE-5 | `wrongtype.zip` |
| Accepts wrong ranges | R-RES | `badrange.bin` |
| Schedule does nothing after a reboot | R-Q-3b, 3c | LC-19, LC-19b |
| Names streams `seg000` | R-STR-10 | `/hls/single`, `/hls/multi` |
| Parks forever on a missing piece | R-STR-7, 7b | `/hls/missing` |
| Retries without end | R-RETRY | `drop-always.bin`, `stall.bin` |

## 11. Play Store

- **Target API 36**, required for new apps since 31 August 2026 ([policy](https://support.google.com/googleplay/android-developer/answer/11926878?hl=en)).
- **Background service:** needs a declaration with a description, the effect of stopping it, and a video of the person starting it ([policy](https://support.google.com/googleplay/android-developer/answer/13392821?hl=en)). Android's guide lists a manifest permission for transfer jobs and doesn't mention a Play declaration ([guide](https://developer.android.com/develop/background-work/background-tasks/uidt)). I'll check the console form again in Phase 8.
- **Not requested:** `MANAGE_EXTERNAL_STORAGE` and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`. Trawl opens the battery page instead of asking by pop-up.
- **Optional, asked only when the feature is turned on:** exact alarms, drawing over other apps, usage access for the whole-phone data limit.
- **Data safety:** nothing collected, nothing shared. This stays simple if the speed test is left out.

## 12. Still unverified

- Whether libtorrent4j supports 16 KB pages.
- Whether several transfer jobs can share one notification cleanly. The summary I got of the Android reference says the most recent notification is shown.
- TS and DASH merging on a real phone.
- The size estimate.
- Kuber's performance numbers come from its own documents. I didn't measure them again.
