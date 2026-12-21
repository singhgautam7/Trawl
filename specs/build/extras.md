# Brief: backup, speed test, stats, widgets, tiles, capture (Kotlin)

Owns: `system/{backup,speed,stats,widget,tile,overlay,clipboard}`, `channel/{BackupApiImpl,SpeedApiImpl}.kt`, resources for them, manifest entries for them, tests.
Read: study `01` sections 12, 14 and 15, `plan.md` section 5 (backup), HANDOFF sections 9a and 10, boards X1 to X7, `bk.*`, `cl.*`, `fw.*` style keys in `assets/settings.json` (grep the page names).
1. Backup zip with manifest, optional password (PBKDF2 and AES-GCM), preview, merge or replace, refuses a newer schema. Weekly backup by WorkManager. Import from another app: a plain list of links.
2. Speed test over OkHttp against Cloudflare (D16), all addresses in `SpeedTestConfig`. Facts checked on 22 Dec 2026:
   - `GET https://speed.cloudflare.com/__down?bytes=N` and `POST /__up?bytes=N`. `bytes=0` is the ping. A single download of 100,000,000 bytes gets 403; keep each request at 25 MB or less.
   - Parallel connections use `t0` to `t3.speed.cloudflare.com`. Start small and grow the request size with the measured speed.
   - Whole test about 20 seconds and never more than 200 MB, both directions together. Stop cancels at once.
   - Send no cookies, no token and no results. Never log or keep the `cf-meta-*` headers: they hold the IP address and place.
   - 401, 403 and 429 end in the failure event, never in a retry loop. Tests use MockWebServer, not Cloudflare.
3. Stats from `DailyStat`. Data limit from the engine's count, or usage access when allowed.
4. Widgets with RemoteViews as Kuber's (small, medium), quick settings tiles, shortcuts, floating window, clipboard watcher (off by default, foreground only as Android allows).
All of it works with Flutter not running.
Done when: a backup round trip test passes for merge and replace with and without a password, and the widget and tiles are seen on the emulator.
