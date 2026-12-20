# 🧾 Reconciliation & Ingestion — external records without ids, matched without a cross product

> Land raw, then process under a lock. Give every id-less record a versioned identity hash. Match by block → score → solve; anything ambiguous goes to review, never to auto-match.

As of 2026-12. Distilled from a cash-management service that ingests statement rows from many providers, and a reconciliation engine that matches statement rows against ledger entries.

## 🚫 What an agent gets wrong

| ❌ Wrong | ✅ Right |
|---|---|
| A new source gets its own fetch → dedupe → persist orchestrator | Every source writes raw batches into the **one** canonical pipeline; the source only parses |
| Status is a free string column; any code sets any value | Status is a transition map validated by the model; an illegal jump fails the write |
| Dedupe key `(reference, date, amount)` — two identical same-day fees collapse into one | Same tuple + an **occurrence index** `0, 1, 2…` within the collision group |
| "Fix" twins by adding `description` to the key | Description is display text: providers reword, truncate and re-encode it → the same row re-hashes as new |
| Change the identity tuple in place | Bump an **identity version**; every hash is stored with the version it was computed under |
| `for a in left: for b in right: score(a, b)` | Blockers emit ≤ k candidates per row; score only those |
| Take the best-scoring pair, always | Runner-up within `contest_margin` → review; exact tie → review |
| Match a split payment by trying random combinations, or with floats | Exact subset-sum in minor units over a capped pool; count solutions — two means ambiguous |
| Unmatched rows silently fall out of the result | Every row ends in exactly one state; unmatched is a state |
| Order a day's rows by `created_at` / position in the file | Order by running-balance continuity (an Eulerian path), anchor loop days |
| Fixture = a full recorded page with real amounts | Fixture = the fragment the parser reads, synthetic amounts |

## 🚪 One ingestion path

**Rule: producers parse and land; one processor persists.** A parallel persister works in QA, then gets unwound — dedupe, retry, backoff, sync-session bookkeeping all re-derived, each slightly wrong.

| Stage | Owns | Never |
|---|---|---|
| Producer (per source) | fetch, parse, write raw batches (≤ 1,000 rows each), enqueue | persists domain rows, dedupes, retries on its own |
| Processor (one job per account) | the per-account lock, bounded retry, resume after the last committed batch | holds every batch in memory — stream them, one resident at a time |
| Pipeline (shared) | identity hash, dedupe, persist in committed chunks | knows which source a row came from beyond its identity config |

- **Mark a batch `completed` only after its persist call returned.** A retry then resumes at the first non-completed batch.
- **A lock bounds a crash, not the run.** Renew it after every batch; a lost lock stops the run for the retry to resume — see [replicas-and-singletons.md](replicas-and-singletons.md).
- **Two passes over the batches** when identity needs the whole window (occurrence indices, sort order): pass 1 keeps only hashes, positions and dates; pass 2 persists. Memory tracks the identity data, not the payloads.

### Status is a transition map

```ruby
VALID_STATUS_TRANSITIONS = {
  nil        => %i[pending],
  pending:    %i[processing],
  processing: %i[completed failed],
  completed:  [],                      # terminal
  failed:     %i[pending processing]   # manual reset, or automatic retry
}.freeze

validate :valid_status_transition, if: :status_changed?
```

- Terminal states have an empty list — a completed batch cannot be re-processed by accident.
- Pair with "stuck" scopes: `processing` and `updated_at` older than the lock bound → an alert, never a silent re-run.

## 🔑 Identity for records with no stable id

**Rule: identity = hash of a per-provider tuple + occurrence index, stamped with the tuple's version.**

```text
tuple(row)  = provider.identity_fields.map { row[f] }     # e.g. [reference, date, amount_minor]
group       = rows of the window with equal tuple, oldest first, stable order
assert complete(group)                                    # whole days, no truncated page — else review
row.occ     = position of row in its group                # 0, 1, 2 …
row.key     = sha256(provider ‖ tuple ‖ occ)              # occ folded in only if the provider lists it
row.key_ver = provider.identity_version                   # positive int; missing → raise, never default
```

| Decision | Why it holds |
|---|---|
| Tuple is **per provider**, in config | Providers differ in which fields are stable; one global key fits none |
| Occurrence index over the **whole fetch window**, oldest = 0 | A per-batch index restarts at each batch → the same twin gets two keys across runs |
| Index only a **complete** collision group | A fetch holding only the second twin numbers it 0 → it dedupes against the first and is lost. Windows cut on whole-day boundaries (the date is in the tuple); a group that may be partial — truncated page, intraday cut, fewer twins than already stored — goes to review, never to index dedupe |
| Index is opt-in per provider | A provider with a true reference never needs it; folding it in there only adds risk |
| Version column, never back-filled | A row says which tuple produced its hash; a tuple change cannot silently re-key history into duplicates |
| No fallback version for a configured provider | A made-up version is exactly the disagreement the column exists to rule out |

**Failure modes the fix history shows** — each one a recurring production bug class:

| Symptom | Cause |
|---|---|
| Row stored twice, one day apart | Provider re-dated a completed row by a day; date is in the tuple and nothing matched the neighbour day → fix the matcher, then archive the copies with an audit |
| Second copy of a same-day fee missing | A pre-batch dedupe filter keyed `[amount, reference, date, description]` dropped the twin **before** the occurrence index ran — the two rows differed only in running balance |
| Twin re-keyed on a re-fetch | Occurrence identity not preserved when a completed row was reused — the stored index must win over the parsed one |
| Same movement from two feeds (live list, later statement) | No pairing rule between the feeds — the statement row must fill the stored row's missing fields (running balance), not insert |

**Overlap windows are the norm.** Re-fetch with overlap in whole days, let the key absorb repeats. What "the provider returned nothing" means is a coverage question — see [change-feeds.md](change-feeds.md).

### Stream form: one row per key

```text
canonical_record(tenant, dataset, key) → (hash, payload, updated_at)
upsert … on conflict (tenant, dataset, key) do update … where canonical_record.hash <> excluded.hash
```

- A re-read with no change writes nothing — no churn, no downstream re-trigger.
- Keep history elsewhere if needed; the canonical table holds the current version only.
- Resume from a checkpoint table; read with keyset pages and an `updated_at` watermark minus a lag — see [../architecture/data-and-scale.md](../architecture/data-and-scale.md).

## 🧩 Matching: block → score → solve

**Rule: never O(n·m).** Candidate generation is the algorithm; scoring is a detail.

```text
cands  = union(blockers).pairs(left, right)         # each blocker: ≤ k per left row, closest first
scored = chunks(cands, 32k).parallel_map(features)  # bounded memory per chunk
scored = best_strategy(scored) − vetoes(scored)
groups = greedy_unique(scored, contest_margin=0.03)
# then 1:N / N:1 over what is still unmatched (below)
```

Cost: `O((n + m) log m + p·f)` for `p ≤ k·n` pairs and `f` features — linear in the input, not in its product.

| Blocker | Pairs when | Guard |
|---|---|---|
| Exact amount | equal signed amount within a date window | `max_per_row` |
| Amount band | `|right| ∈ [|left|·low − slack, |left|·high + slack]` — a fee or withholding in between | band derived from the explanations it must name |
| Reference token | shared digit run (`010012` ~ `10012`) in reference + description | token on > `max_postings` rows is noise (a year, a branch code) → skipped |
| Counterparty | same counterparty, same sign, `|right| ≤ |left|` | pool source for 1:N |

### Greedy with contest margin

```text
sort pairs by score desc (ties: by row ids, deterministic)
for each run of equal scores:
    pairs whose left and right are both free and appear once → take
        contested if runner-up(left) or runner-up(right) ≥ score − margin  → review
    the rest (rows shared inside the run) → union-find into tie groups   → review
```

- A taken but contested pair is **review**, not matched. A near-tie is the system saying "I can't tell".
- Exact ties grouped by union-find → one review item per connected component, not N² noise.
- Vetoes run before the solver: a vetoed pair never reaches greedy, however high it scored.

### Cross-currency and net payouts

| Case | Do |
|---|---|
| Left in currency A, right in B | Convert left at **that day's** rate, re-run the 1:1 pass; keep the FX difference as a reconciling item |
| Payout net of fees | `Σ right ∈ [|left|, |left| × fee_high]`; the gap becomes a fee item with its own evidence |
| Any 1:1 amount difference | Must be named by an explanation (fee, withholding) or it is not a match |

Money in minor units, never floats — see [money-and-ledgers.md](money-and-ledgers.md).

## ➕ Many-to-one: exact subset-sum

**Rule: exact, capped, counted.** One payment settling several invoices (or the reverse) is subset-sum — NP-hard in general, cheap with a capped pool.

```text
pool  = pool_blocker(anchor)                         # fetch past the cap to know it was hit
truncated = pool.capped or |pool| > max_pool
pool  = pool take max_pool=12, largest first
if |pool| > max_group_size: LimitHit                 # never a guess
A, B  = halves of pool
SA    = all subset sums of A                         # 2^(s/2)
SB    = all subset sums of B, sorted
for a in SA (check deadline after the first):
    for b in SB where lo − a ≤ b ≤ hi − a:           # binary-search the range
        if ++found == 2: return Ambiguous           # → review
        keep (a, b)
if truncated: return Review                        # a dropped item may make a second subset — or the only one
return found == 1 ? Unique : None
```

| Detail | Why |
|---|---|
| Meet-in-the-middle | `O(2^(s/2) · s)` instead of `2^s` — 12 items → 2×64 half-sums |
| Sums in 128-bit ints | Up to 12 int64 minor-unit amounts, plus the range bounds, overflow int64 |
| Stop at 2 solutions | Two subsets that sum right = no evidence for either → review |
| Truncated pool → review | Target 100, kept `60 + 40`, dropped 13th item 20 → `60 + 20 + 20` also fits; uniqueness over a cut pool proves nothing, and neither does "no subset" (kept items of 95, dropped 5 → `95 + 5`). Solve anyway — any subset is review evidence |
| Deadline is a `LimitHit`, never `None` | A found-but-unproven-unique subset is review evidence, never an auto-match |
| Range `[lo, hi]`, not equality | The same solver serves exact sums and net-of-fee bands |

## 📊 Every row ends in exactly one state

| State | Means |
|---|---|
| matched | unique, uncontested, evidence recorded |
| review | contested, tied, ambiguous subset, limit hit |
| reconciling item | a named difference (FX, fee, withholding) attached to a group |
| unmatched | no candidate survived — still an output row |

- **Every match group records evidence + the rules version.** A rules change is then a diff over groups, and "why did this match" has an answer.
- **Streaming**: unmatched rows stay **open by blocking key** until the counterpart arrives or a horizon expires; expiry turns them into `unmatched`, never drops them. Checkpoint-then-ack — see [outbox-and-delivery.md](outbox-and-delivery.md).

## 🔗 Ordering rows with no sequence number

**Rule: a day's rows form a path over running balances.** Each row is an edge `balance_before → balance_after`; the day's order is an **Eulerian path** (Hierholzer).

| Case | Handling |
|---|---|
| Path exists, covers every edge | that is the order |
| Built chain shorter than the row count | disconnected graph (two isolated loops) → infeasible, fail the day loudly |
| Parallel edges (identical before/after) | interchangeable; sort adjacency by `balance_after` so the result is deterministic across runs |
| Start balance = end balance | a **loop** — a circuit can open on any vertex; the day alone cannot say where it starts |

**Anchoring a loop day:**

| Situation | Anchor |
|---|---|
| Loop run mid-period | ending balance of the previous non-loop day |
| Loop run opens the period | starting balance of the first non-loop day after it (rewrite the run forward) |
| Nothing known yet | previous period's closing balance if it is a shared vertex, else the lowest shared vertex as a deterministic placeholder |
| Consecutive loops share no vertex | fail the day — never pick one |

## 🧪 Fixtures from real failures

- **Fragments only**: the sub-tree the parser reads (a table, a form), never a whole page or response.
- Synthetic amounts, invented account numbers, no names, no credentials, no cookies.
- Cut from the debug bundle of a failed run → the failure becomes a one-file regression test.
- Identity and matching tests assert on **twins, near-ties and two-solution subsets** — the cases that break in production. See [../architecture/testing.md](../architecture/testing.md).

## 🔗 Related

| Doc | For |
|---|---|
| [change-feeds.md](change-feeds.md) | coverage cursors; "empty is a claim" for external sync |
| [money-and-ledgers.md](money-and-ledgers.md) | minor units, ledger invariants |
| [outbox-and-delivery.md](outbox-and-delivery.md) | idempotent writes, checkpoint-then-ack |
| [replicas-and-singletons.md](replicas-and-singletons.md) | per-account locks, lease renewal |
| [algorithms-and-data-structures.md](algorithms-and-data-structures.md) | the catalog: meet-in-the-middle, union-find, Hierholzer |
| [../architecture/data-and-scale.md](../architecture/data-and-scale.md) | keyset pages, watermarks, bounded work per run |
| [../architecture/testing.md](../architecture/testing.md) | test shape |
