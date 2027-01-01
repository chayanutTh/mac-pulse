# Copyright (C) 2027 chayanutTh
# SPDX-License-Identifier: GPL-3.0-only
"""Mac Pulse report relay: store a problem report first, then turn it into a GitHub issue.

  relay.py serve          run the service
  relay.py list           reports that are held, waiting or failed
  relay.py show <id>      one report in full, contact included
  relay.py approve <id>   let a held report become a public issue
  relay.py discard <id>   delete the text and contact of a held, waiting or failed report; no issue is made
  relay.py retry <id>     queue a failed report again
  relay.py health         exit 0 when the running service is healthy

<id> may be the short reference shown in the issue.

Python standard library only. Settings come from the environment; see .env.example.
"""
import fcntl, hashlib, http.client, ipaddress, json, os, random, re, shutil, signal, socket, sqlite3, sys, threading, time
import unicodedata, urllib.parse, uuid
from collections import OrderedDict, deque
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MAX_BODY, MAX_TEXT, MAX_CONTACT = 64 * 1024, 5000, 200
DIAGNOSTICS = {"app": 40, "model": 40, "chip": 80, "macos": 40, "language": 20}
DIAGNOSTIC_FORM = re.compile(r"[A-Za-z0-9 ,.()_?-]*")       # these become public too, so no free text
SENSORS = {"cpu", "cpu_temperature", "gpu", "gpu_temperature", "memory", "fan", "disk_space", "disk_activity", "network", "battery"}


class Settings:
    def __init__(self, env=os.environ):
        g = lambda k, d="": (env.get(k) or d).strip()
        self.db = g("DB_PATH", "/data/reports.db")
        self.port = int(g("PORT", "8080"))
        self.host = g("REPORT_HOST").lower()                # when set, other Host names are refused
        self.proxy = g("TRUSTED_PROXY", "caddy")            # container name, address or CIDR, comma separated
        self.repo = g("GITHUB_REPO")                        # owner/name
        self.label = g("GITHUB_LABEL")
        self.token, self.token_file = g("GITHUB_TOKEN"), g("GITHUB_TOKEN_FILE", "/run/secrets/github_token")
        self.api = g("GITHUB_API", "https://api.github.com").rstrip("/")
        self.keep_days = float(g("KEEP_DAYS", "30"))
        # From one address: requests a minute, new reports an hour and a day. From everyone: new reports a day, issues a day.
        self.requests, self.per_hour, self.per_day = int(g("REQUESTS_PER_MINUTE", "20")), int(g("REPORTS_PER_HOUR", "3")), int(g("REPORTS_PER_DAY", "6"))
        self.all_per_day, self.issues_per_day = int(g("ALL_REPORTS_PER_DAY", "100")), int(g("ISSUES_PER_DAY", "20"))
        self.min_free = int(g("MIN_FREE_MB", "200")) * 1024 * 1024
        self.backoff, self.backoff_max = float(g("BACKOFF_SECONDS", "30")), float(g("BACKOFF_MAX_SECONDS", "21600"))
        self.poll = float(g("POLL_SECONDS", "60"))          # how often to look for approved reports
        self.settle = float(g("SETTLE_SECONDS", "60"))      # wait before asking GitHub whether an unclear attempt worked

    def credential(self):
        if self.token:
            return self.token
        try:
            with open(self.token_file) as f:
                return f.read().strip()
        except OSError:
            return ""


def log(*words):                                            # never report text, contact, address or credential
    print(datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), *words, flush=True)


# --- storage ----------------------------------------------------------------------------------------------

class Store:
    """One connection behind a lock. Every write is flushed to disk before it returns."""
    def __init__(self, path, min_free=0):
        self.path, self.min_free, self.lock = path, min_free, threading.RLock()
        self.conn = None

    def open(self):
        if self.conn is None:
            c = sqlite3.connect(self.path, timeout=10, check_same_thread=False, isolation_level=None)
            try:
                c.row_factory = sqlite3.Row
                c.execute("PRAGMA journal_mode=DELETE")
                c.execute("PRAGMA synchronous=FULL")
                c.execute("PRAGMA secure_delete=ON")        # expired text is overwritten, not just unlinked
                c.execute("""CREATE TABLE IF NOT EXISTS reports(
                    id TEXT PRIMARY KEY, created REAL NOT NULL, digest TEXT NOT NULL, text TEXT, contact TEXT, diagnostics TEXT,
                    state TEXT NOT NULL,                    -- held, waiting, sending (outcome unknown until confirmed), done, failed, discarded
                    attempts INTEGER NOT NULL DEFAULT 0, next_try REAL NOT NULL DEFAULT 0, error TEXT, issue INTEGER, done REAL)""")
                c.execute("CREATE TABLE IF NOT EXISTS pulse(one INTEGER PRIMARY KEY, at REAL)")
            except sqlite3.Error:
                c.close()
                raise
            self.conn = c
        return self.conn

    def run(self, sql, *args):
        with self.lock:
            try:
                return self.open().execute(sql, args).fetchall()
            except sqlite3.Error:
                if self.conn:                               # a fresh connection next time: the disk may have come back
                    self.conn.close()
                    self.conn = None
                raise

    def room(self):
        return shutil.disk_usage(os.path.dirname(os.path.abspath(self.path))).free >= self.min_free

    def add(self, r, most):
        """'new', 'again' for a repeat of the same report, 'clash' when the id belongs to another one, 'full' for today."""
        with self.lock:
            old = self.run("SELECT digest FROM reports WHERE id=?", r["id"])
            if old:
                return "again" if old[0]["digest"] == r["digest"] else "clash"
            if self.run("SELECT COUNT(*) n FROM reports WHERE created>?", time.time() - 86400)[0]["n"] >= most:
                return "full"
            if not self.room():
                raise OSError("too little free disk space")
            self.run("INSERT INTO reports(id,created,digest,text,contact,diagnostics,state,error) VALUES(?,?,?,?,?,?,?,?)",
                     r["id"], time.time(), r["digest"], r["text"], r["contact"], r["diagnostics"], "held" if r["private"] else "waiting", r["private"])
            return "new"

    def healthy(self):
        try:
            self.run("INSERT INTO pulse VALUES(1,?) ON CONFLICT(one) DO UPDATE SET at=excluded.at", time.time())
            return self.room()
        except (sqlite3.Error, OSError):
            return False


# --- input ------------------------------------------------------------------------------------------------

class Bad(Exception):
    pass


def clean(s, limit, lines=False):
    """Plain text: no control, bidirectional-override or other invisible characters."""
    if not isinstance(s, str):
        raise Bad("wrong type")
    if len(s) > limit:
        raise Bad("too long")
    s = s.replace("\r\n", "\n").replace("\r", "\n")
    keep = lambda c: (c in "\n\t" and lines) or c in "\u200c\u200d" or unicodedata.category(c) not in ("Cc", "Cf", "Cs", "Co", "Zl", "Zp")
    return "".join(c if keep(c) else (" " if c in "\n\t\u2028\u2029" else "") for c in s).strip()


def private(text):
    """Why this text should be looked at before it becomes public, or None. Errs on the side of holding."""
    t = unicodedata.normalize("NFKC", text)
    if re.search(r"[\w.+-]{1,64}\s?(?:@|[(\[]at[)\]])\s?[\w-]{1,64}\s?(?:\.|[(\[]dot[)\]])\s?\w{2}", t, re.I):
        return "may contain an email address"
    if re.search(r"/Users/\w|/home/\w", t):
        return "may contain a file path with a user name"
    if re.search(r"pass ?(?:word|code|phrase)|passwd|\bpwd\b|\bPIN\b|secret|api[ _-]?key|private key|(?:access|auth|bearer)[ _-]?token|รหัส|พาสเวิร์ด|密码|口令|密钥|令牌", t, re.I) \
            or re.search(r"\bgh[pousr]_|github_pat_|\bsk-|\bxox[a-z]-|\bAKIA|\bAIza|\beyJ|-----BEGIN", t) \
            or any(re.search(r"\d", w) and re.search("[A-Za-z]", w) for w in re.findall(r"[A-Za-z0-9_+/=-]{20,}", t)):
        return "may contain a password or key"
    undated = re.sub(r"(?<!\d)\d{4}-\d\d-\d\d(?!\d)", "date", t)
    if re.search(r"(?:\d[\s().+-]{0,3}){8}", undated):
        return "may contain a phone number"
    return None


def parse(raw):
    # Ours is three levels deep. Python's parser recurses, and a deep enough input overflows a thread's stack.
    depth = 0
    for c in re.findall(rb"[\[\]{}]", re.sub(rb'"(?:\\.|[^"\\])*"', b"", raw, flags=re.S)):
        depth += 1 if c in b"[{" else -1
        if depth > 4:
            raise Bad("nested too deep")
    try:
        d = json.loads(raw)
    except (ValueError, RecursionError):
        raise Bad("not JSON")
    if not isinstance(d, dict) or set(d) - {"id", "text", "contact", "diagnostics"}:
        raise Bad("unexpected fields")
    try:
        rid = str(uuid.UUID(d.get("id")))
    except (ValueError, TypeError, AttributeError):
        raise Bad("bad id")
    text, contact = clean(d.get("text"), MAX_TEXT, lines=True), clean(d.get("contact") or "", MAX_CONTACT)
    if not text:
        raise Bad("empty")
    diag = d.get("diagnostics")
    if diag is not None:
        if not isinstance(diag, dict) or set(diag) - set(DIAGNOSTICS) - {"unavailable"}:
            raise Bad("unexpected diagnostics")
        off = diag.get("unavailable") or []
        if not isinstance(off, list) or not all(isinstance(x, str) and x in SENSORS for x in off):
            raise Bad("unknown sensor")
        diag = {k: clean(diag.get(k) or "", n) for k, n in DIAGNOSTICS.items()} | {"unavailable": sorted(set(off))}
        if not all(DIAGNOSTIC_FORM.fullmatch(diag[k]) for k in DIAGNOSTICS):
            raise Bad("unexpected diagnostics")
    r = {"id": rid, "text": text, "contact": contact, "diagnostics": json.dumps(diag, ensure_ascii=False) if diag else ""}
    r["private"] = private(text) or (diag and private(" ; ".join(diag[k] for k in DIAGNOSTICS)))
    r["digest"] = hashlib.sha256(json.dumps([text, contact, r["diagnostics"]]).encode()).hexdigest()
    return r


class Limiter:
    """Counts in memory only; addresses are never written anywhere."""
    def __init__(self, *rules):                             # (how many, in how many seconds)
        self.rules, self.seen, self.lock = rules, OrderedDict(), threading.Lock()

    def take(self, key, now=None):
        """Seconds to wait, or 0 when allowed."""
        now = now or time.monotonic()
        with self.lock:
            q = self.seen.setdefault(key, deque())
            self.seen.move_to_end(key)
            while len(self.seen) > 10000:
                self.seen.popitem(last=False)
            while q and q[0] <= now - max(span for _, span in self.rules):
                q.popleft()
            wait = max((int(q[-most] + span - now) + 1 for most, span in self.rules if len(q) >= most and q[-most] > now - span), default=0)
            if not wait:
                q.append(now)
            return wait

    def refund(self, key):
        """Our own failure must not use up the sender's turns."""
        with self.lock:
            if self.seen.get(key):
                self.seen[key].pop()


class Proxies:
    """Who may tell us the visitor's address."""
    def __init__(self, spec):
        self.names, self.nets, self.found, self.until, self.lock = [], [], set(), 0, threading.Lock()
        for part in filter(None, (p.strip() for p in spec.split(","))):
            try:
                self.nets.append(ipaddress.ip_network(part, strict=False))
            except ValueError:
                self.names.append(part)

    def trusted(self, ip):
        if any(ip in n for n in self.nets if n.version == ip.version):
            return True
        with self.lock:
            if self.names and time.monotonic() > self.until:
                found = set()
                for n in self.names:
                    try:
                        found |= {ipaddress.ip_address(a[4][0]) for a in socket.getaddrinfo(n, None)}
                    except (OSError, ValueError):
                        pass
                self.found, self.until = found, time.monotonic() + 30
            return ip in self.found

    def visitor(self, peer, forwarded):
        ip = ipaddress.ip_address(peer)
        ip = getattr(ip, "ipv4_mapped", None) or ip
        if forwarded and self.trusted(ip):
            try:
                ip = ipaddress.ip_address(forwarded.split(",")[-1].strip())     # the entry our own proxy added
            except ValueError:
                pass
        return str(ipaddress.ip_network((ip, 64), strict=False)) if ip.version == 6 else str(ip)


# --- web --------------------------------------------------------------------------------------------------

def handler(cfg, store, proxies, wake):
    requests, limiter = Limiter((cfg.requests, 60)), Limiter((cfg.per_hour, 3600), (cfg.per_day, 86400))
    health = {"at": 0.0, "ok": False}
    slots = threading.BoundedSemaphore(16)

    class Handler(BaseHTTPRequestHandler):
        server_version, sys_version, timeout = "relay", "", 10
        protocol_version = "HTTP/1.1"

        def log_message(self, *a):
            pass

        def reply(self, code, body, **headers):
            data = json.dumps(body).encode()
            self.send_response(code)
            for k, v in {"Content-Type": "application/json", "Content-Length": len(data), "Cache-Control": "no-store", "Connection": "close", **headers}.items():
                self.send_header(k.replace("_", "-"), str(v))
            self.end_headers()
            self.wfile.write(data)
            self.close_connection = True

        def refuse(self, code, why, **headers):
            log("refused", code, why)
            self.reply(code, {"received": False, "error": why}, **headers)

        def wrong_host(self):
            return cfg.host and (self.headers.get("Host") or "").split(":")[0].lower() != cfg.host

        def do_GET(self):
            if self.path != "/healthz":
                return self.reply(404, {"error": "not found"})
            if time.monotonic() - health["at"] > 10:
                health.update(at=time.monotonic(), ok=store.healthy())
            self.reply(200 if health["ok"] else 503, {"ok": health["ok"]})

        def do_POST(self):
            if not slots.acquire(blocking=False):
                return self.refuse(503, "busy", Retry_After=10)
            try:
                self.post()
            finally:
                slots.release()

        def post(self):
            if self.path != "/v1/reports" or self.wrong_host():
                return self.refuse(404, "not found")
            visitor = proxies.visitor(self.client_address[0], self.headers.get("X-Forwarded-For"))
            wait = requests.take(visitor)
            if wait:
                return self.refuse(429, "too many requests", Retry_After=wait)
            if (self.headers.get("Content-Type") or "").split(";")[0].strip().lower() != "application/json":
                return self.refuse(415, "JSON only")
            length = self.headers.get("Content-Length") or ""
            if self.headers.get("Transfer-Encoding") or not re.fullmatch(r"\d{1,9}", length):
                return self.refuse(411, "length required")
            if int(length) > MAX_BODY:
                return self.refuse(413, "too long")
            raw, end = b"", time.monotonic() + 15
            try:
                while len(raw) < int(length):
                    chunk = self.rfile.read1(int(length) - len(raw))
                    if not chunk or time.monotonic() > end:
                        return                               # gave up half way or is dripping: nothing was received
                    raw += chunk
            except OSError:
                return
            try:
                report = parse(raw)
            except Bad as e:
                return self.refuse(413 if str(e) == "too long" else 400, str(e))
            try:
                known = store.run("SELECT 1 FROM reports WHERE id=?", report["id"])
                if not known:                                # a retry of something already stored is never limited
                    wait = limiter.take(visitor)
                    if wait:
                        return self.refuse(429, "too many reports", Retry_After=wait)
                result = store.add(report, cfg.all_per_day)
            except (sqlite3.Error, OSError) as e:
                limiter.refund(visitor)
                log("could not store a report:", type(e).__name__, e)
                return self.refuse(503, "storage", Retry_After=300)
            if result == "clash":
                return self.refuse(409, "id already used")
            if result == "full":
                limiter.refund(visitor)
                return self.refuse(429, "too many reports today", Retry_After=3600)
            log("received", report["id"], "(repeat)" if result == "again" else "held: " + report["private"] if report["private"] else "")
            self.reply(200, {"received": True, "id": report["id"]})
            wake.set()

    return Handler


# --- GitHub -----------------------------------------------------------------------------------------------

def marker(rid):
    return f"<!-- mac-pulse-report:{rid} -->"


def reference(rid):
    return rid[:8]


def compose(r):
    """User text goes inside a code fence longer than any run of backticks in it. GitHub renders nothing there:
    no mentions, links, images, HTML or issue references."""
    def fence(s):
        bar = "`" * max(3, 1 + max((len(m) for m in re.findall("`+", s)), default=0))
        return f"{bar}text\n{s}\n{bar}"
    def wrap(line):                                          # code blocks do not wrap, so break long lines at spaces
        out, cur = [], ""
        for w in re.split(r"(?<= )", line):
            if cur and len(cur) + len(w) > 100:
                out.append(cur.rstrip())
                cur = ""
            cur += w
        return "\n".join(out + [cur])
    first = " ".join(r["text"].split())
    first = first[:60].rstrip() + ("…" if len(first) > 60 else "")
    title = "Problem report: " + first.translate({ord("@"): "＠", ord("#"): "＃", ord("`"): "'"})
    parts = ["Sent from inside Mac Pulse.", "### What happened", fence("\n".join(map(wrap, r["text"].split("\n"))))]
    if r["diagnostics"]:
        d = json.loads(r["diagnostics"])
        names = {"app": "Mac Pulse", "model": "Model", "chip": "Chip", "macos": "macOS", "language": "Language"}
        rows = [f"{names[k]}: {d[k]}" for k in names] + ["Unavailable sensors: " + (", ".join(d["unavailable"]) or "none")]
        parts += ["### Diagnostics", fence("\n".join(rows))]
    else:
        parts += ["The sender left the diagnostics out."]
    parts += [f"Report reference: {reference(r['id'])}"]      # never the contact: issues are public
    return title, "\n\n".join(parts + [marker(r["id"])])


class Unsent(Exception):     # GitHub certainly did not create anything
    def __init__(self, why, wait=None, fatal=False):
        super().__init__(why)
        self.wait, self.fatal = wait, fatal


class Unclear(Exception):    # it may have
    pass


class GitHub:
    def __init__(self, cfg):
        self.cfg = cfg

    def call(self, method, path, body=None):
        """No redirects are followed, so the credential only ever goes to the configured address."""
        u = urllib.parse.urlsplit(self.cfg.api)
        kind = http.client.HTTPSConnection if u.scheme == "https" else http.client.HTTPConnection
        conn = kind(u.hostname, u.port, timeout=20)
        try:
            try:
                conn.connect()
            except OSError as e:
                raise Unsent(f"cannot reach GitHub ({type(e).__name__})")
            try:
                conn.request(method, u.path + path, json.dumps(body).encode() if body else None, {
                    "Authorization": "Bearer " + self.cfg.credential(), "Accept": "application/vnd.github+json",
                    "X-GitHub-Api-Version": "2022-11-28", "User-Agent": "mac-pulse-report-relay", "Content-Type": "application/json"})
                a = conn.getresponse()
                data = a.read(8 * 1024 * 1024)
            except (OSError, http.client.HTTPException) as e:
                raise Unclear(f"connection lost ({type(e).__name__})")
            return a.status, a.headers, data
        finally:
            conn.close()

    @staticmethod
    def problem(status, headers):
        """Turns a refusal into how long to wait. 4xx means nothing was created."""
        wait = None
        try:
            if headers.get("Retry-After"):
                wait = float(headers["Retry-After"])
            elif headers.get("X-RateLimit-Remaining") == "0":
                wait = float(headers["X-RateLimit-Reset"]) - time.time()
        except (TypeError, ValueError):
            pass
        return Unsent(f"GitHub answered {status}", max(1, min(wait, 86400)) if wait is not None else None, fatal=status in (413, 422))

    def create(self, title, body):
        payload = {"title": title, "body": body} | ({"labels": [self.cfg.label]} if self.cfg.label else {})
        status, headers, data = self.call("POST", f"/repos/{self.cfg.repo}/issues", payload)
        if status == 201:
            try:
                return int(json.loads(data)["number"])
            except (ValueError, KeyError, TypeError):
                raise Unclear("unreadable answer")
        if status >= 500:
            raise Unclear(f"GitHub answered {status}")
        raise self.problem(status, headers)

    def find(self, rid, created):
        """The issue already made for this report, or None. Reads the list itself; search lags behind."""
        since = datetime.fromtimestamp(created - 3600, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        for page in range(1, 101):
            status, headers, data = self.call("GET", f"/repos/{self.cfg.repo}/issues?state=all&sort=created&direction=desc&since={since}&per_page=100&page={page}")
            if status != 200:
                raise self.problem(status, headers)
            try:
                items = json.loads(data)
                for i in items:
                    if (i.get("body") or "").rstrip().endswith(marker(rid)):
                        return int(i["number"])
            except (ValueError, KeyError, TypeError, AttributeError):
                raise Unclear("unreadable answer")
            if len(items) < 100:
                return None
        raise Unclear("too many issues to look through")


class Forwarder(threading.Thread):
    def __init__(self, cfg, store, wake, stop):
        super().__init__(daemon=True)
        self.cfg, self.store, self.wake, self.stop, self.github = cfg, store, wake, stop, GitHub(cfg)
        self.pause, self.told = 0.0, None

    def run(self):
        # Only one process may forward, also while an old and a new container overlap.
        while not self.stop.is_set():
            try:
                gate = open(self.cfg.db + ".lock", "w")
                fcntl.flock(gate, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except OSError:
                self.stop.wait(5)
        try:                                                 # a restart is how an operator says "try again now"
            self.store.run("UPDATE reports SET next_try=0 WHERE state='waiting'")
        except (sqlite3.Error, OSError):
            pass
        while not self.stop.is_set():
            try:
                wait = self.step()
            except (sqlite3.Error, OSError) as e:
                log("storage problem while forwarding:", type(e).__name__)
                wait = 30
            except Exception as e:                          # a surprise must not end forwarding
                log("unexpected problem while forwarding:", type(e).__name__)
                wait = 60
            self.wake.wait(wait)
            self.wake.clear()

    def expire(self):
        self.store.run("UPDATE reports SET text=NULL, contact=NULL, diagnostics=NULL WHERE state='done' AND text IS NOT NULL AND done<?",
                       time.time() - self.cfg.keep_days * 86400)

    def step(self):
        """Handles at most one report; returns how long to rest."""
        self.expire()
        ready = bool(re.fullmatch(r"[\w.-]+/[\w.-]+", self.cfg.repo) and self.cfg.credential())
        if ready != self.told:
            self.told = ready
            log("forwarding to GitHub is on" if ready else "no GitHub repository or credential set: reports are stored and wait")
        if not ready:
            return 60
        now = time.time()
        made = self.store.run("SELECT COUNT(*) n FROM reports WHERE issue IS NOT NULL AND done>?", now - 86400)[0]["n"]
        open_states = "('waiting','sending')" if made < self.cfg.issues_per_day else "('sending')"      # the rest wait for tomorrow
        if now < self.pause:
            return self.pause - now
        due = self.store.run(f"SELECT * FROM reports WHERE state IN {open_states} ORDER BY next_try, created LIMIT 1")
        if not due:
            return self.cfg.poll
        r = due[0]
        if r["next_try"] > now:
            return min(self.cfg.poll, r["next_try"] - now)
        try:
            issue = None
            if r["state"] == "sending":                     # an earlier attempt ended without a clear answer
                issue = self.github.find(r["id"], r["created"])
            if issue is None and made >= self.cfg.issues_per_day:
                self.store.run("UPDATE reports SET state='waiting', next_try=0 WHERE id=?", r["id"])
                return 2
            if issue is None:
                # Written down before the request leaves, so a crash in between is checked and not repeated blindly.
                self.store.run("UPDATE reports SET state='sending', attempts=attempts+1, next_try=? WHERE id=?", now + self.cfg.settle, r["id"])
                try:
                    issue = self.github.create(*compose(r))
                except Unsent:
                    self.store.run("UPDATE reports SET state='waiting' WHERE id=?", r["id"])
                    raise
            self.store.run("UPDATE reports SET state='done', issue=?, done=?, error=NULL WHERE id=?", issue, time.time(), r["id"])
            log("issue", issue, "holds report", r["id"])
            return 2                                        # GitHub asks for a pause between new issues
        except Unsent as e:
            if e.fatal:
                self.store.run("UPDATE reports SET state='failed', error=? WHERE id=?", str(e), r["id"])
                log("failed", r["id"], e)
                return 2
            why, wait = str(e), e.wait or self.delay(r["attempts"])
            self.pause = time.time() + wait                 # the trouble is GitHub's or the settings', so all reports rest
        except Unclear as e:
            why, wait = str(e), max(self.cfg.settle, self.delay(r["attempts"]))
            self.pause = time.time() + wait
        self.store.run("UPDATE reports SET next_try=?, error=? WHERE id=?", self.pause, why, r["id"])
        log("will try", r["id"], "again in", int(wait), "s:", why)
        return wait

    def delay(self, attempts):
        return min(self.cfg.backoff_max, self.cfg.backoff * 2 ** min(attempts, 20)) * random.uniform(0.8, 1.2)


# --- commands ---------------------------------------------------------------------------------------------

class Server(ThreadingHTTPServer):
    daemon_threads, request_queue_size = True, 32

    def handle_error(self, request, client_address):        # the default prints the visitor's address
        log("request ended early:", sys.exc_info()[0].__name__)


def serve(cfg):
    threading.stack_size(1024 * 1024)                       # musl gives threads very little
    store, wake, stop = Store(cfg.db, cfg.min_free), threading.Event(), threading.Event()
    server = Server(("0.0.0.0", cfg.port), handler(cfg, store, Proxies(cfg.proxy), wake))
    forwarder = Forwarder(cfg, store, wake, stop)
    forwarder.start()

    def end(*_):
        stop.set()
        wake.set()
        threading.Thread(target=server.shutdown, daemon=True).start()
    signal.signal(signal.SIGTERM, end)
    signal.signal(signal.SIGINT, end)
    log("listening on", cfg.port)
    server.serve_forever()
    forwarder.join(25)                                      # let an issue being created finish
    log("stopped")


def health(cfg):
    try:
        c = http.client.HTTPConnection("127.0.0.1", cfg.port, timeout=5)
        c.request("GET", "/healthz")
        return 0 if c.getresponse().status == 200 else 1
    except OSError:
        return 1


def main(args):
    cfg, command = Settings(), args[0] if args else ""
    if command == "serve":
        return serve(cfg)
    if command == "health":
        return health(cfg)
    when = lambda t: datetime.fromtimestamp(t, timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    store = Store(cfg.db)
    if command == "list":
        rows = store.run("SELECT * FROM reports WHERE state NOT IN ('done','discarded') ORDER BY state, created")
        for r in rows:
            print(r["id"], when(r["created"]), {"failed": "failed ", "held": "held   "}.get(r["state"], "waiting"), f"tries:{r['attempts']}", r["error"] or "")
        n = lambda *s: sum(r["state"] in s for r in rows)
        print(f"{n('held')} held, {n('waiting', 'sending')} waiting, {n('failed')} failed, {store.run('SELECT COUNT(*) n FROM reports WHERE state=?', 'done')[0]['n']} done")
        return 0
    if command in ("show", "approve", "discard", "retry") and len(args) == 2:
        rows = store.run("SELECT * FROM reports WHERE substr(id,1,?)=?", len(args[1]), args[1].lower()) if len(args[1]) >= 8 else []
        if len(rows) != 1:
            print("no such report" if not rows else "several reports begin like that; give the full id")
            return 1
        rid, state = rows[0]["id"], rows[0]["state"]
        allowed = {"approve": ("held",), "discard": ("held", "waiting", "failed"), "retry": ("failed",)}.get(command)
        if allowed and state not in allowed:
            print(f"this report is {state}; {command} works only on: {', '.join(allowed)}")
            return 1
        if command == "approve":
            store.run("UPDATE reports SET state='waiting', error=NULL, next_try=0 WHERE id=? AND state='held'", rid)
            print("approved; it becomes a public issue within a minute or so")
            return 0
        if command == "discard":                             # the id stays, so a late repeat is recognised and not stored again
            store.run("UPDATE reports SET state='discarded', text=NULL, contact=NULL, diagnostics=NULL, error=NULL WHERE id=? AND state=?", rid, state)
            left = store.run("SELECT state FROM reports WHERE id=?", rid)[0]["state"]
            print("discarded" if left == "discarded" else f"too late: it is {left} now")
            return 0 if left == "discarded" else 1
        if command == "retry":
            # 'sending' makes the service look for an existing issue first, so a retry cannot double it
            store.run("UPDATE reports SET state='sending', next_try=0, attempts=0, error=NULL WHERE id=? AND state='failed'", rid)
            print("queued; it is picked up within a minute or so")
            return 0
        for k in ("id", "state", "attempts", "error", "issue", "contact", "diagnostics", "text"):
            print(f"{k}: {rows[0][k]}")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
