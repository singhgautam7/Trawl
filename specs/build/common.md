# Rules for every build agent

- Work only in your own worktree. Read `CLAUDE.md`, `specs/decisions.md` and your brief first. Read only the parts of other files you need: grep headings, then a range.
- Touch only the files your brief gives you. If you need something elsewhere, work around it and report it.
- No new packages. No em dashes in text. No hardcoded colours, sizes or durations in Dart.
- Commit at every milestone, so a cut-off loses nothing. Last line of each message: `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`.
- Save tokens: pipe build and test output through `tail -40` or grep, rerun only affected tests, never re-read a file you just edited.
- Final report under 300 words: results exactly as they are, what is missing, deviations. No file dumps.
- Emulators: only `trawl_a` and `trawl_b` are ours. Never touch another running device, and always pass `adb -s`.

## Kotlin
- A fresh worktree lacks ignored files. Copy `android/gradlew`, `android/gradle/wrapper/gradle-wrapper.jar` and `android/local.properties` from the main checkout, then run `flutter pub get`.
- Compile: `cd android && ./gradlew :app:compileDebugKotlin -Ptarget-platform=android-arm64 --max-workers=2`. Test: `:app:testDebugUnitTest ... --tests 'com.grs.trawl.<package>.*'`. Several agents share this Mac, so start every Gradle or `flutter build` command with `lockf -k /tmp/trawl-gradle.lock` and give it a 10 minute timeout.
- Never log links, cookies, headers or passwords.

## Flutter screens
- Boards: `specs/design/Trawl-project/<Name>.dc.html` (light) and `<Name>Dark.dc.html`. Read the light one's markup for text, sizes and order. Open the dark one only for a question. HANDOFF sections 2, 6, 8 and 9 hold the rules and the animation table.
- Build from `lib/shared/widgets`, `lib/core/motion` and `lib/core/theme`. Data comes from `lib/core/data`, settings from `settingProvider`, words for problems from the error table, sizes from `lib/core/format`.
- Rows watch their own id. Progress rebuilds only bars and numbers. Lists are lazy. No work in `build`.
- Every screen has loading, empty and error states, works at 320 dp and at 200% text, and in dark.
- Each feature exports its routes as `List<RouteBase>` from `lib/features/<name>/<name>_routes.dart`. Paths come from `lib/app/routes.dart`. Navigate with those constants only.
- Tests: one golden per main board in light and dark with `FakeTrawl`, plus behaviour tests for taps that send commands. Look at the light goldens and compare them with the board.
