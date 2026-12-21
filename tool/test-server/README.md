# Trawl test server

A dependency-free (Python 3 stdlib) HTTP/HTTPS server that misbehaves on purpose, so download managers can be tested against known, repeatable conditions. Used now to observe the app **1DM** from a phone, later by Trawl's own tests.

Files: `server.py` (the server), `gen_fixtures.sh` (HLS/DASH + TLS cert), `test_server.py` (self-check), `verify.py` (checksum helper), `MANUAL_TEST_SCRIPT.md` (phone script), `logs/requests.jsonl` (created at runtime).

## Run

```sh
cd specs/test-server
./gen_fixtures.sh              # once; needs ffmpeg (libx264, aac) + openssl; ~20 s. Output: fixtures/ (git-ignored)
python3 server.py --port 8080 --tls-port 8443      # --tls-port is optional
python3 test_server.py         # self-check (23 tests; stream tests skip if fixtures are missing)
```

Without fixtures the server still starts; `/hls/*` and `/dash/*` answer **503** with a hint, and HTTPS is disabled. At startup the LAN URLs are printed (`http://192.168.x.y:8080/`). Open that URL on the phone: the index page lists every case as a link (long-press to copy).

**Phone reaches the server:**
- *Same Wi-Fi (default).* Use the LAN URL. Required for Wi-Fi to mobile switching tests, and for anything where the phone's own network changes.
- *`adb reverse tcp:8080 tcp:8080`* then use `http://localhost:8080/` on the phone. Handy over USB when Wi-Fi blocks client-to-client traffic. **Do not use it** for network-switch, airplane-mode or Doze tests: the USB tunnel hides the network change, and the phone must actually lose and regain its network.
- *Mobile data* cannot reach a LAN address. For tests that must run on mobile data, expose the server with a public tunnel (e.g. `cloudflared tunnel --url http://localhost:8080`, `ngrok http 8080`) and use that URL; it will also add its own proxy behaviour (note this in results). Also open the macOS firewall prompt for Python on first run.

## Concepts

- Download cases live at `/f/<name>?<modifiers>`. The file name the client sees is the **last URL path segment** (unless `cd=` sets Content-Disposition). Everything after `/f/` (without the query) is the **file key**: it seeds the content and identifies the file for connection counting, tokens and bumps.
- Friendly aliases (`/normal.bin`, `/maxconn2.bin`, ...) just rewrite to `/f/...` with preset modifiers. Your own query string overrides alias presets, e.g. `/slow.bin?rate=200K`. The index page shows all of them.
- **Content** is deterministic: block `k` (64 KiB) of a file = `SHAKE-128(seed|k)`. Any byte range is computable, nothing is stored, 4+ GiB files stream in 64 KiB writes. Default seed is the file key, override with `?seed=`. The same URL always gives the same bytes; after a bump the version is mixed into the seed so the bytes change.
- **Checksums**: every `/f/` file response carries `X-Expected-SHA256`, `X-Expected-MD5`, `X-Expected-Size` (for the whole file, also on 206 and for `gzip=1`, where they describe the decoded content). Files over 256 MiB carry `X-Expected-Sum-URL` instead (computing takes seconds); fetch `/sum/f/<name>?<same query>` (or `/sum/<alias>`) for `{"size","sha256","md5"}`.
- **Offsets are absolute file offsets** (`drop_at`, `stall_after`, `truncate_at`). A resume that starts at or beyond the offset skips that fault; a restart from byte 0 hits it again. That is deliberate: it distinguishes "resumed" from "restarted".
- Range handling: single ranges (`a-b`, `a-`, `-n`), correct `416` + `Content-Range: bytes */size`, `If-Range` by ETag or Last-Modified (mismatch gives `200` with the full new content), `If-None-Match` gives `304`. **Multiple ranges** (`bytes=0-9,20-29`) are answered with the first range only, as a normal 206 (no multipart).
- HTTP/1.1 keep-alive is honoured. Connections that are cut/truncated/stalled are closed afterwards.

## Cases

Base: `http://HOST:8080`. "Log" = what to look at in `logs/requests.jsonl`.

| Case | Example URL | Server behaviour | Log: look for |
|---|---|---|---|
| Normal | `/normal.bin`, `/f/x.bin?size=10M` | 200/206, Content-Length, Accept-Ranges, ETag, Last-Modified, If-Range, 416 | number of distinct `conn` / `range` values = parts used; `active` = parallel connections |
| Sizes | `/zero.bin`, `/big2g.bin`, `/big4g.bin`, `/big5g.bin` | 0 B, 2 GiB, 4 GiB, 5 GiB | int overflow, FAT32; `X-Expected-Sum-URL` |
| No resume | `/norange.bin`, `/norange-none.bin` | ignores Range (200 full body), no `Accept-Ranges` / `Accept-Ranges: none` | resume attempts: `range` set but `status` 200 |
| Unknown size | `/unknown-size.bin`, `/unknown-size-range.bin` | chunked, no Content-Length (Range ignored / honoured with `Content-Range: bytes a-b/*`) | whether client sends `Range` at all |
| Part limit | `/maxconn2.bin`, `/maxconn2-503.bin` | the N+1th simultaneous request to the file gets 429 (or 503, `Retry-After`) | `status` 429/503 rows, gap until retry, `active` peak |
| Expired link | `/expire-bytes.bin`, `/expire-time.bin`, `/expire-410.bin` | after 5 MiB / 10 s counted per `token` over all connections: in-flight cut, new requests 403 (410) | cut row `end:server-dropped note:"link expired..."`, then 403s; retry timing; try `?token=t2` as refreshed link |
| Changed file | `/changing.bin`, `/changing-size.bin`, `/changing-auto.bin` | after `GET /admin/bump/changing.bin` (or after K GETs) ETag + Last-Modified + bytes change (size too with `change_size=1`). `If-Range` mismatch -> 200 full new body | `if_range` sent? status 200 vs 206 after resume; did the app restart and keep going |
| Slow / stalled | `/slow.bin`, `/stall.bin`, `/stall-headers.bin` | 50 KB/s; 3 MiB then silence (max 10 min); never sends headers | `end:client-closed note:"client gave up during stall"` and `ms` = the app's read timeout |
| Dropped | `/drop.bin`, `/drop-always.bin`, `/drop-at.bin`, `/drop-at-once.bin` | 30% / 100% of responses cut at a random point (seeded); cut at byte 5 MiB; cut once | `end:server-dropped`, next row's `range` start = resume offset, retry delay between rows |
| Redirects | `/redir/chain/3`, `/redir/chain/10`, `/redir/loop`, `/redir/301`, `/redir/307`, `/redir/308`, `/redir/relative`, `/redir/downgrade` (use `https://HOST:8443/redir/downgrade`) | 3xx chains to a normal file; endless A<->B loop; relative `Location`; HTTPS->HTTP | hop count, whether the app gives up on loops, whether it follows the downgrade |
| Login | `/auth/basic` (trawl/trawl), `/auth/login` then `/auth/cookie`, `/auth/page` then `/auth/referer`, `/auth/ua?ua=Trawl` | 401 Basic / 403 without cookie / 403 without Referer containing `/auth/page` / 403 without UA match | `cookie`, `auth`, `referer`, `ua` columns of the app's requests |
| Bad names | `/cd/<variant>`: `none none-slash long emoji both unsafe unsafe_backslash unsafe_chars unsafe_reserved unsafe_dot unsafe_trail unsafe_ctrl dup noext doubleext percent semicolon` | Content-Disposition variants (see `CD` in server.py for exact strings). `none` = name only from URL `download.php?id=7`, `none-slash` = URL ends in `/` | n/a: look at the saved file name on the phone |
| Wrong type | `/wrongtype.zip`, `/htmlerror.zip`, `/htmlerror-redirect.zip`, `/gzip.bin` | says `video/mp4` but zip bytes; 200 `text/html` login page instead of file; 302 to that page; `Content-Encoding: gzip` with compressed Content-Length | did the app save an .html as .zip? did it decompress? |
| Extras | `/e404.bin`, `/e500.bin`, `/e503.bin`, `/truncated.bin`, `/nohead.bin`, `/badrange.bin` | 404; 500; 503 + `Retry-After: 5`; Content-Length 10 MiB but half sent then clean close; HEAD gives 405; 206 with wrong `Content-Range` (start +1) | retries on 5xx, honouring Retry-After, HEAD fallback to GET |
| HLS | `/hls/single/index.m3u8`, `/hls/multi/...`, `/hls/audio/...`, `/hls/aes/...`, `/hls/missing/...`, `/hls/live/...`, `/hls/byterange/...` | single; 240/480/720p master; separate EXT-X-MEDIA audio; AES-128 with open `key.bin`; `seg002.ts` is 404; sliding-window live (3 segs, advances every 2 s, no ENDLIST); EXT-X-BYTERANGE in one `stream.ts` | one row per segment; `range` on byterange; key fetch; behaviour on 404 |
| DASH | `/dash/single/manifest.mpd` (video only), `/dash/audio/...` (video + separate audio AdaptationSet), `/dash/multi/...` (3 reps + audio) | fMP4, `$Number$` template, 2 s segments | init + chunk fetch order, audio/video merge |
| Admin | `/admin/stats`, `/admin/log?n=50`, `/admin/reset[?clear_log=1]`, `/admin/bump/<key>` | JSON stats (active per file, totals, tokens, bumps); last N log lines; clears counters/tokens/bumps (log file kept unless `clear_log=1`); changes ETag/Last-Modified/bytes of `/f/<key>` | |

Stream fixtures: 14 s of `testsrc2` + 440 Hz sine, H.264/AAC, 2 s segments (TS for HLS, fMP4 for DASH). Modifiers on a playlist URL (`/hls/multi/index.m3u8?rate=500K`) are copied onto every URI inside the playlist/manifest, so `rate`, `drop`, `maxconn`, ... also hit the segments (the app must keep the query string for that, as real tokens do). Segments are plain static files with Range support.

## Modifier reference (query string on `/f/<name>`, and on stream URLs unless noted)

| Modifier | Meaning |
|---|---|
| `size=10M` | body size; `K/M/G` are binary; `1.5M` ok; default 10M |
| `seed=s` | content seed (default: file key) |
| `ctype=video/mp4` | lies about Content-Type. `magic=zip\|png\|pdf\|mp4\|gz\|html` makes the first bytes look like that format |
| `cd=<variant>` | Content-Disposition variant (list above) |
| `norange=1` / `norange=none` | ignore Range, 200 always, no `Accept-Ranges` / `Accept-Ranges: none` |
| `chunked=1` / `chunked=range` | chunked, no Content-Length; `range` still honours Range (`Content-Range: bytes a-b/*`) |
| `maxconn=N`, `maxconn_status=503`, `retry_after=S` | N+1th simultaneous request to the same file key: 429 (or given status) with optional `Retry-After` |
| `expire_after_bytes=B`, `expire_after_s=S`, `token=t`, `expire_status=410` | per (file key, token) budget over all connections; exhausted: in-flight cut, new requests 403 (or given status). New token = fresh link, same content |
| `changing=1`, `change_size=1`, `change_after_requests=K` | content/ETag/Last-Modified version bumps via `/admin/bump/<key>` (works on any `/f/` file) or automatically from the (K+1)th GET; `change_size` adds 1000 B per version. `changing=1` is only a label |
| `rate=50K` | bytes/s throttle per connection (streams too) |
| `stall_after=B` | send B bytes, then silence until the client leaves (max 10 min) |
| `stall_headers=1` | accept the request, never answer |
| `drop=0.3`, `seed=` | with this probability the response is cut at a random offset (seeded, so reproducible per file/request count) |
| `drop_at=B`, `drop_times=N` | cut at exactly byte B (first N responses only, default every response) |
| `drop_mode=rst` | cut with TCP RST (`SO_LINGER 0`) instead of a plain FIN close. Default is FIN because on macOS hosts RSTs are often lost and the client just waits for its own timeout |
| `truncate=1` / `truncate_at=B` | Content-Length declares the full size, only half (or B bytes) are sent, then a clean close |
| `status=404`, `retry_after=S` | answer this status instead of the file |
| `nohead=1` | HEAD returns 405 |
| `badrange=1` | 206 `Content-Range` is shifted by one byte (wrong) |
| `htmlerror=1` / `htmlerror=redirect` | 200 `text/html` error page / 302 to that page instead of the file |
| `gzip=1` | body sent gzip-compressed with `Content-Encoding: gzip` and the compressed Content-Length (size <= 128M, no ranges) |
| `etag=none` | no `ETag` and no `Last-Modified`, so a client must use its own overlap check (R-RES-3) |
| `redir_status=301` | status for `/redir/chain/...` hops |

## Log format

One JSON object per request on stdout and appended to `logs/requests.jsonl` (override with `--log`): `t` (epoch ms), `client` (ip:port), `conn` (connection id; same id = keep-alive reuse), `n` (request number on that connection), `tls`, `method`, `path` (as sent, with query), `range`, `if_range`, `if_none_match`, `ua`, `referer`, `cookie` (bool), `auth` (bool), `status`, `bytes` (body bytes sent), `ms`, `end` (`complete` / `client-closed` / `server-dropped` / `stalled`; `error` = server bug), `file` (file key), `active` (in-flight requests for that file when this one was admitted, i.e. the number of parallel connections), `note`. `/admin/log?n=50` shows the tail; `jq -c 'select(.file=="x.bin")' logs/requests.jsonl` follows one file. Note `end:client-closed` is how a pause, cancel or app kill looks from the server.

Parts used by the app = the number of distinct `conn` ids with overlapping requests, or the maximum `active`. Retry delay = difference of `t` between consecutive requests for the same file. Resume offset = start of `range` on the first request after a failure.

## Verify a downloaded file

```sh
python3 verify.py ~/Downloads/normal.bin http://HOST:8080/normal.bin        # prints OK / MISMATCH
# or by hand:
shasum -a 256 normal.bin; curl -sI http://HOST:8080/normal.bin | grep -i x-expected-sha256
```
For gzip cases the expected hash is of the decoded content (so a client that saves the compressed bytes will mismatch). Content-Disposition cases and `htmlerror` files are verified by name / by looking at the file, not by hash.

## Limits and notes

- Test credentials (`trawl` / `trawl`, `session=ok`) are throw-away values for this server only.
- Single process; global state (counters, tokens, bumps) resets with `/admin/reset`. `/hls/live` starts its clock on the first request after start/reset.
- Do not expose this server to the internet unauthenticated beyond short tunnel sessions; it serves arbitrary-size bodies on request.
- Python threads: hundreds of parallel connections are fine, throughput on LAN is limited by the phone's Wi-Fi, not the server (about 1 GB/s locally).
