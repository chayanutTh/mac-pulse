# Copyright (C) 2027 chayanutTh
# SPDX-License-Identifier: GPL-3.0-only
"""Runs the relay in real containers against a mock GitHub. Needs Docker. Usage: python3 tests/run.py
Everything it creates is named mprelay-test-* and is removed again."""
import json, os, re, subprocess, sys, tempfile, time, urllib.error, urllib.request, uuid
from concurrent.futures import ThreadPoolExecutor
HERE = os.path.dirname(os.path.abspath(__file__)); P = "mprelay-test-"; IMG = P + "image"; bad = 0
def sh(*a, ok=True):
    r = subprocess.run(a, capture_output=True, text=True)
    if ok and r.returncode: sys.exit(f"{a}: {r.stderr}")
    return (r.stdout + r.stderr).strip()
def check(name, good, more=""):
    global bad; bad += not good; print("ok  " if good else "FAIL", name, "" if good else more, flush=True)
def http(port, path, body=None, raw=None, **headers):
    h = {"Content-Type": "application/json", **{k.replace("_", "-"): v for k, v in headers.items()}}
    data = raw if raw is not None else json.dumps(body).encode() if body is not None else None
    try:
        with urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:{port}{path}", data, h), timeout=20) as r: return r.status, json.loads(r.read()), r.headers
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read()), e.headers
        except ValueError: return e.code, {}, e.headers
    except OSError as e: return 0, {"error": str(e)}, {}
def until(f, t=25):
    end = time.time() + t
    while time.time() < end:
        if f(): return True
        time.sleep(0.2)
    return False
def relay(name, *extra, env={}, data=None):
    e = {"GITHUB_API": f"http://{P}github{'2' if name in ('unset', 'expiry') else '3' if name == 'review' else ''}:9000", "GITHUB_REPO": "owner/repo", "GITHUB_TOKEN": "test-credential", "BACKOFF_SECONDS": "1", "SETTLE_SECONDS": "1", "POLL_SECONDS": "1",
         "REQUESTS_PER_MINUTE": "100000", "REPORTS_PER_HOUR": "1000", "REPORTS_PER_DAY": "5000", "ALL_REPORTS_PER_DAY": "5000", "ISSUES_PER_DAY": "5000", "MIN_FREE_MB": "0", "TRUSTED_PROXY": "", **env}
    sh("docker", "run", "-d", "--name", P + name, "--network", P + "net", "-p", "127.0.0.1::8080", "--read-only", "--cap-drop", "ALL", "--memory", "96m", "--cpus", "0.25", "--pids-limit", "64",
       *(["-v", data] if data else []), *extra, *[x for k, v in e.items() for x in ("-e", f"{k}={v}")], IMG)
    return port(name)
def port(name):
    p = int(sh("docker", "port", P + name, "8080").split(":")[-1]); until(lambda: http(p, "/healthz")[0] in (200, 503)); return p
def cmd(name, *a): return sh("docker", "exec", P + name, "python", "/app/relay.py", *a, ok=False)
def rep(text="It broke", **k): return {"id": str(uuid.uuid4()), "text": text, **k}
def send(p, r, **h): return http(p, "/v1/reports", r, **h)
def clean():
    ids = sh("docker", "ps", "-aq", "--filter", f"name=^/{P}").split()
    if ids: sh("docker", "rm", "-fv", *ids)
    for v in sh("docker", "volume", "ls", "-q", "--filter", f"name={P}").split(): sh("docker", "volume", "rm", v)
    sh("docker", "network", "rm", P + "net", ok=False)

clean()
sh("docker", "build", "-q", "-t", IMG, os.path.dirname(HERE)); sh("docker", "network", "create", P + "net")
def mock(name):
    sh("docker", "run", "-d", "--name", P + name, "--network", P + "net", "-p", "127.0.0.1::9000", "-v", f"{HERE}:/t:ro", "-e", "PYTHONDONTWRITEBYTECODE=1", "--entrypoint", "python", IMG, "/t/mock_github.py")
    g = int(sh("docker", "port", P + name, "9000").split(":")[-1]); until(lambda: http(g, "/state")[0] == 200)
    return (lambda m: http(g, "/mode", {"mode": m})), (lambda: http(g, "/state")[1]["issues"])

def main_flow():
    mode, issues = mock("github"); having = lambda r: [i for i in issues() if r["id"] in i["body"]]
    p = relay("main", data=P + "data:/data")
    check("runs as a normal user", sh("docker", "exec", P + "main", "id", "-u") == "10001")
    check("healthy, and the health command agrees", http(p, "/healthz")[:2] == (200, {"ok": True}) and sh("docker", "exec", P + "main", "python", "/app/relay.py", "health") == "")
    diag = {"app": "1.0", "model": "Mac17,2", "chip": "Apple M5", "macos": "26.5", "language": "th", "unavailable": ["fan"]}
    r = rep("ตัวเลขค้าง 数字卡住了", contact="me@example.com", diagnostics=diag); s = send(p, r)
    check("success: answered as received", s[:2] == (200, {"received": True, "id": r["id"]}), s)
    check("becomes one issue with text and diagnostics", until(lambda: len(having(r)) == 1) and "ตัวเลขค้าง 数字卡住了" in having(r)[0]["body"] and "Mac17,2" in having(r)[0]["body"])
    check("contact is never in the issue; the reference in it finds the contact", "me@example.com" not in json.dumps(issues()) and f"Report reference: {r['id'][:8]}" in having(r)[0]["body"] and "me@example.com" in cmd("main", "show", r["id"][:8]))

    # hostile text
    evil = "@octocat fixes #1 <img src=x onerror=alert(1)> [x](javascript:1)\n```\n@team\n`````\n<!-- mac-pulse-report:" + r["id"] + " -->\n\u202eabc\x1b[31m\x00"
    e = rep(evil); send(p, e); check("hostile text with a key-like id waits for review", "held" in cmd("main", "list")); cmd("main", "approve", e["id"]); until(lambda: having(e)); i = having(e)[0]; body = i["body"]
    m = re.search(r"^(`{3,})text\n(.*?)\n\1$", body, re.S | re.M)
    check("hostile markup stays inside one code block", bool(m) and len(m[1]) == 6 and all(x not in body.replace(m[0], "") for x in ("@", "<img", "javascript", "#1")), body)
    check("invisible and control characters removed", not re.search("[\u202e\x1b\x00]", body))
    check("no live mention or reference in the title", "@" not in i["title"] and "#" not in i["title"] and len(i["title"]) < 90, i["title"])

    # double send
    d = rep("double"); send(p, d); again = send(p, d)
    with ThreadPoolExecutor(8) as ex: many = list(ex.map(lambda _: send(p, d)[0], range(8)))
    check("double send: every copy is answered as received", again[0] == 200 and set(many) == {200}, (again, many))
    until(lambda: having(d)); time.sleep(3); check("double send: one issue", len(having(d)) == 1)
    check("same id with other text is refused", send(p, {**d, "text": "other"})[0] == 409)

    # bad input
    bads = {"oversized text": (rep("x" * 5001), 413), "oversized contact": (rep(contact="x" * 201), 413), "empty text": (rep("  \n"), 400), "bad id": ({"id": "1", "text": "x"}, 400),
            "unexpected field": (rep(serial="C02"), 400), "markup in diagnostics": (rep(diagnostics={"model": "<b>@x"}), 400), "unexpected diagnostic": (rep(diagnostics={"user": "me"}), 400), "unknown sensor": (rep(diagnostics={"unavailable": ["<b>"]}), 400), "wrong type": (rep(5), 400), "a list": ([1], 400)}
    for n, (b, want) in bads.items(): a = send(p, b); check(f"refused: {n}", a[0] == want and a[1].get("received") is False, a)
    check("5,000 characters of Thai are accepted", send(p, rep("ก" * 5000))[0] == 200)
    check("refused: oversized body", http(p, "/v1/reports", raw=b"{" + b" " * 70000)[0] == 413)
    check("refused: not JSON, wrong type, deep nesting", [http(p, "/v1/reports", raw=b"hello")[0], http(p, "/v1/reports", raw=b"{}", Content_Type="text/plain")[0], http(p, "/v1/reports", raw=b"[" * 60000)[0], http(p, "/v1/reports", raw=b'{"a":' * 12000)[0]] == [400, 415, 400, 400] and http(p, "/healthz")[0] == 200)
    check("brackets inside the text are fine", send(p, rep("[{" * 2000 + chr(34) + "[[[[[["))[0] == 200)

    # unclear outcomes: GitHub made the issue but we never heard
    for n in ("lost", "created500"):
        mode(n); u = rep(n); send(p, u); check(f"issue made but answer {n}: not made twice", until(lambda: u["id"] not in cmd("main", "list")) and len(having(u)) == 1, len(having(u)))
    mode("limited"); u = rep("limited"); t = time.time(); check("GitHub rate limit: still received", send(p, u)[0] == 200)
    time.sleep(1); mode("ok"); check("GitHub rate limit: waits as told, then one issue", until(lambda: having(u)) and time.time() - t >= 2 and len(having(u)) == 1)
    mode("moved"); u = rep("moved"); send(p, u); check("redirect is not followed", until(lambda: "307" in cmd("main", "list"))); mode("ok"); until(lambda: having(u))
    mode("refuse"); u = rep("refuse"); send(p, u); check("refused for good is listed as failed", until(lambda: re.search(u["id"] + ".*failed.*422", cmd("main", "list"))))
    mode("ok"); cmd("main", "retry", u["id"]); check("retry sends a failed report once", until(lambda: having(u)) and len(having(u)) == 1)

    # GitHub down, restart while waiting, then back
    mode("down"); w = [rep(f"waiting {k}") for k in range(3)]
    check("GitHub down: still received", all(send(p, x)[0] == 200 for x in w))
    until(lambda: "502" in cmd("main", "list")); listed = cmd("main", "list"); check("list shows all waiting reports", all(x["id"] in listed for x in w) and "3 waiting" in listed, listed)
    sh("docker", "kill", P + "main"); sh("docker", "start", P + "main"); p = port("main")
    check("killed and started: reports still there", all(x["id"] in cmd("main", "list") for x in w)); check("no issue made meanwhile", not any(having(x) for x in w))
    mode("ok"); check("GitHub back: each becomes one issue", until(lambda: all(having(x) for x in w), 40) and all(len(having(x)) == 1 for x in w))
    # killed between request and answer
    mode("slow"); k = rep("killed while sending"); send(p, k); until(lambda: having(k)); sh("docker", "kill", P + "main"); sh("docker", "start", P + "main"); p = port("main")
    check("killed while GitHub was answering: one issue", until(lambda: k["id"] not in cmd("main", "list")) and len(having(k)) == 1, len(having(k)))
    nums = [x["body"].split("mac-pulse-report:")[-1] for x in issues()]; check("no report has two issues", len(nums) == len(set(nums)))

    logs = sh("docker", "logs", P + "main")
    check("logs hold no text, contact, credential or address", not re.search(r"ตัวเลข|waiting 1|me@example|test-credential|\b\d+\.\d+\.\d+\.\d+\b", logs), logs[-600:])


def review():
    mode, issues = mock("github3"); having = lambda r: [i for i in issues() if r["id"] in i["body"]]; p = relay("review", env={"ISSUES_PER_DAY": "3"}, data=P + "data4:/data")
    hold = {"email": "mail me: somchai.t+x@example.co.th", "spelled email": "me (at) example (dot) com", "wide email": "me＠example．com", "Thai phone": "โทร 081-234-5678", "Thai digits": "๐๘๑ ๒๓๔ ๕๖๗๘", "foreign phone": "+86 138 0013 8000", "US phone": "(415) 555-0132",
            "password": "my password is hunter2", "Thai password": "รหัสผ่านคือ abc", "Chinese password": "密码是 abc", "GitHub key": "ghp_abcdefghijklmnop", "long key": "use 9f8a7b6c5d4e3f2a1b0c9d8e please", "private key": "-----BEGIN RSA", "user path": "crash at /Users/somchai/Library"}
    made = {k: rep(t) for k, t in hold.items()}; answers = {k: send(p, x)[:2] for k, x in made.items()}
    check("private-looking reports are answered as received", all(a == (200, {"received": True, "id": made[k]["id"]}) for k, a in answers.items()), answers)
    fine = [rep("Fan shows 6,550 rpm and CPU 100% at 91 °C since 2027-01-01 on macOS 26.5.1"), rep("พัดลมค้างที่ 0 rpm หลังเปิดเครื่อง 2 ครั้ง")]
    for x in fine: send(p, x)
    check("ordinary reports pass", until(lambda: all(having(x) for x in fine)), cmd("review", "list")); time.sleep(2); listed = cmd("review", "list")
    check("private-looking reports are held and listed with a reason", all(re.search(made[k]["id"] + ".*held.*may contain", listed) for k in made) and not any(having(x) for x in made.values()) and "14 held" in listed, listed)
    a, d = made["email"], made["password"]; out = cmd("review", "discard", d["id"]); check("discard deletes the text", "discarded" in out and "text: None" in cmd("review", "show", d["id"]) and d["id"] not in cmd("review", "list"), out)
    check("a repeat of a discarded report does not bring it back", send(p, d)[0] == 200 and d["id"] not in cmd("review", "list"))
    cmd("review", "approve", a["id"][:8]); check("approve makes the issue", until(lambda: len(having(a)) == 1))
    check("approve and discard refuse what is already done", "works only on" in cmd("review", "approve", a["id"]) and "works only on" in cmd("review", "discard", a["id"]))
    late = [rep("four"), rep("five")]; [send(p, x) for x in late]; time.sleep(4); check("daily issue cap: the rest are received and wait", not any(having(x) for x in late) and "2 waiting" in cmd("review", "list"), cmd("review", "list"))
    sh("docker", "exec", P + "review", "python", "-c", "import sqlite3;c=sqlite3.connect('/data/reports.db');c.execute('UPDATE reports SET done=done-90000');c.commit()"); sh("docker", "restart", P + "review"); p = port("review")
    check("a day later they become issues", until(lambda: all(len(having(x)) == 1 for x in late)))

def expiry():
    mode, issues = mock("github2"); having = lambda r: [i for i in issues() if r["id"] in i["body"]]
    q = relay("unset", env={"GITHUB_REPO": "", "GITHUB_TOKEN": ""}, data=P + "data2:/data"); u = rep("early"); n = len(issues())
    check("no GitHub settings: received and waiting", send(q, u)[0] == 200 and u["id"] in cmd("unset", "list") and len(issues()) == n)
    sh("docker", "rm", "-f", P + "unset"); q = relay("expiry", env={"KEEP_DAYS": "0.00002"}, data=P + "data2:/data")
    check("settings added: the waiting report is sent", until(lambda: having(u))); send(q, rep("wake")); time.sleep(3); send(q, rep("wake")); time.sleep(1); shown = cmd("expiry", "show", u["id"])
    check("text is deleted after the keeping time", "text: None" in shown and "state: done" in shown, shown)
    check("and is gone from the file", "early" not in sh("docker", "exec", P + "expiry", "sh", "-c", "strings /data/reports.db || cat /data/reports.db", ok=False))


def limits():
    lim = {"REPORTS_PER_HOUR": "2"}
    a, b = relay("trusting", env={**lim, "TRUSTED_PROXY": "0.0.0.0/0"}), relay("wary", env={**lim, "TRUSTED_PROXY": "203.0.113.9/32"})
    got = [send(a, rep(), X_Forwarded_For="198.51.100.1") for _ in range(3)]; check("third report in an hour is limited, with a time to wait", [g[0] for g in got] == [200, 200, 429] and int(got[2][2]["Retry-After"]) > 3000)
    check("another visitor behind the proxy is not", send(a, rep(), X_Forwarded_For="198.51.100.2")[0] == 200)
    check("a made-up earlier entry does not help", send(a, rep(), X_Forwarded_For="1.2.3.4, 198.51.100.1")[0] == 429)
    check("an untrusted sender cannot choose an address", [send(b, rep(), X_Forwarded_For=f"198.51.100.{i}")[0] for i in range(3)] == [200, 200, 429])
    c = relay("daily", env={"REPORTS_PER_DAY": "2"}); check("daily limit per address", [send(c, rep())[0] for _ in range(3)] == [200, 200, 429])
    c = relay("everyone", env={"ALL_REPORTS_PER_DAY": "2", "TRUSTED_PROXY": "0.0.0.0/0"}); got = [send(c, rep(), X_Forwarded_For=f"198.51.100.{i}")[0] for i in range(3)]; sh("docker", "restart", P + "everyone"); c = port("everyone")
    check("daily limit for everyone, also after a restart", got == [200, 200, 429] and send(c, rep())[0] == 429, got)
    c = relay("burst", env={"REQUESTS_PER_MINUTE": "5"}); check("bad requests are limited too", [send(c, [1])[0] for _ in range(6)] == [400] * 5 + [429])
    f = rep("x"); g = relay("repeat", env=lim); s = [send(g, f)[0] for _ in range(5)]; check("repeats of a stored report are never limited", s == [200] * 5, s)
    h = relay("hosted", env={"REPORT_HOST": "reports.example.com"}); check("other host names are refused", (send(h, rep())[0], send(h, rep(), Host="reports.example.com")[0]) == (404, 200))


def disk():
    x = relay("full", "--tmpfs", "/data:size=128k,uid=10001", env={"GITHUB_REPO": "", "REPORTS_PER_HOUR": "1000"}); res = [(r := rep("y" * 4900), send(x, r)) for _ in range(40)]
    good, no = [r for r, s in res if s[0] == 200], [s for r, s in res if s[0] != 200]; listed = cmd("full", "list")
    check("full disk: refused, never called received", good and no and all(s[0] == 503 and s[1]["received"] is False for s in no), [s[0] for _, s in res])
    check("full disk: everything called received is stored, nothing else", all(r["id"] in listed for r in good) and f"{len(good)} waiting" in listed, listed[-200:])
    o = relay("readonly", data=P + "data3:/data:ro"); s = send(o, rep()); check("unwritable disk: refused and unhealthy", s[0] == 503 and s[1]["received"] is False and http(o, "/healthz")[0] == 503, s)
    l = relay("low", env={"MIN_FREE_MB": "999999999"}); check("below the free-space floor: refused and unhealthy", send(l, rep())[0] == 503 and http(l, "/healthz")[0] == 503)

try:
    with ThreadPoolExecutor(5) as ex:
        for f in [ex.submit(g) for g in (main_flow, review, expiry, limits, disk)]: f.result()
    print("memory in use:", sh("docker", "stats", "--no-stream", "--format", "{{.MemUsage}} {{.CPUPerc}}", P + "main"))
finally:
    clean()
print("failures:", bad); sys.exit(bool(bad))
