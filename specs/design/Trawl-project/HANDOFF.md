# Trawl: design handoff (round 3)

Source boards: the Trawl design canvas, 33 pages and 350 boards. Each file is one board. The dark file mounts the light one with `mode="dark"`.
Canvas 360 × 780 dp. Boards marked with a larger height show the whole page unrolled; on a phone they scroll.
Scene time: Mon 21 Dec 2026, 8:40 PM IST.

Order of authority: Kuber's code and `app-polish-prompt-v2.md` for style; the trawl-study specs for behaviour, settings and error copy; this file and the boards for layout. Do not invent new general motion.

## 1. Files

| File | What |
|---|---|
| `HANDOFF.md` | This file |
| `trawl-tokens.css` | Colour roles, light and dark. `--k-*` use Kuber's role names, `--t-*` are Trawl content colours |
| `app-icon/` | Icon set, same files as Dally's folder, with `icon.md` |
| `Main` | Colour board |
| `IconB1`, `IconB2`, `IconB3`, `IconLineup` | Icon variations |
| `Motion` | Storyboards for section 6 |

## 2. Screens

**Download row**

| ID | Screen | File | Height |
|---|---|---|---|
| R1 | Every row state | `DownloadRow` · `DownloadRowDark` | 950 |

**First run**

| ID | Screen | File | Height |
|---|---|---|---|
| O1 | Welcome | `Welcome` · `WelcomeDark` | 780 |
| O2 | Set up | `Setup` · `SetupDark` | 780 |
| O3 | Notifications explainer | `SetupNotify` · `SetupNotifyDark` | 780 |
| O4 | Folder not allowed | `SetupFolderRefused` · `SetupFolderRefusedDark` | 780 |

**Home**

| ID | Screen | File | Height |
|---|---|---|---|
| H1 | Home, busy evening | `Home` · `HomeDark` | 780 |
| H2 | Home, scrolled | `HomeScrolled` · `HomeDarkScrolled` | 780 |
| H3 | Home, first run | `HomeEmpty` · `HomeEmptyDark` | 780 |
| H4 | Home, offline | `HomeOffline` · `HomeOfflineDark` | 780 |
| H5 | Home, notifications off | `HomeNotifOff` · `HomeNotifOffDark` | 780 |
| H6 | Smart bar, searching | `HomeSmartSearch` · `HomeSmartSearchDark` | 780 |
| H7 | Smart bar, link pasted | `HomeSmartLink` · `HomeSmartLinkDark` | 780 |

**Downloads**

| ID | Screen | File | Height |
|---|---|---|---|
| D1 | Downloads, all | `Downloads` · `DownloadsDark` | 780 |
| D2 | Downloads, scrolled | `DownloadsScrolled` · `DownloadsDarkScrolled` | 780 |
| D3 | Downloading tab | `DlDownloading` · `DlDownloadingDark` | 780 |
| D4 | Queued tab | `DlQueued` · `DlQueuedDark` | 780 |
| D5 | Downloaded tab | `DlDone` · `DlDoneDark` | 780 |
| D6 | Failed tab | `DlFailed` · `DlFailedDark` | 780 |
| D7 | Search results | `DlSearch` · `DlSearchDark` | 780 |
| D8 | Search, no match | `DlSearchNone` · `DlSearchNoneDark` | 780 |
| D9 | Selection mode | `DlSelect` · `DlSelectDark` | 780 |
| D10 | Overflow menu | `DlMenu` · `DlMenuDark` | 780 |
| D11 | Filter and sort | `DlSort` · `DlSortDark` | 780 |
| D12 | Item sheet, downloading | `DlItem` · `DlItemDark` | 780 |
| D13 | Item sheet, completed | `DlItemDone` · `DlItemDoneDark` | 780 |
| D14 | Item sheet, expired link | `DlItemFailed` · `DlItemFailedDark` | 780 |
| D15 | Speed limit | `DlLimit` · `DlLimitDark` | 780 |
| D16 | Rename | `DlRename` · `DlRenameDark` | 780 |
| D17 | Move | `DlMove` · `DlMoveDark` | 780 |
| D18 | Remove | `DlRemove` · `DlRemoveDark` | 780 |
| D19 | Removed, with Undo | `DlUndo` · `DlUndoDark` | 780 |
| D20 | Loading | `DlLoading` · `DlLoadingDark` | 780 |
| D21 | Empty, All | `DlEmptyAll` · `DlEmptyAllDark` | 780 |
| D22 | Empty, Downloading | `DlEmptyActive` · `DlEmptyActiveDark` | 780 |
| D23 | Empty, Queued | `DlEmptyQueued` · `DlEmptyQueuedDark` | 780 |
| D24 | Empty, Downloaded | `DlEmptyDone` · `DlEmptyDoneDark` | 780 |
| D25 | Empty, Failed | `DlEmptyFailed` · `DlEmptyFailedDark` | 780 |
| D26 | Empty, filtered | `DlEmptyType` · `DlEmptyTypeDark` | 780 |

**Add and editor**

| ID | Screen | File | Height |
|---|---|---|---|
| A1 | Add | `Add` · `AddDark` | 780 |
| A2 | Checking the link | `AddChecking` · `AddCheckingDark` | 780 |
| A3 | One link, checked | `AddLink` · `AddLinkDark` | 780 |
| A4 | Link is a web page | `AddWebPage` · `AddWebPageDark` | 780 |
| A5 | Sign-in needed | `AddSignIn` · `AddSignInDark` | 780 |
| A6 | Site not reachable | `AddUnreachable` · `AddUnreachableDark` | 780 |
| A7 | Many links | `AddMany` · `AddManyDark` | 780 |
| A8 | Download editor | `Editor` · `EditorDark` | 780 |
| A9 | Editor, More options (full page) | `EditorMore` · `EditorMoreDark` | 1675 |
| A10 | Not enough space | `EditorNoSpace` · `EditorNoSpaceDark` | 780 |
| A11 | File over 4 GB on this card | `EditorFat32` · `EditorFat32Dark` | 780 |
| A12 | Name already exists | `EditorExists` · `EditorExistsDark` | 780 |
| A13 | Link already in the list | `AddDuplicate` · `AddDuplicateDark` | 780 |
| A14 | Shared from another app | `Share` · `ShareDark` | 780 |
| A15 | Shared text without a link | `ShareNoLink` · `ShareNoLinkDark` | 780 |
| A16 | Added, with Undo | `Added` · `AddedDark` | 780 |

**Download details**

| ID | Screen | File | Height |
|---|---|---|---|
| I1 | Direct file, downloading | `Details` · `DetailsDark` | 780 |
| I2 | Direct file, scrolled | `DetailsScrolled` · `DetailsDarkScrolled` | 780 |
| I3 | Completed | `DetailsDone` · `DetailsDoneDark` | 972 |
| I4 | Failed | `DetailsFailed` · `DetailsFailedDark` | 958 |
| I5 | Refresh link sheet | `RefreshLink` · `RefreshLinkDark` | 780 |
| I6 | Stream, downloading pieces | `DetailsStream` · `DetailsStreamDark` | 780 |
| I7 | Stream, merging | `DetailsMerging` · `DetailsMergingDark` | 841 |
| I8 | Torrent, Files | `TorrentFiles` · `TorrentFilesDark` | 780 |
| I9 | Torrent, Peers | `TorrentPeers` · `TorrentPeersDark` | 780 |
| I10 | Torrent, Trackers | `TorrentTrackers` · `TorrentTrackersDark` | 780 |
| I11 | Torrent, Info | `TorrentInfo` · `TorrentInfoDark` | 780 |
| I12 | Details menu | `DetailsMenu` · `DetailsMenuDark` | 780 |
| I13 | Refresh link, finished file | `RefreshLinkDone` · `RefreshLinkDoneDark` | 780 |

**Browser**

| ID | Screen | File | Height |
|---|---|---|---|
| B1 | New tab | `BrowserNewTab` · `BrowserNewTabDark` | 780 |
| B2 | Page with files found | `BrowserPage` · `BrowserPageDark` | 780 |
| B3 | Found on this page | `FoundMedia` · `FoundMediaDark` | 780 |
| B4 | Found, selecting | `FoundMediaSelect` · `FoundMediaDarkSelect` | 780 |
| B5 | Protected video | `FoundProtected` · `FoundProtectedDark` | 780 |
| B6 | Nothing found yet | `FoundEmpty` · `FoundEmptyDark` | 780 |
| B7 | Quality picker | `Quality` · `QualityDark` | 780 |
| B8 | Page tools (scrolls) | `PageTools` · `PageToolsDark` | 1190 |
| B9 | Tabs | `Tabs` · `TabsDark` | 780 |
| B10 | Tabs, incognito | `TabsIncognito` · `TabsIncognitoDark` | 780 |
| B11 | Bookmarks | `Bookmarks` · `BookmarksDark` | 780 |
| B12 | History | `History` · `HistoryDark` | 780 |
| B13 | Ad blocker panel | `AdBlock` · `AdBlockDark` | 780 |
| B14 | Page started a download | `Intercept` · `InterceptDark` | 780 |
| B15 | Page can’t load | `CantLoad` · `CantLoadDark` | 780 |
| B16 | Clear browsing data | `ClearData` · `ClearDataDark` | 780 |
| B17 | New tab, incognito | `BrowserIncognito` · `BrowserIncognitoDark` | 780 |

**Torrents**

| ID | Screen | File | Height |
|---|---|---|---|
| T1 | Add torrent | `TorrentAdd` · `TorrentAddDark` | 780 |
| T2 | Getting the details | `TorrentMeta` · `TorrentMetaDark` | 780 |
| T3 | Torrent rows | `TorrentRows` · `TorrentRowsDark` | 780 |
| T4 | Seeding limits | `SeedLimits` · `SeedLimitsDark` | 780 |
| T5 | Nobody is sharing | `TorrentDead` · `TorrentDeadDark` | 780 |

**Queue and scheduler**

| ID | Screen | File | Height |
|---|---|---|---|
| Q1 | Queue | `Queue` · `QueueDark` | 780 |
| Q2 | Schedule | `Schedule` · `ScheduleDark` | 863 |
| Q3 | Schedule, permission missing | `ScheduleBanner` · `ScheduleBannerDark` | 1027 |
| Q4 | Why isn’t it running? | `WhyNot` · `WhyNotDark` | 780 |
| Q5 | Queue, empty | `QueueEmpty` · `QueueEmptyDark` | 780 |
| Q6 | Add downloads to the schedule | `SchedulePick` · `SchedulePickDark` | 780 |
| Q7 | Simultaneous downloads | `AtOnce` · `AtOnceDark` | 780 |

**Site grabber**

| ID | Screen | File | Height |
|---|---|---|---|
| G1 | Set up | `Grabber` · `GrabberDark` | 780 |
| G2 | Looking | `GrabberScan` · `GrabberScanDark` | 780 |
| G3 | Files found | `GrabberResults` · `GrabberResultsDark` | 780 |
| G4 | Nothing found | `GrabberEmpty` · `GrabberEmptyDark` | 780 |

**More**

| ID | Screen | File | Height |
|---|---|---|---|
| M1 | More (full page) | `More` · `MoreDark` | 1038 |
| M2 | Permissions | `Permissions` · `PermissionsDark` | 806 |
| M3 | Battery explainer | `BatteryHelp` · `BatteryHelpDark` | 780 |
| M4 | Analytics (full page) | `Analytics` · `AnalyticsDark` | 1426 |
| M5 | Analytics, empty | `AnalyticsEmpty` · `AnalyticsEmptyDark` | 780 |
| M6 | Backup and restore (full page) | `Backup` · `BackupDark` | 1225 |
| M7 | Restore, preview | `RestorePreview` · `RestorePreviewDark` | 780 |
| M8 | How to use | `HowTo` · `HowToDark` | 842 |
| M9 | About (full page) | `About` · `AboutDark` | 1162 |
| M10 | Speed test, ready | `SpeedTest` · `SpeedTestDark` | 780 |
| M11 | Speed test, running | `SpeedTestRun` · `SpeedTestRunDark` | 780 |
| M12 | Speed test, result | `SpeedTestDone` · `SpeedTestDoneDark` | 855 |
| M13 | Speed test on mobile data | `SpeedTestData` · `SpeedTestDataDark` | 780 |
| M14 | Speed test, offline | `SpeedTestFail` · `SpeedTestFailDark` | 780 |
| M15 | Restore, strategy open | `RestoreStrategy` · `RestoreStrategyDark` | 780 |

**Settings**

| ID | Screen | File | Height |
|---|---|---|---|
| S1 | Settings (full page) | `Settings` · `SettingsDark` | 1306 |
| S2 | Settings, search | `SettingsSearch` · `SettingsSearchDark` | 780 |
| S3 | Settings, no match | `SettingsSearchNone` · `SettingsSearchNoneDark` | 780 |
| S4 | Downloads | `SetDownloads` · `SetDownloadsDark` | 1240 |
| S5 | Folders | `SetFolders` · `SetFoldersDark` | 1318 |
| S6 | Network | `SetNetwork` · `SetNetworkDark` | 990 |
| S7 | Queue and schedule | `SetQueueAndSchedule` · `SetQueueAndScheduleDark` | 780 |
| S8 | Notifications | `SetNotifications` · `SetNotificationsDark` | 1229 |
| S9 | Browser | `SetBrowser` · `SetBrowserDark` | 780 |
| S10 | Ad blocking | `SetAdBlocking` · `SetAdBlockingDark` | 974 |
| S11 | Torrents | `SetTorrents` · `SetTorrentsDark` | 780 |
| S12 | Link capture | `SetLinkCapture` · `SetLinkCaptureDark` | 1168 |
| S13 | Advanced | `SetAdvanced` · `SetAdvancedDark` | 780 |
| S14 | Appearance | `SetAppearance` · `SetAppearanceDark` | 780 |

**Settings, inner pages**

| ID | Screen | File | Height |
|---|---|---|---|
| P1 | Downloads, After a download | `SetDownloadsAfterADownload` · `SetDownloadsAfterADownloadDark` | 780 |
| P2 | Downloads, Streams | `SetDownloadsStreams` · `SetDownloadsStreamsDark` | 780 |
| P3 | Downloads, Retries | `SetDownloadsRetries` · `SetDownloadsRetriesDark` | 783 |
| P4 | Downloads, Advanced | `SetDownloadsAdvanced` · `SetDownloadsAdvancedDark` | 780 |
| P5 | Folders, After a download | `SetFoldersAfterADownload` · `SetFoldersAfterADownloadDark` | 780 |
| P6 | Network, Proxy | `SetNetworkProxy` · `SetNetworkProxyDark` | 780 |
| P7 | Network, DNS | `SetNetworkDns` · `SetNetworkDnsDark` | 780 |
| P8 | Network, Advanced | `SetNetworkAdvanced` · `SetNetworkAdvancedDark` | 780 |
| P9 | Queue and schedule, Schedule | `SetQueueAndScheduleSchedule` · `SetQueueAndScheduleScheduleDark` | 780 |
| P10 | Queue and schedule, Battery and background | `SetQueueAndScheduleBatteryAndBackground` · `SetQueueAndScheduleBatteryAndBackgroundDark` | 780 |
| P11 | Queue and schedule, Advanced | `SetQueueAndScheduleAdvanced` · `SetQueueAndScheduleAdvancedDark` | 780 |
| P12 | Notifications, Floating window | `SetNotificationsFloatingWindow` · `SetNotificationsFloatingWindowDark` | 780 |
| P13 | Browser, Finding files | `SetBrowserFindingFiles` · `SetBrowserFindingFilesDark` | 876 |
| P14 | Browser, Search and start | `SetBrowserSearchAndStart` · `SetBrowserSearchAndStartDark` | 780 |
| P15 | Browser, Tabs | `SetBrowserTabs` · `SetBrowserTabsDark` | 780 |
| P16 | Browser, Pages and video | `SetBrowserPagesAndVideo` · `SetBrowserPagesAndVideoDark` | 874 |
| P17 | Browser, Privacy | `SetBrowserPrivacy` · `SetBrowserPrivacyDark` | 780 |
| P18 | Browser, Sites | `SetBrowserSites` · `SetBrowserSitesDark` | 780 |
| P19 | Browser, Bookmarks | `SetBrowserBookmarks` · `SetBrowserBookmarksDark` | 780 |
| P20 | Browser, Advanced | `SetBrowserAdvanced` · `SetBrowserAdvancedDark` | 780 |
| P21 | Torrents, Sharing | `SetTorrentsSharing` · `SetTorrentsSharingDark` | 780 |
| P22 | Torrents, Trackers | `SetTorrentsTrackers` · `SetTorrentsTrackersDark` | 780 |
| P23 | Torrents, Advanced | `SetTorrentsAdvanced` · `SetTorrentsAdvancedDark` | 780 |
| P24 | Appearance, Theme | `SetAppearanceTheme` · `SetAppearanceThemeDark` | 1251 |
| P25 | Appearance, Header | `SetAppearanceHeader` · `SetAppearanceHeaderDark` | 780 |
| P26 | Appearance, Downloads list | `SetAppearanceList` · `SetAppearanceListDark` | 1002 |

**Errors**

| ID | Screen | File | Height |
|---|---|---|---|
| E1 | Every error, grouped as in the catalogue | `ErrorBoard` · `ErrorBoardDark` | 2391 |
| E2 | Fix sheet, the pattern | `FixSheet` · `FixSheetDark` | 780 |
| E3 | Fix, missing pieces | `FixPieces` · `FixPiecesDark` | 780 |
| E4 | Fix, file changed | `FixChanged` · `FixChangedDark` | 780 |
| E5 | Fix, untrusted certificate | `FixCert` · `FixCertDark` | 780 |
| E6 | Fix, can’t resume | `FixCantResume` · `FixCantResumeDark` | 780 |
| E7 | Sign in | `SignIn` · `SignInDark` | 780 |
| E8 | Storage full, several running | `StorageFull` · `StorageFullDark` | 780 |
| E9 | Download folder lost | `FolderLost` · `FolderLostDark` | 780 |
| E10 | List reset after a crash | `ListReset` · `ListResetDark` | 780 |

**Notifications, widgets, splash**

| ID | Screen | File | Height |
|---|---|---|---|
| X1 | Notifications, progress | `NotifProgress` · `NotifProgressDark` | 780 |
| X2 | Notifications, results and waiting | `NotifResults` · `NotifResultsDark` | 780 |
| X3 | Notifications, less common | `NotifMore` · `NotifMoreDark` | 822 |
| X4 | Home-screen widgets | `Widgets` · `WidgetsDark` | 780 |
| X5 | Quick settings tiles | `Tiles` · `TilesDark` | 780 |
| X6 | Floating progress window | `Overlay` · `OverlayDark` | 780 |
| X7 | Splash | `Splash` · `SplashDark` | 780 |

`DownloadRow`, `ErrorBoard`, `Motion` and `Main` are reference boards, not screens.

## 3. Navigation

- Bottom nav pill: Home · Downloads · More, with the round Add button beside it (Kuber's nav bar and FAB). Pushed pages have a back arrow and no nav.
- Kuber's scroll header: 74 dp at rest, a 56 dp floating pill after scrolling (H2, D2).
- Browser: address field at the top with a round Reload button beside it. Bottom bar has five round buttons: Back, Forward, Found files, Tabs, Menu. Page tools open from Menu. With `br.addressBottom` on, the same address row moves to sit above the bottom bar.
- Incognito tabs use their own cool dark background, in light and dark alike (`data-mode="incognito"` in the tokens). It covers the tab list, the page frame and the sheets opened from them. Downloads and the rest of the app keep the normal theme.
- Item details are a pushed page. Item actions are a sheet. Fix opens a sheet, except storage full, folder lost and list reset, which are pages because they concern several downloads.

## 4. Colour

Theme family `buoy` ("net float"), added to Mull's families and used as Trawl's default:

```
MullFamily(id: 'buoy', name: 'Buoy', blurb: 'net float',
  neutralHue: 55, neutralChroma: 1.3,
  primaryHue: 50, primaryLightness: 0.56, primaryChroma: 0.15, primaryContainerChroma: 0.05)
```

Kuber's `accessible()` guard lowers light primary to L 0.545 (#B24F00). One value is set by hand: dark `inverse-primary` is #AD4A00, because the generated one falls short of 4.5:1 on `inverse-surface`.

| Role | Light | Dark |
|---|---|---|
| `--k-primary` | #B24F00 | #E89362 |
| `--k-on-primary` | #FFFFFF | #0D0805 |
| `--k-primary-container` | #FFDCC8 | #3E200D |
| `--k-on-primary-container` | #7B1A00 | #FED4BE |
| `--k-inverse-primary` | #E89362 | #AD4A00 |
| `--k-secondary` | #923100 | #FBBE9D |
| `--k-on-secondary` | #FFFFFF | #0D0805 |
| `--k-secondary-container` | #FFDCC8 | #3E200D |
| `--k-on-secondary-container` | #7B1A00 | #FED4BE |
| `--k-error` | #BD413F | #F07F77 |
| `--k-on-error` | #FFFFFF | #0D0805 |
| `--k-error-container` | #FFE7E4 | #391917 |
| `--k-on-error-container` | #A92227 | #FFA8A0 |
| `--k-warning` | #945A00 | #E8A95C |
| `--k-warning-container` | #FDE3C6 | #442E11 |
| `--k-on-warning-container` | #693200 | #F8D8B4 |
| `--k-surface` | #FFF8F4 | #1D1510 |
| `--k-surface-container-lowest` | #FFFFFF | #140E0A |
| `--k-surface-container-low` | #FCF2EC | #241B16 |
| `--k-surface-container` | #FAEDE5 | #2A211B |
| `--k-surface-container-high` | #F4E4DA | #362B24 |
| `--k-surface-container-highest` | #ECDBD0 | #3E322C |
| `--k-on-surface` | #1F130A | #F5F1EE |
| `--k-on-surface-variant` | #6F6055 | #ADA29C |
| `--k-outline` | #938278 | #887E78 |
| `--k-outline-variant` | #E4D2C6 | #463A33 |
| `--k-inverse-surface` | #24170F | #EEE6E1 |
| `--k-inverse-on-surface` | #F8F4F2 | #1F130A |
| `--k-viz-1` | #FFCF8F | #530600 |
| `--k-viz-2` | #FFB272 | #722700 |
| `--k-viz-3` | #F18848 | #9F501C |
| `--k-viz-4` | #BA5702 | #D48050 |
| `--k-viz-5` | #8F2E00 | #FFAC7B |
| `--t-merging` | #4E57A9 | #BDC2FF |
| `--t-merging-container` | #E6E6FF | #3F4154 |
| `--t-on-merging-container` | #293284 | #DFE0FF |
| `--t-completed` | #446813 | #A9D473 |
| `--t-completed-container` | #DFEEC6 | #3C452F |
| `--t-on-completed-container` | #274300 | #D9E8C0 |
| `--t-videos` | #6D3BD7 | #D0BCFF |
| `--t-videos-bg` | #EEE4FF | #453F53 |
| `--t-videos-viz` | #8C5DF7 | #C6AFFF |
| `--t-music` | #B4136D | #FFB0CD |
| `--t-music-bg` | #FFE0E9 | #553B44 |
| `--t-music-viz` | #DC3A8C | #FF9EC4 |
| `--t-photos` | #006591 | #89CEFF |
| `--t-photos-bg` | #D4EBFF | #334451 |
| `--t-photos-viz` | #0084BC | #6AC4FF |
| `--t-documents` | #005AC2 | #ADC6FF |
| `--t-documents-bg` | #E0E8FF | #3A4254 |
| `--t-documents-viz` | #2E78EC | #9CBBFF |
| `--t-compressed` | #855300 | #FFB95F |
| `--t-compressed-bg` | #FFE4C7 | #523F27 |
| `--t-compressed-viz` | #AE6E00 | #FFA92A |
| `--t-programs` | #006B5F | #4FDBC8 |
| `--t-programs-bg` | #CAF0E8 | #2E4742 |
| `--t-programs-viz` | #008C7D | #41D0BD |
| `--t-subtitles` | #575E6F | #BFC6DA |
| `--t-subtitles-bg` | #E1E8FC | #3B4252 |
| `--t-subtitles-viz` | #757C8E | #B4BBCF |
| `--t-torrents` | #416900 | #91DB2A |
| `--t-torrents-bg` | #DFEEC6 | #3C452F |
| `--t-torrents-viz` | #568A00 | #87CF1B |
| `--t-others` | #655E4C | #D0C6B0 |
| `--t-others-bg` | #F2E7D1 | #484232 |
| `--t-others-viz` | #837B69 | #C4BBA6 |
| `--t-streams` | #494BD6 | #C0C1FF |
| `--t-streams-bg` | #E8E6FF | #404054 |
| `--t-streams-viz` | #686BF6 | #B3B5FF |
| `--t-parts` | rgba(178,79,0,.08) | rgba(232,147,98,.10) |
| `--t-parts-paused` | rgba(111,96,85,.08) | rgba(173,162,156,.10) |

Rules:
- Light `primary` as text: use on `surface`, `surface-container-low` and `surface-container` only. On `surface-container-high` it is 4.23:1, so the snackbar action uses `secondary`.
- No small `on-surface-variant` text on `surface-container-highest` (4.49:1).
- State colours: downloading = primary; waiting, paused and queued = neutral; trying again = warning; merging and checking = `t-merging`; completed and seeding = `t-completed`; error only when the person must act. **Waiting is never red.**
- Every state also has words or an icon, never colour alone.
- File types use the ten `--t-<type>` tones on a tinted tile. `-viz` tones are for bars in Analytics.

## 5. Type, space and shape

Kuber's, unchanged. Inter, with tabular figures wherever a number changes. File names use proportional figures, because tabular spacing opens gaps around hyphens. JetBrains Mono for links, hashes and addresses. Instrument Serif italic once only, in About.

| Role | Size / line, weight |
|---|---|
| Screen title | 22/28 600 |
| Large title | 28/36 700 |
| Row title | 16/24 600 (download rows 14/20 600) |
| Body, row detail | 14/20 400 |
| Small detail | 12/16 |
| Section header | 12/16 600, capitals, +0.8 |

Margin 20, section gap 28, card padding 16, nav clearance 108. Corners 4, 8, 12, 16, 20, 28, full. Touch targets at least 48 dp.

## 6. Rules this design adds

1. **One button per row state.** Downloading: Pause. Paused: Resume. Failed: Fix. Finished: Open. Everything else is in the item sheet.
2. **Wavy bar means bytes are moving.** Every other state uses a flat bar.
3. **Merging is measured.** The bar shows bytes written out of the total, with the percent in words: "Merging video and audio · 62%". If the total is unknown, use the moving bar from Checking and leave the percent out. Never estimate a percent.
4. **Error copy is fixed.** Messages and button labels come word for word from `05_error_catalogue.md`. E1 shows all of them. Sheet titles in E2 to E6 are short names; the exact message sits below.
5. **Fix sheet:** title, exact message, the file, then buttons in the catalogue's order, first one filled, all full width.
6. **Two buttons side by side** only when both labels fit on one line. Otherwise stack them.
7. Single choice sets are separate buttons with an 8 dp gap. The selected one is a 12 dp squircle in `primary`.
8. Snackbars appear at the top, as in Kuber (`TimedSnackbar`), with a time line and Undo.
9. A setting that depends on another stays visible at 45% opacity, not hidden.
10. Protected video is stated plainly and cannot be downloaded (B5). There is no way around it in the UI.
11. **Every icon button sits on a circle.** 40 dp in headers, sheets, rows' main action and the browser bar; 36 dp for a row's menu and copy buttons; 28 dp only for closing a tab card. Touch target stays 48 dp (44 on tab cards). Fill `surface-container-high`; inside a field, `surface-container-highest`. A disabled button keeps its circle and uses `outline` for the icon.
12. **Settings pages stay short.** A page shows its everyday groups; anything longer or rarer opens an inner page with the parent's name under the title. No collapsed sections.
13. **Refresh link is on every item sheet** and in the details menu, also for finished files. The source page opens in Trawl's browser, so a sign-in or session on that site is used for the new link. For a running or failed file it carries on; for a finished file it downloads again and keeps the old file until the new one is done.
14. A choice that changes what a form does is a dropdown inside the form (Restore strategy, M7), not buttons beside the submit buttons.
15. Long file names take two lines in Downloads and end with an ellipsis elsewhere. Keep the extension visible in the editor.
16. **A faint tint behind the row shows which ranges are finished.** The row's full width is the whole file. Tint `t-parts` while downloading, `t-parts-paused` while paused, nothing in any other state and nothing for a single-part file. Gaps under 8 dp are merged, inner edges fade over 6 dp. Torrents tint by density in 20 cells. The progress bar is unchanged and shows the total. In a tinted row the speed text uses `secondary` and neutral button circles use `surface-container-highest`.
17. **Exact part numbers are in Details**, in the Parts list: range, percent and speed for each part. Up to 8 rows, then "Show all".

## 7. Settings map

228 settings, each on exactly one page. Labels, defaults and types are in the study catalogue. S2 shows search across all of them, with the page name under each result.

| Page | Group | Settings |
|---|---|---|
| Downloads | General | `dl.maxConcurrent`, `dl.parts`, `dl.speedLimit`, `dl.verifyChecksum` |
| Downloads | Adding | `dl.duplicateUrl`, `dl.skipEditor`, `dl.autoStart` |
| Downloads › After a download | When something changes | `dl.nonResumable`, `dl.changedFile` |
| Downloads › After a download | Finished | `dl.removeWhenDone`, `dl.cleanupDays`, `dl.cleanupFailed` |
| Downloads › Streams | Streams | `st.quality`, `st.audioLang`, `st.subtitles`, `st.subtitlesNextToVideo`, `st.container`, `st.tsFallback`, `st.missingSegment` |
| Downloads › Retries | Retries | `dl.retry.enabled`, `dl.retry.perPart`, `dl.retry.baseDelay`, `dl.retry.maxDelay`, `dl.retry.jobAttempts`, `dl.retry.giveUpAfter`, `dl.retry.waitForNetwork`, `dl.retry.hardErrors` |
| Downloads › Advanced | Advanced | `dl.minPartSize`, `dl.dynamicSplit`, `dl.preallocate`, `dl.partSuffix`, `dl.autoReduceParts`, `st.parallel`, `st.keepSegments` |
| Folders | Save to | `fs.defaultFolder`, `fs.useTypeFolders`, `fs.typeFolder.*`, `fs.typeMap` |
| Folders | Names | `fs.duplicate`, `fs.keepEmoji` |
| Folders › After a download | After a download | `fs.moveOnFinish.enabled`, `fs.moveOnFinish.target`, `fs.moveOnFinish.torrents`, `fs.mediaLibrary`, `fs.deleteFile` |
| Folders | Space | `fs.lowSpace`, `fs.storageInfo` |
| Folders | Links | `fs.importExportLinks` |
| Folders, in Space | Advanced | `fs.tempLocation` |
| Network | Mobile data | `net.wifiOnly`, `net.roaming`, `net.mobileAsk` |
| Network | Daily limit | `net.dataLimit.enabled`, `net.dataLimit.amount`, `net.dataLimit.scope` |
| Network › Proxy | Proxy | `net.proxy.enabled`, `net.proxy.type`, `net.proxy.host`, `net.proxy.port`, `net.proxy.user`, `net.proxy.password` |
| Network › DNS | DNS | `net.dns.mode`, `net.dns.customUrl` |
| Network › Advanced | Advanced | `net.connectTimeout`, `net.readTimeout`, `net.userAgent`, `net.userAgentCustom`, `net.redirectDowngrade` |
| Queue and schedule | Queue | `q.addPosition`, `q.finishAction` |
| Queue and schedule › Schedule | Schedule | `q.schedule.enabled`, `q.schedule.start`, `q.schedule.stop`, `q.schedule.days`, `q.schedule.onlyMarked`, `q.schedule.autoMark`, `q.schedule.wifiOnly`, `q.schedule.exact` |
| Queue and schedule › Battery and background | Battery and background | `bg.batteryStop`, `bg.saverPause`, `bg.chargingOnly`, `bg.resumeAfterReboot`, `bg.batteryHelp` |
| Queue and schedule › Advanced | Advanced | `q.hostLimit`, `bg.keepAwake`, `bg.screenOn` |
| Notifications | Progress | `nt.enabled`, `nt.style`, `nt.detail`, `nt.actions`, `nt.hideWhenScreenOff` |
| Notifications | Results | `nt.allDone`, `nt.clearFinished`, `nt.messages` |
| Notifications | Privacy and sound | `nt.lockScreen`, `nt.channelSettings` |
| Notifications › Floating window | Floating window | `ov.enabled`, `ov.combine`, `ov.info`, `ov.size`, `ov.opacity` |
| Browser › Finding files | Finding files | `br.interceptDownloads`, `br.media.detect`, `br.media.badge`, `br.media.sheetAuto`, `br.media.minSize`, `br.media.extraTypes`, `br.skipEditorFor`, `br.mediaTitleAsName`, `br.closeTabAfterCapture` |
| Browser › Search and start | Search and start | `br.homepage`, `br.homepageUrl`, `br.searchEngine`, `br.searchCustom`, `br.suggestions` |
| Browser › Tabs | Tabs | `br.restoreTabs`, `br.newTabs`, `br.backNoHistory`, `br.incognitoDefault`, `br.addressBottom`, `br.swipeTabs`, `br.pullRefresh`, `br.fullscreen` |
| Browser › Pages and video | Pages | `br.darkMode`, `br.textSize`, `br.forceZoom`, `br.blockImages`, `br.userAgent`, `br.userAgentCustom` |
| Browser › Privacy | Privacy | `br.cookies`, `br.thirdPartyCookies`, `br.signals`, `br.clearOnExit`, `br.clearNow`, `br.privateSecure`, `br.safeBrowsing` |
| Browser › Sites | Sites | `br.perm`, `br.popups`, `br.externalApps`, `br.siteSettings` |
| Browser › Bookmarks | Bookmarks | `br.bm.foldersFirst`, `br.bm.importExport`, `br.bm.deleteAll` |
| Browser › Pages and video | Video | `pl.enabled`, `pl.minimize` |
| Browser › Advanced | Advanced | `br.javascript`, `br.stripHeaders`, `br.webrtc`, `br.userscripts` |
| Ad blocking | Blocking | `ad.enabled`, `ad.lists`, `ad.custom`, `ad.showCount` |
| Ad blocking | Filter lists | `ad.filterLists`, `ad.cosmetic` |
| Ad blocking | Updates | `ad.autoUpdate`, `ad.updateEvery`, `ad.updateNow` |
| Torrents | General | `tr.enabled`, `tr.metadataFirst`, `tr.sequential`, `tr.showPeers` |
| Torrents › Sharing | Sharing | `tr.seed`, `tr.seedRatio`, `tr.seedMinutes`, `tr.seedWifiOnly`, `tr.seedCharging`, `tr.maxActiveSeeds`, `tr.uploadLimit` |
| Torrents › Trackers | Trackers | `tr.announceAll`, `tr.trackerListUrl`, `tr.defaultTrackers`, `tr.mergeTrackers` |
| Torrents › Advanced | Advanced | `tr.port`, `tr.discovery`, `tr.firstLast`, `tr.encryption`, `tr.maxConnections`, `tr.maxPerTorrent`, `tr.verifyHttps`, `tr.ipFilterFile` |
| Link capture | Copied links | `au.clip.enabled`, `au.clip.persistent`, `au.clip.allUrls`, `au.clip.exclude` |
| Link capture | Links from other apps | `au.handleLinks`, `au.handleBrowser`, `au.pageToBrowser` |
| Link capture | Automation | `au.tiles`, `au.shortcuts`, `au.intents`, `au.intentToken` |
| Appearance › Theme | Colour | `ui.dynamicColor`, `ui.black`, `ui.accent` |
| Appearance › Downloads list | List | `ui.density`, `ui.nameLines`, `ui.progressText`, `ui.showParts`, `ui.speedUnit`, `ui.listTabs`, `ui.listFilters`, `ui.sortOrder`, `ui.groupBy`, `ui.fabLayout` |
| Appearance (`ui.theme` on Theme) | App | `ui.theme`, `ui.language`, `ui.icon`, `ui.haptics`, `ui.reduceMotion` |
| Backup | Backup | `bk.export`, `bk.import`, `bk.include`, `bk.encrypt`, `bk.auto`, `bk.autoFolder`, `bk.keep`, `bk.import1dm` |
| Advanced | Diagnostics | `pv.diagLog`, `pv.diagShare`, `pv.crash` |
| Advanced | Reset | `pv.resetTips`, `pv.resetSettings` |
| About | About | `ab.version`, `ab.licenses`, `ab.help`, `ab.privacy`, `ab.feedback` |

- Left out because the brief excludes them: `br.passwords`, `br.translate`, `br.reader`.
- Backup and About are the same pages as in More (M6, M9).
- Appearance is a short page that opens Theme, Header and Downloads list. Theme matches Kuber's Theme screen: mode, colour, accent and preview, nothing else. Header holds Kuber's Floating header and Show the pill.

## 8. Components

**Reused from Kuber:** `kuber_nav_bar` and FAB, `kuber_app_bar` with the scroll pill, `kuber_bottom_sheet`, `kuber_list` grouped rows, `kuber_search_pill`, `kuber_search_filter_bar`, `kuber_chips`, `kuber_button_group`, `kuber_segmented_control`, `kuber_menu`, `app_button`, `app_icon_button`, `kuber_form_widgets`, `kuber_empty_state`, `kuber_skeleton`, `kuber_shape_loader`, `kuber_progress` (wavy bar), `kuber_ink_well`, `timed_snackbar`, `animated_amount` (digit roll), `category_icon` (type tiles), `money_bar_chart` (Analytics), `screen_entrance`, `sheet_button_section`.

**New:**

| Component | Notes | Seen on |
|---|---|---|
| `DownloadRow` | Tile, name, bar, status, one state button. All states on R1 | D1, H1 |
| `DownloadBar` | Modes: down, wait, retry, probe, verify, merge, seed, fail | R1 |
| `StateButton` | Pause, Resume, Fix, Open, Add | R1 |
| `ActiveCard` | Speed, bar and list of what is running | H1 |
| `SmartBar` | Paste a link or search in one field | H1, H6, H7 |
| `StatusTabs` | All, Downloading, Queued, Downloaded, Failed, with counts | D1 to D6 |
| `PartMap` | One cell per connection, filled by progress | I1 |
| `PartsTint` | Finished ranges behind the row, rule 16 | R1, D1, D3 |
| `PartsList` | Range, percent and speed for each part, rule 17 | I1 |
| `PiecesMap` | Same idea for stream pieces and torrent pieces | I6, I11 |
| `MergeSteps` | Tracks with checks, bytes written | I7 |
| `LinkCheck` | Result under the link field while and after checking | A2 to A6 |
| `FixSheet` | Rule 5 above | E2 to E6 |
| `ErrorBanner` | Inline message with up to three buttons | A5, I4 |
| `BrowserBar` | Five round buttons, found-files badge | B2 |
| `FoundRow` | File type, quality, size, Add | B3, B4 |
| `QualityPicker` | Video, audio, subtitles | B7 |
| `ScheduleBar` | The night window on a 24-hour line | Q2 |
| `WhyNotSheet` | Each reason with its own button | Q4 |
| `AddressBar` | Field and round Reload button | B1, B2 |
| `SpeedTest` | Big number, speed line, three steps, result tiles. Built from Kuber's cards | M10 to M14 |
| `SelectField` | Dropdown with a line of explanation per option | M7, M15 |
| `FileTree` | Torrent files with checkboxes | T1, I8 |
| `Widget` small and medium | Glance widgets | X4 |

## 9. Animations

Everything not listed uses Kuber's motion, unchanged: springs fast 800/.6, default 380/.8, standard 700/.9, slow 200/.8, subtle 600/1.0 (stiffness/damping ratio); fades 90, 150 and 200 ms on cubic(.33, 1, .68, 1); nav 220, reflow 230, container 240, sheet 260 ms.

| What | Trigger | Duration and curve | Subtle | Off |
|---|---|---|---|---|
| Progress bar | New bytes, at most 4 times a second | springStandard to the new value, no overshoot | Same | Jumps |
| Speed and time left | Once a second | 300 ms digit roll | 150 ms cross-fade | Changes |
| Wave | Bytes are moving and the row is on screen | Kuber's wavy progress loop | Flat bar | Flat bar |
| Parts tint | With the progress bar; fades out in 200 ms when the state ends | springStandard; pause and resume cross-fade 150 ms | Same | Jumps |
| Part map, draw in | Details opens, first time only | 30 ms apart, 200 ms each | Fades in together, 150 ms | Final state |
| Part finishes | A part reaches 100% | Tone change, 200 ms | Same | Changes |
| Part splits | The slowest part is split | Gap opens, springDefault | 150 ms cross-fade | Changes |
| Pause, resume | Tap the state button | Icon swap springFast; button colour 150 ms; wave settles flat and mutes, 200 ms | Cross-fade 150 ms | 90 ms fade |
| Merging starts | The last piece arrives | Colour 200 ms, then the bar restarts at 0 on springStandard | Same | Changes |
| Finished | Last byte saved and checked | Bar closes into a check tile, springDefault, light haptic; holds 600 ms; row leaves in 230 ms (All tab: stays) | Tile fades to a check, 150 ms | Row changes, no hold |
| Failed | Trawl stops and needs the person | Bar to error 200 ms; Fix slides in 16 dp, springDefault. No shake | Fix fades in, 150 ms | Final state |
| New download | Added from anywhere | Scale .92 to 1 and fade, springDefault; other rows move on springStandard | Fade 150 ms | Appears |
| Found-media badge | New file on the page, at most every 2 s | Count rolls 300 ms; bump to 1.15 and back, springFast | Count fades, 150 ms | Changes |
| Add sheet | Tap the round button | Container transform, 240 ms, circle to sheet; plus fades in the first 90 ms, contents in the last 150 ms | Sheet slides up, 260 ms | 90 ms fade |
| Speed test number | A new reading, twice a second | 300 ms digit roll | 150 ms cross-fade | Changes |
| Speed test line | A new reading | The line grows to the new point, linear, 500 ms | Same | Jumps |

All loops stop when the row is off screen or the app is in the background. "Subtle" is used when Reduce animations is on; "Off" when Android's Remove animations is on.

## 9a. Speed test (new, not in the study specs)

- Opens from More, Tools, and from the Speed test shortcut on Home, which replaces Paste link.
- Order: ping, download, upload. About 20 seconds, up to 200 MB. Stop works at any time.
- "Pause downloads during the test" is on by default and shown only when something is running. Paused downloads carry on afterwards, also after Stop or a failure.
- On mobile data it asks first (M13). It never runs by itself.
- Results use the Speed unit setting. The line below gives Mbit/s, because internet plans use it.
- Earlier tests are kept on the phone only.
- It needs a test server: see Open points.

## 10. Notifications and system surfaces

| Notification | Buttons | Channel |
|---|---|---|
| Summary: "3 downloading, 10.3 MB/s" | Pause all, Stop all | Progress, silent |
| One per download, with progress | Pause, Cancel | Progress, silent |
| Finished | Open, Share | Results |
| Failed | Fix, Retry | Results |
| Everything is done | Open Trawl | Results |
| Waiting for Wi-Fi | Use mobile data once | Waiting |
| Paused by Android | Continue | Waiting |
| Interrupted by a restart | Resume all | Waiting |
| Not enough space | Fix | Results |
| Paused to save battery | Resume anyway | Waiting |
| Paste a link (off by default) | Paste | Paste link, silent |

The system draws notification colours; the boards show the default. Widgets: small 2 × 2 (one ring, or a big Add when idle), medium 4 × 2 (two running, Pause all, Add). Tiles: Downloads (running, nothing running, paused) and New download (reads the clipboard only when tapped).

## 11. Sample world

Mon 21 Dec 2026, 8:40 PM, India. 10 downloads: 3 active, 3 queued, 2 downloaded, 2 failed; 10.3 MB/s in total. Main rows: `ubuntu-24.04.2-desktop-amd64.iso` 63%, 3.7 of 5.9 GB, 8.4 MB/s, 4 min left; `Sintel (2010) 1080p.mp4` merging, 62%; `debian-13-netinst.iso` torrent 41%, 1.9 MB/s; `setup-tool-v3.apk` link expired; `dataset-2026-q4.zip` paused at 640 MB of 2.3 GB; `photos-goa-trip.zip` waiting for Wi-Fi; `podcast-ep-148.mp3` queued 2nd; `Big Buck Bunny 720p.mp4` done, 412 MB; `report-final.pdf` got a web page. Sites are on `example.org` and `example.net`. Error boards use other moments, so their numbers differ. All values are samples; the app computes its own.

## 12. Icon

Anchor, variation B1 "Shorter bar". Construction, colours and files are in `app-icon/icon.md`. If B2 or B3 is chosen, only the three paths change.

## 13. Open points

1. Confirm B1, or pick B2 or B3.
2. **Speed test server.** The test needs somewhere to download from and upload to. Pick a public service or your own server; the choice affects privacy, cost and terms of use. No service is named on the boards.
3. The polish prompt says no Motion setting, but the settings catalogue has Reduce animations (`ui.reduceMotion`). The boards keep the catalogue's row. Remove it if Trawl should follow only the phone's setting.
4. Kuber's icon stroke measures 8.5 dp; the rest of the family uses 9. Trawl uses 9.
5. These are still pictures. Motion is described here and on the Motion page, not prototyped.
