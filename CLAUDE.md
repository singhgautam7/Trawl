# Trawl

Android-only download manager. Flutter UI, Kotlin engine. Package `com.grs.trawl`, min SDK 29, target 36.

## Read first
- `specs/decisions.md` wins over everything else in `specs/`.
- `specs/plan.md`, `specs/channel-api.md`, `specs/kuber-patterns.md`, `specs/design-inventory.md`.
- Looks: `specs/design/Trawl-project/HANDOFF.md` and its boards. Behaviour: `../trawl-study/specs/01` to `06`.

## Hard rules
1. **Read-only folders:** `../Kuber - Expense Manager`, `../Mull`, `../trawl-study`, `specs/design`. Never edit, move, delete or commit there.
2. **GPL and MPL code:** never open or copy `../trawl-study/references/libretorrent` or `lightning-browser`.
3. The engine never depends on Flutter. Notifications, widgets, tiles, share and link intents work with Flutter not running.
4. Room is the only copy of the download list. Dart never stores it.
5. No analytics, crash or ad SDKs. No billing. Nothing is sent except what the person starts.
6. No YouTube or site-specific extraction. Protected (DRM) media is refused.
7. Not requested: `MANAGE_EXTERNAL_STORAGE`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.
8. The clipboard is read only when the person taps, except by the opt-in watcher.
9. New packages need approval. Edit `pubspec.yaml` and Gradle files only if your brief says so.
10. Never log links, cookies, headers or passwords outside the opt-in diagnostics log, and strip them when sharing it.

## Conventions
- Kuber is the reference for common components and motion. Look in `lib/shared/widgets` and `lib/core` before writing a widget.
- No hardcoded colours, sizes, radii or durations: `TrawlSpace`, `TrawlShape`, `TrawlMotion`, the colour scheme and `TrawlTokens`.
- Touch targets are at least 48 dp. Every icon button has a label. Moving numbers use tabular figures.
- Scroll views end with `navBarBottomPadding`. Sticky buttons use `systemNavBarInset`.
- Riverpod providers are written by hand. Rows select their own download by id.
- Words: plain, short, sentence case, no em dashes. Error words come only from `lib/core/errors/error_table.dart`.
- Settings come from `assets/settings.json`: key, type, default, limits. Never repeat a default in code.
- Sizes are shown in decimal style as the boards do ("412 MB", "8.4 MB/s"), counted in 1024s as the study does.
- Bug fix means root cause. Non-trivial logic gets a test that fails without it.

## Kotlin packages (`android/app/src/main/kotlin/com/grs/trawl`)
| Package | Owns |
|---|---|
| `engine` | state machine, queue, probe, parts, retry, HTTP |
| `data` | Room, DataStore settings |
| `files` | MediaStore, SAF, names, space |
| `streams` | HLS, DASH, merge |
| `browser` | WebView, finder, blocker, grabber |
| `system` | jobs, service, notifications, widgets, tiles, intents, backup, speed test |
| `channel` | Pigeon output and its implementations |

## Commands
```bash
dart run pigeon --input pigeons/api.dart
flutter analyze
flutter test
cd android && ./gradlew :app:testDebugUnitTest
flutter build apk --release --split-per-abi --target-platform android-arm64,android-arm
```
`adb` is at `~/Library/Android/sdk/platform-tools/adb`.
