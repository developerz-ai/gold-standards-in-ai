# 📦 One VPS + Docker Compose — empty server to live app

> **One box, one compose file, one deploy script, one nightly backup that restores itself.** Only the TLS proxy publishes a port. Migrate runs before the old container stops. A deploy counts when the public URL serves the new build id.

Rung 2 of the [scale ladder](../system-design/scale-ladder.md#-the-rungs). Provider, SSH users, DNS, registry → [servers-and-dns.md](servers-and-dns.md).

`As of 2026-12`. Checked: the compose file parses on Compose 2.40.3 (Ubuntu's package) and 5.8.1; the Caddyfile runs on Caddy 2.11.9; both scripts pass their success and failure paths with a stubbed `docker`, a real Caddy and a real Postgres 16. **Not run: the whole stack on a live server** — the "Done when" column is that test.

## 🧭 The path

| # | Step | Done when |
|---|---|---|
| 1 | DNS `A` record → the box, before the first start | `dig +short app.example.com` prints its IP |
| 2 | [Server, firewall, secrets](#-server-firewall-secrets) | `stat -c %a /opt/app/.env` prints `600` |
| 3 | [Compose file](#-the-compose-file) and Caddyfile in place | `IMAGE=x docker compose config -q` is silent |
| 4 | [First deploy](#-deploy) — the same command as every later one | prints `deployed=<image>` |
| 5 | [Backup](#-backup-with-a-restore-check), run once by hand | prints `backup=ok`, the dead-man service got its ping |
| 6 | Look from **another machine** | `nmap -Pn -p 22,80,443,3000,5432,6379 app.example.com`: only the first three open |
| 7 | Reboot the box once | `/readyz` answers again with nobody logged in |

The image brings four things:

| It has | Used by |
|---|---|
| `ROLE=migrate` runs migrations and exits; `ROLE=web` serves on 3000 | the `migrate` and `app` services → [deploy-contract.md](deploy-contract.md) |
| `ARG BUILD_ID`, copied to `ENV BUILD_ID` **and** `LABEL org.opencontainers.image.revision` | the deploy probe compares the two |
| `/readyz` that checks the database and sends `x-build-id: $BUILD_ID` | healthcheck and probe → [health](../stack/backend-bun-hono.md#-health-livez--readyz) |
| a bounded drain on `SIGTERM`, under 40 s | the swap → [shutdown](../stack/backend-bun-hono.md#-graceful-shutdown-on-sigterm) |

## 🔒 Server, firewall, secrets

```bash
# Ubuntu 24.04, as root; safe to run twice
apt-get update && apt-get install -y docker.io docker-compose-v2 ufw fail2ban unattended-upgrades age rclone
ufw default deny incoming && ufw allow OpenSSH && ufw allow 80/tcp && ufw allow 443 && ufw --force enable
umask 077
install -d -m 750 /opt/app /opt/app/bin /opt/app/caddy && install -d -m 755 /opt/app/db && cd /opt/app
if [ ! -e .env ]; then # Postgres reads these only on an empty volume: never regenerate them
  root_pw="$(openssl rand -hex 32)"; owner_pw="$(openssl rand -hex 32)"; web_pw="$(openssl rand -hex 32)"
  printf 'IMAGE=\nDOMAIN=app.example.com\nPOSTGRES_PASSWORD=%s\nOWNER_PASSWORD=%s\nWEB_PASSWORD=%s\n' \
    "$root_pw" "$owner_pw" "$web_pw" >.env
  printf 'DATABASE_URL=postgres://app_web:%s@db:5432/app\n' "$web_pw" >app.env
  printf 'DATABASE_URL=postgres://app_owner:%s@db:5432/app\n' "$owner_pw" >migrate.env
fi
docker login ghcr.io -u example-bot    # private image: a read-only token, typed at the prompt
```

| Rule | Because |
|---|---|
| **`ufw` does not filter ports Docker publishes** — only `caddy` has `ports:` | Docker diverts that traffic before `ufw` sees it; `5432:5432` is public behind an active firewall. Second layer: the provider's firewall, outside the box |
| Later SSH or firewall edits arm a timed revert | [dead-man switch](ops-scripts.md#-dead-man-switch-before-a-lockout-risk) |
| `.env` = what Compose fills in; `app.env` = what the app reads; `migrate.env` = the schema owner's URL, for `migrate` only; `backup.env` + root's `rclone.conf` = backup only. All root, `600` | the app holds neither the right to change the schema nor the backup credentials; a copy of each value lives in the [vault](secrets.md) |

## 🐳 The compose file

`compose.yml`, `caddy/`, `db/` and `bin/` live in the app repo under `deploy/`; copy them to `/opt/app`.

```yaml
name: app
x-common: &common
  restart: unless-stopped
  logging: { driver: json-file, options: { max-size: 10m, max-file: "3" } } # no default rotation: logs fill the disk
x-app: &app
  <<: *common
  image: ${IMAGE:?set it in .env}
  env_file: [app.env]
  init: true
  read_only: true
  tmpfs: [/tmp]
  cap_drop: [ALL]
  security_opt: ["no-new-privileges:true"]
  mem_limit: 512m
  stop_grace_period: 40s
services:
  db:
    <<: *common
    image: postgres:18.7
    command: [postgres, -c, shared_buffers=256MB, -c, max_connections=50]
    environment:
      POSTGRES_DB: app
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD:?set it in .env}
      OWNER_PASSWORD: ${OWNER_PASSWORD:?set it in .env}
      WEB_PASSWORD: ${WEB_PASSWORD:?set it in .env}
    volumes: ["pgdata-18:/var/lib/postgresql", "./db:/docker-entrypoint-initdb.d:ro"]
    healthcheck: # over TCP: first boot runs a temporary server on the socket only
      { test: [CMD, pg_isready, -h, 127.0.0.1, -U, postgres], interval: 5s, retries: 10, start_period: 30s }
    mem_limit: 1g
    stop_grace_period: 60s
  migrate:
    <<: *app
    env_file: [app.env, migrate.env] # the later file wins: this one connects as the schema owner
    environment: { ROLE: migrate }
    restart: "no"
    healthcheck: { disable: true }
    depends_on: { db: { condition: service_healthy } }
  app:
    <<: *app
    environment: { ROLE: web }
    healthcheck:
      test: [CMD, bun, -e, "fetch('http://127.0.0.1:3000/readyz', { redirect: 'manual' }).then(r => process.exit(r.status === 200 ? 0 : 1), () => process.exit(1))"]
      interval: 10s
      start_period: 30s
      start_interval: 1s
    depends_on: { db: { condition: service_healthy }, migrate: { condition: service_completed_successfully } }
  caddy:
    <<: *common
    image: caddy:2.11.9
    environment: { DOMAIN: "${DOMAIN:?set it in .env}" }
    ports: ["80:80", "443:443", "443:443/udp"]
    volumes: ["./caddy:/etc/caddy:ro", "caddy-data:/data"] # certificates: a lost volume re-orders them, 5 a week at most
    mem_limit: 256m
volumes: { pgdata-18: {}, caddy-data: {} }
```

```bash
# db/roles.sh   runs once, on an empty volume. chmod 644: Postgres reads it as its own user
psql -v ON_ERROR_STOP=1 -U postgres -d app <<'SQL'
\getenv owner_pw OWNER_PASSWORD
\getenv web_pw WEB_PASSWORD
-- not `psql -v`: an argument shows in `ps` on the host
create role app_owner login password :'owner_pw';
create role app_web login password :'web_pw';
alter database app owner to app_owner;
alter default privileges for role app_owner in schema public
  grant select, insert, update, delete on tables to app_web;
alter default privileges for role app_owner in schema public grant usage, select on sequences to app_web;
SQL
```

```caddyfile
{$DOMAIN} {
	encode zstd gzip
	reverse_proxy app:3000 {
		lb_try_duration 60s
	}
}
```

| Choice | Because |
|---|---|
| Three database roles: `postgres` for the init script and the backup, over the socket inside the container; `app_owner` migrates; `app_web` reads and writes rows | the image's own user is a **superuser**. In the web process, one SQL injection drops tables, reads files and runs programs. A table outside `public` needs its own `grant`, in its migration |
| Limits add up to 2.25 GiB, 3 GiB with Dragonfly | `migrate` runs beside the old `app`. Keep 1 GiB free for the system → a 4 GB box |
| Volume named by major, mounted at `/var/lib/postgresql` | 18+ keeps data in a per-major directory. A new major never reads the old one: dump, restore into a new volume |
| The app retries its database at boot; an uptime check runs outside the box | after a reboot Docker ignores `depends_on`. A restart policy reacts to an exit, never to `unhealthy`, so a hung app stays up |
| `lb_try_duration 60s` | Caddy holds new requests while the container is replaced. Measured with a local upstream: a 4 s gap answered `200` in 4.3 s, GET and POST; without it, `502` at once |
| Dragonfly only for a [measured need](../system-design/scale-ladder.md#-do-not-climb-until): `dragonfly --logtostderr --cache_mode=true --proactor_threads=1 --maxmemory=512mb`, `mem_limit: 768m`, no `ports:` | it refuses to start under 256 MB per thread, and it evicts: jobs belong in [Postgres](../system-design/postgres-job-queue.md). Base service → [databases](../stack/databases.md#dragonfly--cache--jobs) |

## 🚀 Deploy

`ssh app-1.example.com sudo /opt/app/bin/deploy ghcr.io/example/app:<commit-sha>`

```bash
#!/usr/bin/env bash
# bin/deploy <image>   exit 0: live · 1: failed, the image after serving= still serves (empty on a first deploy) · 2: nothing good serves
set -euo pipefail
cd /opt/app
exec 9>.deploy.lock; flock -n 9 || { echo "a deploy is already running" >&2; exit 1; }
new="${1:?usage: deploy ghcr.io/example/app:<sha>}"
[[ $new =~ ^ghcr\.io/example/app:[0-9a-f]{7,40}$ ]] || { echo "refused: $new" >&2; exit 1; }
last_good="$(sed -n 's/^IMAGE=//p' .env)"
domain="$(sed -n 's/^DOMAIN=//p' .env)"
migrate() { docker compose run --rm -T migrate; } # the old container still serves
serve() { # swap, then prove the public URL answers with this image's build id
  local want got=""
  want="$(docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$IMAGE")"
  docker compose up -d --no-deps --wait --wait-timeout 120 app caddy || return 1
  for _ in {1..30}; do # status and build id: a 503 or a redirect carries the right id too
    if got="$(curl -sS -m 5 -o /dev/null -w '%{http_code} %header{x-build-id}' "https://$domain/readyz")" &&
      [[ -n $want && $got == "200 $want" ]]; then return 0; fi
    sleep 2
  done
  echo "probe: want=$want got=$got" >&2; return 1
}
export IMAGE="$new" # the shell wins over .env, which keeps the last good image
{ docker compose pull --quiet app && migrate; } ||
  { echo "failed=$new before the swap; serving=$last_good" >&2; exit 1; }
if serve; then
  sed -i "s|^IMAGE=.*|IMAGE=$new|" .env; echo "deployed=$new"
  docker image prune -af --filter until=336h >/dev/null || echo "prune failed: watch the disk" >&2
  exit 0
fi
docker compose logs --tail 50 app >&2
[[ -n $last_good ]] || exit 2
export IMAGE="$last_good"
if migrate && serve; then echo "failed=$new serving=$last_good" >&2; exit 1; fi
echo "failed=$new and $last_good does not serve either" >&2; exit 2
```

| Rule | Because |
|---|---|
| **Never ship a new image with a bare `docker compose up -d`** | Compose replaces containers first and runs `migrate` second (read in the source of 2.40.3 and 5.8.1). A failed migration then leaves nothing serving |
| `run migrate`, then `up --no-deps` | the old container serves during the migration, and `up` does not run it twice |
| Going back runs the older image's `migrate` too | it may refuse a destructive change → [rollback](deploy-contract.md#-rollback). Going back restores service; the repair still [ships forward](../workflow/data-risk-ladder.md#-fix-forward-never-revert) |
| A release that drops or rewrites data | run `bin/backup` first and climb the [data-risk ladder](../workflow/data-risk-ladder.md) |
| CI deploys with a key that can run one command, as a user whose only `sudo` right is that script: `deploy ALL=(root) NOPASSWD: /opt/app/bin/deploy` | `command="sudo /opt/app/bin/deploy $SSH_ORIGINAL_COMMAND",restrict` in its `authorized_keys`; the script refuses any other image. With this key CI sends **only the image**: `ssh app-1.example.com ghcr.io/example/app:<commit-sha>` |

## 🗄️ Backup with a restore check

```bash
#!/usr/bin/env bash
# bin/backup   dump, restore, compare, encrypt, ship, read back, ping
# /etc/cron.d/app:  15 3 * * * root /opt/app/bin/backup 2>&1 | logger -t app-backup
set -euo pipefail
umask 077
cd /opt/app
. ./backup.env # REMOTE, AGE_RECIPIENT, HEARTBEAT_URL, CHECK_SQL='select count(*) from <insert-only table>'
# that table holds a row from day one (the migrations ledger; later, your busiest one): 0 rows fails the check
exec 9>.backup.lock; flock -n 9 || { echo "a backup is already running" >&2; exit 1; } # both use restore_check
object="$REMOTE/$(date -u +%Y-%m-%dT%H%MZ).dump.age"
sql() { docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U postgres -d "$1" -Atqc "$2"; }
rm -rf .backup.?????? # a killed run's leftovers go before the disk is measured, or no retry ever fits
sql postgres "drop database if exists restore_check"
size="$(sql postgres "select pg_database_size('app')")"
free="$(df -B1 --output=avail /opt/app /var/lib/docker | tail -n +2 | sort -n | head -n 1)"
(( free > 3 * size + 2147483648 )) || # dump + encrypted dump + restored copy, on the disk the live database writes to
  { echo "refused: $free bytes free, a restore check needs 3 x $size + 2 GiB" >&2; exit 1; }
work="$(mktemp -d /opt/app/.backup.XXXXXX)"
trap 'rm -rf "$work"; sql postgres "drop database if exists restore_check"' EXIT
before="$(sql app "$CHECK_SQL")"
docker compose exec -T db pg_dump -U postgres -d app --format=custom >"$work/dump"
after="$(sql app "$CHECK_SQL")"
sql postgres "create database restore_check template template0"
docker compose exec -T db pg_restore -U postgres -d restore_check --exit-on-error <"$work/dump"
restored="$(sql restore_check "$CHECK_SQL")"
(( restored > 0 && before <= restored && restored <= after )) ||
  { echo "restore check: before=$before restored=$restored after=$after" >&2; exit 1; }
age -r "$AGE_RECIPIENT" -o "$work/dump.age" "$work/dump"
rclone copyto "$work/dump.age" "$object"
[[ "$(rclone cat "$object" | sha256sum)" == "$(sha256sum <"$work/dump.age")" ]] ||
  { echo "read back differs: $object" >&2; exit 1; }
curl -fsS -m 10 --retry 3 -o /dev/null "$HEARTBEAT_URL"
echo "backup=ok rows=$restored object=$object"
```

| Rule | Because |
|---|---|
| The dead-man service alerts when the ping is **missing** for 26 h | a job that never ran reports no failure → [scheduled jobs](alerting.md#-scheduled-jobs-and-backups) |
| `age` private key in the vault, never on the box; the bucket itself locks objects and expires them after 30 days | a stolen box can neither read nor erase old backups |
| Weekly, on another machine: `rclone cat "$REMOTE/<file>" \| age -d -i backup.key \| pg_restore --exit-on-error --no-owner --no-acl -d "$SCRATCH_URL"` | the only proof that the key and the off-box copy work. That server has no `app_owner` or `app_web`, so ownership is left out |
| Refused for disk → a bigger disk, or restore on the other machine every night instead of here | a full disk stops the live database, which is worse than a missed check |
| Uploaded files go to [object storage](../stack/databases.md#r2-for-blobs), never a volume | this script backs up Postgres only |
| Box lost: steps 1–3, `IMAGE=x docker compose up -d --wait db`, restore into `app`, then `bin/deploy` | up to 24 h of data is lost. Not acceptable → managed Postgres or WAL archiving |

## 🪜 When to move on

| Measured signal | Move |
|---|---|
| Memory or CPU full, nothing else wrong | a bigger VPS |
| Postgres above 50% CPU or 75% IO, sustained | Postgres on its own box; only `DATABASE_URL` changes; the data climbs the [data-risk ladder](../workflow/data-risk-ladder.md) |
| The deploy gap costs money, one dead box is not acceptable, or ~3 nodes of real load | [k3s + ArgoCD](kubernetes-gitops.md): same image, same `ROLE=migrate`, same probe. All triggers → [do not climb until](../system-design/scale-ladder.md#-do-not-climb-until) |

---

**Related:** [deploy-contract](deploy-contract.md) — migrate order, skew window · [secrets](secrets.md) · [ops-scripts](ops-scripts.md) · [alerting](alerting.md) · [observability](observability.md) — error tracking from day one · [databases](../stack/databases.md)
