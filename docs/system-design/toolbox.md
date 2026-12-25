# 🧰 Toolbox — the tools we reach for, and the one rule for each

> One table per family: tool · job · the rule that makes it pay off · as-of. Where a doc already owns the tool, the row links it instead of restating it.

Counts are projects under one workspace that carry the tool's config, measured `As of 2026-12`. The default app stack (Bun, Hono, SolidJS, Postgres, Dragonfly, k3s, ArgoCD) lives in [../architecture/tech-stack.md](../architecture/tech-stack.md) — this page is the tools *around* it.

## 📌 Toolchain pinning

| Tool | Job | Rule | As of |
|---|---|---|---|
| `mise` | one file pins every runtime and CLI a checkout needs (23 projects) | **Exact version, never `"latest"`** — with an older copy installed, `latest` resolves to it and installs nothing. Keep the pin equal to the `engines` floor; `bin/setup` refuses a box below it, never upgrades silently | 2026-12 |
| `ccache` / `sccache` | compiler cache for C / C++ / Rust | The build CLI drives the compiler through it — wrap the existing cache, never write one | 2026-12 |
| Runtime natives (`Bun.SQL`, `Bun.redis`, `Bun.s3`, bundler, test runner) | Postgres, Redis, S3, bundling, tests with no package | **Wrap, don't add** — one framework kept ~40 dependencies out of its lockfile this way. Add a package only for what the runtime cannot do | 2026-12 |
| Pinned CI tools | `gitleaks`, `promtool`, `kustomize`, `kubeconform` at a fixed version or image digest | Download by version, **verify the published checksum** (`sha256sum -c`), cache keyed on the version — never `curl \| bash`. The CI pin and the local pin are one number; a test asserts they match | 2026-12 |

```toml
# mise.toml — exact, with the reason beside it
[tools]
bun = "1.4.4"   # == package.json engines.bun floor; "latest" would resolve to whatever is installed
```

## 🪝 Git hooks & CI hygiene

| Tool | Job | Rule | As of |
|---|---|---|---|
| `lefthook` | pre-commit / pre-push runner (11 projects) | **Pre-commit = staged files only, seconds. Pre-push = `parallel: true`** — the push waits for the slowest leg, not the sum. A comment above each command names the CI red it prevents | 2026-12 |
| Plain `.githooks/` + `core.hooksPath` | hook with zero dependencies | `bin/setup` activates it; a test fails a clone where it is not active | 2026-12 |
| `actionlint` | lints GitHub Actions workflows (23 projects) | Run in the hook *and* CI — a broken workflow is red only after the push otherwise | 2026-12 |
| `zizmor` | security audit of workflows — injection, over-broad `permissions`, unpinned actions (9 projects) | Pin actions by SHA; least `permissions:` per job | 2026-12 |
| Biome · knip · Blacksmith runners | lint/format, dead code, fast CI | → [../developer-experience/linting-ci.md](../developer-experience/linting-ci.md) | 2026-12 |
| Change detection, build caches | skip work nothing changed | → [../developer-experience/smart-builds.md](../developer-experience/smart-builds.md) | 2026-12 |

```yaml
# lefthook.yml — the push asks what CI would ask, in parallel
pre-commit:
  commands:
    lint: { run: "biome check --staged", stage_fixed: true, skip: [merge, rebase] }
# Each leg below once went red in CI after the push — say which, so nobody deletes it.
pre-push:
  parallel: true
  commands:
    lint:      { run: "biome check {push_files}" }
    typecheck: { run: "bun run typecheck" }
    changelog: { run: "bun run changelog-check" }
```

A local gate that skips on a missing tool **prints `SKIP <gate>`** and continues; CI is the hard enforcement. Silent skip is a lie.

## 🧪 Testing & verification

| Tool | Job | Rule | As of |
|---|---|---|---|
| `fast-check` (TS) · `proptest` (Rust) | property-based tests | Use for **invariants** (round-trip, idempotence, ordering, conservation of money), not for examples. Commit the failing seed as a regression case | 2026-12 |
| `loom` (Rust) | exhaustive model check of a concurrent primitive's interleavings | Model the small core — submit / steal / shutdown with ~4 workers — and assert no deadlock, no lost wakeup. Not for whole services | 2026-12 |
| ThreadSanitizer (TSan) | data-race detector | **Nightly lane over every `concurrency`-labelled suite**, not every PR (slow). A test that fails only under TSan with a timeout wants a fake clock, not a bigger wait | 2026-12 |
| PGlite | Postgres in-process (WASM) | The unit tier and `dev` default **when `DATABASE_URL` is unset** — `bun test` on a laptop with nothing installed. Integration still hits a real server | 2026-12 |
| `docker compose up -d --wait` | test datastores | `--wait` blocks on healthchecks — **never write a readiness loop**. CI runs the same two lines as the laptop | 2026-12 |
| tmpfs datastores, durability off | fast, stateless test servers | Data dir on tmpfs; `fsync`, `synchronous_commit`, `full_page_writes` off; Redis no RDB/AOF; host ports off the defaults so a second stack coexists | 2026-12 |

```yaml
# docker-compose.test.yml — RAM, no durability, silent
services:
  postgres:
    image: postgres:17
    tmpfs: [/var/lib/postgresql/data]
    environment:
      # test-only credentials; loopback port only
      # client: TEST_DATABASE_URL=postgres://test:test@127.0.0.1:15432/test
      POSTGRES_USER: test
      POSTGRES_PASSWORD: test   # without it the official image exits on a fresh data dir
      POSTGRES_DB: test
      POSTGRES_INITDB_ARGS: >-
        --no-sync -c fsync=off -c synchronous_commit=off -c full_page_writes=off
        -c jit=off -c autovacuum=off -c max_connections=400
    ports: ["127.0.0.1:15432:5432"]
    logging: { driver: none }
    # TCP, not the socket: the entrypoint's temporary init server listens on the socket only
    healthcheck: { test: ["CMD", "pg_isready", "-h", "127.0.0.1", "-U", "test", "-d", "test"], interval: 1s, retries: 30 }
```

| Setting | Why, measured |
|---|---|
| `jit=off` | JIT compiles plans a 1 ms query never earns back |
| `autovacuum=off` | an autoanalyze racing a suite's own `analyze` changes the plan under its assertion |
| `max_connections=400` | stock 100 ran out under 12 parallel test processes |

Pyramid, timers, concurrency gating → [../architecture/testing.md](../architecture/testing.md).

## ⚡ Performance

| Tool | Job | Rule | As of |
|---|---|---|---|
| `valgrind --tool=cachegrind` | instruction counts | **The PR gate** — counts are deterministic on shared runners; gate ±3% on affected benches only | 2026-12 |
| Deterministic counters | bytes/node, allocations, peak RSS under a fixed seed | PR gate ±2% | 2026-12 |
| `hyperfine` | wall-clock repetitions | **Advisory only** — nightly trend, alert at ±10%, never a PR gate (runner noise) | 2026-12 |
| `heaptrack` | allocation and RSS profile | On demand (`bin/dev profile <bench>`), not in CI | 2026-12 |
| `perf record` + flamegraph | CPU profile | On demand; optimize only a measured hotspot | 2026-12 |

Baselines live in `bench/baselines/*.json`; a baseline changes only in a PR that says why.

## 📨 Data & messaging

| Tool | Job | Rule | As of |
|---|---|---|---|
| Postgres · Dragonfly · R2 | system of record, cache/jobs, blobs | → [../stack/databases.md](../stack/databases.md) | 2026-12 |
| Postgres as a queue | jobs without another server | → [postgres-job-queue.md](postgres-job-queue.md) | 2026-12 |
| NATS JetStream | realtime channels; competing-consumer work queue | **Ack after the result commits**, never on receipt — an unacked message is redelivered and idempotent writes absorb the repeat. Unset `NATS_URL` = in-process bus | 2026-12 |
| DuckDB | analytical queries over big data on one box | One memory cap per process + spill dir on NVMe; partition across workers only when one box is measured short → [scale-ladder.md](scale-ladder.md) | 2026-12 |
| `better_structure_sql` (Rails gem) | deterministic `structure.sql`, optional multi-file (~500-line files) | Same bytes on every machine, no `pg_dump` binary — schema diffs show only real changes, far fewer merge conflicts | 2026-12 |

**An unset variable means the embedded default**: no `DATABASE_URL` → PGlite, no `NATS_URL` → in-process fan-out, no `REDIS_URL` → shared tier absent (not broken). Delivery guarantees → [outbox-and-delivery.md](outbox-and-delivery.md).

## 🔭 Observability

| Tool | Job | Rule | As of |
|---|---|---|---|
| Sentry | errors as an agent work-queue | → [../infrastructure/observability.md](../infrastructure/observability.md) | 2026-12 |
| Prometheus | metrics | Serve `/metrics` on a **separate port** — an ingress routing `/` would make it public on the app port | 2026-12 |
| `promtool check rules` + `promtool test rules` | alert rules are code | **Every rule file has a unit-test file**; a rule nobody fed synthetic series to has never fired | 2026-12 |
| Loki (+ ruler) | logs, log-based alerts | Log alert rules get a test harness too, in CI | 2026-12 |
| Tempo + OTLP | traces | OTLP **HTTP/JSON** (`:4318`) over `fetch` needs no SDK; send span batches **sequentially** — a reordered batch lands a parent after its child and breaks the trace | 2026-12 |

Prometheus text format and OTLP/JSON are small enough to hand-write — one framework did both instead of taking an SDK dependency.

## 🏗️ Infra config gates

| Tool | Job | Rule | As of |
|---|---|---|---|
| `kustomize build` | render manifests | **Render every deploy root in CI** — every ArgoCD `path:` plus unreferenced kustomizations; a ghost Argo path fails the gate | 2026-12 |
| `kubeconform -strict` | schema-validate manifests | Run over every **rendered** kustomization and Helm chart — render proves a stack builds, this proves what it builds is valid | 2026-12 |
| `trivy config` | IaC misconfig scan | HIGH + CRITICAL against a **path-scoped** ignore baseline (`.trivyignore.yaml`); a new finding is red, old ones are listed, not blanket-ignored | 2026-12 |
| `shellcheck` · `bats` | shell lint, shell tests | Every `bin/` script is linted; logic in shell gets a bats test | 2026-12 |
| k3s · ArgoCD | cluster, GitOps | → [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md) | 2026-12 |

The local `bin/check --changed` runs only the gates a changed path can affect; CI runs all of them.

## 🔐 Security & supply chain

| Tool | Job | Rule | As of |
|---|---|---|---|
| `gitleaks` | secret scan over history (12 projects) | Image pinned by digest, `--redact`. **A real hit is cut from branch history and rotated, never allowlisted** → [../infrastructure/secrets.md](../infrastructure/secrets.md) | 2026-12 |
| npm trusted publishing (OIDC) | publish with a provenance attestation | No `NPM_TOKEN` except the one-time bootstrap of a never-published package; `id-token: write` on the `publish` job only. A local `npm publish` ships **no provenance**. Pin npm — 11.6.x regressed provenance (`Cannot find module 'sigstore'`); 11.5.2 works | 2026-12 |
| Dependency cool-down | routine updates wait, CVE fixes ship now | → [../developer-experience/dependency-updates.md](../developer-experience/dependency-updates.md) | 2026-12 |
| `ulsp` | code graph for agents | Nothing to install: the `.mcp.json` entry fetches it where it is missing → [../developer-experience/ulsp.md](../developer-experience/ulsp.md) | 2026-12 |

## 🌐 Backups & networking

| Tool | Job | Rule | As of |
|---|---|---|---|
| `restic` | volume / file backups to object storage | **A backup job that "succeeded" is not a backup** — compare the snapshot inventory to the required volume set; alert on a missing volume, not only on a failed job | 2026-12 |
| Cloudflare Tunnel | the only HTTPS ingress | **Zero public ports on the origin** — the tunnel dials out; nothing listens on the internet | 2026-12 |
| Headscale (WireGuard mesh) + bastion | server-to-server traffic, SSH | The bastion is the sole public entry; SSH via `ProxyJump` → [../infrastructure/servers-and-dns.md](../infrastructure/servers-and-dns.md) | 2026-12 |

## 🚫 What an agent gets wrong

| Wrong | Right |
|---|---|
| `bun = "latest"` in `mise.toml` | exact version equal to the `engines` floor |
| Wall-clock benchmark as a PR gate | instruction counts gate; wall-clock is a nightly trend |
| `until pg_isready; do sleep 1; done` in CI | `docker compose up -d --wait` |
| Test Postgres on a volume with `fsync` on | tmpfs, durability off, host port off the default |
| Ack a work-queue message on receipt | ack after the result commits; writes idempotent |
| Alert rules shipped with no `promtool test rules` file | one test file per rule file, in CI |
| `kustomize build` only the root you touched | render every deploy root |
| Adding a gitleaks allowlist entry for a real key | rewrite branch history, rotate the key |
| `npm publish` from a laptop with `NPM_TOKEN` | OIDC trusted publishing from CI, provenance attached |
| An OpenTelemetry SDK + gRPC for one exporter | OTLP HTTP/JSON over `fetch`, batches sequential |
| A package for Postgres / Redis / S3 on Bun | `Bun.SQL`, `Bun.redis`, `Bun.s3` |
| A hook that silently skips when a tool is missing | print `SKIP <gate>`; CI enforces |
| "Backup job green" as proof of recovery | snapshot inventory vs required volume set |

## 🔗 Related

[../architecture/tech-stack.md](../architecture/tech-stack.md) — the default stack · [../developer-experience/linting-ci.md](../developer-experience/linting-ci.md) · [../developer-experience/smart-builds.md](../developer-experience/smart-builds.md) · [../architecture/testing.md](../architecture/testing.md) · [../stack/databases.md](../stack/databases.md) · [../infrastructure/observability.md](../infrastructure/observability.md) · [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md) · [../infrastructure/secrets.md](../infrastructure/secrets.md) · [scale-ladder.md](scale-ladder.md) · [outbox-and-delivery.md](outbox-and-delivery.md) · [algorithms-and-data-structures.md](algorithms-and-data-structures.md)
