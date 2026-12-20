# 💰 Money & Ledgers — amounts, authority, conservation

> Money is a domain, not a number format: an amount carries its currency, every balance change is one transaction with a key, "unknown" is never zero, and the books are checked every night by code that cannot change them.

Display, rounding at the edge and `Intl` formatting live in [dates-money-timezones.md](../frontend-craft/dates-money-timezones.md#money) — not restated here.

## 📏 The rules

| Rule | Instead of |
|---|---|
| An amount is `(minor, currency)` — integer minor units, the currency travels with it | a bare `number`, a `Float`, a `price: 12.99` column |
| Exchange rates and ratios are decimals (`numeric`, `BigDecimal`, string on the wire) | rates as floats "because they are not amounts" |
| Floats in money code fail **lint**, not review | trusting every reviewer to spot `* 100` |
| `null` = unknown cost; `0` = known to be free | defaulting a missing price to `0` |
| Decide **per piece of state** where authority lives — one tier owns it | "the cache is usually right" |
| Every ownership / balance change: **one DB transaction**, both legs, one idempotency key | debit now, credit in a follow-up call |
| Lock and **re-read** the rows you draw down; compute from the locked copy | writing a residual from the caller's in-memory object |
| External spend: **reserve → call → settle \| release** | calling the vendor, then recording the cost |
| Over budget is a **coded refusal** the caller can act on | a generic `500`, or spending and warning later |
| Multi-currency "settled" = **nothing left in every currency** | checking only the home-currency residual |
| Conservation laws are **property tests** | three hand-picked example trades |
| Nightly invariant checks **detect, never repair** | a cron that "fixes" balances it thinks are wrong |
| Tenant passed **explicitly** into every money job and query | an ambient request context that is `nil` off the request path |

## 🔢 Representation

```ts
type Money = { minor: bigint; currency: string; scale?: number }; // scale: minor digits, from the currency table
// { minor: 129900n, currency: "EUR" }   { minor: 5000n, currency: "JPY", scale: 0 }
```

| Pitfall | What happens | Right |
|---|---|---|
| Float amount | `4.35 * 100` = `434.99999999999994` → truncate → **434** booked | integer minor units end to end |
| `/ 100` hardcoded | wrong for 0-decimal and 3-decimal currencies; ignores the currency | scale from the currency, applied only at format time |
| Rate as float | conversion drifts by a minor unit per row; reconciliation fails by cents | decimal rate, one rounding rule (banker's / half-even), applied once |
| Summing mixed currencies | a meaningless total that looks right | group by currency; convert in an explicit, dated step |
| Unknown cost → `0` | spend disappears from budgets; "free" calls look cheap | `null` carries through to the ledger; reports show it as unknown |
| Ratio flagged as money | percentage of two amounts rejected by the lint | a ratio is not an amount — exempt it by shape (divisor not a literal) |

### Lint it

A float-money lint is cheap and catches what review misses. As of 2026-12, one payments service's custom cop flags:

| Pattern | Matched on |
|---|---|
| `x.to_f`, `Float(x)`, `x.fdiv(y)` | `x` named `*amount*`, `*cents*`, `*balance*`, `*price*`, or a rate |
| `x / 100.0`, `x * 0.01` | same names, numeric-literal divisor/multiplier |

One bug sweep found float money in four places at once — invoice sync, reconciliation panels, rate lookup, a payment-split preview — before the cop existed. Known limit: a name heuristic misses `total`, `sum`, `x`; pair it with a typed `Money` that has no float accessor.

### Unknown is not zero

| Vendor says | Settle as |
|---|---|
| a recognized billable result | the known price |
| an explicit "unknown / not billed" | `0` — the vendor stated it |
| missing, blank, non-string, unrecognized | `null` — cost unknown, flagged for reconciliation |

The regression that caught it: expected `null`, received zero USD. Test the fallback path, not just the happy one.

## 🪜 Consistency tiers — decide where authority lives

Name each piece of state, then its tier. Authority is one tier; the others are copies.

| Tier | Example store | Consistency | May hold |
|---|---|---|---|
| 1 process-local | in-memory struct per connection | none | scratch, per-request state |
| 2 single-owner in-memory | one process owns a shard/world | strong within the owner | live simulation state, positions |
| 3 shared ephemeral | Redis-compatible cache / bus | eventual, broadcast | presence, chat, rate-limit counters, **read** caches |
| 4 transactional | Postgres (or a Postgres-wire distributed SQL) | strong, serializable where it matters | **every quantity anyone owns** — balances, inventory, currency, ledger |

| Contract | How it is enforced |
|---|---|
| Ownership never changes in tier 3 | the cache client's API **cannot express** an ownership write — a compile error, not a review comment |
| A move is two-sided | debit source + credit destination in **one** transaction, or neither |
| A retried request cannot double-apply | an idempotency key on every mutating money/economy op, unique in the DB |
| Ownership changes never ride the bus | services call the transactional store directly; the bus only announces after commit → [outbox-and-delivery.md](outbox-and-delivery.md) |

Get this wrong in a game economy and the result is item/currency duplication ("dupes") — historically the top killer of online-game servers. Same bug in a payments app: double payout.

```ts
// One move, one transaction, one key.
export async function transfer(db: Db, t: Transfer): Promise<{ txId: string }> {
  if (t.amount <= 0n || t.from === t.to) throw new Refusal("INVALID_TRANSFER");
  return db.transaction(async (tx) => {
    const claim = await tx.query(
      `INSERT INTO ledger_tx (tenant_id, idempotency_key, request_hash) VALUES ($1, $2, $3)
       ON CONFLICT (tenant_id, idempotency_key) DO NOTHING RETURNING id`, [t.tenant, t.key, hashOf(t)]);
    // replay: no balance touched; same key + different from/to/amount/currency → Refusal("IDEMPOTENCY_KEY_REUSED")
    if (claim.rowCount === 0) return recordedResult(tx, t.tenant, t.key, hashOf(t));
    const txId = claim.rows[0].id;

    const accounts = await tx.query(
      `SELECT id, balance_minor FROM account
        WHERE id = ANY($1) AND tenant_id = $2 AND currency = $3
        ORDER BY id FOR UPDATE`, [[t.from, t.to], t.tenant, t.currency]);
    if (accounts.rowCount !== 2) throw new Refusal("ACCOUNT_NOT_FOUND");   // throw = rollback, claim included
    const source = accounts.rows.find((r) => r.id === t.from)!;
    if (source.balance_minor < t.amount) throw new Refusal("INSUFFICIENT_FUNDS");

    await tx.query("UPDATE account SET balance_minor = balance_minor - $1::bigint WHERE id = $2", [t.amount, t.from]);
    await tx.query("UPDATE account SET balance_minor = balance_minor + $1::bigint WHERE id = $2", [t.amount, t.to]);
    await tx.query(
      `INSERT INTO ledger_entry (tx_id, account_id, currency, minor) VALUES ($1, $2, $4, -($5::bigint)), ($1, $3, $4, $5::bigint)`,
      [txId, t.from, t.to, t.currency, t.amount]);
    return { txId };
  });
}
```

| Check | Bug without it |
|---|---|
| `amount > 0` and `from ≠ to`, before the transaction | a negative amount passes the funds check and moves money backwards out of the other account |
| Idempotency key claimed with `ON CONFLICT … DO NOTHING`; a replay returns the recorded result | a plain `INSERT` raises a unique violation on replay — or, without the key, the move runs twice |
| The claim stores a hash of the request; a replay with a different hash is refused | a 20-unit transfer reusing a 10-unit transfer's key gets the old success back and moves nothing |
| Amounts bound as `$n::bigint` (or `numeric`) | an untyped `-$5` resolves to `double precision` and books a rounded entry beyond 2^53 |
| `tenant_id` and `currency` on the **locking** read; exactly two rows or refuse | an out-of-scope account is locked (blocking another tenant) or matched by id alone; the debit commits without its credit |
| One `SELECT … ORDER BY id FOR UPDATE` | A→B and B→A at once deadlock |
| Refusals throw, so the claim rolls back with everything else | a refused request's key is burned and the corrected retry is reported as a replay |

## 🔒 Lock, re-read, then draw down

A service that takes a caller's in-memory copy of a row and writes money from it has a race, even when today's callers cannot hit it.

As of 2026-12, the race one billing service's concurrency specs found:

| Step | Caller A | Caller B |
|---|---|---|
| load | invoice owes 100 (copy) | invoice owes 100 (copy) |
| lock credit (150) | draws 100 → credit 50 | waits |
| lock credit (50) | — | draws from its **stale** copy: takes 50 more → credit 0 |
| result | | credit **0**, invoice **still owes 50** |

| Fix | Why |
|---|---|
| Lock the invoice (`SELECT … FOR UPDATE` re-reads it), then lock the credit, then compute | the residual comes from the locked row, not the caller's copy |
| Same lock order as every other path touching both rows (payment apply: invoice, then credit) | two paths with opposite orders deadlock |
| A race spec with two stale copies of one row | proves it with a gated concurrency test → [testing.md](../architecture/testing.md#-concurrency-tests--gate-the-background-never-time-it) |

Fix the **class** — "a money write trusted a caller-supplied copy" — not the one caller shape that happened to expose it.

## 🧾 External spend — reserve, call, settle or release

Paid vendor calls (ads, LLM tokens, verification APIs) are money leaving. Book them like a card hold.

```
estimate → reserve(hold) ──► over budget? → refuse with a code (e.g. BUDGET_EXCEEDED); nothing sent
                │
                ▼
             call vendor (bounded: timeout + caller abort; idempotency key runId:stepId)
                │
     ┌──────────┼──────────────────────────┐
 failed before send     completed              failed after send / timed out
     │                     │                        │
  release(hold)       settle(actual)          settle(actual: null, failed)  — never release
```

| Case | Do | Never |
|---|---|---|
| Failed before anything was sent | release the hold | settle a cost |
| Failed or timed out **after** sending a paid call | settle as **unknown** (`null`) | release it as free — it may have spent |
| Vendor completed, ledger `settle` throws | keep the hold **and durably record the actual** (a pending-settlement row in its own transaction, retried until booked), then return success | report failure — the caller re-sends under a fresh key: a second order, a second post |
| `settle` arrives after the reaper closed the hold | write the actual to the same pending-settlement store for re-booking | drop it, or leave it only in a log line |
| Validate vendor output | **after** settlement | before — malformed output must not skip the booking |
| Spend-class verbs (send, pay, boost) | gated behind policy; no blind retry | auto-retry in a generic job wrapper |

Trap: "keep the hold, log the actual" is over-counted only while actual ≤ estimate. A charge of 120 against a hold of 100 undercounts by 20 until someone reads the log — and logs rotate. The actual must land somewhere durable that a reconciler drains.

Budgets are envelopes keyed by path (org → project → campaign) and inherited; over the envelope → fit the request or raise the envelope with a recorded reason.

## 💱 Multi-currency settlement

| Rule | Bug it prevents |
|---|---|
| "Fully applied" = residual is zero in **every** currency the document carries | a foreign-currency payment reads `0` in the home currency and still has a remainder in its own |
| Store both residuals (`amount_residual`, `amount_residual_currency`) and check both | trusting the converted column alone |
| Conversion is an explicit, dated step with its rate stored beside the result | re-converting later at today's rate and disagreeing with the books |

## ⚖️ Conservation laws as property tests

Example tests check the trades you thought of. Properties check the ones you did not.

| Law | Property |
|---|---|
| Double entry | every ledger transaction's entries sum to zero, per currency |
| Conservation | total quantity of each asset is invariant across any sequence of trade / mail / craft / transfer |
| No free lunch | no operation yields more than it consumed, unless it is an explicit, sourced mint |
| Merge of constraints | merging two policies/limits never widens either (commutative, idempotent where claimed) |

```ts
import fc from "fast-check";

test("a funded transfer applies: debit, credit, two entries", () => {
  const book = openingBook({ A: { EUR: 100n }, B: { EUR: 0n } });
  expect(applyOrRefuse(book, { from: "A", to: "B", currency: "EUR", amount: 40n })).toBe(true);
  expect([balance(book, "A", "EUR"), balance(book, "B", "EUR")]).toEqual([60n, 40n]);
  expect(book.transactions.at(-1)!.entries).toEqual([
    { account: "A", currency: "EUR", minor: -40n },
    { account: "B", currency: "EUR", minor: 40n },
  ]);
});

test("any sequence of transfers conserves the total, per currency", () => {
  fc.assert(
    fc.property(fc.array(arbTransfer, { maxLength: 200 }), (ops) => {
      const book = openingBook();
      const before = totalsByCurrency(book);
      for (const op of ops) {
        const valid = isFundedAndValid(book, op);            // judged before applying
        expect(applyOrRefuse(book, op)).toBe(valid);           // a refuse-everything stub fails here
      }
      expect(totalsByCurrency(book)).toEqual(before);
      for (const t of book.transactions) {
        // Per currency, per transaction: `+1 EUR, -1 USD` sums to 0 overall and is still unbalanced.
        for (const subtotal of subtotalsByCurrency(t.entries).values()) expect(subtotal).toBe(0n);
      }
    }),
  );
});
```

## 🌙 Nightly invariant catalog — detect, never repair

As of 2026-12, one payments service runs a nightly read-only pass over its ledger:

| Property | Rule |
|---|---|
| One catalog | a single list of checks (`N1`…`N10`); manifest, cursor decoder, paging, digest all read from it |
| Each check declares | its population, its cursor shape, every code it may emit |
| Versioned | catalog `VERSION` bumps when a check is added; a run opened under the old version stops as `catalog_version_changed` — never finishes with silently missing coverage |
| Read-only | checks read and report; none writes. Repair is a separate, reviewed, human-triggered act |
| Tenant-scoped | every query filters by tenant; cross-tenant links are themselves a check |
| Bounded pages | checks run as paged SQL with a cursor; a check a bounded page cannot judge is **left out with a written reason**, not approximated |
| Flagged | behind a feature flag, off by default, until its false-positive rate is known |

Example checks worth stealing:

| Check | Tolerance |
|---|---|
| converted amount vs the rate in force that day | 2% or one minor unit |
| stored rate equals its source row | exact |
| one external account identity on two connections | zero |
| imports / raw batches unfinished after 24 h | zero |
| links that cross tenants | zero |
| days where every row was machine-discarded | zero (a parser silently dropped a day) |
| stored labels the current parser would refuse | zero |

Why never repair: a checker that writes turns a detection bug into a data-loss bug, and it hides the upstream defect that produced the bad row.

## 🏢 Tenancy in money jobs

| Rule | Why |
|---|---|
| Pass the tenant **explicitly** into every service and job (`tenantId` in the payload) | ambient request context is reset after each request/job; in a worker, console or rake path it is `nil` |
| A query that leans on ambient tenant is a bug even if it "works" | a scope that skips its filter when the tenant is `nil` returns **every tenant's rows**, silently |
| If you must set ambient context, use a block that restores the previous value (`withTenant(t, () => …)`) | a leaked value bleeds into the next job on that thread |

Isolation mechanism belongs in the query or row-level security → [app-security.md](../architecture/app-security.md), [databases.md](../stack/databases.md).

## ❌ What an agent gets wrong

| Wrong | Right |
|---|---|
| `amount: number` with decimals | `{ minor: bigint, currency }` |
| `total = a.minor + b.minor` across currencies | group by currency; explicit conversion step |
| `cost ?? 0` | `cost ?? null`, and reports render "unknown" |
| debit in one request, credit in a follow-up | both legs in one transaction with one idempotency key |
| writing the balance through the cache "for speed" | cache holds read copies; authority is the transactional store |
| using the row object the caller passed in | `SELECT … FOR UPDATE`, recompute from the locked row, fixed lock order |
| calling the vendor, then inserting a cost row | reserve → call → settle \| release |
| releasing the hold when a paid call timed out | settle as unknown — it may have spent |
| returning an error because the ledger write failed after the vendor succeeded | keep the hold, record the actual durably for a reconciler, return success |
| "settled" when the home-currency residual is 0 | zero residual in every currency |
| a nightly job that fixes balances it thinks are wrong | read-only checks that emit codes; humans repair |
| `Current.tenant` inside a background job | `tenantId` in the job payload, in every query |
| unit tests with three example trades | property tests over random sequences: sum to zero, totals conserved |

## 🔗 Related

| Doc | For |
|---|---|
| [dates-money-timezones.md](../frontend-craft/dates-money-timezones.md#money) | formatting, display rounding, `Intl` |
| [outbox-and-delivery.md](outbox-and-delivery.md) | side effects after commit, steps you cannot repeat |
| [reconciliation-and-ingestion.md](reconciliation-and-ingestion.md) | matching external records against the ledger |
| [replicas-and-singletons.md](replicas-and-singletons.md) | whose clock and whose count is truth |
| [caching.md](caching.md) | what a cache may hold, invalidation |
| [postgres-job-queue.md](postgres-job-queue.md) | idempotent jobs, fenced acks |
| [testing.md](../architecture/testing.md) | concurrency tests, real-DB integration |
| [databases.md](../stack/databases.md) | Postgres defaults |
