# Brief: backup, speed test, stats, widgets, tiles, capture (Kotlin)

Owns: `system/{backup,speed,stats,widget,tile,overlay,clipboard}`, `channel/{BackupApiImpl,SpeedApiImpl}.kt`, resources for them, manifest entries for them, tests.
Read: study `01` sections 12, 14 and 15, `plan.md` section 5 (backup), HANDOFF sections 9a and 10, boards X1 to X7, `bk.*`, `cl.*`, `fw.*` style keys in `assets/settings.json` (grep the page names).
1. Backup zip with manifest, optional password (PBKDF2 and AES-GCM), preview, merge or replace, refuses a newer schema. Weekly backup by WorkManager. Import from another app: a plain list of links.
2. Speed test over OkHttp with a `SpeedTestConfig` constant for the address, empty until chosen: when empty it ends with a clear failure event. Data cap as designed.
3. Stats from `DailyStat`. Data limit from the engine's count, or usage access when allowed.
4. Widgets with RemoteViews as Kuber's (small, medium), quick settings tiles, shortcuts, floating window, clipboard watcher (off by default, foreground only as Android allows).
All of it works with Flutter not running.
Done when: a backup round trip test passes for merge and replace with and without a password, and the widget and tiles are seen on the emulator.
