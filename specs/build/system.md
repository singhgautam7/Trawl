# Brief: engine wiring, channel and keep-alive (Kotlin)

Owns: `system`, `channel` (not `Api.g.kt`), `TrawlApp.kt`, `MainActivity.kt`, `engine/RoomEngineStore.kt`, `AndroidManifest.xml`, `res/` except `mipmap*`, their tests.
Read: `specs/engine.md`, `specs/channel-api.md`, `pigeons/api.dart`, study `04` sections 9, 11 and 15, study `03` section 4, study `06` sections E and G, HANDOFF section 10.

1. `RoomEngineStore` implements `EngineStore` over the Room DAOs. Checkpoints are one transaction.
2. `TrawlApp` (Application) and `Graph`, a plain object holder: settings, database, file store, clients, engine. Lazy, off the main thread, started in `onCreate`. No DI library. Other agents plug in through `Graph`: `registerRunner(type, runner)` and a list of `ChannelModule { fun attach(messenger) ; fun detach() }`.
3. Channel implementations for `DownloadsApi`, `QueueApi`, `SettingsApi`, `SystemApi` (all but stats extras you can't fill), `VisibilityApi`, `TrawlEvents`. Mapping row to `DlRow` in one file. Progress batching as `channel-api.md`. `EventHub` lets the browser, grabber and speed test publish events.
4. Keep-alive: `TransferJob` (UIDT, one per active download, Android 14+), `TransferService` (dataSync) for older versions and as the fallback, `onTimeout` handling, wake and Wi-Fi locks only while bytes move. `AndroidConditions` feeds the engine network, roaming, battery, saver, charging and data limit state.
5. Schedule: exact alarm when allowed, else WorkManager, else the "Tap to start" notification (table in `engine.md`). Boot, time change and package replaced receivers.
6. Notifications in Kotlin, working without Flutter: channels, progress (one for all by default, or one each), finished, failed with fix buttons, waiting. Words from `ErrorWords.kt`, which a test compares with `lib/core/errors/error_table.dart`. Respect every `nt.*` setting. Actions go straight to the engine.
7. Intents: share text, view http(s) links that look like files, `takeLaunchAction` and `LaunchEvent`. No magnet or torrent filters. Label is "Trawl".
8. Agree with "What the screens expect from Kotlin" in `status.md`.

Done when: the debug APK builds with `flutter build apk --debug --target-platform android-arm64`, unit tests for `system`, `channel` and the store pass, and on emulator (`adb`, install, `am start -a android.intent.action.SEND`) a file from `tool/test-server` downloads to `Download/Trawl` with a notification.
