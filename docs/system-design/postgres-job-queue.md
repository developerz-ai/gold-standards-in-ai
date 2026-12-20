# 🐘 Postgres as the Job Queue — claim, lease, fence, wake

> One table, one claim statement, a lease column instead of a reaper, every write fenced on the claim. Correct with N workers and no coordinator; idle cost near zero once the wake is proven. As of 2026-12.

Delivery guarantees per hop, the transactional outbox, poison pills → [outbox-and-delivery.md](outbox-and-delivery.md). Leader election for the cron loop → [replicas-and-singletons.md](replicas-and-singletons.md). Pooler and role timeouts → [../stack/databases.md](../stack/databases.md#postgres-hygiene).

## 🧱 The table

```sql
create table jobs (
  id              uuid primary key,
  queue           text        not null,
  name            text        not null,
  tenant_id       text,
  idempotency_key text        not null,
  state           text        not null,            -- ready | delayed | running | suspended | done | failed | dead
  run_at          timestamptz not null default now(),
  visible_at      timestamptz,                     -- the lease; null unless running
  attempt         int         not null default 0,
  max_attempts    int         not null,
  claims          int         not null default 0,  -- claim ordinal, never reset
  claimed_by      text,
  payload         jsonb       not null
) with (fillfactor = 80);

-- the due scan, predicate spelled exactly as the claim spells it
create index jobs_due_idx on jobs (queue, run_at)
  where state in ('ready', 'delayed', 'suspended');
-- the lapsed-lease scan: bounded by rows IN FLIGHT, not by backlog (visible_at is not a key)
create index jobs_running_idx on jobs (queue, run_at) where state = 'running';
-- idempotency over the LIVE states only
create unique index jobs_idem_live_idx
  on jobs (name, coalesce(tenant_id, ''), idempotency_key)
  where state in ('ready', 'delayed', 'running', 'suspended');
```

| Column | Rule |
|---|---|
| `run_at` | backoff, sleep, shed, schedule — all one future `run_at`. One mechanism, one index |
| `visible_at` | **is** the visibility timeout. Never indexed (see [heartbeats](#-heartbeats-stay-hot)) |
| `attempt` | moved at claim, not at failure — a worker that dies mid-run still burned one |
| `claims` + `claimed_by` | the fence identity every later write is checked against |
| `payload` | a pointer (`{ orgId }`), never a record — business state lives in your tables |

## 🎯 The claim — one statement, one seek per queue

```sql
with picked as (
  select id, exhausted from (
    select d.id, d.run_at, d.exhausted
      from unnest($1::text[]) as q(queue)
      cross join lateral (                          -- due rows: one index seek per queue
        select id, run_at, false as exhausted from jobs
         where queue = q.queue and state in ('ready', 'delayed', 'suspended') and run_at <= now()
         order by run_at limit $2 for update skip locked
      ) d
    union all
    select l.id, l.run_at, l.exhausted
      from unnest($1::text[]) as q(queue)
      cross join lateral (                          -- lapsed leases: the "reaper" is this arm
        select id, run_at, attempt >= max_attempts as exhausted from jobs
         where queue = q.queue and state = 'running' and visible_at <= now()
         order by run_at limit $2 for update skip locked
      ) l
  ) c
  order by run_at limit $2
)
update jobs j
   set state      = case when p.exhausted then 'dead' else 'running' end,  -- claim OR bury
       attempt    = j.attempt + (not p.exhausted)::int,
       claims     = j.claims  + (not p.exhausted)::int,
       claimed_by = case when p.exhausted then null else $3 end,
       visible_at = case when p.exhausted then null
                         else now() + ($4::bigint * interval '1 millisecond') end
  from picked p
 where j.id = p.id
returning j.id, j.name, j.state, j.attempt, j.claims, j.payload;
```

| Element | Why |
|---|---|
| `for update skip locked` | N workers take disjoint batches; a row another worker holds is skipped, never waited on. No advisory locks, no coordinator |
| pick + `update … from` in one CTE | lock and mark in **one round trip** — no window where a row is locked but unmarked, no second statement to lose |
| one `lateral` per queue, per kind | the due arm SEEKS. A single `state in (…) or (state = 'running' and …)` under `queue = any(…)` reads and sorts every due row — cost grows with the backlog |
| lapsed arm instead of a reaper | `visible_at <= now()` re-takes a dead worker's row on the next claim. Nothing to schedule, nothing to fail |
| the lapsed arm's cost | NOT a seek: `visible_at` is kept out of every index ([HOT](#-heartbeats-stay-hot)), so with every lease healthy the arm walks **all `running` rows of the queue** to find none — every claim, even at `limit 1`. O(`running` rows), not O(backlog). That count is live claims **plus abandoned leases not yet lapsed** — a crash loop adds up to workers × slots per restart inside one lease window, so workers × slots is a floor, not a bound. Unmeasured As of 2026-12 — size and benchmark against the worst `running` count (crash loop × lease length), not steady-state concurrency; at tens of thousands, move lapse detection to a periodic sweep |
| burial in the same update | a lease that lapses on the final attempt goes `dead` here — a job that kills its worker ends after `max_attempts` claims, never loops forever |
| `now()` | the **database's** clock decides every lease; a skewed worker can neither steal nor hold one |
| outer `limit` | rows locked but dropped by it stay locked until the statement ends; claim in autocommit so that is milliseconds |

Same shape outside a dedicated queue — a reminder sweep that must mail each row once across concurrent runs: `select … where stamped_at is null for update skip locked`, `update … set stamped_at = now()`, **and insert the mail's job or outbox row — all in one transaction**. Enqueue after commit instead and a crash between the two leaves the row stamped, excluded from every later sweep, mail never sent → [outbox-and-delivery.md](outbox-and-delivery.md#-transactional-outbox--the-commit-is-the-enqueue). Claim-and-stamp is the pattern; the job table is one instance of it.

## 🔒 Fenced acks

```sql
-- ack: lands only for the claim that is still current
update jobs
   set state = 'done', visible_at = null, claimed_by = null
 where id = $1 and state = 'running' and claimed_by = $2 and claims = $3
returning name;                                     -- zero rows = you lost the lease
```

| Write | Fenced on |
|---|---|
| `ack` / `nack` | `state = 'running'` + `claimed_by` + `claims` |
| heartbeat | the same three; answers a boolean — `false` cancels the run |
| progress | the same three |
| durable step write | the same three, read `for share` so a claim cannot commit between fence and write |

| Why `claims` and not only `claimed_by` | Detail |
|---|---|
| a worker can re-claim its own lapsed job | same worker id, two attempts alive — one still unwinding. Only the ordinal tells them apart |
| a zombie (GC pause, partition) wakes after its lease lapsed | its ack matches zero rows; it cannot settle a job another worker now runs |
| step writes from a stale body | refused, so the re-claimer's memo is never overwritten |

| Lifecycle rule | Detail |
|---|---|
| heartbeat window starts at the CLAIM | stamp `claimedAt` before the claim call; a job admitted late renews at once, one admitted past its whole window never starts |
| one failed renewal ≠ lost lease | retry inside the window; lost = a whole window with no renewal landing, decided on the worker's clock from the last success (a hung call never rejects) |
| SIGTERM stops claiming only | running jobs finish up to a deadline, then held claims go back **uncounted** |

## ♨️ Heartbeats stay HOT

| Rule | Why |
|---|---|
| heartbeat sets `visible_at` **alone** — no `updated_at` | any indexed column changed → index writes on every renewal |
| table at `fillfactor = 80` | free space on the page for the new row version → HOT update, zero index writes |
| never index `visible_at` | every renewal would leave HOT; the lapsed scan filters it on `jobs_running_idx` instead |
| `fillfactor` only applies to newly written pages | an existing table reaches it as rows churn — days on a queue |

Measured, As of 2026-11: before the change, **8 HOT of 247,180** heartbeat updates; after, **> 90 %** HOT. Claims and settles change `state` (every partial index's predicate) and stay non-HOT whatever the page holds.

## 🔑 Idempotency is not optional

| Rule | Detail |
|---|---|
| key required by the job **type** | omitting it is a compile error, not a code-review comment an agent forgets |
| unique **partial** index over live states | `(name, coalesce(tenant_id, ''), idempotency_key)` — a finished job frees the key, a live one blocks the duplicate |
| `coalesce` on both sides | the lookup must match the index expression; a bare `tenant_id = $x` never matches a null-tenant row |
| duplicate enqueue | conflicts → return the **existing handle**, no new row, no error |
| key derived from input only | no timestamps, no randomness — a non-deterministic key is a duplicate charge the index cannot see |
| durable steps | each step's result persisted before the next line runs; a retry replays completed steps from storage and resumes at the failed one |
| external call inside a step | provider idempotency header `${jobId}:${stepName}` |

```sql
insert into jobs (id, queue, name, tenant_id, idempotency_key, state, max_attempts, payload)
values ($1, $2, $3, $4, $5, 'ready', $6, $7)
on conflict (name, (coalesce(tenant_id, '')), idempotency_key)
  where state in ('ready', 'delayed', 'running', 'suspended')
do nothing
returning id;                                       -- no row → select the live one, return its handle
```

## 🚦 Fleet concurrency as lease rows

```sql
create table job_leases (
  lease_key  text        not null,                  -- 'job:<name>' or 'job-key:<name>:<key>'
  slot       int         not null,                  -- 0 .. limit-1
  holder     text        not null,
  expires_at timestamptz not null,
  primary key (lease_key, slot)
);
```

| Rule | Detail |
|---|---|
| a cap is N slot rows, taken after the claim | the primary key serialises two workers; no count inside the claim, no `concurrency_key` column |
| TTL = the job lease, renewed on the heartbeat | a crashed holder frees its slot by expiry |
| per-process limiters multiply | an in-heap limiter is × replica count → [replicas-and-singletons.md](replicas-and-singletons.md) |
| over the limit → **deferred**, never dropped | handed back `ready`, attempt **uncounted** |
| `fail` when busy is an explicit opt-in | it leaves a `failed` row — never nothing |

Dropping is a data-loss decision disguised as backpressure. Bounded gates and retry budgets → [backpressure-and-limits.md](backpressure-and-limits.md).

## ⏰ Cron fires once, even with two leaders

```sql
with moved as (                                    -- the watermark IS the fence
  update task_state set fired_at = $2
   where task = $1 and fired_at < $2
  returning task
)
insert into jobs (…)
select … where exists (select 1 from moved);
```

| Rule | Detail |
|---|---|
| fire + watermark in one statement | two nodes that both believe they lead enqueue the occurrence once |
| fire occurrences in ascending order, from the **durable** watermark | the fence is monotonic: an occurrence is refused once a later one committed. Safe only because a later one is fired after the earlier — a node that fires tick 12 before tick 11 (out of order, or from an in-memory start past the watermark) silently suppresses 11 under `run-all` |
| every job carries an occurrence-scoped idempotency key (`<task>:<occurrence>`) | absorbs a re-fire while the first job is live; the watermark covers the rest, since the partial index frees the key once the job is done |
| leader election is a liveness tool, not the correctness fence | election itself → [replicas-and-singletons.md](replicas-and-singletons.md) |
| a cron task only enqueues | work in a task body is a job without retries, steps or a fence |
| missed ticks decided against the durable watermark | `skip` / `run-once` / `run-all` bounded — never "whatever was in memory" |

## 📣 LISTEN/NOTIFY wake — polling stays the guarantee

| Piece | Rule |
|---|---|
| idle worker | claim returns `due_in_ms` (min `run_at` of waiting rows, min `greatest(visible_at, run_at)` of running ones); rest until then, cap **60 s**, in **2 s** slices that re-check the wake is alive |
| listener | one dedicated session per pod beside the pool; re-dial on death |
| proof before trust | after every (re-)listen, send a probe `NOTIFY` **through the pool**; trust the wake only once it round-trips. Unproven → stay on the short (2 s) poll |
| enqueue notify | in the insert statement, throttled to once per **250 ms** per queue, and only for rows due within the rest cap |
| throttle why | every committing transaction that issued `NOTIFY` serialises behind one lock held through the WAL flush — unthrottled, enqueues commit one flush at a time |
| poll remains | a notify sent while the session was down is gone; a delayed row falling due notifies nobody. The rest ends at the next due time regardless |

Measured, As of 2026-10/11:

| Metric | Fixed / backoff poll | Proven wake |
|---|---|---|
| idle statements, one hour (worker ×2 queues, relay, scheduler) | 2,418 | 543 |
| enqueue → start, another process, median | ~1,033 ms | 8 ms |
| idle worker, statements per minute | 30 (backoff) / 480 (fixed 250 ms) | ≤ 1 |

## 🔌 Poolers

| Pooler mode | Breaks |
|---|---|
| transaction pooling | `LISTEN` is accepted and **delivers nothing**; session advisory locks land on a backend you cannot name next round; server-side prepared statements fail (`26000`) |
| fix | the listener gets its own direct session; leases and leaders are **rows**, never session locks; the probe proves the wake before trusting it |

## ❌ What an agent gets wrong

| Wrong | Right |
|---|---|
| `select … for update skip locked`, then a second `update` round trip | one CTE: pick and mark in one statement |
| one claim with `or` across states under `queue = any(…)` | one `lateral` per queue per state set; assert no sort under the lock; know the lapsed arm scans in-flight rows |
| a reaper cron that resets stuck `running` rows | `visible_at` is the lease; the claim's lapsed arm re-takes or buries |
| `attempt++` in the failure handler | increment at claim — a crash that never reaches the handler still counts |
| `update jobs set state = 'done' where id = $1` | fenced on `state`, `claimed_by`, `claims`; zero rows = lease lost |
| lease expiry on `Date.now()` from the worker | `now()` in the statement — the database clock |
| heartbeat also bumps `updated_at`; index on `visible_at` | heartbeat writes `visible_at` alone; `fillfactor = 80`; keep it out of every index |
| optional idempotency key, full unique index | required key; partial unique index over live states; duplicate returns the existing handle |
| over the concurrency limit → drop or count a failed attempt | defer `ready`, attempt uncounted |
| `NOTIFY` per enqueue, no poll | throttled notify in-statement + bounded rest; polling is the floor |
| `LISTEN` through PgBouncer transaction mode | dedicated session + probe round-trip before trusting it |
| `pg_try_advisory_lock` through a pool for the cron leader | an expiring lease row; the fire statement is the fence anyway |
| full record in `payload` | a pointer; a retry re-reads current state |

## 🔗 Related

| Doc | For |
|---|---|
| [outbox-and-delivery.md](outbox-and-delivery.md) | per-hop delivery, transactional outbox, poison pills |
| [replicas-and-singletons.md](replicas-and-singletons.md) | leader election, per-process limits × replicas |
| [backpressure-and-limits.md](backpressure-and-limits.md) | bounded queues, retry budgets, backoff with jitter |
| [failure-and-failover.md](failure-and-failover.md) | classify failures: retry, terminal, retry-after |
| [../stack/databases.md](../stack/databases.md) | pooler, role timeouts, index shapes |
| [../architecture/query-shape.md](../architecture/query-shape.md) | one statement per question |
| [../architecture/data-and-scale.md](../architecture/data-and-scale.md) | bounded sweeps, lock-safe DDL |
