# 🏃 DX Scripts

Every project exposes the same handful of commands. The agent (and any human) learns one repo and knows them all. Great DX = great agents.

## The core trio
| Command | Does | Run |
|---|---|---|
| `bin/setup` | prerequisites → `bun install` → `.env` → boot Docker services → migrate | once, after clone |
| `bin/dev` | bring up the full local stack with hot reload | every session |
| `bin/check` | lint + typecheck + unit and integration tests (the CI gate, locally) | before push; [scoped checks](inner-loop.md) before that |

Plus: `bin/fmt` (auto-format), `bun run db:migrate`, `bun run db:seed`, `bun run test:integration`.

## `bin/setup` — fresh clone to running
```bash
#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"

ok(){ echo -e "\033[0;32m✔\033[0m  $*"; }

echo "▸ Checking prerequisites"
command -v bun    >/dev/null || { echo "bun not found"; exit 1; }
command -v docker >/dev/null || { echo "docker not found"; exit 1; }
ok "bun $(bun --version), docker present"

echo "▸ Installing deps"; bun install; ok "deps installed"

echo "▸ Env"
[ -f .env.development.local ] || cat > .env.development.local <<'EOF'
# Per-box overrides + secrets — GITIGNORED, wins over .env.development
EOF

echo "▸ Starting data stores"
docker compose -f docker/docker-compose.yml up -d
ok "Postgres/Yugabyte + Dragonfly up"

echo "▸ Waiting for DB, then migrating"
until docker compose -f docker/docker-compose.yml exec -T db pg_isready >/dev/null 2>&1; do sleep 2; done
bun --filter @product/db db:migrate
ok "Setup complete. Next: bin/dev"
```

## 🔌 Ports on a shared box — resolve once, persist to `.env`
**Rule: `bin/setup` picks a free host port once and writes it to `.env`; compose, `bin/dev`, the tests and the gate all read that one value.** On a dev box running several stacks, the default port (`5434`) is often held by someone else's database. Probing in each consumer lets them disagree: compose publishes one port, the tests connect to the default, and the gate passes or fails against a foreign database.

| Rule | Fails when |
|---|---|
| Our own running service keeps its published port (`docker compose port <svc> 5432`, or match compose's project + service labels) | setup "moves" a port our stack already holds |
| Probe by **binding** the wildcard address Docker publishes (`0.0.0.0` and `::`), not a loopback connect alone | a listener on another interface is missed, `compose up` fails |
| Occupied → scan upward; an unexpected probe error **aborts**, never counts as free | a permission error picks a port that later fails |
| Validate the number (1–65535, no leading zero) before writing it | a hand-edited `.env` value poisons every consumer |
| Write `.env` **atomically**: read it whole, write a temp file with the same mode, `mv`; refuse a symlinked `.env` | a failed read truncates the file |
| Every consumer loads `.env` — compose's `${TARGET_DB_PORT}`, `bin/dev`, the test fixtures, the gate | one consumer still hardcodes the default |
| Never stop or reconfigure the foreign listener | setup kills another stack's database |
| Regression tests: port occupied, port free, every consumer resolves the same value | the next refactor reintroduces the split |

```bash
# bin/lib/port.sh — sourced by bin/setup and bin/dev
reserve_ports() {
  local port="${TARGET_DB_PORT:-5434}"
  if our_service_running target-db; then
    port="$(published_port target-db 5432)" || return 1
  else
    port_probe "$port"; case $? in           # 0 free · 1 occupied · anything else: probe failed
      0) ;;
      1) port="$(find_free_port "$((port + 1))")" || return 1 ;;
      *) echo "port probe failed: $port" >&2; return 1 ;;   # abort before .env is written
    esac
  fi
  write_env_atomic TARGET_DB_PORT "$port" || return 1
  export TARGET_DB_PORT="$port"
}
```

## `bin/dev` — boot what you're working on
```bash
#!/usr/bin/env bash
set -euo pipefail; cd "$(dirname "$0")/.."
target="${1:-all}"
case "$target" in
  web)     exec bun run --filter @product/web dev ;;
  api)     exec bun run --filter @product/api dev ;;
  all)     trap 'kill $(jobs -p) 2>/dev/null' EXIT
           bun run --filter @product/api dev &
           bun run --filter @product/web dev &
           wait ;;
  *) echo "usage: bin/dev [web|api|all]"; exit 2 ;;
esac
```

## `bin/check` — the gate
```bash
#!/usr/bin/env bash
set -euo pipefail; cd "$(dirname "$0")/.."
bun run lint
bun run typecheck
bun run test
bun run test:integration    # brings up the test stack itself → ../architecture/testing.md
bun scripts/i18n-check.ts   # catalog parity → ../frontend-craft/i18n.md
```
Wire the same commands into [CI](linting-ci.md) so local and CI agree; `CLAUDE.md` says "run `bin/check` before every push" → [permissions](../writing-for-agents/permissions.md).

## Alternative runner: justfile
For smaller repos a `justfile` works well:
```just
default: @just --list
setup:     bun install
dev:       bun run dev
verify:    bun run lint && bun run typecheck && bun run test
fix:       bun run lint:fix
```

## Committed defaults = zero-config boot
Commit non-secret defaults so `bun run dev` works with no manual setup:
- `.env.development` — non-secret local defaults (committed)
- `.env.development.local` — per-box secrets/overrides (gitignored, wins)
- `biome.json`, `drizzle.config.ts`, `tailwind.config.js`, `docker/docker-compose.yml`

## Scripts are Bun TypeScript, not bash
`bin/*` entrypoints are tiny shell shims, but the real automation lives in **Bun TS** under `scripts/`. TypeScript means types, `bun test`, and no fragile string-munging — and it's the same language as the rest of the stack.

```
scripts/
├── <resource>/<verb>.ts     # one verb per file: servers/list.ts, dns/upsert.ts, mail/create.ts
├── lib/                      # reusable modules — the shared brain (≤200 LOC, pure where possible)
│   ├── args.ts              # flag parsing
│   ├── cmd.ts               # run / runOrThrow subprocess helpers
│   ├── log.ts               # leveled logging
│   ├── <provider>/client.ts # ALL HTTP for a provider goes through one client
│   └── ssh/{exec,scp}.ts    # ALL SSH goes through here (ProxyJump-aware)
└── help.ts                  # prints the full catalog
```

Run them directly: `bun scripts/dns/upsert.ts example.com A @ 1.2.3.4`.

### Rules for `scripts/`
- **One verb per file.** `scripts/<resource>/<verb>.ts`.
- **`scripts/lib/**/*.ts` is reusable code** — SRP modules, ≤200 LOC, pure where possible. Don't duplicate logic across scripts; lift it to `lib/`.
- **No inline HTTP** — every external API call goes through `lib/<provider>/client.ts`.
- **No inline SSH / no inline bash / no hand-parsed YAML** — wrap each in a `lib/` helper with one well-tested implementation.
- **Typecheck the scripts too:** `tsc -p scripts/tsconfig.json` in `bin/check`.
- **`lib/` is unit-tested** — pure helpers are the easiest, highest-value tests in the repo → [../architecture/testing.md](../architecture/testing.md).

## A `./tmp/` scratch dir
Give the agent a gitignored `./tmp/` for intermediate work — generated keys, scratch scripts, downloaded artifacts, command output it wants to re-read, a place to stage files before moving them. It keeps junk out of the source tree and out of commits.
```gitignore
# .gitignore
/tmp/
```
- One per repo (and the agent's own session scratch dir for truly throwaway files).
- Anything that should persist graduates out of `tmp/` into a real path; everything else is safe to wipe.
- Never put secrets meant for commit here; `tmp/` is disposable by definition.

## Rules
- **Wrap every external system** (hosting, CI, DNS, DB, monitoring) in a script the agent can run — this is how it works end-to-end ([philosophy #2](../00-philosophy.md)).
- **Read-only where it counts** — DB scripts use a read-only role.
- **Full permissions** so the agent runs `scripts/*` and `bin/*` without prompts → [permissions](../writing-for-agents/permissions.md).
