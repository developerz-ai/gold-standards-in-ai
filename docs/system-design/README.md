# 🧮 System design

Distributed systems, the patterns that keep them correct, the algorithms and data structures behind them, and the tools we run them with — distilled from production systems agents built and operate. As of 2026-12.

| File | Topic |
|---|---|
| [outbox-and-delivery.md](outbox-and-delivery.md) | 📬 **Outbox & delivery** — a lose/duplicate table per hop, the commit is the enqueue, unrepeatable steps recorded before they act and ended "in doubt", epoch-fenced status hops, poison pills, kill-at-every-boundary proofs |
| [postgres-job-queue.md](postgres-job-queue.md) | 🐘 **Postgres as the job queue** — one claim CTE, `visible_at` as the lease (no reaper), every write fenced on the claim, HOT heartbeats, live-state idempotency index, a NOTIFY wake proven before it's trusted |
| [replicas-and-singletons.md](replicas-and-singletons.md) | 🧬 **Guarantees multiply by replica count** — declared scope + boot refusal, lease-row leaders + watermark fence, read-your-writes by LSN, time and quota from the authority |
| [change-feeds.md](change-feeds.md) | 🔄 **Change feeds** — a write-timestamp cursor skips late commits; gap-free positions after commit, numbered bus messages, sync cursors only over proven coverage, new enum values readers-first |
| [caching.md](caching.md) | 🗄️ **Caching, correct first** — keys carry the reader's authority and the build id, invalidation declared at the write, a fill fence against mid-fill invalidation, byte-bounded LRU, jittered TTLs |
| [backpressure-and-limits.md](backpressure-and-limits.md) | 🚦 **Backpressure & limits** — every gate, queue and retry has a number and a refusal past it: gates sized by resource, bounded streams, rate-limit algorithms, retry budgets, one backoff, propagated deadlines |
| [failure-and-failover.md](failure-and-failover.md) | 🧯 **Failure & failover** — classify by what fixes it (clock, human, nobody), durable breakers, provider outages proven by independent probes, rendezvous placement, failover that says so |
| [realtime-fanout.md](realtime-fanout.md) | 📡 **Realtime fan-out** — cursor + per-node ring makes a reconnect a zero-DB delta, caps as synchronous reservations, server-paced jittered reconnects behind an admission bucket |
| [deterministic-simulation.md](deterministic-simulation.md) | 🎲 **Deterministic simulation** — same `(content, seed, inputs)` → same bytes: fixed-point, labelled RNG streams, total order, canonical hash; lockstep vs rollback vs authoritative; spatial hash, flow fields |
| [reconciliation-and-ingestion.md](reconciliation-and-ingestion.md) | 🧾 **Reconciliation & ingestion** — versioned identity for id-less records, block → score → solve matching, ties to review, exact subset-sum, Eulerian ordering by running balance |
| [money-and-ledgers.md](money-and-ledgers.md) | 💰 **Money & ledgers** — `(minor, currency)`, unknown ≠ 0, one tier owns each balance, reserve → call → settle, conservation property tests, nightly checks that detect, never repair |
| [scale-ladder.md](scale-ladder.md) | 🪜 **Scale ladder** — one box to distributed with app code unchanged: unset env = embedded default, one image + `ROLE`, autoscale signal per role, a measurable "do not climb until" per rung |
| [algorithms-and-data-structures.md](algorithms-and-data-structures.md) | 🧠 **Algorithms & data structures** — the catalog: every trick we use, when to reach for it, when not to, and the doc that owns it |
| [toolbox.md](toolbox.md) | 🧰 **Toolbox** — the tools around the stack, one usage rule each: exact pins, parallel pre-push hooks, instruction-count perf gates, tmpfs test databases, promtool-tested alerts |

## The one-paragraph version
Every guarantee has a **scope** (one process or the fleet) and every hop a **delivery contract** (can it lose, can it duplicate) — write both down. **The commit is the enqueue**; a timestamp is not commit order; a cache miss must be correct, only slower. **Everything is bounded** — gates, queues, retries, subscriptions — and refuses past its bound instead of queueing into a memory fault. Classify each failure by **what fixes it**. Climb the **scale ladder** one measured rung at a time, with app code that never changes between rungs. Start from [data-and-scale.md](../architecture/data-and-scale.md) (shape now, capacity later) and [api-contracts.md](../architecture/api-contracts.md) (the HTTP edge).
