# Build status

Read this first when picking the work up again. Briefs are in this folder; `common.md` applies to all.

| Piece | Brief | State |
|---|---|---|
| Dart data layer | | Merged |
| UI kit | `ui-kit` (old brief) | Running, branch `worktree-agent-a813c4411e73e6594` |
| Storage | | Running, branch `worktree-agent-aa16537999c4b96fc` |
| HTTP engine | | Running, branch `worktree-agent-a5ff6fef2266a7d5a` |
| Store documents | | Running in the main checkout |
| Engine wiring, channel, keep-alive | `system.md` | Waits for storage and engine |
| Streams | `streams.md` | Waits for engine |
| Browser | `browser.md` | Waits for engine and storage |
| Downloads screens | `ui-downloads.md` | Waits for UI kit |
| Browser screens | `ui-browser.md` | Waits for UI kit |
| More and settings screens | `ui-more.md` | Waits for UI kit |
| Backup, speed test, widgets | `extras.md` | Waits for engine wiring |
| Torrent library size and 16 KB test | | Separate throwaway build |
| Whole-app test on a device, sizes | | Last |

Needs the owner: the icon export (D9) and the speed test server (D1).
