# 🧬 Replicas & Singletons — what breaks when one process becomes N

> Every guarantee has a scope. A limit, a lock or a clock that lives in one process is a different guarantee at N replicas — declare the scope, and refuse to boot when the store cannot honour it.

As of 2026-12. Pool sizing (`pods × pool`) → [../architecture/query-shape.md](../architecture/query-shape.md#-pool-pressure). Lock release by token → [../stack/databases.md](../stack/databases.md#dragonfly--cache--jobs). Bounded drain → [../architecture/resource-lifetimes.md](../architecture/resource-lifetimes.md#-bounded-drain-on-shutdown). Postgres queue internals → [postgres-job-queue.md](postgres-job-queue.md).

## 🔢 Guarantees multiply by replica count

Correct on a laptop, silently wrong at 3 pods. The app code does not change; the meaning of its numbers does.

| Guarantee | In one process | At N replicas, process-scoped | Shared fix |
|---|---|---|---|
| Rate limit `60/min` | 60/min | 60 × N per min | counter in Postgres / Redis, checked at the authority |
| Auth lockout after 5 failures | 5 tries | 5 × N tries — brute force spread by the load balancer | shared lockout store |
| Idempotency key store | one execution | one per pod the retry lands on | unique key in the database, claimed in the business transaction |
| Job `concurrency: 1` | one at a time | N at a time | one lease row per held slot; the primary key serialises claimers |
| Cache invalidation | entry gone | gone on the pod that wrote; stale on N − 1 | shared tier or a fan-out bust → [caching.md](caching.md) |
| Cron / scheduler | fires once | fires N times — every rolling restart overlaps two | leader lease + per-task watermark (below) |
| Per-tenant / per-socket caps | the cap | cap × N | accept it and say so, or move it to a shared row |

**Rule: every limit declares `scope: 'process' | 'shared'`.** No default. Boot derives the scope from the store actually installed and refuses a mismatch:

```ts
export function assertRateLimitScope(declared: Scope | undefined, store: LimitStore): void {
  if (declared === undefined) throw new BootError("RATE_LIMIT_SCOPE_UNSET");
  if (declared === "shared" && store.scope === "process") {
    throw new BootError(`RATE_LIMIT_SCOPE_UNSATISFIABLE: declared shared, store ${store.name} is per-process`);
  }
}
```

| Rule | Why |
|---|---|
| Unset scope is a boot error, not `'process'` | a silent default is the multiplied number nobody chose |
| `'shared'` with an in-memory store refuses | otherwise "shared" is a comment |
| A concurrency limit with no lease store refuses the job at worker start | capping per process is the bug, wearing the feature's name |
| List what still multiplies, in the deploy doc | an accepted per-process cap is a decision; an undiscovered one is an incident |

## 👑 Singletons: leader election by who owns the connection

**The lock must belong to something your process can name.** A Postgres session advisory lock belongs to the *backend session*, not to your process.

| Where the lock lives | What happens |
|---|---|
| Session advisory lock on a **pooled** connection | the grant outlives the transaction; the pool's reset policy, not you, decides whether it survives the connection's return. You can neither renew it nor prove you hold it. Shipped this way, a rolling update double-fired every scheduled task |
| Session advisory lock on a **dedicated, long-lived connection you own** | correct — and a crash drops the session, which releases the lock with nothing to clean up |
| **Expiring lease row** on a pool | correct — expiry reclaims a crashed leader's lease; works through any pool |
| `insert … on conflict do nothing` with no expiry | a crashed leader holds it forever |

Pick by who holds the wire: a component with its own protocol client owns a connection → session lock. A component handed a pool → lease row.

### Lease row

```sql
-- acquire() IS the renewal. Database clock only: now(), never the caller's.
insert into leader_lease (role, holder, expires_at)
values ($1, $2, now() + make_interval(secs => $3 / 1000.0))
on conflict (role) do update
  set holder = excluded.holder, expires_at = excluded.expires_at
  where leader_lease.holder = excluded.holder      -- I renew mine
     or leader_lease.expires_at < now()            -- or take an expired one
returning holder;                                  -- a row back = I lead
```

| Knob | Value (As of 2026-11) | Reason |
|---|---|---|
| TTL | 60 s | comfortably longer than the tick (1 s), or a slow round loses the lease mid-dispatch |
| Renew every | TTL / 3 = 20 s | two renewals may fail before leadership is at risk |
| Trust a grant for | the renew interval, not per dispatch | asking before every task was one write per task per second, deciding nothing |
| Holder id | per-process UUID | a hostname a restarted pod reuses inherits a dead lease |
| Failover, killed leader | ≤ TTL + one ask ≈ 80 s | the price of 3 writes/min instead of 6 at TTL 30 s |
| Failover, drained leader | release on shutdown → ≤ 20 s | drain calls `release()` |

### The fence makes the lease safe, not the TTL

Two nodes can both believe they lead: a GC pause, a lost renewal, a late timer. **Each occurrence fires in one statement fenced on a per-task watermark**, in the same transaction as the enqueue:

```sql
update schedule_state set last_fired_at = $2      -- $2 = this occurrence's instant
where task = $1 and last_fired_at < $2
returning task;                                   -- no row = someone already fired it: enqueue nothing
```

Old leader's late fire → zero rows → no-op. **The watermark is monotonic, so catch-up fires each task's occurrences oldest first** — fire 10:01 before a delayed 10:00 and 10:00 is rejected though nobody ran it. Every occurrence must run and order cannot be guaranteed → claim a unique `(task, occurrence)` row in the enqueue transaction instead of a watermark. Add an occurrence-scoped idempotency key on the enqueued job as a second belt across deploys. General fencing → [outbox-and-delivery.md](outbox-and-delivery.md).

### Standby behaviour

| State | Does |
|---|---|
| Holds lease / lock | runs, `/readyz` 200 |
| Does not | **up, not ready, idle** — retries on jittered backoff; never "degraded" double work |
| Lost it mid-run | stops work, releases everything, asks again on backoff |
| Rollout of a 1-per-database singleton | `Recreate` strategy — let the holder go first |

### Migration lock: bounded, never blocking

```ts
const MIGRATE_LOCK = 4919202607n;
// One dedicated connection, bounded by the server and the driver — no client-side race wrapper.
// connect_timeout bounds the dial; statement_timeout bounds each query server-side;
// tcp_user_timeout drops a dead peer, so a stalled socket errors instead of hanging.
const conn = await connect(
  `${DATABASE_URL}?connect_timeout=10&tcp_user_timeout=10000&options=-c%20statement_timeout%3D5s`,
);
// A peer that ACKs at TCP level but never answers SQL defeats every timeout above:
// a client-side backstop destroys the socket, so the pending await rejects.
const backstop = setTimeout(() => conn.destroy(), 70_000);
try {
  const deadline = Date.now() + 60_000;
  while (!(await conn.one`select pg_try_advisory_lock(${MIGRATE_LOCK}) as ok`).ok) {
    if (Date.now() > deadline) throw new DeployError("MIGRATE_CONCURRENT"); // fail the deploy
    await sleep(500);
  }
  clearTimeout(backstop); // the backstop bounds acquisition only — never the migration itself
  await migrate(conn);  // a long step raises its own bound: SET LOCAL statement_timeout
} finally {
  clearTimeout(backstop);
  await conn.close();   // ending the session releases the lock — on success and on every failure
}
```

| Rule | Why |
|---|---|
| Dedicated connection, never a pooled one | the session lock must belong to a session this process owns and ends |
| Every wait bounded by the server or the driver | a stalled query or socket errors out instead of hanging past the 60 s budget |
| `finally` closes the connection | no path leaves a session holding — or later taking — the lock |
| Polled `pg_try_advisory_lock`, never blocking `pg_advisory_lock` | the blocking form has no timeout — a wedged predecessor hangs the deploy instead of failing it |

## 🚇 Transaction-pooling proxies

A transaction-mode pooler hands a different backend to each transaction.

| Breaks | Symptom | Do |
|---|---|---|
| Session advisory locks (migrate lock, single-consumer singletons) | lock "held" on a backend you no longer have | connect those roles direct, or session-mode pooling |
| Server-side prepared statements | `SQLSTATE 26000` — prepared statement does not exist | disable them in the client, or connect direct |
| `SET` without `LOCAL` | leaks to the next tenant of the backend | role-level settings → [../stack/databases.md](../stack/databases.md#postgres-hygiene) |
| Lease row | nothing — it is just a row | why the scheduler uses one |

## 📖 Read replicas: read-your-writes

A standby lags. A user who writes then reloads must not see the old value.

| Rule | Mechanism |
|---|---|
| Plain reads go to the standby; every write and every transaction to the primary | one client facade decides per statement |
| **A write pins the rest of the request to the primary** | the request scope flips on the first write |
| **The write's position crosses requests** | after the commit, read `pg_current_wal_insert_lsn()` on the primary — not `pg_current_wal_lsn()`, which under `synchronous_commit = off` can trail an acknowledged commit; send it as a cookie / header |
| Next request reads the standby only once it replayed past that position | `select pg_last_wal_replay_lsn() >= $1::pg_lsn`; false → primary |
| A position from another WAL history is void | after a failover / promotion the timeline changed: carry the timeline id with the LSN, ignore a mismatched cookie, read the primary |
| Standby failing → breaker back to primary | e.g. 3 failures / 10 s |
| Test against a real standby | a single-node test proves none of the above |

## 🧵 Many processes per container

One process per CPU, one port.

| Rule | Mechanism |
|---|---|
| Children share the port with `reusePort` | a plain bind refuses siblings |
| Supervisor installs `SIGTERM`/`SIGINT` handlers **before** spawning | a runtime as PID 1 ignores an unhandled `SIGTERM`; the pod waits out the grace period |
| Restart backoff 1, 2, 4 … s, cap 30 s, reset after 60 s up | a crash loop does not spin the CPU |
| 5 unexpected exits of one child in 5 min → drain all, exit 1 | let the orchestrator see the crash loop |
| A boot refusal that the image and env alone decide is never restarted | restarting a config error is a loop by construction |
| **Pool size and job concurrency are SPLIT across children, never multiplied** | child `i` of `N` gets `share(total, i, N)`; a doctor check sums every role × replica × child against `max_connections` |
| Busy is not dead | health poll every 5 s, restart after 3 consecutive misses — a saturated child answered 1.9–5.2 s late |
| IPC carries primitives only | JSON IPC turns a `Date` into a string and a `Map` into `{}`, silently |
| Merge child metrics with a `child` label | one scrape per container |

## 🕰️ Whose clock, whose count is truth

**Time and quota come from the authority, never from a local copy.**

| Question | Authority | Wrong | Evidence |
|---|---|---|---|
| "Is this job due?" | the store's clock — `redis.call('TIME')` **inside** the same Lua script that promotes | `Date.now()` on the worker | a worker 2 min slow left a due job unpromoted for 45 s+ of observation; a fast one promotes early. A separate `TIME` round trip fixed it and regressed idle throughput — fold it into the existing call |
| "Has the lease expired?" | the database's `now()` | the caller's timestamp passed as a parameter | — |
| "How much remote quota is left?" | **the provider's reported remaining, minus my in-flight requests** | a local tally of my own requests | local ledger said 2,619 left while the API reported 4,529 and 7,498 in the same minute; 951 jobs wrongly deferred in one hour |
| "When does the limit reset?" | the provider's reported reset — not nudged by jitter | my own backoff guess | — |

```lua
-- Cutoff from the store, in the same script that uses it.
local t = redis.call('TIME')
local now_ms = tonumber(t[1]) * 1000 + math.floor(tonumber(t[2]) / 1000)
local due = redis.call('ZRANGEBYSCORE', KEYS[1], '-inf', now_ms, 'LIMIT', 0, ARGV[1])
```

**Quota ledger:** a reservation is `pending` until its response arrives; each response lowers `remaining` to the provider's number (lowest across the window when the provider splits one identity across counters). Pending requests carry over one window, then are forgotten. Headroom = `remaining − pending`.

### Trust the authority's number — after you parse it defensively

| Trap | Seen | Do |
|---|---|---|
| Epoch **seconds** read as a duration | parked an account until 2083 | a bare number in `[1e9, 1e11)` is an instant in seconds; check it against the response's own `Date`; no `Date` → not trusted |
| `Number()` on a header | `Number("0x10")` → 16 s, `Number("1e9")` → 31 years | `Retry-After` is digits or an HTTP-date (RFC 9110); anything else states no reset |
| Absurd reset | a ten-year `Retry-After` | cap at the longest documented window (8 days for a weekly quota); past the cap → use the cap, label it `estimated` |
| A rate-limit header on a hard failure | `402` + `remaining: 0` | the classified failure outranks the header; a dead balance is not a countdown → [failure-and-failover.md](failure-and-failover.md) |

## ❌ What an agent gets wrong

| Wrong | Right |
|---|---|
| In-memory `Map` as the rate-limit / idempotency store, "we'll scale later" | declare `scope`; boot refuses `'shared'` on a process store |
| `pg_try_advisory_lock` through the app's pool for a scheduler | expiring lease row, renewed at TTL / 3 |
| Leader check as the only guard against a double fire | watermark-fenced fire in the enqueue transaction |
| Standby replica "runs anyway, just in case" | up, not ready, idle |
| Blocking `pg_advisory_lock` in the migrate step | polled `pg_try_advisory_lock`, fail after ~60 s |
| `DATABASE_POOL_MAX=20` per child × 8 children × 6 pods | split the total across children; check the sum against `max_connections` |
| Read replica with no position tracking | write pins the request; LSN cookie gates the next read |
| `Date.now()` on the worker decides "due" or "expired" | the store's clock, inside the same atomic call |
| Count my own requests to know remaining quota | provider's remaining − in-flight |
| `Number(header)` and trust it | parse strictly, infer units, cap, label `estimated` |
| Passing a `Date` / `Map` over IPC | strings, numbers, booleans |

## 🔗 Related

| Doc | For |
|---|---|
| [scale-ladder.md](scale-ladder.md) | which rung makes which row above mandatory |
| [backpressure-and-limits.md](backpressure-and-limits.md) | rate-limit algorithms, retry budgets, backoff |
| [outbox-and-delivery.md](outbox-and-delivery.md) | fencing tokens, crash-proof jobs |
| [postgres-job-queue.md](postgres-job-queue.md) | claim, lease, `SKIP LOCKED` |
| [caching.md](caching.md) | cross-node invalidation |
| [realtime-fanout.md](realtime-fanout.md) | the single-consumer change feed behind fan-out |
| [../architecture/data-and-scale.md](../architecture/data-and-scale.md) | idempotency, leases vs timeouts |
| [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md) | rollout strategy, grace period |
