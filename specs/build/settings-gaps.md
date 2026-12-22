# Brief: settings that did nothing

Found on 22 Dec 2026 by searching the code for every key in `assets/settings.json`. Each of these is shown and changes nothing. Make each work as study `02_settings_catalogue.md` says, on the smallest path that exists, with a test per setting that fails without it.

Owns: `engine/`, `streams/`, `files/`, `channel/` (not `TorrentsApiImpl`), `system/`, `data/`, `MainActivity.kt`, `AndroidManifest.xml`, and in Dart `lib/app`, `lib/shared`, `lib/features/{add,details,home,downloads,browser}`, `settings_model.dart`, `assets/settings.json`. Not `torrent/`, `TorrentsApiImpl.kt`, `Notices.kt`, `browser/*.kt`, `pigeons/`, generated code.

| Key | What it must do |
|---|---|
| `fs.moveOnFinish.enabled`, `.target` | HTTP and stream downloads: after the file is whole, it goes to the target folder before the row says finished. Reuse `FileStore.move`. If the target can't be written, the file stays where it is, the row is finished, and the person gets a message. A kill in the middle leaves one whole file. Torrents do this already |
| `dl.removeWhenDone` | The entry goes, the file stays, stats still count |
| `dl.cleanupDays`, `dl.cleanupFailed` | At start and once a day. Never deletes files. Never a torrent that is sharing |
| `dl.duplicateUrl` | ask (as now), add, open |
| `q.finishAction` | close: when the last download ends and Trawl is in the background, finish its task. Never while it is on screen or a torrent is sharing |
| `fs.tempLocation` | `phone`: single files are written in app storage and then put in place (the path for storage that refuses `rw`). `automatic` as now. Remove `target`: stream pieces can't be kept beside the file |
| `nt.messages` | Filters snack bars: all, main, errors, none. Undo bars and answers to something the person just tapped always show |
| `au.handleLinks`, `au.handleBrowser` | Turn the matching intent filters on and off through `activity-alias`, as torrents do with `tr.enabled`. Applied at start and on change. Torrent links stay with `tr.enabled` |
| `au.pageToBrowser` | A shared link that is a web page opens in Trawl's browser instead of the add sheet |
| `bg.screenOn` | `FLAG_KEEP_SCREEN_ON` while Trawl is open |
| `ui.showParts` | Hides the parts map in details |
| `ui.fabLayout` | Add only, Add and Browser, Browser and Add |
| `ui.haptics` | A light tap when a link is caught from outside or the clipboard watcher |
| `pv.diagLog` | Off: nothing is written. On: starts, errors, retries, finishes go to `event_log`, at most 5,000 rows or 2 MiB. Sharing it strips queries, cookies, headers and passwords from links (rule 10) |
| `ui.language`, `ui.icon` | One choice each, so nothing to choose: add to `notShown` |

Last: a Dart test that every key is either in `notShown` or read somewhere in `lib` or the Kotlin sources, so this can't come back.
