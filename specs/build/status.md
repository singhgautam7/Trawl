# Build status

Read this first when picking the work up again. Briefs are in this folder; `common.md` applies to all.

| Piece | Brief | State |
|---|---|---|
| Dart data layer | | Merged |
| UI kit | | Merged |
| Storage | | Merged |
| HTTP engine | | Running, branch `worktree-agent-a5ff6fef2266a7d5a` |
| Store documents | | Done |
| Engine wiring, channel, keep-alive | `system.md` | Waits for storage and engine |
| Streams | `streams.md` | Waits for engine |
| Browser | `browser.md` | Waits for engine and storage |
| Home and Downloads list | `ui-downloads.md` A | Running |
| Add, details, fixes, queue, first run | `ui-downloads.md` B | Running |
| Browser screens | `ui-browser.md` | Waits for UI kit |
| More and settings screens | `ui-more.md` | Waits for UI kit |
| Backup, speed test, widgets | `extras.md` | Waits for engine wiring |
| Torrent library size and 16 KB test | | Separate throwaway build |
| Whole-app test on a device, sizes | | Last |

Needs the owner: the icon export (D9), the speed test server (D1), and a contact address for `PRIVACY_POLICY.md`, which has only a name.
