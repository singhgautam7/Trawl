# Decisions

Newest first. "User" means decided in chat; "Plan" means a recommendation the user accepted.

## 21 Dec 2026

| # | Decision | By | Notes |
|---|---|---|---|
| D1 | **Speed test ships**, as designed (M10 to M14 and the Home shortcut) | User | Server: see D16 |
| D2 | **Kuber is the reference for common components and motion**: buttons, headers, theme, snack bars, sheets, lists, chips, menus | User | Overrides `kuber-patterns.md` wherever it took Mull's version. Mull is used only for what Kuber lacks: `BranchStack`, `WarmTab`, page slide |
| D3 | **Motion setting as in Kuber**: Auto, Expressive, Subtle, Off | User | Replaces the design's Reduce animations switch and polish prompt B2. The phone's Remove animations always wins. Key stays `ui.reduceMotion`, stored as a choice |
| D4 | **Theme changer exactly as in Kuber**: mode, Expressive colours, Pure black, all families, wallpaper card, preview | User | Buoy is added first and is the default. Wallpaper colours are off by default, as in Kuber. No Pro locks |
| D5 | **Ask for notifications and unrestricted battery**, saying they are used only for downloads | User | First run, turning on the scheduler, and Permissions. Opens Android's battery page. The `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` pop-up stays unused: the kickoff prompt rules it out and Play restricts it |
| D6 | **Build and test as a whole**, without stopping after each phase | User | Replaces the per-phase stop in the kickoff prompt |
| D7 | ~~Torrents are "Coming soon" in the app~~ Replaced by D20 | User | The library is still tested for size and 16 KB pages in a separate build. It is not in the release APK, and Trawl doesn't claim magnet or `.torrent` links until torrents ship |
| D8 | Size is managed later. Code quality and speed come first | User | Sizes are still reported |
| D9 | Icon B1 with a placeholder until the export arrives | Plan | Blocks release |
| D10 | Screens without a board are built from existing components | Plan | The hide-element picker and wide-screen layouts wait for drawings |
| D11 | 223 settings rows: no "later" rows, no crash reports | Plan | Torrent rows are listed but disabled under the "Coming soon" note |
| D12 | Ask once, on first opening the browser, to download a block list | Plan | |
| D13 | No freezed, json_serializable or flutter_launcher_icons | Plan | |
| D14 | No MKV choice in `st.container` | Plan | Media3 has no MKV writer |
| D16 | **Speed test uses Cloudflare**, `speed.cloudflare.com` | User left the choice to Claude | 22 Dec 2026. It is the default address of Cloudflare's own MIT-licensed client. No key, no results sent. fast.com has no public API, and Ookla's licence is for personal use only. Cloudflare publishes no terms for use without a token, and its token version is in private beta, so the address stays one constant and a refusal ends in a clear failure |
| D17 | Contact is singhgautam.dev@gmail.com. No website for now. The privacy policy link is `PRIVACY_POLICY.md` in the GitHub repo | User | 22 Dec 2026. The repo must be public by the time the app is submitted |
| D18 | **One layout for every download row**: stacked buttons as on R1, title and tile always at the same height, whether or not there is a bar. Rows without a bar show a second line of detail so they don't look empty. State changes are animated | User | 22 Dec 2026. Side-by-side buttons were tried and made most rows taller |
| D19 | **Splash is native, as in Kuber.** Splash and launcher icon are vectors drawn from boards X7 and B1 | User (splash), Plan (icon) | 22 Dec 2026. Replaces the placeholder of D9 |
| D20 | **Torrents ship in the first release.** libtorrent4j 2.1.0-39 is in the app, magnet and `.torrent` links are claimed while `tr.enabled` is on, and nothing says "Coming soon" | User | 22 Dec 2026. Replaces D7. Measured: arm64 12.3 to 18.6 MB, every library aligned for 16 KB pages |
| D21 | **Every torrent row has a "Torrent" pill**, and the Torrents type chip finds them | User | 22 Dec 2026. Kind stays `torrent` and the tile follows board T3 |
| D22 | **Onboarding has four steps**: all-in-one welcome, setup, permissions with the reason for each, terms with required boxes as in Kuber | User | 22 Dec 2026. No boards for the last two, so they are built from existing components |
| D23 | Repo is `github.com/singhgautam7/Trawl`, public. Privacy link: `https://github.com/singhgautam7/Trawl/blob/main/PRIVACY_POLICY.md` | User | 22 Dec 2026 |
| D24 | **Settings search opens in the header, as on Downloads.** There is no search page, and More has no search button | User | 22 Dec 2026. Replaces the field and the header of boards `Settings` and `SettingsSearch`; their result rows stay |
| D25 | **Back and a tab change close what is open in a tab first** (a search, a selection). Sheets cover the nav pill | User | 22 Dec 2026. `NavShell.closeIn` asks the tab, since the router gives Back to the root navigator only |
| D26 | **Changing browser tab, and between Tabs and Incognito, is animated**: a short slide from its side, colours fade | User | 22 Dec 2026. The web view is one native view, so the old page can't slide out |
| D27 | **Finished ranges show as a tint behind the row, with sharp edges**, and Details lists every part with its range, percent and speed | User | 22 Dec 2026. Handoff rules 16 and 17, except that rule 16 fades inner edges over 6 dp and the user wants them sharp. Streams have no tint, as the handoff names only parts and torrents |
| D28 | **Both browser bars hide while a page scrolls down and return when it scrolls up.** The page always fits between them. `br.fullscreen` now only hides the status bar | User | 22 Dec 2026. The page is resized once per change and then moved, so it doesn't jump. A screen reader keeps the bars |
| D29 | **The browser has one screen.** Closing the last tab goes to the browser home, and a link from elsewhere goes to the open browser (`openBrowser`) | User (last tab), Plan | 22 Dec 2026. There is a single native web view, so a second screen would take it from the first |
| D30 | **Selecting downloads changes only the rows' colour and tile**, as in Kuber's History. The bar shows what fits the selected files' states, the rest is under More | User | 22 Dec 2026. Replaces the compact rows of board D9. `selection_actions.dart` holds the rules |
| D31 | **Search engines show their real logos**, on a light tile in both themes | User | 22 Dec 2026. From Lobe Icons (MIT), listed in the licences. Startpage has none there, so it shows a letter |
| D32 | **Re-download asks first when it would delete a finished file** | Plan | 22 Dec 2026. It can't be undone |
| D33 | **Desktop site keeps the phone's identity on sites with a robot check**, and still lays the page out wide | User (it must work), Plan (how) | 22 Dec 2026. Trawl does not disguise itself further to get past such checks |
| D34 | **A closed tab can be brought back for 7 seconds**, with its history, however it was closed (swipe, X or Back). An incognito tab, and "Close all", can't be undone | User (swipe, Undo), Plan (the rest) | 22 Dec 2026. An incognito tab's data is wiped when it closes |
| D35 | **"Remove identifying headers" is gone** (`br.stripHeaders`), though the board shows it | User | 22 Dec 2026. WebView dropped the feature it needed, so it did nothing |
| D15 | Study contradictions settled as in `plan.md` §9 | Plan | |
