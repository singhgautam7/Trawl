# Briefs: downloads screens (Flutter)

Two agents, separate folders. Shared: `lib/app/routes.dart` and `lib/app/router.dart` are done, so don't edit them. Fill in the existing `<name>_page.dart`, `<name>_routes.dart` and `add_entry.dart` files, keeping their names and signatures. Use `trawlPage` from `lib/app/transitions.dart` for pushed pages.

## A: list and home
Owns: `lib/features/{home,downloads}` and `test/features/{home,downloads}`.
Boards: R1 (`DownloadRow`), D1 to D26 (`Downloads*`, `Dl*`), H1 to H7 (`Home*`).
Behaviour: study `03` section 2 (list, menus) and the flows for pause, remove, undo, rename, move, select.
Order, committing after each: `downloads/widgets/download_row.dart` with every R1 state (Home uses it too); Downloads list, tabs, search, sort, type filter, selection, item menu, limit, rename, move, remove with undo; loading and empty states; Home with the smart bar, active cards, storage, recent, offline and notifications-off banners, browser and speed test shortcuts.
The Fix button calls `showFixSheet(context, id)` from `lib/features/details/fix_sheet.dart` (agent B fills it; the stub exists).
Rules: the list never jumps when progress arrives, and a progress event must not rebuild rows (prove it with a build counter test). Undo uses the snack bar with its time ring.

## B: add, details, fixes, queue, first run
Owns: `lib/features/{onboarding,add,details,queue,permissions}` and `test/features` for them.
Boards: A1 to A16 (`Add*`, `Editor*`, `Share*`), I1 to I13 (`Details*`, `RefreshLink*`, `SignIn`, not torrents), E1 to E10 (`Fix*`, `ErrorBoard`, `StorageFull`, `FolderLost`, `ListReset`), Q1 to Q7 (`Queue*`, `Schedule*`, `WhyNot`, `AtOnce`), O1 to O4 (`Welcome`, `Setup*`), `Permissions`, `BatteryHelp`, `Quality`.
Behaviour: study `03` section 5 for add, many links, duplicate, sign in, refresh link, fix and schedule flows. Editors with no board (headers, cookies, referer, user agent) are plain field pages (D10).
Order, committing after each: Fix sheet, driven only by the error table; Add sheet with link check and duplicate; editor and many links; quality picker for streams (`add/quality_sheet.dart`, also used by the browser later); details with part map, stream pieces and merging; queue, schedule and why not running; first run and permissions.
Rules: battery and notification text says they are used only for downloads (D5). Magnet and torrent links show "Coming soon" (D7). Leaving first run sets the `onboarded` flag through `onboardedProvider`; redirecting there is done by the router's owner, so report what it needs.
