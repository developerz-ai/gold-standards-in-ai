# 📬 Outbox & Delivery — no lost jobs, no silent doubles

> Every hop a job crosses has its own answer to "can a crash lose it, can a crash run it twice". Write that answer down per hop, make the commit the enqueue, and make every step safe to see twice.

## 📏 The rules

| Rule | Instead of |
|---|---|
| Delivery is **at-least-once**. Design every handler to be run twice | trusting "exactly-once" on a queue's landing page |
| State the contract **per hop** — lose? duplicate? — in a table in the repo | one adjective ("reliable") for the whole path |
| **The commit is the enqueue** — job row in the same transaction as the business write | `publish()` beside the transaction and hoping both land |
| Payload is a **pointer** (`{ orgId }`), never a snapshot | 30 serialized fields that drift from the row |
| The **step** is the retry unit; each step's result is stored | re-running the whole job from the top |
| A step you cannot repeat is **recorded before it acts**; a redelivery ends in a named in-doubt state | the requeue deciding to try the payment again |
| Status hops are **CAS on `(status, epoch)`** | `UPDATE … SET status = 'done' WHERE id = $1` |
| Crash-safety is **proved by killing the worker at every boundary** | a happy-path test and a code review |

## 🗺️ The per-hop contract

The path most job systems share. Fill this in for yours; an empty cell is a bug nobody has found yet.

| Hop | Typical mechanism | Can a crash **lose** it? | Can a crash **duplicate** it? |
|---|---|---|---|
| enqueue → broker | client push | **yes** — broker down and no buffer → the call raises; push outside the tx → ghost or lost job ([outbox](#-transactional-outbox--the-commit-is-the-enqueue)) | yes — lost reply, caller retries |
| scheduled / retry set → queue | poller: claim, push, remove | no — a crash re-promotes after the claim's lease | **yes** — pushed, crashed before remove |
| queue → worker (fetch) | atomic move into a per-worker private list | no — the job sits in the private list | no — but a claim whose reply was lost waits for the reaper |
| worker runs | handler | no — reaper reclaims a dead worker's list | **yes** — rerun from the top, every committed side effect again |
| worker → done (ack) | delete from private list | no | **yes** — killed after the work, before the ack |

As of 2026-12, the numbers that teach, from one Redis-backed job runner:

| Mechanism | Detail | Why |
|---|---|---|
| Reaper interval | every 60s, one cluster-wide `SET NX` lock living 48s | about one sweeper per interval at any fleet size; leader-independent |
| Orphan grace | missing heartbeat → wait **30s on the reaper's own clock** → re-check → reclaim | a missing heartbeat does not prove death: 25 CPU-bound jobs held one beat back 17.4s; a Redis restored from an older snapshot shows every heartbeat lapsed |
| Lost-reply claim | runs up to **two reaper intervals** late (2 min) | delayed, never lost |
| Reclaim order | push to the queue **head**, then remove from the private list, counter written last | a refused write leaves the job where it was; interrupted work runs next |
| Ack | rides the next fetch's round trip | free, but widens the "done, not acked" window |

## 🧮 Decide and move in one atomic step

Every reclaim / promote / settle is **check + decide + move in one script or one transaction**. Split across round trips, another actor acts in between.

```lua
-- reclaim one orphaned job (sketch)
if not redis.call('LPOS', private_list, job) then return 'gone' end   -- someone else moved it: touch nothing
local n = tonumber(redis.call('GET', counter) or '0') + 1
if n > MAX_RECLAIMS then redis.call('ZADD', dead_set, now, job)        -- poison pill: never reaches the queue
else redis.call('RPUSH', queue, job) end                               -- push first …
redis.call('LREM', private_list, -1, job)                              -- … remove after
redis.call('SET', counter, n, 'EX', 259200)                            -- counter last, 72h TTL
```

| Rule | Why |
|---|---|
| Re-check the item is still there before moving it | a reclaim that races an ack must find nothing and do nothing |
| **Write first, remove after**, bookkeeping last | an engine that keeps earlier writes when a later command in the script fails (seen under memory pressure on a Redis-compatible store) must leave the job in place, never nowhere |
| Send a non-idempotent script **once**; on a dropped connection, **read back** what happened | a resend finds the job gone and reports someone else's move as its own |
| A replayable settle leaves a **witness** of the half it already did | a replay after a partial write must finish the job, not decrement a counter twice |
| Fire callbacks (death handlers, metrics) **after** the script returns | a callback inside the decision runs even when the move failed |

## ☠️ Poison pills

A job that kills its worker every time loops forever under at-least-once.

| Rule | Value that works |
|---|---|
| Count **reclaims of unfinished attempts** per job id | counter key per job, TTL 72h |
| Reset the counter on **any finished attempt** (success or a booked retry) | a job that completes is not the one killing workers |
| Past the cap, the reclaim script moves it **straight to the dead set** | cap 3 → the 4th orphaning kills it; it never becomes visible on its queue |
| Dead-setting fires the same death hooks as retry exhaustion | one alert path, not two |
| Retry exhaustion and poison are **different counters** | a raise is a retry; a vanished worker is a reclaim |

## 📤 Transactional outbox — the commit is the enqueue

`enqueue()` inside a transaction writes a job row **in that transaction**. A relay ships committed rows to whatever broker runs the workers.

```ts
await db.transaction(async (tx) => {
  const post = await posts.publish(tx, postId);                                   // business write
  await outbox.enqueue(tx, "notify-subscribers", { postId: post.id, orgId });     // same tx: pointer, not snapshot
});
// relay (separate loop): SELECT … FROM outbox WHERE sent_at IS NULL ORDER BY id LIMIT 500
//   → publish → UPDATE outbox SET sent_at = now() WHERE id = ANY($1)
```

| Bug class | Without an outbox | With one |
|---|---|---|
| **Ghost job** | enqueue landed, tx rolled back → worker processes a row that does not exist | rollback removes the job too |
| **Lost job** | tx committed, broker `publish` failed → effect never happens, nothing logs | the row is committed; the relay retries until sent |
| **Double effect** | handler retried → enqueues twice → two welcome emails | dedupe on a deterministic job id ([data-and-scale.md](../architecture/data-and-scale.md#-idempotency--exactly-once-enough)) |
| **Ordering inversion** | worker reads before the writer's commit is visible → "not found" → retry storm | the relay only sees committed rows |

| Rule | Why |
|---|---|
| An external broker (Redis, NATS) **does not exempt** you — the table is the record, the relay is the transport | atomicity is a property of the commit, not the broker |
| The relay is **at-least-once** too: publish, then mark sent | crash between the two → re-publish → consumers dedupe on job id |
| Durable business state lives in **your tables**; the queue can be drained, swapped, migrated | the business must rebuild from the database alone |
| A fresh outbox table and relay need a **non-test caller and a boot that starts them** | see the failure below |

**Defer-to-commit is half an outbox.** A client that holds the push until the commit hook removes ghost jobs and ordering inversions — and keeps the lost job (commit succeeded, push failed). Know which one you run.

Failures seen as of 2026-12, each in a real codebase:

| What happened | Lesson |
|---|---|
| The outbox store, table and relay were built and exported — **zero non-test callers**, table never created, relay never started; every `enqueue()` published outside its tx | a guarantee nothing calls is not a guarantee; assert in a boot test that the relay is running |
| Defer-to-commit was global, but **bulk push bypassed it**; converting one single push to bulk inside a unit of work left rates `NULL` | a lint rule sees only a call written inside the block — add a **runtime guard** on the client: raise in test/dev when a bulk push runs inside an open transaction, report (don't raise) in prod |
| A job declared a uniqueness lock with a custom key method that **was never implemented** → the lock keyed on all args, including a per-session id → **71 duplicate jobs** for one account, **480** active DB connections vs <50 normal | key uniqueness on the work's identity (account + range), never on incidental args; and **locking was off under test**, so a lock spec must turn it on |
| A uniqueness claim was taken before validation and dispatch; a failed enqueue left the claim blocking its own retry | release a claim only when the enqueue is **provably abandoned**, via a compare-and-delete on an acquisition token; a lost reply keeps the claim (it may have landed) |

## 🪜 Durable steps — the step is the retry unit

```ts
export const onboardOrg = job({
  input: t.object({ orgId: t.uuid }),
  idempotencyKey: ({ orgId }) => `onboard:${orgId}`,   // REQUIRED by the type — from input only
  async run({ input, step, ctx }) {
    const org = await step.run("provision", () => ctx.orgs.provision(input.orgId));
    await step.run("welcome-email", () => ctx.mail.send(welcome, org, { key: `${ctx.jobId}:welcome-email` }));
    await step.sleep("3d");                              // persisted wake time, worker released
    await step.run("nudge", () => ctx.mail.send(nudge, org, { key: `${ctx.jobId}:nudge` }));
  },
});
```

| Rule | Why |
|---|---|
| `step.run(name, fn)` stores its result under `(jobId, name)`; a replay returns it without calling `fn` | a failure on day 3 retries `nudge` only — no re-provision, no second email |
| Step names unique and **stable** | renaming a step invalidates its stored result |
| A step answers the **same stored shape** on first run and replay | a replay never returns a second type |
| `idempotencyKey` is a **required field of the type** — a compile error, not a lint | "remember to add a key" is exactly what an agent drops under pressure |
| Key built from **input only** — no timestamp, no random, no context | a key that changes per attempt dedupes nothing |
| An external call inside a step carries the provider's idempotency key `` `${jobId}:${stepName}` `` | the step can land and its answer be lost; only the provider can dedupe that |
| Reads outside a step are fine; **effects outside a step are the bug** | the crash test below finds them |

## 🧾 Steps you cannot repeat — record, then act

A login that spends a one-time code, a payment send, a write to an external system with no idempotency key: no key can make a second attempt safe.

| Rule | Shape |
|---|---|
| **Acquire** the intent before the act — one unique, fenced insert per `(run, step)` | only the attempt whose insert wins may send; the record commits, then the call goes out |
| The guard is that insert, **not a read** of the history | read-then-write races: a lapsed lease lets two workers both read "not spent" and both send |
| A losing insert (0 rows) is "already spent" | the attempt ends in doubt or stops — it never sends |
| A spent resource ends the run in a **named in-doubt terminal state** | `X_WRITE_IN_DOUBT`, `X_RUN_INTERRUPTED_AFTER_SEND` — a human or a reconciler resolves it |
| **The requeue never decides to redo** | the queue's retry is for steps that did not spend anything |
| Classify every failure by **"was the scarce resource spent?"** | not spent → retry freely; spent → stop, wait, or fix offline |
| `step.run(…, { once: true })` killed after its `started` record → outcome unknown, `fn` ran at most once | that is the correct answer, not a divergence |

```sql
-- one row per irreversible step: the unique key allows one send ever; the locked epoch check stops a zombie winning it
INSERT INTO step_intents (run_id, step, lease_epoch, sent_at)
SELECT $1, $2, $3, now()
  FROM runs WHERE id = $1 AND status = 'running' AND lease_epoch = $3   -- still the owner
   FOR UPDATE                                                           -- waits for a concurrent reclaim, rechecks the new epoch
ON CONFLICT (run_id, step) DO NOTHING
RETURNING run_id;                                                       -- 0 rows → spent or fenced: do not send
```

| Failure | Spent? | Do |
|---|---|---|
| target unreachable — first page never loaded | no | retry on a fresh worker |
| blocked before any credential left (anti-bot, geo) | no | retry, but never re-ask a human for credentials |
| session already open / rate-limited sign-in | a session exists | wait; do not rerun |
| anything after the submit / send | **yes** | stop; resolve in doubt, never blind-retry |

Money and publish side effects carry `runId:stepId` keys and are **never blind-retried** → [money-and-ledgers.md](money-and-ledgers.md).

## 🛡️ Fence status hops with an epoch

A lease lapses while the old worker still runs ([lease ≠ timeout](../architecture/data-and-scale.md#-long-jobs-a-lease-is-not-a-timeout)). The zombie then tries to settle a job a second worker now owns.

```sql
-- claim bumps the epoch; every later hop proves it still holds that epoch
UPDATE tasks SET status = 'running', lease_epoch = lease_epoch + 1, lease_until = now() + interval '60 seconds'
 WHERE id = $1 AND status = 'queued'
RETURNING lease_epoch;

UPDATE tasks SET status = 'done'
 WHERE id = $1 AND status = 'running' AND lease_epoch = $2;   -- 0 rows → you were fenced: stop, write nothing
```

| Rule | Why |
|---|---|
| Only the harness flips status; every hop is a CAS on **expected status + epoch** | a stale settle matches 0 rows instead of overwriting the new owner |
| 0 rows is a **signal**, not a no-op to ignore | the fenced worker must abort its side effects too |
| An observed external fact (a merge, a provider receipt) flips state under a CAS | a redelivered event cannot double-apply |
| Persist "terminal call observed" **before** the job can be retried | after the terminal call a hung stream must never re-run |

Claim internals (`SKIP LOCKED`, visibility, vacuum) → [postgres-job-queue.md](postgres-job-queue.md).

## 💥 Prove it: kill at every boundary

A durable job is only as durable as what its author left outside a step. Test it the way it fails.

| Test | Does | Red when |
|---|---|---|
| **Crash at every boundary** | one clean run, recording **committed effects** (row writes, mails, calls out, enqueues — deduped by their idempotency key, as the provider would) apart from **attempts**; then one run per boundary crossed — after each step write, each settle — killing the worker there and letting a second worker reclaim after the lease; then the same boundary with the write's **answer lost** | a repeatable effect lands a different number of times than in the clean run (naming the effect and the step it follows); a nonrepeatable step sends **more than once**, or sends fewer times than the clean run without the run ending in its named in-doubt state; or, after recovery, the run is **not in an allowed terminal state** (stuck in `running` with every count right is still red) — extra **attempts** alone are never red |
| **Seeded fault simulation** | N workers, one queue, every driver call interleaved by a seeded picker and faulted: `kill`, `answer-lost`, `lease-lapse`, `duplicate-claim`, `clock-jump` | the app's invariant fails (replay by seed) — or **one seed traces two ways** (each seed runs twice) |
| **Real locking on** | the uniqueness / lock spec enables the lock the test env disables | the duplicate gets through |

- **A lost answer is at-least-once, never red**: the step landed, the caller heard "no" — no framework can tell those apart. Key the external call; the retry shows up as an extra attempt, the key keeps the committed effect at one.
- Count calls and you fail every correct keyed retry; count committed effects and you catch the unkeyed one.
- Fake the clock, the RNG and the queue under one owner → [deterministic-simulation.md](deterministic-simulation.md) · [../architecture/testing.md](../architecture/testing.md).
- The simulator does not cover the real database; run conformance tests on the driver and fault drills on real sockets.

## 🚫 What an agent gets wrong

| ❌ Wrong | ✅ Right |
|---|---|
| "The queue is reliable, so the job runs once" | at-least-once; rerun from the top is the contract |
| `queue.publish()` after `tx.commit()` — or before it | job row in the same tx; relay ships it |
| Enabling defer-to-commit and calling it an outbox | defer-to-commit still loses a job when the push fails after commit |
| `perform_bulk` / batch push inside a transaction | push after commit; runtime guard raises in test |
| Payload carries the whole record | `{ orgId }`; worker reads the row |
| Idempotency key with `Date.now()` or a session id in it | key from the work's identity only |
| Uniqueness lock declared, key method missing, locks off in test | implement the key; a spec runs with locking on |
| Retrying a payment / login / external write on redelivery | win a unique, fenced intent insert first; redelivery ends in-doubt |
| Guard = "read the history, then send" | guard = the insert; 0 rows → never send |
| Reclaim = "heartbeat missing → requeue now" | grace on your own clock, re-check, then move atomically |
| `UPDATE … SET status = 'done' WHERE id = $1` | CAS on status + epoch; 0 rows → abort |
| Remove from the source, then push to the destination | push first, remove after; a half-done move leaves a duplicate, never a loss |
| Retrying a dropped non-idempotent script | read back what it did |
| A job that crashes its worker retried forever | count reclaims, dead-set past the cap |
| Testing the happy path and calling it durable | kill at every boundary; compare effect counts |

## 🔗 Related

| Doc | For |
|---|---|
| [postgres-job-queue.md](postgres-job-queue.md) | Postgres-as-queue claim internals |
| [backpressure-and-limits.md](backpressure-and-limits.md) | retry budgets, backoff, bounded queues |
| [failure-and-failover.md](failure-and-failover.md) | classify failures by what fixes them |
| [replicas-and-singletons.md](replicas-and-singletons.md) | leader election, singletons, guarantees × replicas |
| [change-feeds.md](change-feeds.md) | commit-visibility and gap-free positions for relays |
| [../architecture/data-and-scale.md](../architecture/data-and-scale.md#-idempotency--exactly-once-enough) | deterministic enqueue ids, lease ≠ timeout |
| [../architecture/api-contracts.md](../architecture/api-contracts.md#-idempotency-key-on-writes) | `Idempotency-Key` on inbound HTTP |
