# Kuber patterns for Trawl

> **Changed by `decisions.md` D2 to D4.** Kuber's version is the reference for every common component and for motion, including its motion setting. Take Mull's only for `BranchStack`, `WarmTab` and the page slide. All Kuber theme families are kept, plus Buoy.

Which Kuber code Trawl takes, what it becomes, and which performance rules it follows. Read from Kuber at commit `19c1663` (2 Dec 2026) and Mull `main` at `f971d49`. Both folders are read-only; files are copied out, never edited in place.

## 1. How copying works

1. Copy the file, rename `Kuber*` to `Trawl*`, and remove the Kuber-only imports listed below.
2. Replace `l10n_ext` lookups with plain strings from one `strings.dart`. Trawl is English only at launch.
3. Keep Kuber's numbers. Nothing is retuned while copying.
4. Where the polish prompt names Mull's version as the corrected one, take Mull's.
5. Every copied component gets a golden test in light and dark before a screen uses it.

## 2. Theme and tokens

| From Kuber | Becomes | Change |
|---|---|---|
| `core/theme/app_theme.dart` (742 lines): `KuberSpace` :13, `KuberShape` :50, `KuberMotion` :111, `AppTheme` | `TrawlSpace`, `TrawlShape`, `TrawlMotion`, `AppTheme` | None to the values. HANDOFF §5 uses the same spacing and radii, plus a 4 dp radius that Kuber has no name for |
| `core/theme/theme_families.dart` (543): `MullFamily` :315, `guardedLightness` :407, `palette()` :422 | `TrawlFamily` | Add **Buoy** with HANDOFF §4's numbers and the hand-set dark inverse primary `#AD4A00`. Keep the seven families on the Theme board: Mull, Vellum, Foxglove, Fern, Perch, Iris, Slate |
| `core/theme/oklch.dart` (105) | same | None |
| `core/theme/kuber_tokens.dart` (215) | `trawl_tokens.dart` | Money colours become download state and file type colours from `trawl-tokens.css`, plus the incognito palette |
| `core/utils/locale_font.dart` (210) | `text_theme.dart` | Keep the Latin branch only |
| Fonts: Inter variable, JetBrains Mono, Instrument Serif Italic, with their OFL files | same files | JetBrains Mono: Regular and SemiBold only. Instrument Serif is used once, in About |

A test compares the Dart colours with `trawl-tokens.css`, so the two can't drift apart.

**Theme cache.** `app.dart` :80-81 keeps the built light and dark `ThemeData` and rebuilds them only when a theme setting changes. Copy that.

**First frame.** `main.dart` :128-175 reads theme settings before `runApp` and passes them in as provider overrides, so the first frame is already the right colour. Copy that too.

## 3. Motion

| From | File | Notes |
|---|---|---|
| Kuber | `animated_list`, `animated_weight`, `container_transform`, `cross_fade`, `expand_collapse`, `kuber_haptics`, `pressable`, `route_styles`, `shimmer`, `spring_curve`, `theme_ripple`, `chart_draw_in` | Copy as they are |
| Mull `feature/app-polish-2` | `motion_level.dart` (49 lines) | Kuber's copy imports add-transaction code. Mull's has no Kuber ties |

Springs (stiffness/damping): fast 800/0.6, default 380/0.8, slow 200/0.8, standard 700/0.9, subtle 600/1.0. Fades 90, 150 and 200 ms. Container 240, sheet 260, reflow 230, digit roll 300, theme ripple 800 (500 subtle).

**The motion setting needs a decision.** The polish prompt says there should be none, and Mull's `feature/app-polish-2` followed that. Mull's `main` then put a four-way setting back in commit `8871a4e`, and Kuber ships the same one. Trawl's design has a simple Reduce animations switch. See `plan.md` §1, question 4.

## 4. Shell and navigation

| Part | Take from | Why |
|---|---|---|
| Router | Kuber `core/router/app_router.dart` :401 | `StatefulShellRoute` with a navigator per tab. Kuber's `CLAUDE.md` still says ShellRoute; the code is right |
| Warm tabs, tab fade | Mull `app/nav_shell.dart`: `BranchStack` :86, `WarmTab` :262 | Kuber has no equivalent class. The polish prompt names Mull's |
| Nav pill and round Add button | Kuber `kuber_nav_bar.dart` `KuberNavPill` :169, `kuber_extended_fab.dart` :55, `app_scaffold.dart` :409 | Three tabs instead of four. Quick-action sheets and account checks removed |
| Side rail from 840 dp | Kuber `kuber_nav_bar.dart` `KuberNavRail` :531 | Copy |
| Page slide | Mull `app/transitions.dart` | Kuber still uses the default Material transition on most pushed pages. The polish prompt asks for the slide |
| Bottom padding | Kuber `core/utils/breakpoints.dart` :10 `navBarBottomPadding`, :29 `systemNavBarInset` | This is the fix for three-button navigation. Every scroll view and sticky button uses one of the two |

## 5. Components

| Trawl | Source | Work needed |
|---|---|---|
| `TrawlAppBar`, `TrawlHeaderPage` | Mull `app_header.dart` (1154), checked against Kuber `kuber_app_bar.dart` | Mull's has the corrected search header. Remove its settings import |
| `TrawlBottomSheet` | Mull `app_bottom_sheet.dart`, `_SheetRoute` :183 | Fixes the sheet that jumped at the end of its slide |
| `TrawlListRow`, `TrawlCard`, `TrawlGroup` | Kuber `kuber_list.dart` :268, :106, :163 | Rename only |
| `TrawlChip`, `TrawlDropdownChip` | Mull `chips.dart` for selection, Kuber `kuber_chips.dart` :218 for the dropdown | Selected is a 12 dp squircle |
| `TrawlMenu` | Mull `app_menu.dart` | Rename only |
| `TrawlSearchField`, `TrawlSearchPill` | Mull `fields.dart` :73, Kuber `kuber_search_pill.dart` :14 | Rename only |
| `TrawlButton`, `TrawlIconButton`, `TrawlButtonGroup`, `TrawlSegmentedControl` | Kuber `app_button`, `app_icon_button`, `kuber_button_group` :45, `kuber_segmented_control` | Rename only |
| `TrawlLinearProgress`, `TrawlRingProgress` | Kuber `kuber_progress.dart` :47, :157 | Base for `DownloadBar`. Mull has no wavy bar |
| `TrawlLoader`, `TrawlSkeleton` | Kuber `kuber_shape_loader`, `kuber_skeleton` | Rename only |
| `RollingText` | Kuber `animated_amount.dart` :158 | Drop the currency part |
| `TrawlSnackBar` | Kuber `timed_snackbar.dart` :130 | Rename only |
| `TrawlFormPage` | Kuber `kuber_form_widgets.dart` `KuberFormScaffold` :1418 | Take this one class, not the 1,512-line file. `KuberSaveButton` :883 is the one to avoid |
| `TrawlEmptyState`, `ScreenEntrance`, `TrawlInkWell` | Kuber files of the same name | Rename only |
| `FileTypeTile` | Kuber `category_icon.dart` | Type colours from the tokens |
| `TrawlBarChart` | Kuber `money_bar_chart.dart`, `kuber_bar_style.dart` | Bytes instead of money |
| `SheetButtonSection` (button area of a sheet) | Kuber `sheet_button_section.dart` :45 | Rename only |

The 22 components HANDOFF lists as new are built on top of these. No other widget gets a new visual style.

**Not copied:** everything about transactions, accounts, budgets, loans, investments, Pro and trial, quick navigation, attachments and the calculator.

## 6. Features

| Kuber pattern | Trawl | Difference |
|---|---|---|
| `settings_provider.dart` + `prefs_keys.dart` (SharedPreferences, async notifier with a synchronous first read) | UI-only settings | Engine settings live in Kotlin. See `plan.md` §5 |
| `settings_pages.dart`, `settings_anchor.dart`, `settings_index.dart` :111 | Settings pages, and search that jumps to and highlights a row | Pages and the search index both come from one settings table, so a row can't be missing from search |
| `SettingsOnResume` `settings_pages.dart` :381 | Permissions page and battery help | Kuber's Permissions page doesn't refresh when you come back from Android settings. Trawl's will |
| `onboarding_flow.dart` (450) | O1 to O4 | Two pages instead of four |
| `json_backup_service.dart` | Not reused | Kuber's backup is plain JSON, never checks its version on restore, and can only replace. Your prompt asks for a zip with a manifest and version check, and the design has merge. This is new code |
| `SafBackupHandler.kt` | Automatic backup to a chosen folder | Reuse the folder-permission handling |
| `WidgetUi.kt`, `WidgetUpdater.kt` (RemoteViews) | Home screen widgets | HANDOFF says Glance. Kuber's real widgets are RemoteViews, which need no extra library |
| `flutter_local_notifications` | Not used | Notifications must work without Flutter running, so they are native |
| `tool/generate_icons_test.dart` | Copied | Makes the legacy icon and splash images from the SVGs |

## 7. Where the prompt and Kuber disagree

| Prompt says | Kuber does | Proposed |
|---|---|---|
| freezed and json_serializable | Neither. Hand-written models | Neither. See `plan.md` §1, question 8 |
| flutter_launcher_icons | Removed on purpose (`pubspec.yaml` :139): it turned vectors into bitmaps and dropped the themed icon layer | Follow Kuber |
| Latest packages | Riverpod 2.6.1, go_router 14.8.1 | Kuber's versions, so copied code compiles unchanged |
| Backup like Kuber's | No zip, no version check | New code, as above |

## 8. Performance rules followed

**Startup**
- Only theme settings and the first-run flag are read before `runApp`. The engine starts in `Application.onCreate`, off the main thread, and Flutter doesn't wait for it.
- Other work waits until after the first frame settles, as in Kuber's `_runOnOpenBatch` (1,620 ms), and tabs are warmed 1,500 ms after that.
- Target: first frame under 150 ms on the profile build. Kuber measures about 120.

**Scrolling and progress**
- Lists are built lazily, and rows are keyed by download id.
- A row watches only its own download. A progress update rebuilds the bar and the two numbers, not the row or the list.
- Each moving bar has its own `RepaintBoundary`.
- All loops stop when a row is off screen, the tab is hidden or the app is in the background.
- Progress arrives at most 4 times a second for visible rows and once a second otherwise.
- Targets: no slow frames while scrolling with 3 downloads running, and at most 2 on a tab switch.

**Build**
- R8 full mode and resource shrinking, one APK per ABI, and Kuber's `abiFilters` arrangement so an arm64 build carries only arm64 libraries.
- Release ships `arm64-v8a` and `armeabi-v7a`. `x86_64` is for emulator builds only.

**Tests**
- Copy `golden_fonts.dart` and `riverpod_test_helper.dart`, and base the timing test on Mull's `perf_feel_test.dart`.
- Performance is judged on a profile build on a real phone, never on an emulator.

## 9. Licences

Kuber and Mull are your own apps, so copying needs no notice. Third-party code is covered in `plan.md` §3.
