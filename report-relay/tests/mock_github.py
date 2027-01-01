# Copyright (C) 2027 chayanutTh
# SPDX-License-Identifier: GPL-3.0-only
"""Stand-in for the GitHub issues API. POST /mode {"mode": ...} sets how it behaves; GET /state shows what it holds."""
import json, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
issues, calls, mode = [], [], {"mode": "ok"}

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def out(self, code, body, **h):
        d = json.dumps(body).encode(); self.send_response(code)
        for k, v in h.items(): self.send_header(k.replace("_", "-"), v)
        self.send_header("Content-Length", str(len(d))); self.end_headers(); self.wfile.write(d)
    def do_GET(self):
        if self.path == "/state": return self.out(200, {"issues": issues, "calls": calls})
        calls.append(["GET", self.path.split("?")[0], time.time()])
        if mode["mode"] == "down": return self.out(502, {})
        page = int(self.path.split("&page=")[1]); newest = issues[::-1]
        self.out(200, newest[(page - 1) * 100:page * 100])
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/mode": mode.clear(); mode.update(body); return self.out(200, {})
        m = mode["mode"]; calls.append(["POST", self.path, time.time()])
        if self.headers.get("Authorization") != "Bearer test-credential": return self.out(401, {})
        if m == "down": return self.out(502, {})
        if m == "limited": return self.out(403, {}, Retry_After="2")
        if m == "moved": return self.out(307, {}, Location="http://example.invalid/")
        if m == "refuse": return self.out(422, {})
        issues.append({"number": len(issues) + 1, **body})
        if m == "lost": mode["mode"] = "ok"; self.connection.close(); return        # created, but the answer never arrives
        if m == "created500": mode["mode"] = "ok"; return self.out(500, {})
        if m == "slow": mode["mode"] = "ok"; time.sleep(6)
        self.out(201, issues[-1])

if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 9000), H).serve_forever()
