# Brief: More, settings, backup, analytics, speed test, about (Flutter)

Owns: `lib/features/{more,settings,backup,analytics,speedtest,about}` and their tests.
Two agents share this brief. **S** owns `settings` (S and P boards, `Set*`, `Settings*`, `AdBlock`, `SeedLimits`). **M** owns the other five folders.
Boards: M1 to M15, S1 to S14, P1 to P26, Backup, Restore*, Analytics*, SpeedTest*, About, HowTo, SetTorrents* (only as a "Coming soon" page with disabled rows).
Settings pages are generated from `assets/settings.json` (page, group, type) with one row widget per type, not written row by row. HANDOFF section 7 gives the page map. Special pages: Appearance and theme (exactly Kuber's changer: read Kuber's `lib/features/settings` theme screen, read-only), folder for each type, file types, storage and cache, block lists, my rules, open source licences (from `assets/licenses.json`). Search covers every row and scrolls to it with the anchor highlight.
A test walks every settings key and proves it is reachable on a page.
The speed test runs in Kotlin against Cloudflare (D16). Dart only talks to the channel and never names the address; the page may say "Uses Cloudflare" in its small print.
