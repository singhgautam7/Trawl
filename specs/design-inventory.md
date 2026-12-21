# Design inventory

What is in `specs/design/`, checked against the study specs on 21 Dec 2026. Nothing in the design folder was changed.

How it was checked: every board was rendered and its visible text extracted. Scripts then compared that text with the settings catalogue (`02`) and the error catalogue (`05`). Features and flows (`01`, `03`) were compared by reading. About a dozen key boards were looked at as pictures. The rest were read as text only.

## 1. What is there

Everything sits in `specs/design/Trawl-project/`, one level deeper than the kickoff prompt says.

| Item | Contents |
|---|---|
| Boards | 350 `.dc.html` files on 33 canvas pages, nearly all as light and dark pairs |
| `HANDOFF.md` | Round 3. Colours, type, rules, settings map, components, animation table, notifications |
| `trawl-tokens.css` | Colours and shadows for light, dark and incognito. Type, radii and spacing are in HANDOFF |
| `canvas.json`, `README.md`, `_runtime/` | Canvas layout and the board viewer |
| Icon files | **None.** See gap G1 |

| Group | Boards | Group | Boards |
|---|---|---|---|
| Colour, icon, motion | Main, IconB1 to B3, IconLineup, Motion | Queue and scheduler | Q1 to Q7 |
| Download row | R1, 14 states | Site grabber | G1 to G4 |
| First run | O1 to O4 | More | M1 to M15 |
| Home | H1 to H7 | Settings hub and search | S1 to S14 |
| Downloads | D1 to D26 | Settings inner pages | P1 to P26 |
| Add and editor | A1 to A16 | Errors | E1 to E10 |
| Details | I1 to I13 | System surfaces | X1 to X7: notifications, widgets, tiles, floating window, splash |
| Browser | B1 to B17 | Torrents | T1 to T5 |

**New components (22):** DownloadRow, DownloadBar, StateButton, ActiveCard, SmartBar, StatusTabs, PartMap, PiecesMap, MergeSteps, LinkCheck, FixSheet, ErrorBanner, BrowserBar, FoundRow, QualityPicker, ScheduleBar, WhyNotSheet, AddressBar, SpeedTest, SelectField, FileTree, Widget (small and medium).

**Animations:** 15 rows in HANDOFF §9, each with a subtle and an off version. They are described and shown as still frames, not prototyped.

## 2. What matches

- **Errors:** every message in `05` is on the error board. All buttons are too, except **Open as {type2}** on E-32.
- **Settings:** 227 of 231 rows are on a board. Of the four missing, three are "later" rows (`br.passwords`, `br.translate`, `br.reader`) and one is `ab.version`, which About shows as "Version 1.0.0". `br.newTabs`, `ui.accent` and `bk.import1dm` are drawn under different labels.
- **Defaults:** 93 of 95 switches could be compared. 91 match. The two that differ are C5 and C6 below.

## 3. Gaps

Nothing here has been invented or filled in.

### G1. Icon files are missing (blocks the launcher icon and splash)

HANDOFF §1 and §12 point to an `app-icon/` folder with `icon.md` and SVGs. It isn't in the project or in the original zip. Only pictures of three options exist (B1, B2, B3), and HANDOFF still lists the choice as open. The polish prompt says not to draw an icon when the handoff is missing.

Needed, using Dally's folder as the model: `ic_launcher_foreground.svg`, `ic_launcher_background.svg`, `ic_launcher_monochrome.svg`, `ic_stat_notification.svg`, `splash_icon.svg`, `splash_icon_night.svg`, `play-store-512.png`, `icon.md`.

### G2. Version 1 screens with no board

| Screen | Where it is mentioned |
|---|---|
| Edit file types | `fs.typeMap` |
| Folder for each type (list of 9) | `fs.typeFolder.*` |
| Storage and cache | `fs.storageInfo` |
| Site settings list and one site's page | `br.siteSettings` |
| Block lists chooser | `ad.lists` |
| My rules editor | `ad.custom` |
| Open-source licences | `ab.licenses` |
| Find in page bar | Page tools row exists, the bar doesn't |
| Bookmark edit, new folder, move | Bookmarks options button |
| Headers, cookies, referer, user agent and sign-in editors | Rows in "More options" of the editor |
| Camera, microphone and location prompt; pop-up bar; "open other app" prompt | `br.perm`, `br.popups` and related rows |
| Warning before pausing a download that can't resume | Flow F7 |
| Password entry for an encrypted backup, both ways | `bk.encrypt` |

### G3. Version 1.1 features with no board

Site rules (parts and downloads per site), more than one schedule, "Pattern" tab in Add many links, hide-element picker, page resource list, manual AES key and IV, filter-list manager and "subscribe from a link", load a link list into the grabber, the grabber's text filter, mirror links, add by info hash, torrent file priorities, torrent recheck and save `.torrent`, the "Import from another app" steps, and the chip shown when a copied link is found.

### G4. Wide screens

No board covers tablets, foldables or landscape. Apps that target Android 16 can't lock orientation on large screens, so Trawl will be shown wide whether or not it was designed for it. Kuber's `KuberNavRail` covers navigation from 840 dp, but nothing says how the lists, sheets or browser should use the width.

## 4. Contradictions

Rows marked **Ask** are in the question list of `plan.md` §1. For the others the plan follows your order of truth (design for looks, study for behaviour) and says so.

| # | Subject | One source says | The other says | Handling |
|---|---|---|---|---|
| C1 | Speed test | Design: five boards, a More row and a Home shortcut | Study and kickoff prompt: no such feature. It needs an outside server and up to 200 MB a run | **Ask** |
| C2 | Reduce animations | Design and `ui.reduceMotion`: a switch | Polish prompt B2: no motion setting. Kuber and Mull's current `main` both ship one | **Ask** |
| C3 | "All 231 rows" | Prompt §7 | Seven rows are tagged later, and the same prompt keeps "later" out. Four of them are drawn: `br.webrtc`, `br.userscripts`, `pl.enabled`, `pl.minimize` | **Ask** |
| C4 | Send crash reports | `pv.crash`, drawn on the Advanced board | Prompt §2: no crash or telemetry SDKs | **Ask** |
| C5 | Colours from wallpaper | Catalogue: on | Board: off. On would hide the orange theme on Android 12+ | Design: off |
| C6 | Scheduler switch | Catalogue: off | Board: on | Off. The board shows a running example |
| C7 | Accent | Catalogue: "Trawl blue", 8 presets | Design: Buoy plus 7 Kuber families | Design |
| C8 | Block list | Catalogue: "bundled default list", blocking on | Prompt §7: lists downloaded on opt-in | **Ask** |
| C9 | Main navigation | Study: Downloads, Browser, Queue | Design: Home, Downloads, More | Design |
| C10 | List tabs | Catalogue: All, Downloading, Finished, Failed, Scheduled | Design: All, Downloading, Queued, Downloaded, Failed | Design. The row stays configurable |
| C11 | Progress notification | Catalogue default: one for all | Design draws a summary plus one per download | Default one for all. The design's look is the "one each" choice |
| C12 | Widgets | `01`: later. HANDOFF: Glance | Prompt §7: ship them. Kuber uses RemoteViews | Ship, with RemoteViews like Kuber |
| C13 | Home shortcut | Study has Paste link | Design replaced it with Speed test | Follows C1 |
| C14 | Parts in the editor | `02` §18: 1 to 16 | Board and `dl.parts`: up to 32 | 1 to 32, still capped by `q.hostLimit` (16 by default) |
| C15 | Restore | Design: merge or replace | Kuber: replace only | Design |
| C16 | Fix buttons | `03` flows F5 and F21 | `05` uses other names | `05`, as HANDOFF says |

The study specs also disagree with each other in a few engine details. Those are settled in `plan.md` §9.

## 5. Small points

- The tokens include an incognito mode that HANDOFF §4 doesn't list. HANDOFF §6 describes it.
- HANDOFF draws the trunk of the icon at 9 dp where Kuber's measures 8.5.
- There is no text size setting for the app itself, so text follows the phone's size. No board shows large text; it needs its own test pass.
