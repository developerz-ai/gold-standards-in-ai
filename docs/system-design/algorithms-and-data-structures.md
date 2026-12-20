# 🧰 Algorithms & Data Structures — the catalog

> One row per trick we actually ship: what it is, when to reach for it, when not to, and the sibling doc that owns the depth. Tricks with no other home are written out below the catalog.

## 📏 The rules

| Rule | Fails when |
|---|---|
| Name the structure before writing the loop — most "slow" code is a missing index, heap or map | a nested scan ships because nobody asked "what lookup is this?" |
| Reach for the boring row first; a clever structure needs a measured trigger | a bloom filter guards a set that fits in a `Set` |
| Every in-memory index is **bounded** — by count or bytes, oldest evicted | a per-request or per-job map grows with the corpus |
| Every ordering is **total** — tie-break on a unique key | two stores (dev memory, prod SQL) return different pages for the same query |
| A hash that places data or names a key is **stable across processes and releases** — pin it with golden vectors | a language's built-in hash, or a hash "upgrade", reshuffles every key |
| A deferred structure carries its trip condition in the code | "we'll add an index later" with no number attached |

## 🗂️ The catalog

### 🚚 Queues & scheduling

| Structure | The trick | Reach for it when | Don't when | Owner |
|---|---|---|---|---|
| `for update skip locked` claim | N workers take disjoint batches in one statement; held rows are skipped, never waited on | Postgres is already the system of record and jobs/sec fit one primary | fan-out of millions/sec — a log broker's job | [postgres-job-queue.md](postgres-job-queue.md#-the-claim--one-statement-one-seek-per-queue) |
| Lease rows | fleet-wide concurrency = a bounded set of rows with an expiry, claimed like jobs | a cap must hold across replicas ("≤ 4 exports at once") | one process — a local semaphore is enough | [postgres-job-queue.md](postgres-job-queue.md#-fleet-concurrency-as-lease-rows) |
| Partial unique index | unique index over **live** states only → a duplicate enqueue returns the existing job; a finished one frees the key | idempotent enqueue that must allow a re-run after completion | the key must be unique forever — a plain unique index | [postgres-job-queue.md](postgres-job-queue.md#-idempotency-is-not-optional) |
| LPT chunks | sort background work **largest-first**, hand out in chunks of 16 | uneven task sizes on a fixed pool — the long task starts first, not last | tasks are uniform — FIFO is simpler | below — [Search & indexes](#-symbol-search-index) |
| d-ary min-heap (4-ary) | shallower than binary (log₄ n levels), children share a cache line; capacity kept across `clear()` → zero allocs once warm; ~1.3–2× faster for A* open sets | a hot priority queue: pathfinding, event scheduling in-process | a durable schedule — `order by run_at` on an index is the queue | — |
| Heap + version stamps (lazy deletion) | push `(cost, a, b, ver[a], ver[b])`; on pop skip if a stamp ≠ current version; bump version on change | priorities change often and decrease-key is awkward (mesh edge collapse, Dijkstra variants) | stale entries would outnumber live ones 10:1 — rebuild instead | — |

### 🗄️ Caches

| Structure | The trick | Reach for it when | Don't when | Owner |
|---|---|---|---|---|
| Byte-bounded LRU | linked list + `Map`, budget in **bytes** of the encoded value, decode per hit | per-instance hot reads | the value is a live object other readers can mutate | [caching.md](caching.md#-in-process-lru) |
| Tag index | `tag → Set<key>` maintained on set/evict → tag invalidation never scans | one write invalidates many keys | keys map 1:1 to rows — delete the key | [caching.md](caching.md#-in-process-lru) |
| Fill fence | a fill started before an invalidation may not write its stale value back | any read-through cache with concurrent writers | never — single-flight alone does not fix this race | [caching.md](caching.md#-the-fill-fence--the-race-single-flight-does-not-fix) |
| Ring buffer + `(epoch, seq)` | bounded per-node history; reconnect inside the ring = delta, zero DB work; epoch change = snapshot | live fan-out with reconnect herds | durable history — that is a change feed | [realtime-fanout.md](realtime-fanout.md#-cursor-ring-epoch) |

### 🚦 Rate limiting & backpressure

| Structure | The trick | Reach for it when | Don't when | Owner |
|---|---|---|---|---|
| Token bucket | refill rate + burst size | allow bursts, cap the average | the downstream cap is on *in-flight*, not rate | [backpressure-and-limits.md](backpressure-and-limits.md) |
| Sliding window | count in the trailing window, no reset-boundary double burst | a provider's quota is "N per rolling minute" | a fixed-window quota you must mirror exactly | [backpressure-and-limits.md](backpressure-and-limits.md) |
| Leaky bucket | constant drain rate | smooth output to a strict-pace downstream | bursts are fine | [backpressure-and-limits.md](backpressure-and-limits.md) |
| Concurrency limiter / bounded gate | cap in-flight + a bounded wait queue; full queue → reject fast | a downstream that degrades with parallelism (DB pool, LLM provider) | — every outbound call has one | [backpressure-and-limits.md](backpressure-and-limits.md) |
| Retry budget | retries ≤ a fraction of requests across the fleet | any retrying client | — a per-call `maxRetries` alone multiplies load in an outage | [backpressure-and-limits.md](backpressure-and-limits.md) |
| Clamp-before-jitter backoff | cap the exponential **then** jitter — jitter on an unclamped value overflows or herds at the cap | any retry loop | — | [backpressure-and-limits.md](backpressure-and-limits.md) |
| Deterministic jitter | jitter seeded from `hash(key, attempt)` → spread, yet reproducible in tests | scheduled retries you must replay | security-relevant randomness | [backpressure-and-limits.md](backpressure-and-limits.md) |

### 🎯 Hashing & placement

| Structure | The trick | Reach for it when | Don't when | Owner |
|---|---|---|---|---|
| Rendezvous (HRW) hashing | score `hash(key ‖ member)`, take the highest; a resize moves only the lost/new member's share | sticky placement over a small member set (≤ ~100), weights or exclusions needed | `hash % n` — a resize moves almost every key | [failure-and-failover.md](failure-and-failover.md#-sticky-placement--rendezvous-hashing) |
| Jump consistent hash | `jump_hash(stable_hash(key), n)`: n → n+1 moves 1/(n+1) of keys, O(ln n), no ring memory | partitioning a stream by key into **numbered** buckets that only grow | members leave from the middle or carry weights — rendezvous | — |
| Golden vectors | hard-coded `(input) → bucket` assertions | any placement or key-deriving hash | — a hash change is a breaking change with a migration note | [failure-and-failover.md](failure-and-failover.md#-sticky-placement--rendezvous-hashing) |
| Stable hash (FNV-1a 64) | same bytes → same hash on every process, machine, release | placement, partitioning, fingerprints | anything adversarial or authority-bearing — keyed hash, ≥ 64 bits | [realtime-fanout.md](realtime-fanout.md) |

### 🔎 Search & indexes

| Structure | The trick | Reach for it when | Don't when | Owner |
|---|---|---|---|---|
| Hybrid search + RRF | fuse full-text and vector rankings **by rank**, not score | user-typed queries over docs/tickets/code | the corpus is short labels — full-text alone | [below](#-hybrid-search-with-reciprocal-rank-fusion) |
| Filtered hnsw widening | bounded iterative scan, else app-computed `ef_search`; exact search only for a small tenant | a tenant/metadata filter on a shared vector index | one tenant per table | [below](#filtered-hnsw-widen-the-scan-then-fall-back) |
| Signed, scoped keyset cursor | HMAC over `(scope, key tuple, id)` | any paginated read | — offset is never the answer | [below](#-keyset-cursors-signed-and-scoped) |
| Microtask coalescing + sibling preload | point lookups → one `where id in (…)` | an ORM-style `findById` called per row | the caller can write the join itself — write it | [below](#-automatic-n1-removal) |
| Trigram + segment-head index | name trigrams + camel/snake boundary heads, delta+varint postings | symbol / identifier search | full-text over prose — Postgres FTS | [below](#-symbol-search-index) |
| Interval index | per file sorted `(start, end, sym)` → enclosing symbol for `file:line` | mapping stack traces, diffs, grep hits to symbols | — | [below](#-symbol-search-index) |
| Sharded interner | 64 shards → `StringId` u32 | millions of repeated strings across threads | single-threaded — one map | [below](#-symbol-search-index) |

### 🧩 Matching & reconciliation

| Structure | The trick | Reach for it when | Don't when | Owner |
|---|---|---|---|---|
| Block → score → solve | block on cheap keys, score candidate pairs, assign one-to-one | matching external records to internal ones | an exact shared id exists — join on it | [reconciliation-and-ingestion.md](reconciliation-and-ingestion.md) |
| Meet-in-the-middle subset sum | split candidates in half, enumerate sums of each, join → O(2^(n/2)) | "which of these n payments add up to this deposit", n ≤ ~40 | n large — bound the candidate set first | [reconciliation-and-ingestion.md](reconciliation-and-ingestion.md) |
| Eulerian path (Hierholzer) | every edge used once, linear time | chaining transfers/legs into one route | the graph is not connected or degrees don't balance — check first | [reconciliation-and-ingestion.md](reconciliation-and-ingestion.md) |
| Occurrence index | identity = `(natural key, occurrence n)` | identical-looking external rows that are genuinely distinct | the source supplies a stable id | [reconciliation-and-ingestion.md](reconciliation-and-ingestion.md) |
| Semantic 3-way JSON merge | merge generated JSON by key, not line | i18n catalogs, manifests, lockfile-like JSON in git | hand-written JSON with comments/order meaning | [below](#-semantic-merge-driver-for-generated-json) |

### 🗺️ Spatial & simulation

| Structure | The trick | Reach for it when | Don't when | Owner |
|---|---|---|---|---|
| Uniform spatial hash | cell = `floor(position / size)`; query neighbours = 9 cells | many similar-sized moving entities | sizes vary by orders of magnitude | [deterministic-simulation.md](deterministic-simulation.md) |
| Quadtree | adaptive subdivision | clustered or mostly-static data of mixed size | everything moves every tick — rebuild cost dominates | [deterministic-simulation.md](deterministic-simulation.md) |
| Flow field | one BFS/Dijkstra from the goal, every unit reads its cell | many agents, one destination | few agents, many destinations — A* per agent | [deterministic-simulation.md](deterministic-simulation.md) |
| Generational entity ids | `(index, generation)`; a stale handle fails the generation check | slot reuse in an entity store | ids are database rows | [deterministic-simulation.md](deterministic-simulation.md) |
| Splitmix sub-stream RNG | one seed → independent named streams | replayable simulation where adding a consumer must not shift others | crypto | [deterministic-simulation.md](deterministic-simulation.md) |

### 🔒 Ordering & concurrency

| Structure | The trick | Reach for it when | Don't when | Owner |
|---|---|---|---|---|
| Commit-visibility fence | advance a cursor only below the oldest in-flight transaction | reading "what changed" from a table | — a write timestamp is not a commit order | [change-feeds.md](change-feeds.md) |
| Gap-free positions | assign positions at capture under one lock → a closed prefix | an exact change feed | best-effort feeds — watermark minus a lag | [change-feeds.md](change-feeds.md#-the-exact-feed-capture-publish-page-to-head) |
| `(producer, seq)` gap detection | `seq > expected` = gap → fresh snapshot | live updates over an at-most-once bus | the bus is durable and replayable | [change-feeds.md](change-feeds.md#-at-most-once-buses-number-every-message) |
| Generation fence | bump a counter per key; a result tagged with an older generation is dropped | async work whose input can change mid-flight (re-index, autocomplete, reconfigure) | — correctness never depends on prompt cancellation | [backpressure-and-limits.md](backpressure-and-limits.md) |
| Serial lane per key | one executor per key; ordered within, parallel across | per-document / per-account ordering without locks | global order is required | [realtime-fanout.md](realtime-fanout.md#-ordering-serial-lanes-per-key) |
| State transition map | `Record<State, State[]>`; terminal states map to `[]`; an illegal move throws | any lifecycle (`running → waiting_input → done`) | — persist with `update … where status = $from` | [outbox-and-delivery.md](outbox-and-delivery.md) |

### 🔤 Encoding

| Structure | The trick | Reach for it when | Don't when | Owner |
|---|---|---|---|---|
| Delta + varint postings | store gaps between sorted u32 ids, 7 bits per byte | sorted id lists (postings, adjacency) | random access by position — fixed width | [below](#-symbol-search-index) |
| UUIDv7, app-side | time-ordered ids → keyset by id, index locality | every new table | the id must not leak creation time | [../architecture/api-contracts.md](../architecture/api-contracts.md#-pagination--keyset-always) |
| Null-tagged cursor keys | `~` for NULL, `!` + value for present | a nullable sort key in a cursor | — | [below](#-keyset-cursors-signed-and-scoped) |

## 🔍 Hybrid search with reciprocal-rank fusion

Rule: run full-text **and** vector, fuse by rank. Pure vector loses on exact identifiers, error codes, SKUs and rare terms — what embeddings blur.

```sql
create table chunks (
  id        text primary key,
  content   text not null,
  embedding vector(1024) not null,
  tsv       tsvector generated always as (to_tsvector('english', content)) stored
);
create index on chunks using hnsw (embedding vector_cosine_ops);
create index on chunks using gin (tsv);
```

| Piece | Rule |
|---|---|
| Fusion | `score(d) = Σ 1 / (k + rank_i(d))`, `k = 60` — only order counts, so incomparable score scales need no normalising |
| Ties | common in RRF (two docs swap rank across lists → equal score) → order `score desc, id asc` in **every** store, or dev memory and prod SQL return different pages |
| Lexical query | each word its own `phraseto_tsquery`, OR-ed, ranked by `ts_rank_cd` — nothing a user typed is query syntax |
| `k`, `rrfK` | validated finite — a `NaN` makes every fused score `NaN` |
| Filtered vector read | see [Filtered hnsw: widen the scan, then fall back](#filtered-hnsw-widen-the-scan-then-fall-back) |

```sql
-- any-word lexical query: an identifier the parser splits still matches as one phrase
select string_agg('(' || phraseto_tsquery('english', w)::text || ')', ' | ')::tsquery
from regexp_split_to_table($1, '[[:space:]]+') w
where length(to_tsvector('english', w)) > 0;
```

### Filtered hnsw: widen the scan, then fall back

Rule: pgvector filters **after** the index scan, so a filtered read sees only the scan's candidates. Expected hits ≈ `candidates × selectivity` — a tenant holding 0.5% of rows gets ~0.5 hits from `ef_search = 100`, ~5 from the 1000 cap. A fixed multiple of `k` is wrong; size from the filter.

Try in order; stop at the first step that returns `k` rows (or every row the tenant holds):

| Step | Read |
|---|---|
| 1. Bounded iterative scan (pgvector ≥ 0.8) | `set local hnsw.iterative_scan = relaxed_order` — scans on until `k` rows pass, capped by `hnsw.max_scan_tuples` (default 20 000); `relaxed_order` → re-sort the page by distance |
| 1′. Older pgvector | compute `ef = clamp(ceil(k / s × 2), 40, 1000)` **in the app** (`s` = tenant rows ÷ table rows, cached count), then `select set_config('hnsw.ef_search', $1, true)` **in the same explicit transaction as the vector query** — `SET` takes a literal, never an expression; `true` = transaction-local, so under autocommit it resets before the next statement |
| 2. Exact filtered search | only when the tenant's **absolute** row count is small (≤ ~the scan budget, e.g. 20 000) — cost is its row count, not its share |
| 3. Still short, tenant large | partial hnsw index or partition for that tenant — never an exact scan over a million rows per query |

```sql
-- exact: the planner must not pick hnsw → order by an expression the index cannot serve
select id, content, embedding <=> $2 as distance
from chunks
where tenant_id = $1
order by (embedding <=> $2) + 0, id
limit $3;
```

A tiny tenant is the cheap case for exact search: its row count *is* the cost.

| Query builder | Problem |
|---|---|
| `to_tsquery` | user `& \| ! : *` parsed as operators → syntax errors, injected logic |
| `plainto_tsquery` | ANDs every word, no phrases |
| `websearch_to_tsquery` | safe syntax, but ANDs every word → a whole question matches no chunk, and hybrid silently degrades to vector-only |
| per-word `phraseto_tsquery`, OR-ed | any word matches, rank orders, split identifiers stay one phrase |

## 🔖 Keyset cursors, signed and scoped

Rule: a cursor is `(scope, sort-key tuple, id)`, HMAC-signed, verified with a timing-safe compare. Basic keyset: [api-contracts.md](../architecture/api-contracts.md#-pagination--keyset-always) · [query-shape.md](../architecture/query-shape.md#keyset-not-offset).

| Piece | Rule |
|---|---|
| Signed, **not** encrypted | the client already holds the rows; the signature stops it *inventing* a position |
| Scope | `(entity, filters, sort)` — a cursor replayed against another read → coded `X_CURSOR_INVALID`, never a silently wrong page, never "from the top" |
| Authz | tamper-evidence only — policy still runs on every page |
| Tie-break | primary key last in the tuple → total order |
| Nullable sort key | `asc nulls last` / `desc nulls first`; encode `~` NULL / `!` present; no row-value comparison across a nullable key |
| Unseekable types | `jsonb`, `bytea`, arrays refused at plan time, before a statement exists |
| Bad cursor fix text | "drop the cursor and request the first page" |

## 🔁 Automatic N+1 removal

Rule: keep `findById`'s signature; make it batch underneath. Explicit batching first: [query-shape.md](../architecture/query-shape.md#batched-ports).

| Layer | Catches | Mechanism |
|---|---|---|
| Microtask coalescing | `Promise.all(rows.map(r => findById(r.authorId)))` | lookups issued in one microtask → one `where id in (…)`, chunked at 500 ids per statement |
| Sibling preload | `for (const r of rows) await findById(r.authorId)` — each await is its own microtask, the coalescer never sees two | a page already read is indexed by its FK **values**; the first lookup of one loads all siblings in one statement, the rest of the loop is served from memory |

| Guard | Rule |
|---|---|
| Bounded | both maps capped (e.g. 4 × 500 keys), oldest page evicted — the store lives as long as the request **or the whole job attempt** |
| Same authority | a preloaded row is served only to a lookup with the same scope key, same client, **no write since** — a security boundary, not a tuning knob |
| Any write forgets | triggers and FK actions rewrite rows the statement never named → forget on every write, any entity |
| One switch | a driver option, not an app config key |

## 🔀 Semantic merge driver for generated JSON

Rule: generated JSON merges **by key**. A line merge conflicts on every parallel addition — the entry before each gains a trailing comma on both sides.

```gitattributes
# .gitattributes — ships in the repo
locales/*.json  merge=json-keys
```
```ini
# .git/config — per clone; set by bin/setup
[merge "json-keys"]
    driver = ./bin/merge-json-keys %O %A %B
```

| Case | Result |
|---|---|
| key added on one side / both sides with the same value | taken |
| key removed on one side, unchanged on the other | removed |
| two different values for one key | **conflict** — which wording ships is a decision, not the driver's |
| output | keys sorted deep → byte-stable, diff-friendly |
| driver not configured in this clone | git falls back to the text merge **silently** → `bin/setup` writes the config; CI never needs it |

## 🔡 Symbol search index

Rule: index identifiers the way people type fragments of them. Design for a code-intelligence engine, as of 2026-12; targets exact ≤ 0.5 ms, fuzzy p99 ≤ 5 ms at 1M symbols.

| Piece | Rule |
|---|---|
| Tokens | trigrams of the lowercased name + trigrams of **segment heads** (camelCase / snake_case / digit boundaries) + 1–2 char tokens → `gUB` finds `getUserById` |
| Postings | sorted u32 symbol ids, delta + varint |
| Intersection | shortest list first, galloping (exponential) search into the longer → cost tracks the rarest token |
| Ranking | fuzzy DP on **candidates only**, never the corpus; × kind prior × graph rank × proximity × BM25 |
| Prefix | sorted `(lower name, sym)` array + binary search |
| Content grep | linear SIMD scan; a content trigram index is **deferred** until grep p99 > 100 ms on the real corpus |
| Interner | 64 shards (mutex + map + arena) → `StringId` u32; lock-free read of already-interned ids; compact when garbage > 30% |
| Scheduling | background pool pops chunks of 16, largest-first (LPT); interactive pool routes `hash(doc) % n` for cache affinity; a per-file generation counter drops stale results |

## 🚫 Deliberately absent

As of 2026-12. Each has a trigger; none is wired in without it.

| Structure | Status | Reach for it when |
|---|---|---|
| Hash ring (consistent hashing with vnodes) | not used — rendezvous covers small member sets, jump hash covers numbered partitions | thousands of members **and** arbitrary member removal **and** O(n) scoring per key measured too slow |
| Bloom / cuckoo filter | not used | a negative lookup against a set too big for memory, where each false "maybe" costs one I/O and each avoided I/O is measured |
| CRDTs | not used | offline **concurrent** edits of one document must merge without a server — collaborative text; not lists of rows → [realtime-fanout.md](realtime-fanout.md#-pick-the-tier-first) |
| Priority queue as a **durable** queue | not used — `order by run_at` on an index is the queue | never in-process for durable work; in-process heaps (above) are for hot transient searches only |

## ❌ What an agent gets wrong

| Wrong | Right |
|---|---|
| vector-only RAG | hybrid + RRF; exact codes and ids live in full-text |
| min-max normalising BM25 and cosine before summing | fuse by rank |
| `websearch_to_tsquery(question)` | per-word `phraseto_tsquery`, OR-ed |
| `where tenant_id = $1 order by embedding <=> $2 limit 10` on a shared hnsw index, default settings | bounded iterative scan (or app-computed `ef_search` via `set_config`); exact search only for a small tenant; partial index for a big one |
| base64 cursor of the last row, unsigned | HMAC-signed, scoped to the read, coded error on mismatch |
| encrypting cursors "for security" | sign; authorize every page |
| `offset` for "admin only" tables | keyset |
| `Promise.all` batching only | coalescing **and** sibling preload — sequential awaits are the common loop |
| an unbounded per-job identity map | bounded by keys, oldest page evicted |
| line merge on generated JSON, conflicts resolved by hand | key-wise merge driver; real value conflicts stay conflicts |
| `hash(key) % n` for placement | rendezvous or jump hash, golden vectors |
| `std::hash` / language hash for a persisted bucket | a specified stable hash (FNV-1a 64, xxh3) |
| decrease-key bookkeeping on a heap | push again with a version stamp, skip stale on pop |
| adding a bloom filter, content index or CRDT "for scale" | the trigger in the table above, measured |

## 🔗 Related

| Doc | Owns |
|---|---|
| [postgres-job-queue.md](postgres-job-queue.md) | claim, lease rows, partial unique idempotency |
| [caching.md](caching.md) | LRU, tag index, fill fence |
| [backpressure-and-limits.md](backpressure-and-limits.md) | rate limiters, gates, retry budgets, backoff, generation fence |
| [failure-and-failover.md](failure-and-failover.md) | rendezvous hashing, golden vectors |
| [change-feeds.md](change-feeds.md) | commit visibility, gap-free positions, seq gaps |
| [realtime-fanout.md](realtime-fanout.md) | rings, epochs, serial lanes, CRDT tiers |
| [reconciliation-and-ingestion.md](reconciliation-and-ingestion.md) | matching algorithms, occurrence index |
| [deterministic-simulation.md](deterministic-simulation.md) | spatial structures, entity ids, RNG streams |
| [../architecture/query-shape.md](../architecture/query-shape.md) | one statement per question, batched ports |
| [../architecture/api-contracts.md](../architecture/api-contracts.md) | keyset pagination on the wire |
| [../stack/databases.md](../stack/databases.md) | Postgres, pgvector |
