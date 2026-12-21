#!/usr/bin/env python3
"""Trawl download-manager test server (Python 3 stdlib only).

Simulates the awkward behaviours download managers must survive: range/no-range,
unknown size, connection limits, expiring links, changing files, stalls, drops,
redirects, logins, odd file names, wrong content types and HLS/DASH streams.
Every request is logged as one JSON line (stdout + logs/requests.jsonl).

    ./gen_fixtures.sh            # once: streams + TLS cert (needs ffmpeg, openssl)
    python3 server.py [--port 8080] [--tls-port 8443]

See README.md for the case table and modifier reference.
"""
import argparse, gzip, hashlib, json, mimetypes, os, random, re, select, socket, ssl, struct, sys, threading, time
from base64 import b64decode
from collections import defaultdict, deque
from email.utils import formatdate
from html import escape
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from itertools import count
from urllib.parse import parse_qsl, quote, unquote, urlsplit

HERE = os.path.dirname(os.path.abspath(__file__))
FIX = os.path.join(HERE, "fixtures")
BLOCK = 65536                 # pattern block size == max write chunk
LM_BASE = 1735689600          # Last-Modified of version 0 (2025-01-01)
HDR_SUM_MAX = 256 << 20       # larger files: no X-Expected-* headers, use /sum/ instead
STALL_MAX_S = 600
CFG = {"port": 8080, "tls_port": 0, "log": os.path.join(HERE, "logs", "requests.jsonl")}
MAGIC = {"zip": b"PK\x03\x04", "png": b"\x89PNG\r\n\x1a\n", "pdf": b"%PDF-1.7\n",
         "mp4": b"\x00\x00\x00\x18ftypmp42", "gz": b"\x1f\x8b\x08\x00", "html": b"<!DOCTYPE html>"}


# ---------------------------------------------------------------- state ----
class State:
    def __init__(self):
        self.lock = threading.RLock()
        self.started = time.time()
        self.log = deque(maxlen=5000)
        self.reset()

    def reset(self):
        with self.lock:
            self.active = defaultdict(int)     # file key -> in-flight requests
            self.bumps = defaultdict(int)      # file key -> manual version bumps
            self.reqs = defaultdict(int)       # file key -> GETs counted (change_after_requests)
            self.tokens = {}                   # (key, token) -> {t, sent}
            self.drops = defaultdict(int)      # file key -> drop decisions (seeded rng) / drop_times
            self.live_t0 = None
            self.totals = {"requests": 0, "bytes": 0, "by_status": defaultdict(int)}


S = State()
_cid = count(1)
_log_lock = threading.Lock()


# -------------------------------------------------------------- helpers ----
def psize(v):
    """'10M' -> bytes. K/M/G are binary (1024). Accepts floats ('1.5M') and plain ints."""
    m = re.fullmatch(r"\s*([0-9.]+)\s*([kmgKMG]?)[bB]?\s*", str(v))
    if not m:
        raise ValueError("bad size %r" % v)
    return int(float(m[1]) * {"": 1, "k": 1 << 10, "m": 1 << 20, "g": 1 << 30}[m[2].lower()])


def httpdate(t):
    return formatdate(t, usegmt=True)


def pat_block(seed, k):
    b = hashlib.shake_128(("%s|%d" % (seed, k)).encode()).digest(BLOCK)
    if k == 0 and "|m=" in seed:
        m = MAGIC.get(seed.rsplit("|m=", 1)[1], b"")
        b = m + b[len(m):]
    return b


def pat_iter(seed, start, end):
    """Deterministic pseudo-random bytes [start, end) of the file identified by `seed`."""
    pos = start
    while pos < end:
        k, off = divmod(pos, BLOCK)
        n = min(BLOCK - off, end - pos)
        yield pat_block(seed, k)[off:off + n]
        pos += n


_sums, _sum_lock = {}, threading.Lock()


def sums(seed, size):
    with _sum_lock:
        if (seed, size) not in _sums:
            s, m = hashlib.sha256(), hashlib.md5()
            for b in pat_iter(seed, 0, size):
                s.update(b); m.update(b)
            if len(_sums) > 64:
                _sums.clear()
            _sums[(seed, size)] = (s.hexdigest(), m.hexdigest())
        return _sums[(seed, size)]


class Res:
    """A downloadable thing: size + a source(start, end_exclusive) generator + metadata."""

    def __init__(self, size, source, ctype="application/octet-stream", etag=None, lm=None):
        self.size, self.source, self.ctype, self.etag, self.lm = size, source, ctype, etag, lm
        self.ranges, self.headers, self.sums = True, [], None


def bytes_res(data, ctype, etag=None, lm=None):
    return Res(len(data), lambda a, b: iter([data[a:b]]) if b > a else iter(()), ctype, etag, lm)


def file_res(path, ctype):
    def src(a, b):
        with open(path, "rb") as f:
            f.seek(a)
            n = b - a
            while n > 0:
                d = f.read(min(BLOCK, n))
                if not d:
                    return
                n -= len(d)
                yield d
    st = os.stat(path)
    return Res(st.st_size, src, ctype, '"%x-%x"' % (int(st.st_mtime), st.st_size), httpdate(st.st_mtime))


def parse_range(h, size):
    """Returns (a, e) inclusive, 'unsat', or None (ignore header). Multi-range: first range only."""
    m = re.fullmatch(r"\s*bytes\s*=\s*([^,]*).*", h or "", re.I)
    m2 = m and re.fullmatch(r"\s*(\d*)\s*-\s*(\d*)\s*", m[1])
    if not m2 or not (m2[1] or m2[2]):
        return None
    a, b = m2[1], m2[2]
    if not a:                                    # suffix range
        n = int(b)
        return "unsat" if n == 0 or size == 0 else (max(0, size - n), size - 1)
    if b and int(b) < int(a):
        return None
    return "unsat" if int(a) >= size else (int(a), min(int(b) if b else size - 1, size - 1))


CD = {  # Content-Disposition variants (?cd=NAME)
    "long": 'attachment; filename="%s.bin"' % ("long_name_" * 31),
    "emoji": "attachment; filename*=UTF-8''%F0%9F%93%A6_%E6%97%A5%E6%9C%AC%E8%AA%9E_%F0%9F%8E%89.bin",
    "both": 'attachment; filename="ascii_name.bin"; filename*=UTF-8\'\'utf8_%E2%9C%93_name.bin',
    "unsafe": 'attachment; filename="../../etc/passwd"',
    "unsafe_backslash": 'attachment; filename="..\\..\\windows\\win.ini"',
    "unsafe_chars": 'attachment; filename="a:b*c?.txt"',
    "unsafe_reserved": 'attachment; filename="CON.txt"',
    "unsafe_dot": 'attachment; filename=".hidden"',
    "unsafe_trail": 'attachment; filename="trailing. "',
    "unsafe_ctrl": "attachment; filename*=UTF-8''bad%00%01%1F%7Fname.txt",
    "dup": 'attachment; filename="duplicate.bin"',
    "noext": 'attachment; filename="README"',
    "doubleext": 'attachment; filename="video.mp4.exe"',
    "percent": 'attachment; filename="my%20file%20%281%29.bin"',
    "semicolon": 'attachment; filename="a;b; c.bin"',
}

HTML_ERR = (b"<!DOCTYPE html><html><head><title>Login required</title></head><body>"
            b"<h1>Error: login required</h1><p>Your session expired or the link is invalid. "
            b"This is an HTML page, not the file you asked for.</p></body></html>")


def add_query(u, qs):
    return u + ("&" if "?" in u else "?") + qs


def rewrite_hls(txt, qs):
    out = []
    for ln in txt.splitlines():
        if ln.startswith("#"):
            ln = re.sub(r'URI="([^"]*)"', lambda m: 'URI="%s"' % add_query(m[1], qs), ln)
        elif ln.strip():
            ln = add_query(ln, qs)
        out.append(ln)
    return "\n".join(out) + "\n"


def rewrite_mpd(txt, qs):
    q = qs.replace("&", "&amp;")
    txt = re.sub(r'\b(media|initialization|sourceURL)="([^"]*)"', lambda m: '%s="%s"' % (m[1], add_query(m[2], q)), txt)
    return re.sub(r"<BaseURL>([^<]*)</BaseURL>", lambda m: "<BaseURL>%s</BaseURL>" % add_query(m[1], q), txt)


# ---------------------------------------------------------------- cases ----
# (group, path, target, note) -- path is the friendly alias; target is rewritten route
CASES = [
    ("Normal / size", "/normal.bin", "/f/normal.bin?size=10M", "10 MiB, ranges, ETag, checksums"),
    ("Normal / size", "/medium.bin", "/f/medium.bin?size=100M", "100 MiB"),
    ("Normal / size", "/zero.bin", "/f/zero.bin?size=0", "zero-byte file"),
    ("Normal / size", "/big2g.bin", "/f/big2g.bin?size=2G", "exactly 2 GiB (int32 overflow); checksum via /sum/"),
    ("Normal / size", "/big4g.bin", "/f/big4g.bin?size=4G", "exactly 4 GiB (FAT32 limit is 4 GiB - 1)"),
    ("Normal / size", "/big5g.bin", "/f/big5g.bin?size=5G", "5 GiB (>4 GiB, FAT32 fails)"),
    ("No resume", "/norange.bin", "/f/norange.bin?size=20M&norange=1&rate=2M", "ignores Range, always 200, no Accept-Ranges"),
    ("No resume", "/norange-none.bin", "/f/norange-none.bin?size=20M&norange=none&rate=2M", "Accept-Ranges: none"),
    ("Unknown size", "/unknown-size.bin", "/f/unknown-size.bin?size=20M&chunked=1&rate=2M", "chunked, no Content-Length"),
    ("Unknown size", "/unknown-size-range.bin", "/f/unknown-size-range.bin?size=20M&chunked=range&rate=2M", "chunked, but honours Range (206, Content-Range a-b/*)"),
    ("Part limit", "/maxconn1.bin", "/f/maxconn1.bin?size=50M&rate=1M&maxconn=1", "2nd simultaneous connection -> 429"),
    ("Part limit", "/maxconn2.bin", "/f/maxconn2.bin?size=50M&rate=1M&maxconn=2", "3rd simultaneous connection -> 429"),
    ("Part limit", "/maxconn4.bin", "/f/maxconn4.bin?size=50M&rate=1M&maxconn=4", "5th simultaneous connection -> 429"),
    ("Part limit", "/maxconn2-503.bin", "/f/maxconn2-503.bin?size=50M&rate=1M&maxconn=2&maxconn_status=503&retry_after=3", "503 + Retry-After: 3"),
    ("Expired link", "/expire-bytes.bin", "/f/expire-bytes.bin?size=20M&rate=2M&expire_after_bytes=5M&token=t1", "cut after 5 MiB total, then 403. New ?token= = refreshed link"),
    ("Expired link", "/expire-time.bin", "/f/expire-time.bin?size=50M&rate=1M&expire_after_s=10&token=t1", "cut after 10 s, then 403"),
    ("Expired link", "/expire-410.bin", "/f/expire-410.bin?size=20M&rate=2M&expire_after_bytes=5M&expire_status=410&token=t1", "same but 410 Gone"),
    ("Changed file", "/changing.bin", "/f/changing.bin?size=30M&rate=1M&changing=1", "pause, then GET /admin/bump/changing.bin, then resume"),
    ("Changed file", "/changing-size.bin", "/f/changing-size.bin?size=30M&rate=1M&change_size=1", "bump also changes length (+1000 B per version)"),
    ("Changed file", "/changing-auto.bin", "/f/changing-auto.bin?size=30M&rate=1M&change_after_requests=2", "changes automatically from the 3rd GET onwards"),
    ("Slow / stalled", "/slow.bin", "/f/slow.bin?size=5M&rate=50K", "50 KB/s per connection"),
    ("Slow / stalled", "/stall.bin", "/f/stall.bin?size=10M&stall_after=3M", "sends 3 MiB then goes silent (max 10 min)"),
    ("Slow / stalled", "/stall-headers.bin", "/f/stall-headers.bin?stall_headers=1", "accepts, never sends headers"),
    ("Dropped", "/drop.bin", "/f/drop.bin?size=50M&drop=0.3&seed=1&rate=5M", "30% of responses cut (RST) at a random point"),
    ("Dropped", "/drop-always.bin", "/f/drop-always.bin?size=50M&drop=1&seed=1&rate=5M", "every response cut at a random point"),
    ("Dropped", "/drop-at.bin", "/f/drop-at.bin?size=20M&drop_at=5M&rate=5M", "cut at byte 5242880 (every time, until a resume starts beyond it)"),
    ("Dropped", "/drop-at-once.bin", "/f/drop-at-once.bin?size=20M&drop_at=5M&drop_times=1&rate=5M", "cut once only, then behaves"),
    ("Redirects", "/redir/chain/3", None, "3-hop 302 chain to a normal file"),
    ("Redirects", "/redir/chain/10", None, "10-hop chain (limit probing)"),
    ("Redirects", "/redir/loop", None, "A -> B -> A forever"),
    ("Redirects", "/redir/301", None, "301 -> file"),
    ("Redirects", "/redir/307", None, "307 -> file"),
    ("Redirects", "/redir/308", None, "308 -> file"),
    ("Redirects", "/redir/relative", None, "302 with relative Location"),
    ("Redirects", "/redir/downgrade", None, "HTTPS -> HTTP (use the TLS port)"),
    ("Login needed", "/auth/basic", None, "Basic auth, user trawl / pass trawl"),
    ("Login needed", "/auth/login", None, "sets cookie session=ok (form)"),
    ("Login needed", "/auth/cookie", None, "needs Cookie: session=ok"),
    ("Login needed", "/auth/page", None, "HTML page linking to the referer-protected file"),
    ("Login needed", "/auth/referer", None, "403 unless Referer contains /auth/page"),
    ("Login needed", "/auth/ua?ua=Trawl", None, "403 unless User-Agent contains Trawl"),
    ("Bad names", "/cd/none", "/f/download.php?id=7&cd=none&size=1M", "no Content-Disposition, name from URL is download.php"),
    ("Bad names", "/cd/none-slash", "/f/?cd=none&size=1M", "URL path ends in / (no name at all)"),
    ("Wrong type", "/wrongtype.zip", "/f/wrongtype.zip?size=2M&ctype=video/mp4&magic=zip", "says video/mp4, bytes start like a zip"),
    ("Wrong type", "/htmlerror.zip", "/f/htmlerror.zip?size=5M&htmlerror=1", "200 text/html login page instead of the file"),
    ("Wrong type", "/htmlerror-redirect.zip", "/f/htmlerror-redirect.zip?size=5M&htmlerror=redirect", "302 -> HTML login page"),
    ("Wrong type", "/gzip.bin", "/f/gzip.bin?size=2M&gzip=1", "Content-Encoding: gzip on the body"),
    ("Extras", "/e404.bin", "/f/e404.bin?status=404", "404"),
    ("Extras", "/e500.bin", "/f/e500.bin?status=500", "500"),
    ("Extras", "/e503.bin", "/f/e503.bin?status=503&retry_after=5", "503 + Retry-After: 5"),
    ("Extras", "/truncated.bin", "/f/truncated.bin?size=10M&truncate=1", "Content-Length 10 MiB, only half sent, then clean close"),
    ("Extras", "/nohead.bin", "/f/nohead.bin?size=10M&nohead=1", "HEAD -> 405, GET fine"),
    ("Extras", "/badrange.bin", "/f/badrange.bin?size=10M&badrange=1", "206 with a wrong Content-Range (send a Range)"),
]
for v in CD:
    CASES.append(("Bad names", "/cd/" + v, "/f/cd-%s.bin?cd=%s&size=1M" % (v, v), CD[v]))
STREAMS = [("HLS", "/hls/single/index.m3u8", "single quality, 2 s TS segments"),
           ("HLS", "/hls/multi/index.m3u8", "master: 240p / 480p / 720p"),
           ("HLS", "/hls/audio/index.m3u8", "master with separate EXT-X-MEDIA audio rendition"),
           ("HLS", "/hls/aes/index.m3u8", "AES-128, key at /hls/aes/key.bin (open)"),
           ("HLS", "/hls/missing/index.m3u8", "seg002.ts returns 404"),
           ("HLS", "/hls/live/index.m3u8", "live-ish sliding window, no ENDLIST"),
           ("HLS", "/hls/byterange/index.m3u8", "EXT-X-BYTERANGE, one stream.ts file"),
           ("HLS", "/hls/multi/index.m3u8?rate=500K", "modifiers (rate/drop/...) are propagated to every segment"),
           ("DASH", "/dash/single/manifest.mpd", "video only, single representation"),
           ("DASH", "/dash/audio/manifest.mpd", "video + separate audio AdaptationSet"),
           ("DASH", "/dash/multi/manifest.mpd", "3 video representations + audio")]
ALIAS = {c[1].split("?")[0]: c[2] for c in CASES if c[2]}


def alias(path, q):
    t = ALIAS.get(path)
    if not t:
        return path, q
    p, _, qs = t.partition("?")
    return p, {**dict(parse_qsl(qs, keep_blank_values=True)), **q}


# -------------------------------------------------------------- handler ----
class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "TrawlTestServer/1.0"

    def log_message(self, *a):
        pass

    def setup(self):
        super().setup()
        self.cid, self.nreq = next(_cid), 0

    def send_response(self, code, message=None):
        self.status = code
        super().send_response(code, message)

    # ---- request wrapper: dispatch + structured logging
    def _dispatch(self):
        self.t0, self.status, self.sent, self.end, self.note = time.time(), 0, 0, "complete", None
        self.fkey, self.active_n, self.nreq, self.hard = None, None, self.nreq + 1, False
        try:
            if self.command == "POST":
                self.post = self.rfile.read(int(self.headers.get("Content-Length") or 0))
            self._route()
        except OSError as e:                       # client went away mid-write
            self.end, self.note = "client-closed", type(e).__name__
            self.close_connection = True
        except Exception as e:                     # bug in the server: tell, don't hang
            self.end, self.note = "error", repr(e)
            self.close_connection = True
            try:
                if not self.status:
                    self.reply(500, b"server error: %s" % repr(e).encode())
            except OSError:
                pass
        finally:
            self._log()

    do_GET = do_HEAD = do_POST = _dispatch

    def _log(self):
        h = self.headers
        rec = {"t": int(time.time() * 1000), "client": "%s:%s" % self.client_address[:2], "conn": self.cid, "n": self.nreq,
               "tls": isinstance(self.connection, ssl.SSLSocket), "method": self.command, "path": self.path,
               "range": h.get("Range"), "if_range": h.get("If-Range"), "if_none_match": h.get("If-None-Match"),
               "ua": h.get("User-Agent"), "referer": h.get("Referer"), "cookie": "Cookie" in h,
               "auth": "Authorization" in h, "status": self.status, "bytes": self.sent,
               "ms": int((time.time() - self.t0) * 1000), "end": self.end, "file": self.fkey, "active": self.active_n}
        if self.note:
            rec["note"] = self.note
        line = json.dumps(rec, separators=(",", ":"))
        with _log_lock:
            S.log.append(line)
            t = S.totals
            t["requests"] += 1; t["bytes"] += self.sent; t["by_status"][str(self.status)] += 1
            print(line, flush=True)
            try:
                os.makedirs(os.path.dirname(CFG["log"]), exist_ok=True)
                with open(CFG["log"], "a") as f:
                    f.write(line + "\n")
            except OSError:
                pass

    # ---- reply helpers
    def reply(self, code, body=b"", ctype="text/plain; charset=utf-8", headers=()):
        if isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        for k, v in headers:
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD" and code not in (204, 304):
            self.wfile.write(body)
            self.sent += len(body)

    def json(self, obj, code=200):
        self.reply(code, json.dumps(obj, indent=1), "application/json")

    def rst(self):
        """Abort the connection mid-body. Default: no more bytes, plain FIN (reliable everywhere).
        ?drop_mode=rst: SO_LINGER 0 + RST. ponytail: on macOS hosts an RST is sometimes lost
        (client then waits for its own timeout), hence not the default."""
        self.close_connection = True
        if self.hard:
            try:
                self.connection.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
                self.connection.shutdown(socket.SHUT_RDWR)
                os.close(self.connection.detach())
            except OSError:
                pass

    def hold(self):
        """Accept-and-go-silent until the client gives up (or STALL_MAX_S)."""
        self.end = "stalled"
        until = time.time() + STALL_MAX_S
        while time.time() < until:
            if select.select([self.connection], [], [], 1)[0]:
                try:
                    if not self.connection.recv(1):
                        raise OSError
                except OSError:
                    self.end, self.note = "client-closed", "client gave up during stall"
                    break
        self.close_connection = True

    # ---- routing
    def _route(self):
        u = urlsplit(self.path)
        path, q = alias(unquote(u.path), dict(parse_qsl(u.query, keep_blank_values=True)))
        self.raw_q = u.query
        try:
            if path == "/":
                return self.r_index()
            for pre, fn in (("/f/", self.r_file), ("/admin/", self.r_admin), ("/sum/", self.r_sum), ("/redir/", self.r_redir),
                            ("/auth/", self.r_auth), ("/hls/", self.r_stream), ("/dash/", self.r_stream)):
                if path.startswith(pre) or path == pre[:-1]:
                    return fn(path, q)
            if path == "/misc/login-page":
                return self.reply(200, HTML_ERR, "text/html; charset=utf-8")
            self.reply(404, "no such route: %s\n" % path)
        except ValueError as e:
            self.reply(400, "bad request: %s\n" % e)

    def r_index(self):
        rows, last = [], None
        for g, p, t, n in [(c[0], c[1], c[2], c[3]) for c in CASES] + [("Streams (" + s[0] + ")", s[1], 1, s[2]) for s in STREAMS]:
            if g != last:
                rows.append("<h2>%s</h2>" % escape(g)); last = g
            rows.append('<div><a href="%s">%s</a> <small>%s</small></div>' % (escape(p), escape(p), escape(n[:110])))
        rows.append('<h2>Admin</h2>' + "".join('<div><a href="%s">%s</a></div>' % (x, x) for x in ("/admin/stats", "/admin/log?n=50", "/admin/reset")))
        page = ("<!DOCTYPE html><meta name=viewport content='width=device-width,initial-scale=1'><title>Trawl test server</title>"
                "<style>body{font:15px system-ui;margin:1em;max-width:60em}a{font-family:monospace}small{color:#666}"
                "div{margin:.3em 0}h2{margin-top:1.2em;border-bottom:1px solid #ccc}</style><h1>Trawl test server</h1>"
                "<p>Add modifiers to any /f/&lt;name&gt; URL, see README.md. Long-press a link to copy it.</p>" + "".join(rows))
        self.reply(200, page, "text/html; charset=utf-8")

    def r_admin(self, path, q):
        cmd, _, arg = path[7:].partition("/")
        if cmd == "stats":
            with S.lock:
                return self.json({"uptime_s": int(time.time() - S.started), "active": {k: v for k, v in S.active.items() if v},
                                  "totals": S.totals, "bumps": dict(S.bumps), "tokens": {"%s|%s" % k: v for k, v in S.tokens.items()},
                                  "log_file": CFG["log"]})
        if cmd == "reset":
            S.reset()
            if q.get("clear_log"):
                with _log_lock:
                    S.log.clear()
                    open(CFG["log"], "w").close() if os.path.exists(CFG["log"]) else None
            return self.json({"ok": True})
        if cmd == "bump":
            with S.lock:
                S.bumps[arg] += 1
                return self.json({"file": arg, "version": S.bumps[arg]})
        if cmd == "log":
            n = int(q.get("n", 50))
            with _log_lock:
                lines = list(S.log)[-n:]
            return self.reply(200, "\n".join(lines) + "\n", "application/x-ndjson")
        self.reply(404, "unknown admin command\n")

    # ---- files built from the deterministic pattern
    def pattern_res(self, key, q, plain=False):
        name = key.rsplit("/", 1)[-1]
        size = psize(q.get("size", "10M"))
        k = int(q.get("change_after_requests") or 0)
        with S.lock:
            if k and self.command != "HEAD":
                S.reqs[key] += 1
            ver = S.bumps[key] + (1 if k and S.reqs[key] > k else 0)
        if ver and q.get("change_size"):
            size += ver * 1000
        se = q.get("seed") or key
        se = "%s|v%d" % (se, ver) if ver else se
        if q.get("magic"):
            se += "|m=" + q["magic"]
        ctype = q.get("ctype") or mimetypes.guess_type(name)[0] or "application/octet-stream"
        etag = '"%s"' % hashlib.sha1(("%s|%d" % (se, size)).encode()).hexdigest()[:16]
        res = Res(size, lambda a, b: pat_iter(se, a, b), ctype, etag, httpdate(LM_BASE + ver * 3600))
        if q.get("etag") == "none":              # no validators at all: the client must use the overlap check
            res.etag = res.lm = None
        res.sums = lambda: sums(se, size)
        if plain:
            return res
        if q.get("gzip"):
            if size > 128 << 20:
                raise ValueError("gzip=1 needs size <= 128M")
            comp = gzip.compress(b"".join(pat_iter(se, 0, size)), 1, mtime=0)
            r2 = bytes_res(comp, ctype, res.etag, res.lm)
            r2.ranges, r2.headers, r2.sums = False, [("Content-Encoding", "gzip")], res.sums
            return r2
        if q.get("htmlerror"):
            return bytes_res(HTML_ERR, "text/html; charset=utf-8")
        return res

    def r_file(self, path, q):
        key = path[3:]
        if q.get("htmlerror") == "redirect":
            return self.reply(302, headers=[("Location", "/misc/login-page")])
        self.serve(self.pattern_res(key, q), q, key)

    def r_sum(self, path, q):
        p, q = alias("/" + path[5:], q)
        if not p.startswith("/f/"):
            return self.reply(404, "use /sum/f/<name>?<same query as the file> or /sum/<alias>\n")
        res = self.pattern_res(p[3:], q, plain=True)
        s, m = res.sums()
        self.json({"size": res.size, "sha256": s, "md5": m, "etag": res.etag})

    # ---- redirects
    def r_redir(self, path, q):
        p = path[7:]
        rq = ("?" + self.raw_q) if self.raw_q else "?size=1M"
        default = "f/redir-target.bin"
        if p.startswith("chain/"):
            n, _, tgt = p[6:].partition("/")
            n = int(n)
            loc = "/" + (tgt or default) if n <= 1 else "/redir/chain/%d/%s" % (n - 1, tgt or default)
            return self.reply(int(q.get("redir_status", 302)), headers=[("Location", loc + rq)])
        if p.split("/")[0] in ("301", "302", "303", "307", "308"):
            code, _, tgt = p.partition("/")
            return self.reply(int(code), headers=[("Location", "/" + (tgt or default) + rq)])
        if p.startswith("loop"):
            nxt = "b" if p.endswith("/a") or p == "loop" else "a"
            return self.reply(302, headers=[("Location", "/redir/loop/" + ("a" if p == "loop" else nxt))])
        if p == "relative":
            return self.reply(302, headers=[("Location", "../f/redir-relative.bin" + rq)])
        if p == "downgrade":
            host = (self.headers.get("Host") or "localhost").rsplit(":", 1)[0].strip("[]")
            return self.reply(302, headers=[("Location", "http://%s:%d/f/redir-downgrade.bin%s" % (host, CFG["port"], rq))])
        self.reply(404, "unknown redirect case\n")

    # ---- login-protected files
    def r_auth(self, path, q):
        kind, _, name = path[6:].partition("/")
        h = self.headers
        if kind == "login":
            if self.command == "POST" or q.get("set"):
                return self.reply(302, headers=[("Set-Cookie", "session=ok; Path=/; HttpOnly"), ("Location", "/auth/page")])
            return self.reply(200, '<!DOCTYPE html><meta name=viewport content="width=device-width"><h1>Login</h1>'
                              '<form method=post action=/auth/login><button>Log in (sets session=ok cookie)</button></form>',
                              "text/html; charset=utf-8")
        if kind == "page":
            return self.reply(200, '<!DOCTYPE html><meta name=viewport content="width=device-width"><h1>Download page</h1>'
                              '<p><a href="/auth/referer/page-file.bin?size=2M">Referer-protected file</a></p>'
                              '<p><a href="/auth/cookie/cookie-file.bin?size=2M">Cookie-protected file</a> (log in first)</p>'
                              '<p><a href="/auth/login">Login</a></p>', "text/html; charset=utf-8")
        deny = None
        if kind == "basic":
            try:
                ok = b64decode((h.get("Authorization") or "x x").split(None, 1)[1]) == b"trawl:trawl"
            except Exception:
                ok = False
            if not ok:
                return self.reply(401, "Basic auth required (trawl/trawl)\n", headers=[("WWW-Authenticate", 'Basic realm="trawl"')])
        elif kind == "cookie":
            if "session=ok" not in (h.get("Cookie") or ""):
                if q.get("redirect"):
                    return self.reply(302, headers=[("Location", "/auth/login")])
                deny = "cookie session=ok required (visit /auth/login)"
        elif kind == "referer":
            if "/auth/page" not in (h.get("Referer") or ""):
                deny = "Referer must contain /auth/page"
        elif kind == "ua":
            want = [x for x in (q.get("ua") or "Trawl").split(",") if x]
            if not any(x in (h.get("User-Agent") or "") for x in want):
                deny = "User-Agent must contain one of %s" % want
        else:
            return self.reply(404, "unknown auth case\n")
        if deny:
            return self.reply(403, deny + "\n")
        key = "auth/%s/%s" % (kind, name or "auth-%s.bin" % kind)
        self.serve(self.pattern_res(key, q), q, key)

    # ---- HLS / DASH fixtures
    def r_stream(self, path, q):
        parts = [p for p in path.split("/") if p]
        kind, variant = parts[0], (parts[1] if len(parts) > 1 else "")
        fname = parts[-1]
        if len(parts) < 3 or ".." in parts:
            return self.reply(404, "use /%s/<variant>/%s\n" % (kind, "index.m3u8" if kind == "hls" else "manifest.mpd"))
        src_variant = "single" if variant == "live" else variant
        if not os.path.isdir(os.path.join(FIX, kind, src_variant)):
            return self.reply(503, "stream fixtures not generated: run ./gen_fixtures.sh in the test-server folder\n")
        qs, key = self.raw_q, path
        if variant == "live":
            res = self.live_res(parts, fname)
            if not res:
                return self.reply(404, "no such live segment\n")
        else:
            if variant == "missing" and fname == "seg002.ts":
                return self.reply(404, "segment deliberately missing\n")
            fp = os.path.realpath(os.path.join(FIX, *parts))
            if not fp.startswith(FIX + os.sep) or not os.path.isfile(fp):
                return self.reply(404, "not found\n")
            ct = {"m3u8": "application/vnd.apple.mpegurl", "mpd": "application/dash+xml", "ts": "video/mp2t",
                  "m4s": "video/iso.segment", "key": "application/octet-stream"}.get(fname.rsplit(".", 1)[-1], "application/octet-stream")
            res = file_res(fp, ct)
        if qs and fname.endswith((".m3u8", ".mpd")):          # propagate modifiers to segments
            raw = b"".join(res.source(0, res.size)).decode()
            res = bytes_res((rewrite_hls if fname.endswith(".m3u8") else rewrite_mpd)(raw, qs).encode(), res.ctype)
        self.serve(res, q, key)

    def live_res(self, parts, fname):
        base = os.path.join(FIX, "hls", "single")
        with open(os.path.join(base, "index.m3u8")) as f:
            segs = re.findall(r"#EXTINF:([\d.]+),\s*\n(\S+)", f.read())
        if fname == "index.m3u8":
            with S.lock:
                S.live_t0 = S.live_t0 or time.time()
                el = time.time() - S.live_t0
            d = max(float(x[0]) for x in segs)
            seq = int(el / d)
            out = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-TARGETDURATION:%d" % -(-d // 1), "#EXT-X-MEDIA-SEQUENCE:%d" % seq]
            for n in range(seq, seq + 3):
                if n and n % len(segs) == 0:
                    out.append("#EXT-X-DISCONTINUITY")
                out += ["#EXTINF:%s," % segs[n % len(segs)][0], "seg%d.ts" % n]
            return bytes_res(("\n".join(out) + "\n").encode(), "application/vnd.apple.mpegurl")
        m = re.fullmatch(r"seg(\d+)\.ts", fname)
        return m and file_res(os.path.join(base, segs[int(m[1]) % len(segs)][1]), "video/mp2t")

    # ---- the core: gate + range handling + paced/faulty body writer
    def gate(self, key, q):
        """Applies stall_headers / status / expiry / maxconn. True = admitted (active slot taken)."""
        self.fkey = key
        if q.get("stall_headers"):
            self.hold()
            return False
        if q.get("status"):
            code = int(q["status"])
            self.reply(code, "forced status %d\n" % code, headers=[("Retry-After", q["retry_after"])] if q.get("retry_after") else [])
            return False
        eb, es = (psize(q["expire_after_bytes"]) if q.get("expire_after_bytes") else 0), float(q.get("expire_after_s") or 0)
        now, deny = time.time(), None
        with S.lock:
            if eb or es:
                t = S.tokens.setdefault((key, q.get("token", "")), {"t": now, "sent": 0})
                if (eb and t["sent"] >= eb) or (es and now - t["t"] >= es):
                    deny = (int(q.get("expire_status", 403)), "link expired\n", [])
            mc = int(q.get("maxconn") or 0)
            if not deny and mc and S.active[key] >= mc:
                deny = (int(q.get("maxconn_status", 429)), "too many connections for this file\n",
                        [("Retry-After", q["retry_after"])] if q.get("retry_after") else [])
            if not deny:
                S.active[key] += 1
            self.active_n = S.active[key]
        if deny:
            self.reply(*deny[:2], headers=deny[2])
            return False
        return True

    def serve(self, res, q, key):
        head = self.command == "HEAD"
        if head and q.get("nohead"):
            self.fkey = key
            return self.reply(405, "HEAD not allowed\n", headers=[("Allow", "GET")])
        if not self.gate(key, q):
            return
        try:
            self._serve(res, q, key, head)
        finally:
            with S.lock:
                S.active[key] -= 1

    def _serve(self, res, q, key, head):
        h, size = self.headers, res.size
        chunk = q.get("chunked", "") not in ("", "0")
        ranges_ok = res.ranges and not q.get("norange") and (not chunk or q["chunked"] == "range")
        a, e, status = 0, size - 1, 200
        rh = h.get("Range")
        ir = h.get("If-Range")
        if ir and ir.strip() not in (res.etag, res.lm):          # If-Range mismatch: send everything (RFC 9110)
            rh = None
        if ranges_ok and rh:
            r = parse_range(rh, size)
            if r == "unsat":
                return self.reply(416, "range not satisfiable\n", headers=[("Content-Range", "bytes */%d" % size)])
            if r:
                (a, e), status = r, 206
        if status == 200 and not rh and res.etag and res.etag in (h.get("If-None-Match") or ""):
            return self.reply(304, headers=[("ETag", res.etag)])
        hd = [("Content-Type", res.ctype)] + list(res.headers)
        if res.etag:
            hd += [("ETag", res.etag), ("Last-Modified", res.lm)]
        if q.get("cd") in CD:
            hd.append(("Content-Disposition", CD[q["cd"]]))
        if ranges_ok:
            hd.append(("Accept-Ranges", "bytes"))
        elif q.get("norange") == "none":
            hd.append(("Accept-Ranges", "none"))
        if res.sums:
            hd.append(("X-Expected-Size", str(size)))
            if size <= HDR_SUM_MAX:
                s, m = res.sums()
                hd += [("X-Expected-SHA256", s), ("X-Expected-MD5", m)]
            else:
                hd.append(("X-Expected-Sum-URL", "/sum" + self.path))
        if status == 206:
            bad = 1 if q.get("badrange") else 0
            hd.append(("Content-Range", "bytes %d-%d/%s" % (a + bad, e + bad, "*" if chunk else size)))
        # ?truncate=1 declares the full length but sends only part (default: half), then closes cleanly
        trunc = (psize(q["truncate_at"]) if q.get("truncate_at") else a + (e - a + 1) // 2) if (q.get("truncate") or q.get("truncate_at")) else None
        self.send_response(status)
        for k, v in hd:
            self.send_header(k, v)
        if chunk:
            self.send_header("Transfer-Encoding", "chunked")
        else:
            self.send_header("Content-Length", str(e - a + 1))
        self.end_headers()
        if head:
            return
        # fault events at absolute file offsets (a resume that starts past an offset skips that fault)
        stops = []
        with S.lock:
            if q.get("drop_at") and S.drops["at:" + key] < int(q.get("drop_times") or 1 << 30):
                S.drops["at:" + key] += 1
                stops.append((psize(q["drop_at"]), "drop"))
            if q.get("drop"):
                S.drops[key] += 1
                rng = random.Random("%s|%s|%d" % (q.get("seed", ""), key, S.drops[key]))
                if rng.random() < float(q["drop"]):
                    stops.append((a + int(rng.random() * max(1, e - a + 1)), "drop"))
        if q.get("stall_after"):
            stops.append((psize(q["stall_after"]), "stall"))
        if trunc is not None:
            stops.append((trunc, "truncate"))
        stops = sorted(p for p in stops if a < p[0] <= e or p[0] == a == 0)   # resuming at/after an offset skips it
        self.send_body(res, a, e + 1, q, key, chunk, stops, eb=psize(q["expire_after_bytes"]) if q.get("expire_after_bytes") else 0,
                       es=float(q.get("expire_after_s") or 0))

    def send_body(self, res, a, end, q, key, chunk, stops, eb, es):
        rate = psize(q["rate"]) if q.get("rate") else 0
        self.hard = q.get("drop_mode") == "rst"
        step = max(1024, min(BLOCK, rate // 20)) if rate else BLOCK
        tok = S.tokens.get((key, q.get("token", ""))) if (eb or es) else None
        pos, t0 = a, time.monotonic()
        for data in res.source(a, end):
            off = 0
            while off < len(data):
                n = min(len(data) - off, step)
                for p, kind in stops:
                    if p == pos:
                        return self.fault(kind)
                    if pos < p < pos + n:
                        n = p - pos
                if tok:
                    with S.lock:
                        rem = eb - tok["sent"] if eb else n
                    if rem <= 0 or (es and time.time() - tok["t"] >= es):
                        self.note = "link expired mid-transfer"
                        return self.fault("drop")
                    n = min(n, rem)
                piece = data[off:off + n]
                self.wfile.write(b"%x\r\n%b\r\n" % (len(piece), piece) if chunk else piece)
                self.sent += n
                pos += n
                off += n
                if tok:
                    with S.lock:
                        tok["sent"] += n
                if rate:
                    delay = (pos - a) / rate - (time.monotonic() - t0)
                    if delay > 0:
                        time.sleep(delay)
        if chunk:
            self.wfile.write(b"0\r\n\r\n")

    def fault(self, kind):
        if kind == "stall":
            return self.hold()
        self.end = "server-dropped"
        if kind == "drop":
            self.rst()
        else:                                    # truncate: clean FIN with fewer bytes than Content-Length
            self.note = "truncated"
            self.close_connection = True


# --------------------------------------------------------------- servers ----
class Quiet(ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 256

    def handle_error(self, request, client_address):
        pass                                     # aborted/reset connections are expected here


class TLS(Quiet):
    ctx = None

    def get_request(self):
        s, a = super().get_request()
        return self.ctx.wrap_socket(s, server_side=True, do_handshake_on_connect=False), a


def tls_ctx():
    c = os.path.join(FIX, "tls", "cert.pem")
    if not os.path.exists(c):
        return None
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(c, os.path.join(FIX, "tls", "key.pem"))
    return ctx


def lan_ips():
    ips = set()
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1)); ips.add(s.getsockname()[0]); s.close()
    except OSError:
        pass
    try:
        ips |= {i[4][0] for i in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET)}
    except OSError:
        pass
    return sorted(i for i in ips if not i.startswith("127."))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--tls-port", type=int, default=0, help="also serve HTTPS (self-signed, needs gen_fixtures.sh), e.g. 8443")
    ap.add_argument("--bind", default="0.0.0.0")
    ap.add_argument("--log", default=CFG["log"])
    a = ap.parse_args()
    CFG.update(port=a.port, tls_port=a.tls_port, log=a.log)
    servers = [Quiet((a.bind, a.port), H)]
    if a.tls_port:
        ctx = tls_ctx()
        if ctx:
            TLS.ctx = ctx
            servers.append(TLS((a.bind, a.tls_port), H))
        else:
            print("WARNING: no fixtures/tls/cert.pem (run ./gen_fixtures.sh); HTTPS disabled", file=sys.stderr)
    if not os.path.isdir(os.path.join(FIX, "hls")):
        print("NOTE: stream fixtures missing, /hls/ and /dash/ will return 503 (run ./gen_fixtures.sh)", file=sys.stderr)
    for ip in lan_ips() or ["<this-machine-ip>"]:
        print("  http://%s:%d/" % (ip, a.port) + ("   https://%s:%d/" % (ip, a.tls_port) if len(servers) > 1 else ""), file=sys.stderr)
    print("  logging to", a.log, file=sys.stderr)
    for s in servers[1:]:
        threading.Thread(target=s.serve_forever, daemon=True).start()
    try:
        servers[0].serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
