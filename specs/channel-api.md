# Channel API

The contract is `pigeons/api.dart`; this file explains how it behaves. Generated code is never edited.

## Rules
1. **Commands are safe to repeat.** Pausing a paused download returns `ok` and does nothing. An empty id list means every download.
2. **Commands return when the change is saved,** not when the work finishes. Results arrive as events.
3. **Expected problems are values:** `ok = false` with an `errorId` from the study's error catalogue and its `errorArgs`. Exceptions mean a bug.
4. **Words live in Dart** (`lib/core/errors/error_table.dart`). Notifications use the same words from `ErrorWords.kt`; a test compares the two.
5. **Times** are epoch milliseconds, **sizes** bytes, **speeds** bytes per second, `-1` means unknown, **percent** is 0 to 1000.

## Events
One stream, `TrawlEvents.events()`.

| Event | When |
|---|---|
| `RowsEvent` | A row is added, changes state or goes away. Gathered for 100 ms |
| `ProgressEvent` | While bytes move: 4 times a second for ids in `setVisible`, once a second for others, never when `foreground` is false |
| `PageEvent` | Browser page, found count or tab count changes. At most 5 times a second |
| `BrowserPromptEvent` | A page wants a permission, a pop-up, another app or a download |
| `GrabEvent`, `SpeedEvent` | Site grabber and speed test |
| `SystemEvent` | Network, permission, folder or space changes, and on resume |
| `MessageEvent` | A short message to show |
| `LaunchEvent` | A link or shortcut arrived while the app was open |

After subscribing, Kotlin sends one `RowsEvent` with every active row and one `SystemEvent`, so the UI never starts blank.

## How the UI uses it
- Lists come from `list(query)`, then `RowsEvent` keeps them right. The UI asks again only when the query changes.
- `ProgressEvent` updates a per-id provider. A row's bar and numbers watch it; the row itself doesn't.
- `details(id)` is read on opening and on that row's `RowsEvent`, and once a second while the page is visible and bytes are moving.

## Error ids
E-01 to E-61 as in study `05`. The browser uses the same list. `listReset` is E-61.

## Settings
`getAll` returns engine settings only. `set` checks the type and limits from `assets/settings.json` and returns false when they don't fit. A key with `secret: true` is never returned; its value comes back as `true` when set. Flutter-only settings (`"store": "ui"`) use SharedPreferences and never cross the channel, except inside a backup.
