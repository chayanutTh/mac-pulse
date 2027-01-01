# Report relay

Receives problem reports from Mac Pulse, stores them, and then turns each one into a GitHub issue.

- A report is on disk (SQLite, flushed) before the app is told "received". If the disk is full or read-only the app is told it was not.
- A background loop creates the issues. It waits and retries while GitHub is down or limiting, and carries on after a restart.
- Before repeating an attempt whose outcome is unknown, it looks through the repository's issues for that report's hidden id, so one report does not become two issues.
- Issues are public. The contact is never put in one; the issue shows a short report reference, and `show <reference>` on the server finds the contact.
- A report that seems to contain an email address, phone number, password, key or user folder is **held** for review instead of posted. This is pattern matching: it holds some harmless reports and can miss private details written in an unusual way.
- Limits by default: per address 20 requests a minute, 3 new reports an hour and 6 a day; for everyone together 100 new reports a day and 20 new issues a day. Further reports wait for the next day.
- User text sits inside a code block longer than any backticks in it, so mentions, links, images and HTML stay plain text.
- Report text, contact and diagnostics are deleted `KEEP_DAYS` (30) days after the issue exists. Reports without an issue are kept until you approve or discard them, or GitHub accepts them.
- Visitor addresses are used for rate limiting in memory only, never stored or logged. Caddy has its own logs: leave access logging off for this site, or they will hold addresses.

One Python file, standard library only. Limits: 96 MB memory, a quarter of a CPU, no published port, not root, read-only file system.

## GitHub permission

A **fine-grained personal access token** limited to **only the repository the issues go to**, with one permission: **Issues: Read and write**.
(GitHub adds "Metadata: Read" by itself.) Give it an expiry date and note when to renew; if it expires, reports are stored and wait.

## Deploy

On the server, in a copy of this folder:

```sh
docker network ls                                  # 1. find the network the Caddy container is on, and its name
cp .env.example .env                               # 2. set REPORT_HOST and GITHUB_REPO, and the two from step 1
touch secrets/github_token
sudo chown 10001 secrets/github_token && sudo chmod 400 secrets/github_token
sudo nano secrets/github_token                     # 3. paste the token, nothing else
docker compose up -d --build                       # 4. start
docker compose ps                                  #    should say (healthy) within a minute
docker compose logs relay                          #    should say "forwarding to GitHub is on"
```

5. Point the DNS record of `reports.example.com` at the server.
6. Back up the Caddyfile, add the block from `Caddyfile.example`, then check and reload inside the Caddy container:
   `caddy validate --config /etc/caddy/Caddyfile && caddy reload --config /etc/caddy/Caddyfile`
7. `curl https://reports.example.com/healthz` should answer `{"ok": true}`.
8. Build the app with Send switched on: `REPORT_LIVE=yes ./build.sh`. Send one test report and check its issue.

## Day to day

```sh
docker compose exec relay python /app/relay.py list          # held, waiting and failed reports, with the reason
docker compose exec relay python /app/relay.py show <id>     # one report in full, contact included
docker compose exec relay python /app/relay.py approve <id>  # post a held report publicly
docker compose exec relay python /app/relay.py discard <id>  # delete its text and contact; no issue is made
docker compose exec relay python /app/relay.py retry <id>    # queue a failed one again
docker compose restart relay                                 # try waiting reports now, for example after renewing the token
```

Nothing announces a held report, so run `list` now and then. `<id>` may be the short reference.

"Failed" means GitHub refused the content for good. Everything else keeps waiting and is retried at least every six hours.

Backup (the copy contains people's reports):

```sh
docker compose exec relay python -c "import sqlite3; sqlite3.connect('/data/reports.db').execute(\"VACUUM INTO '/data/backup.db'\")"
docker compose cp relay:/data/backup.db ./reports-backup.db && docker compose exec relay rm /data/backup.db
```

## Roll back

- **Stop receiving at once:** remove the block from the Caddyfile and reload Caddy. Apps then say the report was not sent and keep the text.
- **Return to an earlier version:** before updating, note the current `RELAY_VERSION` in `.env` and give the new build the next number. To go back, set the old number and run `docker compose up -d --no-build`.
- **Remove it:** `docker compose down`. Stored reports stay in the volume. `docker compose down -v` deletes them as well, so run `list` first.

## Settings

All are explained in `.env.example`. Less usual ones, with their defaults: `BACKOFF_SECONDS` 30, `BACKOFF_MAX_SECONDS` 21600, `SETTLE_SECONDS` 60 (wait before checking whether an unclear attempt worked), `GITHUB_API`.

## Test

`python3 tests/run.py` needs Docker. It runs the service in containers against a mock GitHub and never contacts the real one.
