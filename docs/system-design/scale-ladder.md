# 🪜 Scale Ladder — one box to distributed, app code unchanged

> Climbing a rung is a driver swap, an env var and someone else's infrastructure — never a rewrite. Each rung carries a measurable trigger; do not climb before it fires.

As of 2026-12. When to defer capacity at all → [../architecture/data-and-scale.md](../architecture/data-and-scale.md#shape-vs-capacity). What breaks when one process becomes N → [replicas-and-singletons.md](replicas-and-singletons.md). Cluster mechanics → [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md).

## 📏 The rules

| Rule | Fails when |
|---|---|
| The app code is identical on every rung | climbing needs a PR to a handler, a query or a job |
| An unset env var means the embedded default — **absent, not broken** | a missing `NATS_URL` crashes the boot instead of selecting the in-process bus |
| One image; `ROLE` picks the process | a role has its own Dockerfile or dependency set |
| No role holds durable state | a pod restart loses a job, a session or an upload |
| Every driver passes one conformance suite — the embedded dev engine included | the memory driver accepts a duplicate key the real one refuses |
| Each rung's claims are labelled measured-at-N or reasoned | a capacity number has no run behind it |
| Climb on a measured trigger, never on a forecast | "we'll need Kubernetes eventually" |
| A rung you cannot observe is a rung you cannot operate | rung 3 ships before metrics; "one of eleven pods is slow and nothing says which" |

## 🔀 May change / never changes

| May change on the way up | Never changes |
|---|---|
| `DATABASE_URL`, `REDIS_URL`, `NATS_URL`, `S3_ENDPOINT`, `REPLICATION_*` | any file of app code — handlers, entities, jobs, routes |
| `ROLE` — which process this container is | the primitives, their shapes, their authz |
| driver constructors at boot (one `runtime.ts`) | call sites: `db()`, `ctx.jobs.enqueue()`, `query()`, `live()` |
| replica counts, node counts, autoscaler targets | the API contract, the typed client, the tool schemas → [../architecture/api-contracts.md](../architecture/api-contracts.md) |
| declarative app config (cache tiers, queue names) | migrations already applied |

The left column is read at boot only. A driver chosen in a request path is a driver that can differ between two replicas.

## 🌱 Unset means embedded

| Env var | Set | Unset |
|---|---|---|
| `DATABASE_URL` | real Postgres | embedded Postgres (PGlite) in a local dir |
| `NATS_URL` | NATS fan-out + JetStream KV presence | in-process bus — correct only while every publisher and subscriber shares one process |
| `REDIS_URL` | shared cache tier + cross-replica invalidation | in-process tiers only; shared tier absent |
| `S3_ENDPOINT` | object store | local directory driver |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | OTLP export | no-op exporter |

```ts
// boot only — never in a request path
export const transport = env.NATS_URL ? natsTransport(env.NATS_URL) : inProcessTransport();
export const storage   = env.S3_ENDPOINT ? s3Driver(env) : localDriver(".data/files");
```

- **The default is a real implementation, not a stub.** It passes the same conformance suite as the remote driver.
- **A declared tier the environment cannot supply refuses the boot.** Config asks for `shared` cache and `REDIS_URL` is unset → exit with a typed error, never a silent in-process fallback.
- **Config keys accepted and ignored are a gate, not a habit.** A CI script that refuses any config leaf with no reader in source. One framework shipped twelve dead keys before the gate existed → [declared, never wired](../writing-for-agents/guards-and-gotchas.md#-declared-never-wired--refuse-a-config-key-with-no-reader).
- Dev engine ≠ prod engine traps → [../architecture/data-and-scale.md](../architecture/data-and-scale.md#-your-dev-engine-is-not-your-prod-engine).

## 🧪 One conformance suite per seam

```ts
// the same contract, every driver — memory, embedded, real server, third-party
for (const [name, make] of [["memory", memoryDriver], ["embedded", pgliteDriver], ["server", pgDriver]] as const) {
  describe(name, () => entityDriverConformance(make));
}
```

| Pinned by the suite | Why |
|---|---|
| a patch property present as `undefined` is absent; only `null` clears | the memory driver otherwise "clears" what Postgres keeps |
| duplicate primary key and duplicate unique refused by every driver | a laptop-green insert fails in prod |
| storage: list order, missing-key error, overwrite semantics | local dir and S3 disagree by default |

A driver swap is a rung climb. Re-run the whole gate, never only the call you touched — **a live test that exercises only the surface you changed is a false pass.**

## 🧩 One image, `ROLE` picks the process

```bash
docker build -t app .        # once
ROLE=web        app          # SSR + RPC over HTTP
ROLE=realtime   app          # websockets, live queries, fan-out
ROLE=worker     app          # jobs
ROLE=scheduler  app          # cron → enqueue only
ROLE=replicator app          # logical replication → change feed
ROLE=migrate    app          # pre-deploy, run once, exits
```

| Role | Replicas | Holds | Lost replica |
|---|---|---|---|
| `web` | N, stateless | nothing | next request lands elsewhere |
| `realtime` | N, **no sticky sessions** | sockets only — reconnectable | clients reconnect to any node → [realtime-fanout.md](realtime-fanout.md) |
| `worker` | N, competing consumers | in-flight leases | lease expires, job redelivered → [postgres-job-queue.md](postgres-job-queue.md) |
| `scheduler` | fixed 1 + warm standby | a lease row | standby takes the lease after expiry → [replicas-and-singletons.md](replicas-and-singletons.md) |
| `replicator` | 1 per database | the replication slot (advisory lock) | standby stays up **unready** until the lock frees |
| `migrate` | run-once | the migration lock | bounded wait, then refuse — a wedged predecessor fails the deploy, never hangs it |

- Every role can co-locate in one process for dev — isolation simulated, not skipped.
- Durable state lives in Postgres, the bus, object storage. Never on a pod disk.

## 🪜 The rungs

Footprints are order-of-magnitude, not quotes. `As of 2026-12`.

| Rung | You run | Footprint | App code change |
|---|---|---|---|
| **0 — PaaS, one process** | one web service on a free/hobby plan + managed Postgres | $0 → tens of $/mo | none |
| **1 — PaaS, roles split** | one service per `ROLE`, managed Postgres + Redis-protocol cache + a shared bus once `realtime` is its own service | 2–4 small instances; low hundreds $/mo | none — `ROLE` per service, `REDIS_URL` set, `NATS_URL` set when `realtime` splits off |
| **2 — one box, Compose** | one 6 vCPU / 12 GiB host: Postgres, cache, NATS, every role | one VPS + backups; tens of $/mo | none — compose file, `NATS_URL` set |
| **3 — Kubernetes** | per-role Deployments + autoscalers, NATS JetStream, shared cache, logical replication | 3 control + 2–3 workers + a DB-tainted node | none — chart values, `REPLICATION_*`, `replicator` enabled |
| **4 — distributed SQL** | multi-AZ, distributed SQL, JetStream R3, full tracing/metrics | ≥3 DB nodes on top of rung 3 | none intended — see [where it breaks](#-where-the-invariant-breaks) |

Rung 3b, big data on one box before any cluster: DuckDB on all cores, one memory cap per process, spill to an NVMe dir. Partition across workers only after one box's spill runs out.

## ⛔ Do not climb until

| Do not climb to | Until — measurable |
|---|---|
| a paid plan | the free instance's sleep costs a cron you need, a cold start users notice, or the free DB refuses a connection |
| a second process type | a job must outlive its request, or you have a cron |
| a shared cache tier | >1 web replica **and** a measured cross-replica miss that costs you → [caching.md](caching.md) |
| your own box | PaaS bill > a server + the hours to run it, or a platform limit actually blocks you (NATS, an extension, the build) |
| a shared bus (NATS) | an event crosses a process boundary — the first split of `web`/`worker` from `realtime` (rung 1), or >1 `realtime` replica. The in-process bus is correct and free only inside one process |
| the `replicator` | you use live queries |
| a read replica | primary CPU is read-bound and you measured which reads; it doubles the connection arithmetic |
| Kubernetes | ~3 nodes of real workload, a user-visible deploy gap that costs money, or availability needs a second machine |
| splitting a database off | >50% CPU or >75% IO sustained, an extension unsafe cluster-wide, or compliance |
| distributed SQL | multi-region write locality or surviving a zone loss without manual failover. **Throughput alone is not a reason** |

Write the trigger next to the config it will change — a trip condition, not a roadmap item.

## 📊 Each rung, measured or marked

`As of 2026-11`, one busy 12-core box unless noted — orders of magnitude, never ceilings.

| Rung | Measured | Figure | Teaches |
|---|---|---|---|
| 0 | hello route on the dev server, 4-core CI runner | ~1,061 req/s, p99 ~31 ms | rung 0 is not a toy |
| 1 | Postgres job queue, 1 / 4 / 16 worker processes | 799 / 1,618 / 2,277 claims/s; tuned, plateau ~3,700 | the queue saturates before the workers do |
| 0–2 | processes per container, N = 1 / 2 / 4 | CPU-bound handler 2.9–3.3× at N=4; pure I/O wait 1.05× | more processes buy CPU, not I/O concurrency |
| 2 | three web pods on one host | did not scale | replicas on one box share one box |
| 3 | 10k subscribers across 3 realtime nodes over NATS | p99 ~23 ms, 200,000 of 200,000 delivered | cross-node fan-out is not the bottleneck |
| 3 | rolling upgrade under load | 0 of 8,686 failed — was 695 of 8,692 before the drain fix | zero-downtime is a drain bug away → [../stack/backend-bun-hono.md](../stack/backend-bun-hono.md#-graceful-shutdown-on-sigterm) |
| 3 | pods on separate hosts | **unmeasured** | — |
| 4 | distributed SQL, multi-region, clustered cache | **unmeasured** | — |

An unmeasured row names what would measure it. A number in prose is held to a committed result file by a CI check, or it is not a number.

## 📈 Autoscale per role

| Role | Scale on | Never on | Why |
|---|---|---|---|
| `web` | RPS; p95 latency as guardrail | — | classic |
| `realtime` | concurrent connections | CPU | idle sockets cost memory, not cycles — CPU moves only when a fan-out burst sheds everything at once |
| `worker` | queue demand (held + due) + oldest-ready age | ready-only depth | ready-only depth reads **0 while every job is held**; age catches a stalled pool depth hides |
| `scheduler` | fixed 1 + standby | anything | a second leader double-fires |
| `replicator` | fixed 1 per DB | lag | lag is an **alert**, not a scale signal — a second instance double-delivers |
| `migrate` | — | — | run-once |

- **An autoscaler on an absent metric sits at `<unknown>` and never scales.** Install the custom-metrics adapter first, or pin replicas.
- Fleet-wide signals (queue demand — every worker reports the same number) are `External` metrics, not `Pods` averages.
- **Metrics on a separate port** (e.g. `METRICS_PORT=9090`). An ingress routing `/` would publish `/metrics` on the app port.
- Name the signals once in code; the chart and the roles read the same constant so they cannot drift.

## 🩺 Readiness reads state, never awaits it

Liveness ≠ readiness basics → [../stack/backend-bun-hono.md](../stack/backend-bun-hono.md#-health-livez--readyz). At rung 3 two refinements:

| Rule | Fails when |
|---|---|
| Each readiness check is a **synchronous getter** over state a background poll refreshes | an awaited probe turns a slow dependency into a wedged endpoint, then a restart loop |
| The body reports `registered` + a `checks` **map** | `checks: {}` reads the same for "all passed" and "nobody registered one" |
| A check registers only when its dependency can be lost | the in-process bus reports a `transport` check it cannot fail |
| A standby (`scheduler`, `replicator`) stays up unready, never degraded | it runs half a singleton |

```json
{ "state": "ready", "ready": true, "role": "realtime",
  "checks": { "database": "ok", "transport": "ok" }, "registered": 2 }
```

## 💥 Where the invariant breaks

List breaks by name, verified against the code — never soften one into "planned".

| Break | Rung | Fix or stated limit |
|---|---|---|
| A published host port has one binder → `web`/`realtime` capped at 1 replica in Compose | 2 | declare `replicas: 1` honestly; more cores via processes-per-container; more containers = add a reverse proxy |
| A transaction-pooling proxy breaks session advisory locks (migration lock, replicator singleton) and server-side prepared statements (`SQLSTATE 26000`) | 3 | route every role direct or via session pooling; leaders use a lease row, not a session lock → [postgres-job-queue.md](postgres-job-queue.md#-poolers) |
| Distributed SQL: advisory locks, `SKIP LOCKED` under Serializable, `gin`, non-transactional DDL vary by engine version | 4 | audit the SQL you emit against the target; untested = unsupported |
| Shared cache on a clustered node: multi-key scripts must hash to one slot | 1+ | hash-tag keys per entity; clustered run still unmeasured → [caching.md](caching.md) |
| A Compose restart is visible — one binder, one gap | 2 | not claimed; zero-downtime starts at rung 3 |

None of these is app code. Each is a rung the platform should pay for on the author's behalf.

## ❌ What an agent gets wrong

| Wrong | Right |
|---|---|
| `if (process.env.NATS_URL)` inside a handler | select the driver once at boot; handlers see one interface |
| Roles split into services, `NATS_URL` unset — `web` publishes into a bus `realtime` never hears | a shared bus from the first process split; a `realtime` role booting without one while other roles run elsewhere refuses the boot |
| Unset `REDIS_URL` → crash | unset = embedded default; a *declared* tier that cannot be supplied → refuse boot with a typed error |
| A role-specific Dockerfile | one image, `ROLE` env |
| Memory driver tested only by unit tests | memory, embedded and real driver run one conformance suite |
| Adding NATS / Redis / Kubernetes "for scale" | climb on the written trigger; one 6 vCPU host runs every role |
| Realtime tier autoscaled on CPU | scale on connections |
| Worker HPA on ready-only queue depth | queue demand (held + due) + oldest-ready age |
| Scheduler or replicator with `replicas: 3` | fixed 1 + unready standby |
| `/readyz` awaits `select 1` on every probe | read a cached value a poll refreshes |
| `/metrics` on the app port behind the ingress | separate metrics port |
| An HPA without a metrics adapter | adapter first, or pin replicas — `<unknown>` never scales |
| "Scales to 100k" in a README with no run | measured-at-N with a result file, or marked unmeasured |
| Three replicas on one host as a scaling proof | replicas on one box share one box — measure across hosts |
| Re-testing only the driver call that changed | re-run the full gate on every driver swap |

## 🔗 Related

| Doc | For |
|---|---|
| [replicas-and-singletons.md](replicas-and-singletons.md) | guarantees at N replicas, leader election, read-your-writes |
| [postgres-job-queue.md](postgres-job-queue.md) | the queue behind `worker` scaling |
| [realtime-fanout.md](realtime-fanout.md) | the `realtime` tier, reconnect herds |
| [caching.md](caching.md) | the shared tier added at rung 1 |
| [backpressure-and-limits.md](backpressure-and-limits.md) | admission control when a rung saturates |
| [failure-and-failover.md](failure-and-failover.md) | zone loss, provider outages |
| [../architecture/data-and-scale.md](../architecture/data-and-scale.md) | shape now, capacity later; trip conditions |
| [../architecture/query-shape.md](../architecture/query-shape.md) | pool arithmetic as replicas grow |
| [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md#-workload-runtime-contract) | probes, PDBs, rollout strategy at rung 3 |
| [../infrastructure/observability.md](../infrastructure/observability.md) | the observability a rung needs before you climb |
