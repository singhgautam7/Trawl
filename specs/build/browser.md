# Brief: browser, finder, blocker, grabber (Kotlin)

Owns: package `browser`, `channel/BrowserApiImpl.kt`, `channel/GrabberApiImpl.kt`, `assets` for the finder script, tests in `browser`.
Read: study `01` sections 3, 4, 5 and 8, study `03` browser parts, study `06` section H and MD rows, `specs/plan.md` "Browser", `pigeons/api.dart` BrowserApi and GrabberApi, `br.*` and `ad.*` keys in `assets/settings.json`. Never open the `lightning-browser` or `libretorrent` references.

1. `BrowserHost`: one platform view (`trawl/browser`) that shows the active tab's WebView. `TabManager` keeps at most a few live WebViews, saves state and thumbnails, restores tabs after a kill. Incognito uses `androidx.webkit` profiles where supported, never touches Room, and is cleared on close.
2. Clients: progress, titles, errors, certificate, sign-in, file upload, full-screen video, pop-ups, permission prompts, external apps. Prompts go out as `BrowserPromptEvent` and are answered by `answerPrompt`. Desktop mode, find in page, text zoom, and the other `br.*` settings. Safe defaults: no file access, no mixed content, no JavaScript bridge open to pages except one message listener limited to the finder script.
3. `Finder`: `shouldInterceptRequest`, `DownloadListener` and a small script for `video`, `audio`, `source` and links. Groups playlists with their variants, marks protected media and likely ads, never site-specific. No YouTube: say it isn't supported, as the error table does.
4. `Blocker`: parses Adblock and hosts syntax (network rules, exceptions, third-party, types, domains, simple element hiding), answers in well under a millisecond with a token index, own rules, per-site off switch. Lists are fetched only when turned on, saved locally, updated weekly by WorkManager. Nothing is bundled (D12). Blocked requests get an empty reply on WebView's thread without waiting.
5. `Grabber`: depth, same site, types, size and count limits, robots-friendly pacing, results in memory.
6. Bookmarks, history, site rules, suggestions, clear data through the DAOs.
Expose `BrowserModule(graph)` implementing `ChannelModule`; it registers the view factory.
Done when: unit tests pass for the rule parser and matcher (with a timing check on 50,000 generated rules), finder grouping, address or search decision, grabber limits against MockWebServer, and it compiles.
