# Copyright (C) 2027 chayanutTh
# SPDX-License-Identifier: GPL-3.0-only
"""A relay that misbehaves on purpose, one way per path. Local only."""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
seen, flaky = [], []
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def out(self, code, body, kind="application/json", **h):
        self.send_response(code); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(body)))
        for k, v in h.items(): self.send_header(k, v)
        self.end_headers(); self.wfile.write(body)
    def do_GET(self): self.out(200, json.dumps(seen).encode() if self.path == "/seen" else b"<html>hello</html>")
    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers["Content-Length"]))); p = self.path
        seen.append({"path": p, "body": b, "headers": dict(self.headers)})
        good = json.dumps({"received": True, "id": b["id"]}).encode()
        if p == "/slow": time.sleep(4)
        if p == "/flaky" and not flaky: flaky.append(1); return self.out(502, b"{}")
        if p == "/redirect": return self.out(302, b"", Location="/ok2")
        code, body = {"/limited": (429, b"{}"), "/error": (500, b"oops"), "/refuse": (400, b"{}"), "/portal": (200, b"<html>Log in to Wi-Fi</html>"), "/garbage": (200, b"\xff\xfe"),
                      "/otherid": (200, b'{"received":true,"id":"00000000-0000-4000-8000-000000000000"}'), "/notreceived": (200, json.dumps({"received": False, "id": b["id"]}).encode())}.get(p, (200, good))
        try: self.out(code, body)
        except OSError: pass
ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
