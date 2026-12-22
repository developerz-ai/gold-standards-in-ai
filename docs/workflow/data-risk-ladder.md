# 🪜 Data-Risk Ladder — never lose data

**Any step that can lose data climbs the ladder, one rung at a time, each rung proven before the next.** A cutover, a datastore move, a restore, a teardown, a migration that drops or rewrites. Losing data is the one failure an agent cannot fix forward.

**An additive migration does not climb it.** A new table or a nullable column deploys with the code, writers running, no drill. Its lock still counts: while `ALTER TABLE` waits for a long transaction, every later query waits behind it. Set `lock_timeout` **below the live request deadline** and retry with backoff. An index on a big table is its own job, which drops an `INVALID` leftover before it retries → [lock-safe DDL](../architecture/data-and-scale.md#-lock-safe-ddl--deploy-ordering).

## 🪜 The rungs (as of 2026-11)

| # | Rung | Proof before the next rung |
|---|---|---|
| 1 | **Stop and fence the writers** — scale them to zero, close the queue, then revoke write grants or set the database or role read-only | none running, and a test write is refused |
| 2 | **Prove zero writes** — never by row count: updates, and inserts balanced by deletes, leave it unchanged | a write-sensitive signal read twice, minutes apart, unchanged: the WAL/LSN position, the per-table insert/update/delete counters, or a checksum over the data |
| 3 | **Back up** | the backup exists in a second place, with a size and a timestamp after rung 2 |
| 4 | **Verify the backup by restoring it** | restored into a scratch target; row counts and a checksum or spot query match the source |
| 5 | **Switch** — point the readers and writers at the new target | a live probe reads and writes through the new path; the old one takes no traffic |

A backup nobody restored is a hope, not a backup. Rung 4 is the one skipped under time pressure, and the one that matters.

## ♻️ After the switch

| Rule | Because |
|---|---|
| **Tear down the old system fast** | two live systems drift and split writes |
| **Keep the old data copy until its retention holds** | it is the only rollback left past the point of no return |
| **Delete the last copy only as a human act** | nothing restores it → [the acts that stay human](../00-philosophy.md#who-this-is-for-ai-writes-100-of-the-code) |
| **Never rotate a live secret as a side effect** | every holder of the old key breaks at once, mid-cutover |

## 🔁 Fix forward, never revert

A broken change is fixed by a new change: a red deploy gets a fix PR, written from the evidence — logs, the failing probe, the trace.

**Users are hurting now → bring the service back first, in minutes.** Redeploying the last good image is a deploy, not a revert: `main` keeps the change and the fix goes forward from it.

| Broken | First | Then |
|---|---|---|
| the new build, schema unchanged or only added to | redeploy the last good image → [when that is safe](../infrastructure/deploy-contract.md#-rollback) | the fix PR |
| the new build, after a drop or a rewrite | no way back: the fix PR, at once | the missing rung goes into the plan |
| data written wrong | stop the writer | a gated backfill |
| `main` is red, nothing deployed | the fix PR. A clean `git revert` only when `main` blocks others and no fix is in hand | re-land with the fix |

| Why not `git revert` | The mechanism |
|---|---|
| Migrations do not revert | a migration runs once, everywhere, on merge → [merge → deploy](../developer-experience/ai-first-cicd.md#6-merge--deploy-without-a-human-bottleneck); reverting the code leaves old code on the new schema |
| A revert drops what rode the change | the other fixes in the PR go with it, and the next attempt starts from less |
| A revert is an unplanned change of state | it skips the thinking the fix needed; the defect comes back in the re-land |

Data written by the bad change is repaired forward too: a backfill with its own gate → [../architecture/data-and-scale.md](../architecture/data-and-scale.md#-migrations-vs-backfills).

---

**Related:** [opportunistic-improvement.md](opportunistic-improvement.md) — what may ride a cutover, and what never does · [shipping-doctrine.md](shipping-doctrine.md) — one path, replaced completely
