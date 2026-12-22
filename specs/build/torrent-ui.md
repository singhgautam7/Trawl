# Brief: torrent screens (Flutter)

Owns: `lib/features/torrent/` (new), `lib/core/data/` additions for `TorrentsApi`, `lib/features/{add,downloads,details,home,settings}`, `lib/features/about/how_to_page.dart`, `lib/app/{launch,routes,router}.dart`, `lib/shared/widgets/{part_map,download_bar,file_type_tile}.dart`, `assets/settings.json` (only remove `soon` from `tr.*`), `test/fakes`, tests for these. Not `lib/features/onboarding`, `about_page.dart`, `permissions`, Kotlin or `pigeons/`.
Read: `pigeons/api.dart` (Torrents, `TorrentLive`), `specs/decisions.md` D18, D20, D21, HANDOFF rows T1 to T5, I8 to I11, S11, P21 to P23, study `03` F13.
Boards: `TorrentAdd`, `TorrentMeta`, `TorrentRows`, `SeedLimits`, `TorrentDead`, `TorrentFiles`, `TorrentPeers`, `TorrentTrackers`, `TorrentInfo`, `SetTorrents*`.

1. **Ways in:** Home's Torrent tile, "Add torrent file" and a pasted magnet, info hash or link that checks as a torrent in the Add sheet, `LaunchAction` kind `torrent`. All lead to the T2 sheet, which becomes T1 in place (motion as other sheets). Cancel calls `cancelOpen`. E-55 offers Keep trying and Cancel. A duplicate offers "Open it". With `tr.metadataFirst` off a magnet is added at once.
2. **T1:** folder tree with checkboxes (part state for folders), search when there are more than 20 files, select all, size of the selection, folder and free space, Download in order, Start. Lazy: 5,000 files must scroll smoothly.
3. **Rows (T3):** the D18 layout as is. Peers while downloading, "Getting torrent info", "Sharing · ratio 0.42 of 1.0" with the sharing tone, the quiet note (T5). Pill "Torrent" from the shared chip or badge widget on every torrent row, on Home and in Downloads, in a place that doesn't push the title at 320 dp and 200% text. Row motion between these states as the other states.
4. **Filter:** the Torrents chip and its empty state work. Check each tab, type chip and sort with torrents in the list.
5. **Details (I8 to I11):** tabs Files, Peers, Trackers, Info in the existing details page, polled once a second while visible. File priority on tap: First, Normal, Don't download. Peers off by setting: say so, with a button to turn it on. Trackers: add, remove, reannounce. Info: hash and magnet copy, pieces map, ratio, download in order, seeding limits. Menu: Recheck, Reannounce, Seeding limits, Copy magnet, Copy hash, Save torrent file, Stop sharing. Hide items that don't fit a torrent (Refresh link, checksum, parts).
6. **Settings:** the "Coming soon" note goes and every `tr.*` row works. How-to page: a real torrent entry.
7. No text anywhere says torrents are coming soon. Wording is neutral: "Only share and download what you have the right to."

Tests: goldens in light and dark for each board, behaviour tests for every command, 320 dp and 200% text for rows, T1 and the tabs.
