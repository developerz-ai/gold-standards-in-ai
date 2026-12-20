# 🗄️ Caching — correct first, then fast

> A miss must be correct and merely slower. Key by the read's authority, invalidate at the write site, fence every fill against the invalidation that raced it.

## 📏 The rules

| Rule | Instead of |
|---|---|
| **A miss is correct, only slower** — no code path depends on a hit | a feature that breaks when the cache is cold or down |
| Authorization runs **before** any tier is read | a cached payload served to a caller the policy would refuse |
| The key carries the read's **authority** — actor by default; tenant or global only by a written declaration | a hand-built key that forgets the tenant |
| Keys are **generated** from query name + authority + input fingerprint + tags | string concatenation at each call site |
| **Payload** keys include the build id; **invalidation** keys (tag buckets, generations) do not | two versions reading each other's payloads — or a bust on one build missing the other's entries |
| Invalidation is **declared at the write site** as typed tags | "remember to also bust X" in a file the writer never opens |
| Every fill is **fenced**: sample the invalidation epoch before `load()`, check it before publishing | a read-through that republishes pre-write rows for a full TTL |
| Every key has a TTL, **jittered** | identical leases that all expire in the same second |
| In-process tier bounded in **bytes** | an entry-count cap with variable-size payloads |
| A failed load is **never cached** | one transient error pinned as the answer until TTL |
| A stalled shared store is a **miss within a deadline** (~150 ms) | a request hanging on the cache |
| No `flushAll`; bust by tag | purging everything because nobody knows what a write touched |

Basics already in the KB — TTL on every key, `SCAN` not `KEYS`, single-flight, token-checked lock release: [../stack/databases.md](../stack/databases.md). Not restated here.

## 🪜 Tiers, read in order

| Tier | Store | Lifetime | Hit cost | Holds |
|---|---|---|---|---|
| 1 | request memo | one request | ~0 | the same read called by three components → one load |
| 2 | in-process LRU | process, byte-bounded | µs | hot rows, policy lookups, compiled templates — per instance, so a probabilistic hit |
| 3 | shared Redis-protocol store | cross-instance, jittered TTL | ~1 ms | shared query results, rendered fragments |
| 4 | CDN / HTTP headers | client + edge | — | `Cache-Control`, `ETag`, `stale-while-revalidate` |

| Rule | Why |
|---|---|
| Read 1 → 2 → 3 → origin, only after `policy` passed | a tier never decides who may read |
| Promote 3 → 2 with the **remaining** life, read server-side (`PTTL`) | a fresh full lease on promotion extends staleness; a client-clock lease breaks under skew |
| Opt large or per-tenant-unbounded values **out** of tier 2 | one tenant's blobs evicting everyone's hot rows |
| Anything regenerated on another instance (ISR, background render) needs tier 3 | tier 2 on the regenerating box never saw the write |

## 🔑 Keys carry authority

```ts
// key = name + authority + fingerprint(parsed input) + sorted tag keys
cacheKeyFor({
  name: 'posts.list',
  authority: readAuthority(ctx, scope), // 'actor' (default) | 'tenant' | 'global'
  input,                                 // parsed, then fingerprinted — never raw
  tags: [tag('post', postId)],
});
```

| Scope | Key per | Use when |
|---|---|---|
| `actor` (default) | caller + grants | always correct; the narrowest key |
| `tenant` | org | rows are identical for everyone in the org — written down in the declaration |
| `global` | nothing | rows are public — written down in the declaration |

- An actor with no org asking for `tenant` scope narrows back to `actor`.
- The build-id namespace separates **deploys**, not tenants — a different problem, a different key segment.

## 🧱 Shared-tier key layout

| Key | Shape | Why |
|---|---|---|
| value | `<prefix>:<buildId>:c:<key>` | build-scoped: `JSON.parse` does not validate — an old pod reading a renamed field gets `undefined` on half the fleet for the length of a rolling deploy. Capped (e.g. 1 MiB); larger → blob store, cache the pointer |
| collection tag bucket | `<prefix>:t:{<entity>}` | **shared across builds** — members are full value keys of every build; `{entity}` is a Redis Cluster **hash tag** |
| row tag bucket | `<prefix>:t:{<entity>}:<id>` | same hash tag → same slot as its collection |
| invalidation generation | `<prefix>:g:{<entity>}:r:<id>` · `:c` · `:a` | shared across builds — the fleet-wide fence, see below |

**Trap: one namespace for everything.** Putting buckets and generations under `<prefix>:<buildId>` too means a write on build B bumps only B's generations and scans only B's buckets — build A's entries stay stale until TTL for the whole rollout. Scope **payloads** by build; keep **invalidation metadata** build-independent (or bust every active build's namespace).

- **Single-key commands only** — `GET`, `SET … PX`, `PTTL`, `ZADD`, `ZREMRANGEBYSCORE`, `ZSCAN`, `ZREM`, `UNLINK`. No command names two keys → no `CROSSSLOT` → cluster-safe by construction.
- **A script only where one key needs an atomic read-modify-write** (e.g. grow a bucket's lease, never shrink it), and it declares that one key. Engines that check declared keys (Dragonfly) then need no global-lock fallback.
- Plain `GET`/`SET` wherever it suffices — a test fake that cannot run Lua can still prove every interleaving.

**Tag buckets are bounded.** Bucket = sorted set scored by member expiry + ~60 s grace. Every write joins, prunes members past their score, and raises the bucket lease only when longer. Without pruning, membership outlives values: a month-old bucket holds millions of dead keys and one bust becomes an outage. A bust pages `ZSCAN` (~1,000 per page), `UNLINK`s each value, `ZREM`s what died — 10k members ≈ 25 sequential round trips.

## 🚧 The fill fence — the race single-flight does not fix

Single-flight merges concurrent **loads**. It does nothing about time:

```text
t0  fill: miss → load() reads row v1
t1  write: commit v2 → bust tag → nothing cached yet, nothing cleared
t2  fill: SET key = v1            ← stale for a full TTL, errors: []
```

**Fix: record the invalidation epoch before `load()`; check it before the write and again after it.**

```ts
const fence = await sampleFence({ key, tags });      // before load
const value = await load();
if ((await fence.verdict()) !== 'valid') return value; // known stale → never publish
await tier.set(key, value, ttl);
if ((await fence.verdict()) !== 'valid') await tier.drop(key); // bust raced the set
return value;
```

| Check | Closes |
|---|---|
| before `set` | the common case — a bust that finished during `load()`; nothing stale is ever published |
| after `set` | the bust that lands between the pre-check and the `set`; without it the stale value lives a full TTL |
| residual window | between `set` and `drop` a reader can hit the stale value — one round trip, the same order as the commit → fan-out gap every post-commit invalidation already has |
| need zero window | store the sampled generations in the value envelope and compare them on **every hit** (one extra `GET` per tag per hit) — pay it only where a stale read is a correctness bug, not a freshness one |

| Piece | Rule |
|---|---|
| Process fence | ring of recent invalidations (~1,024 marks); a fence older than the ring answers "unprovable" — one refetch beats a stale row until TTL |
| Shared fence | per-tag **generation** keys in the shared store, so a bust on another replica is visible without waiting on a broadcast that may be lost |
| Generation value | a fresh random token per bust, never `INCR` — an expired counter restarts at 1 and repeats a sampled value |
| Generation lease | finite (e.g. 120 s); the fence vouches only for half of it — past that an unchanged reading proves nothing |
| Bust order | bump generations **before** reading the buckets. The fill checks **after** its own `SET` → either it sees the bump and withdraws, or it wrote early enough that the bucket read finds and deletes it |
| Granularity | three generations per entity — row, collection, any. One counter per entity declines every row fill while any other row is written |
| Verdict `busted` | proof of staleness → withdraw the **whole** fill, near tiers too |
| Verdict `unprovable` | no proof either way → skip **that tier only**; a shared store that cannot vouch must not take the local tier down with it |
| Joiners | a single-flight joiner folds its declared tags into the leader's fence, **retroactively** to the sample — otherwise its tags are unfenced for exactly the window they were absent |

Same idea as a fencing token on a write: [outbox-and-delivery.md](outbox-and-delivery.md). Numbers above from one agent-built framework's cache, `As of 2026-12`.

## 🧠 In-process LRU

| Choice | Rule |
|---|---|
| Structure | doubly linked list + `Map` → O(1) touch and evict |
| Budget | **bytes** (e.g. 64 MiB), measured on the encoded value |
| Tag index | `tag → Set<key>` maintained on set/evict → tag invalidation never scans the cache |
| Stored form | encoded text, decoded per hit — a stored object reference is the writer's live object, mutated by one reader for every later one |
| Default TTL | short (e.g. 60 s) — stale-by-default is the safe default for a per-instance tier |
| Cross-instance bust | broadcast on the bus; a lost message costs a stale read until TTL, never a wrong write |

## ⚡ Stampedes and cliffs

| Problem | Fix |
|---|---|
| N concurrent misses on one key | single-flight: one `load()`, joiners share value **and** write-back → 200 readers, one `set` per tier |
| Leader rejects | clear the in-flight entry — joiners get the rejection, the next caller retries |
| Leader never settles | optional per-key deadline frees the key; the work itself is not cancellable from there |
| Leader's caller aborted (closed tab) | a joiner with a live signal re-leads with its own load |
| Post-deploy expiry cliff — 40k keys warmed in 30 s all expire 5 min later | jitter: shave a random 0–5 % off each lease at the one TTL choke point; clamp the roll so it can only **shorten** |

## 🎯 Invalidation at the write site

**Agents are measurably bad at distant invariants** — "edit here, remember to also edit there" is where generated code regresses most. Make the invariant local and typed:

```ts
export const publishPost = action({
  input: t.object({ postId: t.uuid }),
  policy: can('post:publish', ownsPost),
  cache: { invalidates: [tag.post, tag.feed] }, // unknown tag = compile error
  async handle({ input, ctx }) { return ctx.posts.publish(input.postId); },
});
```

| Rule | Why |
|---|---|
| Tags are a typed registry + one runtime list | a typo is a compile error, not a silent no-op |
| Row tag `tag('post', id)` is the ergonomic default; collection `tag.post` only when every row moved | narrowest eviction |
| Tags do not cascade — a write lists every tag it stales | implicit graphs are distant invariants again |
| Reads declare tags too; the write→evict graph is a build artifact you can print | "what will this write evict?" answered before running it |
| Fan out **after commit**, in the same call, across every tier | a rolled-back write never purges; one fan-out → no tier drift |
| A tier that is down lands in the report's errors, never fails the write | the cache is never the source of truth |
| A crash between commit and fan-out → entries live until TTL | bounded by the TTL; want stronger → [outbox-and-delivery.md](outbox-and-delivery.md) |
| An untagged cached read is reachable and undroppable until TTL | flag it in review or with a lint |

## ⚠️ What an agent gets wrong

| Wrong | Right |
|---|---|
| Tag buckets and generations under the build-id namespace | payloads per build, invalidation keys shared → a bust on B also clears A's entries mid-rollout |
| Hand-built key `posts:${id}` with no tenant/actor | generated key with authority segment → no cross-tenant leak |
| Same namespace across builds | build id in the namespace → old pods never read a renamed field as `undefined` mid-rollout |
| Calling `revalidate()` at nine call sites | declare tags on reads and writes; the graph resolves it — nobody forgets the ninth |
| `flushAll` when unsure | bust the narrow tag; an operator "clear" busts every declared tag |
| Read-through with single-flight, no fence | sample epoch before load, verdict after set |
| `INCR` as the generation | random token per bust |
| LRU capped at 10,000 entries | capped at N bytes |
| Caching the rejection of a failed load | clear the in-flight entry on reject |
| Same TTL for every key | jittered TTL |
| Promoting shared → local with a fresh TTL | promote with remaining `PTTL` |
| Multi-key `MGET`/`DEL` or Lua over many keys | one key per command, hash-tagged; script only for one key's atomic RMW |
| Tag bucket as a plain set that only grows | expiry-scored sorted set, pruned on every write |
| Awaiting the cache with no deadline | stalled store = miss within ~150 ms |
| Checking policy after a cache hit | policy first, then any tier |
| Busting before the transaction commits | fan out after commit |

## 🔗 Related

[../stack/databases.md](../stack/databases.md) — TTLs, `SCAN`, locks · [backpressure-and-limits.md](backpressure-and-limits.md) — deadlines and bounded queues · [replicas-and-singletons.md](replicas-and-singletons.md) — read-your-writes across replicas · [change-feeds.md](change-feeds.md) — live queries bypass the cache entirely · [outbox-and-delivery.md](outbox-and-delivery.md) · [algorithms-and-data-structures.md](algorithms-and-data-structures.md) · [../architecture/app-security.md](../architecture/app-security.md) — tenant isolation · [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md) — rolling deploys
