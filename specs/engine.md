# Engine notes

The engine follows `../trawl-study/specs/04_engine_spec.md`, with the rulings in `plan.md` §9. This file holds only what the study leaves open.

## Order of a checkpoint
Note each part's offset, flush the file (`force(false)`), then commit to Room. Every second or every 4 MiB. The disk is always at or ahead of the database, so a crash costs at most one second of data and never leaves a hole.

## Keep-alive
- Android 14+: one transfer job per active download. The job only keeps the process alive and carries the network rule. The engine does the work.
- Android 10 to 13, and whenever the system refuses a job: one `dataSync` service for all downloads.
- `onTimeout` on Android 15+: pause cleanly, keep the state, show "Continue".

## Starting at night
| What the person allowed | How the window starts |
|---|---|
| Exact alarms | Alarm, then the service. Android exempts exact alarms |
| Unrestricted battery | WorkManager, then the service. Android exempts these apps |
| Neither | WorkManager tries. If refused (E-46), a "Tap to start" notification; rows stay Scheduled |

Turning the scheduler on asks for one of the first two and says it is used only for downloads (D5).

## Folders
`Download/Trawl/<type>/` through MediaStore needs no permission. Unfinished files are MediaStore entries with `IS_PENDING = 1`. Custom folders and SD cards use SAF. Both are written by position through a file descriptor.

## Torrents
libtorrent4j, one session for the app, started with the first torrent and stopped with the last. It plugs in as a `Runner` like streams. Brief: `build/torrent-engine.md`.
