#!/usr/bin/env python3
"""Self-check for server.py (stdlib unittest). Run: python3 test_server.py"""
import gzip, hashlib, http.client, json, os, socket, ssl, tempfile, threading, time, unittest
from urllib.parse import urlsplit

import server as srv

HERE = os.path.dirname(os.path.abspath(__file__))
HAVE_STREAMS = os.path.isdir(os.path.join(srv.FIX, "hls", "single")) and os.path.isdir(os.path.join(srv.FIX, "dash", "multi"))
HAVE_TLS = os.path.exists(os.path.join(srv.FIX, "tls", "cert.pem"))
httpd = tlsd = None


def setUpModule():
    global httpd, tlsd
    srv.print = lambda *a, **k: None          # silence the per-request JSON lines
    srv.CFG["log"] = os.path.join(tempfile.mkdtemp(), "requests.jsonl")
    httpd = srv.Quiet(("127.0.0.1", 0), srv.H)
    srv.CFG["port"] = httpd.server_address[1]
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    if HAVE_TLS:
        srv.TLS.ctx = srv.tls_ctx()
        tlsd = srv.TLS(("127.0.0.1", 0), srv.H)
        threading.Thread(target=tlsd.serve_forever, daemon=True).start()


def tearDownModule():
    httpd.shutdown()
    tlsd and tlsd.shutdown()


def req(path, method="GET", headers=None, tls=False, timeout=10, read=True):
    """One-shot request (no redirects). Returns (status, headers dict lower-cased, body or None)."""
    if tls:
        c = http.client.HTTPSConnection("127.0.0.1", tlsd.server_address[1], timeout=timeout, context=ssl._create_unverified_context())
    else:
        c = http.client.HTTPConnection("127.0.0.1", httpd.server_address[1], timeout=timeout)
    c.request(method, path, headers=headers or {})
    r = c.getresponse()
    h = {k.lower(): v for k, v in r.getheaders()}
    body = r.read() if read else None
    if read:
        c.close()
    return r.status, h, body if read else (c, r)


def pat(key, a, b, seed=None):
    return b"".join(srv.pat_iter(seed or key, a, b))


class Cases(unittest.TestCase):
    def setUp(self):
        req("/admin/reset")

    # --- normal / ranges / checksums
    def test_normal_and_range(self):
        s, h, b = req("/f/t.bin?size=1M")
        self.assertEqual((s, len(b)), (200, 1 << 20))
        self.assertEqual(h["accept-ranges"], "bytes")
        self.assertEqual(h["content-length"], str(1 << 20))
        self.assertTrue(h["etag"] and h["last-modified"])
        self.assertEqual(b, pat("t.bin", 0, 1 << 20))
        s, h, b = req("/f/t.bin?size=1M", headers={"Range": "bytes=100-199"})
        self.assertEqual((s, h["content-range"], b), (206, "bytes 100-199/1048576", pat("t.bin", 100, 200)))
        s, h, b = req("/f/t.bin?size=1M", headers={"Range": "bytes=1048000-"})
        self.assertEqual((s, len(b)), (206, 576))
        s, h, b = req("/f/t.bin?size=1M", headers={"Range": "bytes=-10"})
        self.assertEqual((s, b), (206, pat("t.bin", (1 << 20) - 10, 1 << 20)))
        s, h, b = req("/f/t.bin?size=1M", headers={"Range": "bytes=0-9,20-29"})  # multi-range: first only
        self.assertEqual((s, len(b)), (206, 10))
        s, h, _ = req("/f/t.bin?size=1M", headers={"Range": "bytes=5000000-"})
        self.assertEqual((s, h["content-range"]), (416, "bytes */1048576"))

    def test_checksum_headers(self):
        s, h, b = req("/f/c.bin?size=3M")
        self.assertEqual(h["x-expected-sha256"], hashlib.sha256(b).hexdigest())
        self.assertEqual(h["x-expected-md5"], hashlib.md5(b).hexdigest())
        s, h2, _ = req("/f/c.bin?size=3M", headers={"Range": "bytes=10-20"})
        self.assertEqual(h2["x-expected-sha256"], h["x-expected-sha256"])
        _, _, j = req("/sum/f/c.bin?size=3M")
        self.assertEqual(json.loads(j)["sha256"], h["x-expected-sha256"])
        s, h, _ = req("/f/d.bin?size=1G", "HEAD")                # big: no hash header, pointer to /sum/
        self.assertEqual((h["content-length"], "x-expected-sha256" in h, h["x-expected-sum-url"]), (str(1 << 30), False, "/sum/f/d.bin?size=1G"))

    def test_large_sizes(self):
        s, h, _ = req("/f/big.bin?size=5G", "HEAD")
        self.assertEqual(h["content-length"], str(5 << 30))
        a = (4 << 30) + 12345
        s, h, b = req("/f/big.bin?size=5G", headers={"Range": "bytes=%d-%d" % (a, a + 99)})
        self.assertEqual((s, b, h["content-range"]), (206, pat("big.bin", a, a + 100), "bytes %d-%d/%d" % (a, a + 99, 5 << 30)))

    def test_zero_byte_and_status_codes(self):
        s, h, b = req("/zero.bin")
        self.assertEqual((s, h["content-length"], b), (200, "0", b""))
        self.assertEqual(req("/e404.bin")[0], 404)
        self.assertEqual(req("/e500.bin")[0], 500)
        s, h, _ = req("/e503.bin")
        self.assertEqual((s, h["retry-after"]), (503, "5"))

    def test_norange_and_chunked(self):
        s, h, b = req("/f/n.bin?size=64K&norange=1", headers={"Range": "bytes=5-9"})
        self.assertEqual((s, len(b), "accept-ranges" in h), (200, 65536, False))
        self.assertEqual(req("/f/n.bin?size=64K&norange=none")[1]["accept-ranges"], "none")
        s, h, b = req("/f/n.bin?size=300K&chunked=1", headers={"Range": "bytes=5-9"})
        self.assertEqual((s, h["transfer-encoding"], "content-length" in h, b), (200, "chunked", False, pat("n.bin", 0, 300 * 1024)))
        s, h, b = req("/f/n.bin?size=300K&chunked=range", headers={"Range": "bytes=5-9"})
        self.assertEqual((s, "content-length" in h, b, h["content-range"]), (206, False, pat("n.bin", 5, 10), "bytes 5-9/*"))

    def test_if_range_and_bump(self):
        _, h1, b1 = req("/f/b.bin?size=100K&changing=1")
        e1 = h1["etag"]
        req("/admin/bump/b.bin")
        _, h2, _ = req("/f/b.bin?size=100K&changing=1", "HEAD")
        self.assertNotEqual(e1, h2["etag"])
        s, h, b = req("/f/b.bin?size=100K&changing=1", headers={"Range": "bytes=10-19", "If-Range": e1})
        self.assertEqual((s, len(b)), (200, 100 * 1024))                    # mismatch: full new content
        self.assertNotEqual(b, b1)
        s, h, b = req("/f/b.bin?size=100K&changing=1", headers={"Range": "bytes=10-19", "If-Range": h2["etag"]})
        self.assertEqual((s, len(b)), (206, 10))
        s, h, _ = req("/f/b.bin?size=100K&change_size=1", "HEAD")           # change_size: length follows version
        self.assertEqual(h["content-length"], str(100 * 1024 + 1000))
        et = [req("/f/auto.bin?size=1K&change_after_requests=2")[1]["etag"] for _ in range(3)]
        self.assertEqual((et[0] == et[1], et[1] != et[2]), (True, True))
        s, _, _ = req("/f/b.bin?size=100K&changing=1", headers={"If-None-Match": h2["etag"]})
        self.assertEqual(s, 304)

    # --- faults
    def test_maxconn(self):
        u = "/f/m.bin?size=10M&rate=50K&maxconn=2"
        held = [req(u, read=False)[2][0] for _ in range(2)]
        s, h, _ = req(u)
        self.assertEqual(s, 429)
        s, h, _ = req(u + "&maxconn_status=503&retry_after=7")
        self.assertEqual((s, h["retry-after"]), (503, "7"))
        st = json.loads(req("/admin/stats")[2])
        self.assertEqual(st["active"]["m.bin"], 2)
        for c in held:
            c.close()
        time.sleep(1)
        self.assertEqual(req(u, headers={"Range": "bytes=0-9"})[0], 206)

    def test_expire_bytes_and_refresh(self):
        u = "/f/x.bin?size=4M&expire_after_bytes=500K&token=a"
        try:
            s, h, b = req(u)
            self.assertLess(len(b), 4 << 20)
        except (http.client.IncompleteRead, ConnectionError):
            pass
        s, _, _ = req(u)
        self.assertEqual(s, 403)
        self.assertEqual(req(u + "&expire_status=410")[0], 410)
        self.assertEqual(req("/f/x.bin?size=4M&expire_after_bytes=500K&token=b", headers={"Range": "bytes=0-9"})[0], 206)  # refreshed

    def test_expire_time(self):
        u = "/f/xt.bin?size=1M&expire_after_s=0.5&token=z"
        self.assertEqual(req(u, headers={"Range": "bytes=0-9"})[0], 206)
        time.sleep(0.7)
        self.assertEqual(req(u)[0], 403)

    def test_drop_at_and_truncate(self):
        for u in ("/f/d.bin?size=2M&drop_at=100000", "/f/d.bin?size=2M&truncate_at=100000"):
            c, r = req(u, read=False)[2]
            got = b""
            try:
                got = r.read()
                self.fail("expected the body to be cut short")
            except (http.client.IncompleteRead, ConnectionError) as e:
                if isinstance(e, http.client.IncompleteRead):
                    got = e.partial
            self.assertLessEqual(len(got), 100000)
            self.assertGreater(len(got), 0)
            self.assertEqual(got, pat("d.bin", 0, len(got)))
        try:                                                     # explicit RST mode: error or short, never a full body
            self.assertLess(len(req("/f/d.bin?size=2M&drop_at=100000&drop_mode=rst", timeout=3)[2]), 2 << 20)
        except (http.client.IncompleteRead, ConnectionError, TimeoutError):
            pass
        s, h, b = req("/f/d.bin?size=2M&drop_at=100000", headers={"Range": "bytes=100000-"})   # resume past the fault
        self.assertEqual((s, len(b)), (206, 2 * 1024 * 1024 - 100000))
        s, h, _ = req("/f/d.bin?size=2M&truncate=1", "HEAD")
        self.assertEqual(h["content-length"], str(2 << 20))

    def test_drop_probability_and_times(self):
        try:
            req("/f/p.bin?size=2M&drop=1&seed=3")
            self.fail("drop=1 must always cut")
        except (http.client.IncompleteRead, ConnectionError):
            pass
        for _ in range(2):
            try:
                req("/f/o.bin?size=2M&drop_at=1000&drop_times=1")
            except (http.client.IncompleteRead, ConnectionError):
                pass
        self.assertEqual(len(req("/f/o.bin?size=2M&drop_at=1000&drop_times=1")[2]), 2 << 20)

    def test_stall_and_slow(self):
        c, r = req("/f/s.bin?size=1M&stall_after=1000", read=False, timeout=1)[2]
        self.assertEqual(len(r.read(1000)), 1000)
        with self.assertRaises(TimeoutError):
            r.read(10)
        c.close()
        with self.assertRaises(TimeoutError):
            req("/f/h.bin?stall_headers=1", timeout=1)
        t = time.time()
        req("/f/r.bin?size=100K&rate=100K")
        self.assertGreater(time.time() - t, 0.7)

    def test_keepalive_and_log(self):
        c = http.client.HTTPConnection("127.0.0.1", httpd.server_address[1])
        for _ in range(2):
            c.request("GET", "/f/k.bin?size=1K", headers={"Range": "bytes=0-9", "User-Agent": "T/1"})
            c.getresponse().read()
        c.close()
        time.sleep(0.2)
        lines = [json.loads(x) for x in req("/admin/log?n=5")[2].decode().splitlines()]
        k = [x for x in lines if "k.bin" in x["path"]]
        self.assertEqual((len(k), k[0]["conn"] == k[1]["conn"], k[1]["n"], k[0]["range"], k[0]["ua"], k[0]["status"], k[0]["end"]), (2, True, 2, "bytes=0-9", "T/1", 206, "complete"))
        for f in ("t", "client", "conn", "method", "path", "if_range", "cookie", "auth", "bytes", "ms", "active"):
            self.assertIn(f, k[0])
        with open(srv.CFG["log"]) as fh:
            self.assertGreater(len(fh.readlines()), 2)

    # --- redirects
    def follow(self, path, tls=False, limit=15):
        hops = []
        for _ in range(limit):
            s, h, _ = req(path, tls=tls)
            hops.append((s, h.get("location")))
            if s not in (301, 302, 303, 307, 308):
                return hops
            path = h["location"] if h["location"].startswith("/") else "/" + h["location"].lstrip("./")
        return hops

    def test_redirects(self):
        hops = self.follow("/redir/chain/3")
        self.assertEqual([x[0] for x in hops], [302, 302, 302, 200])
        hops = self.follow("/redir/loop")
        locs = [x[1] for x in hops]
        self.assertEqual(len(hops), 15)
        self.assertEqual(set(locs), {"/redir/loop/a", "/redir/loop/b"})
        for code in (301, 307, 308):
            self.assertEqual(req("/redir/%d" % code)[0], code)
        loc = req("/redir/relative")[1]["location"]
        self.assertFalse(loc.startswith(("/", "http")))
        s, h, _ = req("/redir/chain/1/f/q.bin?size=10")
        self.assertEqual(h["location"], "/f/q.bin?size=10")

    @unittest.skipUnless(HAVE_TLS, "run gen_fixtures.sh for the TLS cert")
    def test_https_to_http_downgrade(self):
        s, h, _ = req("/redir/downgrade", tls=True)
        self.assertEqual((s, h["location"].startswith("http://127.0.0.1:%d/" % srv.CFG["port"])), (302, True))
        self.assertEqual(req("/normal.bin", "HEAD", tls=True)[0], 200)

    # --- auth
    def test_auth(self):
        s, h, _ = req("/auth/basic")
        self.assertEqual((s, "Basic" in h["www-authenticate"]), (401, True))
        import base64
        ok = {"Authorization": "Basic " + base64.b64encode(b"trawl:trawl").decode()}
        self.assertEqual(req("/auth/basic", headers=ok)[0], 200)
        self.assertEqual(req("/auth/basic", headers={"Authorization": "Basic " + base64.b64encode(b"x:y").decode()})[0], 401)
        self.assertEqual(req("/auth/cookie")[0], 403)
        s, h, _ = req("/auth/login?set=1")
        self.assertEqual((s, "session=ok" in h["set-cookie"]), (302, True))
        self.assertEqual(req("/auth/cookie", headers={"Cookie": "session=ok"})[0], 200)
        c = http.client.HTTPConnection("127.0.0.1", httpd.server_address[1])
        c.request("POST", "/auth/login", body=b"", headers={"Content-Length": "0"})
        r = c.getresponse(); r.read()
        self.assertIn("session=ok", r.getheader("Set-Cookie"))
        self.assertEqual(req("/auth/referer")[0], 403)
        self.assertEqual(req("/auth/referer", headers={"Referer": "http://x/auth/page"})[0], 200)
        self.assertEqual(req("/auth/ua?ua=Trawl")[0], 403)
        self.assertEqual(req("/auth/ua?ua=Trawl", headers={"User-Agent": "Trawl/1.0"})[0], 200)
        self.assertIn(b"/auth/referer/", req("/auth/page")[2])

    # --- names and types
    def test_content_disposition_variants(self):
        want = {"long": 300, "emoji": "filename*=UTF-8''%F0%9F", "both": "filename*=", "unsafe": "../../etc/passwd",
                "unsafe_chars": "a:b*c?.txt", "unsafe_reserved": "CON.txt", "unsafe_dot": '".hidden"', "unsafe_trail": 'trailing. "',
                "unsafe_ctrl": "%00%01", "dup": "duplicate.bin", "noext": '"README"', "doubleext": "video.mp4.exe",
                "percent": "my%20file", "semicolon": "a;b; c.bin", "unsafe_backslash": "..\\..\\"}
        for v, w in want.items():
            s, h, _ = req("/cd/" + v, "HEAD")
            cd = h["content-disposition"]
            self.assertTrue(len(cd) > w if isinstance(w, int) else w in cd, (v, cd))
        s, h, _ = req("/cd/none", "HEAD")
        self.assertEqual("content-disposition" in h, False)
        self.assertEqual(req("/cd/none-slash", "HEAD")[0], 200)

    def test_wrong_type(self):
        s, h, b = req("/wrongtype.zip")
        self.assertEqual((h["content-type"], b[:4]), ("video/mp4", b"PK\x03\x04"))
        s, h, b = req("/htmlerror.zip")
        self.assertEqual((s, h["content-type"].startswith("text/html"), b"login required" in b), (200, True, True))
        s, h, _ = req("/htmlerror-redirect.zip")
        self.assertEqual((s, h["location"]), (302, "/misc/login-page"))
        s, h, b = req("/gzip.bin")
        self.assertEqual((h["content-encoding"], int(h["content-length"]) == len(b)), ("gzip", True))
        self.assertEqual(gzip.decompress(b), pat("gzip.bin", 0, 2 << 20))
        self.assertEqual(req("/nohead.bin", "HEAD")[0], 405)
        self.assertEqual(req("/nohead.bin", headers={"Range": "bytes=0-1"})[0], 206)
        s, h, _ = req("/badrange.bin", headers={"Range": "bytes=0-9"})
        self.assertEqual(h["content-range"].split("/")[0], "bytes 1-10")

    def test_admin_and_index(self):
        s, h, b = req("/")
        self.assertTrue(b"/normal.bin" in b and b"/hls/multi/index.m3u8" in b and b"/cd/emoji" in b)
        req("/f/st.bin?size=1K")
        st = json.loads(req("/admin/stats")[2])
        self.assertGreaterEqual(st["totals"]["requests"], 1)
        self.assertEqual(json.loads(req("/admin/reset")[2]), {"ok": True})
        self.assertEqual(json.loads(req("/admin/stats")[2])["totals"]["requests"], 1)   # only the stats call itself... + this one
        self.assertEqual(req("/nothing")[0], 404)
        self.assertEqual(req("/f/x.bin?size=abc")[0], 400)


class Streams(unittest.TestCase):
    def setUp(self):
        req("/admin/reset")

    def test_missing_fixtures_503(self):
        old, srv.FIX = srv.FIX, "/nonexistent-fixtures"
        try:
            s, _, b = req("/hls/single/index.m3u8")
            self.assertEqual((s, b"gen_fixtures.sh" in b), (503, True))
        finally:
            srv.FIX = old

    @unittest.skipUnless(HAVE_STREAMS, "run gen_fixtures.sh")
    def test_hls(self):
        s, h, b = req("/hls/multi/index.m3u8")
        t = b.decode()
        self.assertEqual((s, h["content-type"], t.count("#EXT-X-STREAM-INF"), "RESOLUTION=1280x720" in t, "BANDWIDTH=" in t), (200, "application/vnd.apple.mpegurl", 3, True, True))
        s, _, v = req("/hls/multi/q240/index.m3u8")
        self.assertIn("#EXT-X-ENDLIST", v.decode())
        seg = [l for l in v.decode().splitlines() if l.endswith(".ts")][0]
        s, h, b = req("/hls/multi/q240/" + seg)
        self.assertEqual((s, h["content-type"], b[0]), (200, "video/mp2t", 0x47))
        t = req("/hls/audio/index.m3u8")[2].decode()
        self.assertIn("TYPE=AUDIO", t)
        self.assertEqual(req("/hls/audio/audio/index.m3u8")[0], 200)
        t = req("/hls/aes/index.m3u8")[2].decode()
        self.assertIn("METHOD=AES-128", t)
        self.assertIn("IV=0x", t)
        s, _, key = req("/hls/aes/key.bin")
        self.assertEqual((s, len(key)), (200, 16))
        self.assertEqual(req("/hls/missing/seg002.ts")[0], 404)
        self.assertEqual(req("/hls/missing/seg001.ts")[0], 200)
        t = req("/hls/byterange/index.m3u8")[2].decode()
        self.assertIn("#EXT-X-BYTERANGE:", t)
        s, h, b = req("/hls/byterange/stream.ts", headers={"Range": "bytes=0-187"})
        self.assertEqual((s, len(b)), (206, 188))

    @unittest.skipUnless(HAVE_STREAMS, "run gen_fixtures.sh")
    def test_hls_live_and_modifier_propagation(self):
        t = req("/hls/live/index.m3u8")[2].decode()
        self.assertNotIn("ENDLIST", t)
        self.assertEqual(t.count("#EXTINF"), 3)
        seg = [l for l in t.splitlines() if l.endswith(".ts")][0]
        self.assertEqual(req("/hls/live/" + seg)[1]["content-type"], "video/mp2t")
        t = req("/hls/aes/index.m3u8?rate=1M&drop=0")[2].decode()
        self.assertIn('URI="key.bin?rate=1M&drop=0"', t)
        self.assertIn("seg000.ts?rate=1M&drop=0", t)
        s, _, _ = req("/hls/aes/seg000.ts?rate=1M")
        self.assertEqual(s, 200)

    @unittest.skipUnless(HAVE_STREAMS, "run gen_fixtures.sh")
    def test_dash(self):
        s, h, b = req("/dash/multi/manifest.mpd")
        t = b.decode()
        self.assertEqual((s, h["content-type"], t.count("<AdaptationSet"), t.count("<Representation")), (200, "application/dash+xml", 2, 4))
        self.assertIn('contentType="audio"', t)
        self.assertEqual(req("/dash/multi/init-0.m4s")[0], 200)
        self.assertEqual(req("/dash/multi/chunk-0-00001.m4s")[0], 200)
        t = req("/dash/single/manifest.mpd?rate=1M&x=1")[2].decode()
        self.assertIn("init-$RepresentationID$.m4s?rate=1M&amp;x=1", t)
        self.assertEqual(req("/dash/single/../../server.py")[0], 404)
        self.assertEqual(req("/dash/audio/manifest.mpd")[2].decode().count("<AdaptationSet"), 2)


if __name__ == "__main__":
    unittest.main(verbosity=1)
