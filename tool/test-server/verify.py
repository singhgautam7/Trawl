#!/usr/bin/env python3
"""Check a downloaded file against the server's X-Expected-* values.
Usage: verify.py <downloaded-file> <url-that-was-downloaded>      (exit 0 = identical)"""
import hashlib, json, sys, urllib.request
from urllib.parse import urlsplit

f, url = sys.argv[1], sys.argv[2]
try:
    r = urllib.request.urlopen(urllib.request.Request(url, method="HEAD"), timeout=15)
except Exception:                                   # nohead=1 or redirects to an error: fall back to a 1-byte GET
    r = urllib.request.urlopen(urllib.request.Request(url, headers={"Range": "bytes=0-0"}), timeout=15)
h = r.headers
if h.get("X-Expected-Sum-URL"):                     # big files: server computes on demand (slow for GiBs)
    u = urlsplit(r.geturl())
    h = {"X-Expected-SHA256": json.load(urllib.request.urlopen("%s://%s%s" % (u.scheme, u.netloc, h["X-Expected-Sum-URL"]), timeout=600))["sha256"]}
want = h.get("X-Expected-SHA256")
if not want:
    sys.exit("server sent no expected checksum for this URL (not a /f/ pattern file?)")
s, n = hashlib.sha256(), 0
with open(f, "rb") as fh:
    while b := fh.read(1 << 20):
        s.update(b); n += len(b)
ok = s.hexdigest() == want
print("%s  size=%d  sha256=%s  expected=%s" % ("OK" if ok else "MISMATCH", n, s.hexdigest()[:16], want[:16]))
sys.exit(0 if ok else 1)
