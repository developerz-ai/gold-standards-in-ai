# 🔄 Change Feeds — read "what changed" without missing a row

> A cursor is a promise that everything behind it was seen. Write timestamps, producer counters and empty pages break that promise silently — prove visibility, number the gaps, and advance only over coverage you can show.

## 🧭 Pick the shape

| Need | Shape | Section |
|---|---|---|
| Walk rows committed long ago — a backfill, a one-off sweep | keyset `where (created_at, id) > ($1,$2)` → [data-and-scale.md](../architecture/data-and-scale.md#work-per-run-is-bounded-by-a-constant-not-by-table-size) | — |
| Incremental re-read where a repeat is harmless (idempotent upsert by key) | `updated_at` watermark **minus a lag** | [Cheap fallback](#-cheap-fallback-watermark-minus-a-lag) |
| A feed consumers checkpoint against, no loss allowed | capture in the producer's tx → one publisher assigns positions → readers page to a committed head | [The exact feed](#-the-exact-feed-capture-publish-page-to-head) |
| Live changes over an at-most-once bus | `(producer, seq)` on every message, gap or silence timeout → fresh snapshot | [Gap detection](#-at-most-once-buses-number-every-message) |
| Pulling from a provider you don't control | cursor advances only over contiguous **proven** coverage | [External sync](#-external-sync-empty-is-a-claim) |

## ⏱️ A write timestamp is not a commit order

`(created_at, id) > cursor` as a change feed **skips rows**. `created_at` (and an app-side UUIDv7) is stamped when the row is written, not when it becomes visible.

| t | Session A | Session B | Reader |
|---|---|---|---|
| 1 | `insert` row a, `created_at = 10:00:00` — not committed | | |
| 2 | | `insert` row b, `created_at = 10:00:01`, commit | |
| 3 | | | reads → `[b]`, `has_more=false`, cursor = b |
| 4 | commit | | |
| 5 | | | resumes after b → **0 rows**. Row a is behind the cursor forever |

Proved with two Postgres sessions and synthetic data; a fresh read from the start returned both rows. Production incidence was never measured — which is the point: the loss is invisible. As of 2026-12.

- **Any column assigned before commit has this bug** — `created_at`, `updated_at`, `bigserial`, UUIDv7, a producer-side counter.
- **A settle delay shrinks the window, never closes it.** One slow transaction, a lock wait, a long backfill commits behind any fixed delay.

## ✅ The exact feed: capture, publish, page to head

| Step | Who | Rule |
|---|---|---|
| 1. Capture | the **producer's** transaction | a trigger on **every mutation the feed promises** (`AFTER INSERT OR UPDATE OR DELETE`) writes one capture row (ids, tenant, op, ordinal) — ORM, bulk and raw SQL all covered. Rollback = no capture |
| 2. Publish | **one** bounded publisher per tenant | locks the tenant's counter row, takes committed unpublished captures in capture order, assigns positions `head+1…head+n`, advances head — same tx. Producers never touch the counter lock |
| 3. Read | any consumer | one short snapshot: read head `H` + generation, page `position > cursor and position <= H order by position limit N+1` |
| 4. Checkpoint | consumer | store the last position it **processed**; never past the first one it skipped |

**Pick the payload contract.** Current-state feed: the capture holds ids only, the consumer reads the row as it is now — an update before the read collapses into one newer state, a delete reads as gone; correct for sync, wrong for an audit trail. Change-log feed: the capture holds the row's **version or an immutable payload** written in the same tx. An insert-only trigger is enough only when the source rows are immutable (an append-only audit table).

Why it works: a late commit is simply captured late and gets the **next** position. Positions `≤ H` are a closed, gap-free prefix — the publisher held the counter lock through commit.

```sql
-- publisher, one tenant per transaction
begin;
select head from feed_head where tenant_id = $1 for update;          -- the counter lock

with batch as (
  select ordinal, row_number() over (order by ordinal) as rn
  from feed_capture
  where tenant_id = $1 and position is null                          -- committed, unpublished
  order by ordinal
  limit 500
)
update feed_capture c
   set position = $head + b.rn
  from batch b
 where c.ordinal = b.ordinal;

update feed_head set head = head + $assigned where tenant_id = $1;
commit;                                                               -- closes the prefix
```

- **Per-entity order.** Two mutations of the same entity must publish in mutation order — the source row lock already serializes them; skip a locked entity **as a unit**, never half its captures.
- **Publisher crash between assign and head update** = the whole tx rolls back: no half prefix, no duplicate positions.
- **Delayed consumers** (a rules engine waiting N minutes) sample the cutoff once per page and stop at the first position that hasn't aged in. A later eligible row never advances the checkpoint past an earlier ineligible one.

### Cursors

| Rule | Why |
|---|---|
| Opaque, **signed**, **versioned** | a client can't forge a position into another tenant; a format change is detectable |
| Bound to tenant + scope + **generation** | a purge / restore bumps the generation in the same tx as the deletion → every old cursor is rejected loudly, never silently resumed into a rewritten history |
| `limit + 1` | the extra row is `has_more`; no `count(*)` |
| Old protocol stays until consumers move | an opt-in v2 cursor beside the legacy one; retire after the compatibility gate |

### Alternatives that fail

| Alternative | Fails because |
|---|---|
| Longer settle delay | a transaction can always commit behind it; timeouts don't cover every writer |
| Producer sequence (`bigserial`, app counter) | allocated before commit — a lower, still-invisible number appears after the reader moved past it |
| Order by transaction id / snapshot `xmin` | early-xid order inverts real outcomes (A gets its xid first, B restores, A deletes → xid order says delete→restore); and one old open transaction stalls every tenant |
| `after_commit` hook → Redis/queue as the only capture | crash between commit and publish = lost; bulk/raw writers bypass callbacks. Use a transactional outbox → [outbox-and-delivery.md](outbox-and-delivery.md) |
| App-level capture service | fine **only** if an enforced seam covers every writer, bulk and raw SQL included |

## 💸 Cheap fallback: watermark minus a lag

When a consumer re-reading a row is harmless, skip the publisher. Freeze each sweep's window, keyset-page inside it, advance the durable watermark only after the window is exhausted:

```sql
-- sweep start: freeze the window once
--   $lo = watermark - interval '10 minutes'   (lag > longest writer tx)
--   $hi = now()
-- each page; ($after_ts, $after_id) starts at ($lo, nil uuid)
select * from source
where (updated_at, id) > ($after_ts, $after_id)
  and updated_at <= $hi
order by updated_at, id
limit 500;
-- page shorter than 500 → window exhausted → watermark = $hi
```

- **Never page on `updated_at` alone.** 501 rows sharing one timestamp and a `> $watermark` + `limit 500` poll returns the same first 500 forever.

| Holds when | Breaks when |
|---|---|
| target is keyed: one row per `(tenant, key)`, rewritten only when a content **hash** moves | the consumer emits side effects (webhooks, emails) per row read |
| lag exceeds the longest writer transaction, **measured** | a backfill or bulk job runs longer than the lag |
| missing one row for a lag window is recoverable | the contract says "no loss" — then build the exact feed |

Write the lag and the measured max tx duration next to the query — a trip condition → [data-and-scale.md](../architecture/data-and-scale.md#shape-vs-capacity).

## 📡 At-most-once buses: number every message

Fire-and-forget pub/sub (core NATS `publish`, Redis pub/sub, UDP) cannot tell "nothing happened" from "eleven changes went by while I reconnected". A WAL/log position can't either — it is a byte offset, so a legitimate next change is an arbitrary jump.

| Rule | Detail |
|---|---|
| Stamp `(producer, seq)` on every envelope | `producer` = one run; `seq` monotonic from 1 within it |
| `seq > expected` = gap | a repeat or reorder is **not** a gap — the window's own position guard drops those; never lower `expected` on a redelivery |
| First message a node ever sees ≠ gap | a late joiner missed everything by definition; its subscriptions started after it did |
| A **new run** after a known one = gap | unless it says `from` (where it resumed) **and** the node already saw a change at or above `from`. Silence = gap |
| Clean handover raises the chain | a graceful shutdown announces how far it confirmed, so a deploy chains; a crash (no goodbye) still gaps |
| Side-by-side producers never chain | one per app process — a new one says nothing about the others; a hole inside any one sequence is a gap |
| Repair = fresh snapshot | tell the subscriber "re-read", never replay a log the bus never kept |
| Fields optional on the wire | a node reading an older producer detects nothing, rather than reporting false gaps |
| Silence past a timeout = gap | a gap shows only when a later number arrives, so a lost last message stays hidden while the producer is quiet — or dead. Idle producers beat `(producer, last_seq)`; a beat whose `last_seq` is **ahead of the last applied** seq = gap → re-snapshot. The **subscriber** also re-snapshots when it hears nothing from a producer for T — the fallback when the producer is dead |

**Detection, not delivery.** The sequence makes a loss visible — or once the subscriber's silence timeout fires; it does not make the bus reliable. Need delivery → a durable stream or the outbox → [outbox-and-delivery.md](outbox-and-delivery.md). Live fan-out mechanics → [realtime-fanout.md](realtime-fanout.md).

## 🌐 External sync: "empty" is a claim

A provider page that comes back empty or short is **ambiguous**: no data, a provider hiccup, a session that silently lost scope, or a truncated page.

| Rule | Detail |
|---|---|
| First empty bounded read **holds** the cursor | record it with a reason (`window_empty`), `succeeded=false`, cursor unchanged |
| A **confirmed repeat** is the minimum, not proof | a second session reads the exact same window — same account, same dates — and also gets empty. A one-day drift, another account, or the same session is not confirmation. A repeat does not rule out a scope loss that persists across sessions |
| Release on **independent evidence** | the session proves it can see the account (it is listed, a neighbouring window returns rows) **and** the window is complete (an authoritative record count of 0 for that window). Without it, advancing on a repeat is an accepted risk — write it down and keep a later reconciliation that re-reads the window |
| Advance only over **contiguous** coverage | interval finishing beyond a gap is remembered (`completed_ahead`), not crossed; the cursor absorbs it once the gap closes |
| Verdict from **committed state** | parallel intervals finish in any order; a row's `succeeded` is computed from the committed cursor at write time, never "whatever the last writer said" |
| A false negative beats a false positive | a covered day reported uncovered costs one more sync; an uncovered day reported covered is a silent stop |

Last-writer-wins on a verdict fails both ways: interval B is remembered, A advances and absorbs B, then B's stale "not advanced" lands last → a covered window reads failed. Or X advances, Y is remembered past a gap, X lands last → an **uncovered** window reads succeeded. That second order froze one account's cursor for ~2.5 months while every row said `succeeded: true` (1 of ~17k cursor rows across ~4.3k accounts). As of 2026-12.

### Pagination truncation recurs

| Symptom | Real case |
|---|---|
| A query helper returns its **default page** when no limit is given | four reads silently stopped at 50 rows — the caller held neither every row nor a page it chose |
| A recovery sweep reads only page one | 1,001 earlier parked rows hid a live approved step forever |

- **A read either takes an explicit `limit` and a cursor, or is bounded by construction.** Lint for the bare "all" call.
- **A sweep that must reach everything pages to exhaustion** (or to a budget it reports) → [data-and-scale.md](../architecture/data-and-scale.md#work-per-run-is-bounded-by-a-constant-not-by-table-size).
- **Test with N+1 rows past the page size**, with the interesting row last.

## 🧩 Mixed-version fleets: closed sets take two releases

During a rollout, old and new pods read the same rows and the same bus.

| Release | Readers | Writers |
|---|---|---|
| N | accept the new enum value / message kind / event type | never emit it (gated or not yet routed) |
| N+1 — after N is fully rolled out | — | emit it |

- **Same release = outage.** The first new pod writes the value; an old pod's strict parser throws on every read of that row until it rolls. One measured case: ingest answered 500 for the minutes between two app rolls; the sender does not redeliver a 5xx and disables the hook after repeats.
- **A stored member is forever.** Every reader of that row must understand it; removing a member is its own one-way door.
- **Persisted formats carry a version marker** (checkpoint files, cursors, cache records, envelopes). An old format is **rejected loudly**, never decoded with shifted fields. Without one, a field added mid-record decodes an old checkpoint with every later field shifted — plausible, wrong.
- Schema columns follow the same readers-first order → [data-and-scale.md](../architecture/data-and-scale.md#-lock-safe-ddl--deploy-ordering).

## ❌ What an agent gets wrong

| Wrong | Right |
|---|---|
| `where (created_at, id) > cursor` as a change feed | capture in the producer tx, publish positions, page to a committed head |
| "Add a 5-minute delay so in-flight writes land" | a delay is not a visibility fence — fix the ordering, keep delays only as a consumer policy |
| Ordering a feed by `bigserial` / txid | positions assigned **after** commit, by one publisher under a lock |
| Plain base64 position as the cursor | signed, versioned, tenant- and generation-bound |
| Subscriber assumes the bus delivered everything | `(producer, seq)` + gap detector + silence timeout → re-snapshot |
| Gap repaired by replaying "the log" | fresh snapshot; the at-most-once bus kept no log |
| Empty provider page → advance the cursor | hold; advance on a confirmed repeat **plus** evidence of scope and an authoritative zero count |
| Cursor jumps to the max finished interval | advance over contiguous coverage only; remember the rest |
| Aggregate verdict = last writer's flag | recompute from committed state at write time |
| `.all()` / no `limit` on a sync read | explicit limit + cursor, paged to exhaustion, tested past page one |
| New enum value written and read in one release | readers in N, writers in N+1 |
| New field in a persisted record, no version bump | version marker; old format rejected loudly |

## 🔗 Related

[outbox-and-delivery.md](outbox-and-delivery.md) — transactional outbox, per-hop guarantees · [postgres-job-queue.md](postgres-job-queue.md) — the publisher as a queued job · [realtime-fanout.md](realtime-fanout.md) — live fan-out, reconnects · [reconciliation-and-ingestion.md](reconciliation-and-ingestion.md) — external record identity · [../architecture/data-and-scale.md](../architecture/data-and-scale.md) — keyset sweeps, watermarks, deploy ordering · [../architecture/api-contracts.md](../architecture/api-contracts.md) — keyset pagination for list APIs
