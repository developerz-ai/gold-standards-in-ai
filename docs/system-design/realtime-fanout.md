# 📡 Realtime Fan-out — live queries, rings, and deploys without a herd

> Steady state is cheap; reconnect is the bill. Make a reconnect a delta from a bounded per-node ring, a miss one bounded snapshot shared by every waiter, and a deploy a server-paced trickle behind an admission bucket.

## 📏 The rules

| Rule | Instead of |
|---|---|
| The server is the truth; a client is **never the merge authority** | CRDTs because "it's realtime" |
| Every frame carries `(epoch, seq)`; a reconnect sends its cursor | refetch everything on every reconnect |
| Reconnect inside the ring = **delta, zero DB work**; outside = **one bounded snapshot** | replaying the WAL / event log per client — O(history) |
| A ring miss costs **one shared read per (window, node)** — waiters join the read in flight | one snapshot query per reconnecting client |
| A dropped frame marks the subscriber **gapped** → one `replay-gap` → client re-reads | silently skipping the frame; resending it unbounded |
| Every subscribe cap is a **reservation taken before the first `await`** | `if (count < max) await subscribe()` |
| Ordering lane per **subscription / query**, never per socket | one lane per socket behind its slowest snapshot read |
| Window key = **authority scope + ≥64-bit hash** of canonical input, derived by the server | `name + input` alone, 32-bit FNV, or a key the client chooses |
| Drain = server sends `reconnect` with a jittered `afterMs` sized from live connections | closing every socket and trusting client backoff |
| Admission is a **token bucket on the upgrade path**, shedding before any query runs | accepting every upgrade, then falling over in the query path |
| Live queries declare a `limit`; caps per socket, per tenant, per node | unbounded result sets held per subscriber |
| Scale the socket tier on **connection count** | CPU — sockets are idle most of the time |

## 🧭 Pick the tier first

| Tier | Gives | Costs | Reach for it when |
|---|---|---|---|
| 1 — refetch on event | list updates on a nudge | a query per nudge | low write rate, few viewers |
| 2 — server-authoritative live queries | list updates without refresh, optimistic own writes, auto-reconnect | the machinery below | **~90% of "make it realtime"** |
| 3 — offline writes | writes survive being offline | durable local store, **ordered outbox replay**, a conflict story **per mutator** | field apps, notes, mobile-first — and only then |

- Tier 3 is opt-in **per entity**, never global. Charging every app for offline writes is how a realtime framework becomes a slow one.
- Offline writes are an ordered outbox, not a CRDT: the server still decides. Client side: [../frontend-craft/pwa-offline.md](../frontend-craft/pwa-offline.md).
- CRDTs only when offline *concurrent* edits of one document must merge without a server — collaborative text. Not for lists of rows.

## 🔁 Cursor, ring, epoch

Each open topic (or live query) on a node keeps a ring: an **epoch**, a monotonic **seq**, and the last N frames.

| Piece | Rule |
|---|---|
| epoch | minted fresh by the node (`uuidV7()`-style) when the ring is created — a restarted node can never reuse one |
| seq | `+1` per frame, per topic, per node |
| ring size | bounded by count **and** bytes; one shape, As of 2026-12: 256 frames per channel topic; 1024 patches / ~30 s of ops per live query, byte-capped |
| lifetime | dropped with the topic's last local member; the next member gets a new epoch |
| scope | **per node** — a patch needs the query's compiled shape, matcher and current window, which only the serving node holds |

| Situation | Server | Client |
|---|---|---|
| steady state | one frame per change, `seq + 1` | apply `seq` > contiguous cursor; drop duplicates (`seq <=` cursor) |
| frame dropped under backpressure | count it, mark (socket, topic) **gapped**, send **one** `replay-gap` once the socket drains | re-run the catch-up read, buffer frames meanwhile, apply them over the read |
| resubscribe, cursor inside ring, same epoch | replay from the ring — **0 DB queries** | apply |
| cursor out of ring / other epoch / in the future | `replay-gap` or snapshot at current position | one bounded read |
| first join, no cursor | one `replay-gap` | one catch-up read — covers rows written between page render and join |
| new epoch on a frame | — | treat as reset: catch-up, then the frame |

```text
client → subscribe { qid: <name>, input, cursor }
server:
  1. reserve sid + caps            (synchronous)
  2. authorize(actor, input)
  3. window = [hash(name, input), tenantOf(actor)]   (server-derived)
  4. cursor null          → snapshot
     cursor in ring       → patch from ring          (0 DB; cursor bound to this window)
     cursor out of ring   → snapshot at current pos  (1 bounded query, shared)
  5. per-subscriber policy pass over the shared rows   (leak guard, not the filter)
```

- **Never replay history.** Outside the ring the answer is a fresh snapshot at a current position. Reconnect cost is O(limit), never O(downtime).
- A numeric hole the client never saw is **not** a gap — only `replay-gap` is. Positions on the source bus have their own gap story: [change-feeds.md](change-feeds.md).
- **Per-node ring = moving node costs a snapshot.** A client that lands on a node that never served its query takes the snapshot path. The fix is not sticky sessions — it is the shared fill below. Cross-node deltas need an *entity*-keyed window every node fills from the change stream; that is a redesign, not a placement tweak.
- Changing the fan-out key format invalidates every cursor in flight: one snapshot per subscription for the length of the rolling deploy. Correct, not free — plan it.

## 🫂 One read per (window, node), shared

```ts
function fill(entry: QueryEntry): Promise<Window> {
  // every subscriber arriving during a read joins it
  entry.reading ??= readSnapshot(entry).finally(() => { entry.reading = null; });
  return entry.reading;
}
```

| Rule | Why |
|---|---|
| The in-flight read is the dedupe key | 5,000 reconnects onto one popular window = 1 query, not 5,000 |
| The read runs in the window's tenant context; each subscriber's policy filters the shared rows | the shared read is pre-policy — one read, then one policy pass per subscriber, never one read per subscriber |
| **Visibility before `limit`.** Share a limited window only among subscribers who see the same rows; put the visibility predicate in the window key and the read's `WHERE` | `limit: 1`, row 1 hidden, row 2 visible: filtering the shared page returns 0 rows, not row 2 |
| Clear the slot in `finally`, and only if it is still yours | a read that never settles pins the slot for the life of the process |
| Bound the read (`limit`, index-backed) and give it a deadline | a shared read that hangs hangs every waiter |

Same move as the cache fill fence: [caching.md](caching.md).

## 🧵 Ordering: serial lanes, per key

`sync` delivers changes as `void deliver(change)` off the bus — nothing upstream orders them. A window update is match → apply → append → per-subscriber policy across awaits; two interleaving shows a subscriber seq 2 before seq 1, then rewinds its cursor.

| Lane | Key | Guards |
|---|---|---|
| outbound | live query id | window read-modify-write across awaits |
| inbound `subscribe` on a query | `sub:<sid>` | `add` then `drop` for one sid lands in order |
| inbound `subscribe` on a channel | `channel:<name>:<params>` | one membership |
| `hello`, read-only kinds | none | they write no state |

- A lane is a promise-chain FIFO; a rejection goes to its own caller only.
- **Not one lane per socket**: every frame waits behind the slowest — a snapshot read — which is exactly the restart storm.
- The lane map is **empty when idle**. A lane keyed by a client-chosen id that outlives its work is an unbounded map one socket can grow.
- The lane primitive itself: [backpressure-and-limits.md](backpressure-and-limits.md).

## 🎟️ Caps are reservations, not checks

**One socket write carrying N `subscribe` frames is dispatched concurrently. N handlers read a count nothing has grown yet, and every cap is bypassed by batching** — the ordinary case, not an attack. A lane cannot fix it: a per-tenant cap spans sockets no lane sees.

```ts
async function subscribe(socket: Socket, sid: string, input: unknown) {
  const claim = book.reserve(socket, sid);   // throws X_SUBSCRIPTION_LIMIT synchronously;
  try {                                     // counts include in-flight reservations
    await authorize(socket.actor, input);
    await attach(socket, sid, input);
    claim.commit();
  } finally {
    claim.release();                         // no-op after commit; idempotent
  }
}
```

| Cap | Scope | Reserved before first `await` |
|---|---|---|
| sid uniqueness | socket | yes |
| subscriptions | socket, tenant | yes |
| topics | socket, node | yes |
| live-query result size | query (declared `limit`) | at declaration |
| inbound frames/s | socket | token bucket |

- Hold claims in a `WeakMap` keyed by the socket — a connection that dies mid-subscribe takes its claims with it.
- A cap refusal is a **typed error** (`X_SUBSCRIPTION_LIMIT`), a load-shedding decision, not a crash.
- Same shape as any check-then-act limit: [backpressure-and-limits.md](backpressure-and-limits.md).

## 🔑 Window key: authority scope + 64-bit hash, server-derived

| Rule | Why |
|---|---|
| `queryId = name + ":" + first 16 hex of SHA-256(canonicalJson(input))` | names the read |
| `windowId = JSON.stringify([queryId, tenantOf(actor)])` — bare `queryId` only for an org-less actor | the window key decides **which subscribers share rows**; two tenants on `listInvoices({})` are two entries, two reads, two rings |
| tenant comes from the **authenticated actor**, never from input | a client must not pick the tenant it is served from |
| JSON-encode the pair, never `a + ":" + b` | an org id is app data; a value that can spell a separator can spell someone else's key |
| same window key scopes the snapshot, the ring and the cursor; a cursor naming another window (same browser, other org) or with a bad signature is a **cold start** — snapshot, never a ring replay | resume must never replay another tenant's ring; a cursor is client data |
| a row policy still runs per subscriber | the tenant scope is the wall; the policy is not the only thing between tenants |
| a row-level policy that narrows a limited query belongs in the key (role, owner) | post-filtering a shared `limit` page under-fills it — see the fill section above |
| ≥64 bits | 32-bit FNV-1a is ~4×10⁹ values — a collision is found **offline in seconds**; a colliding input passes `authorize` on its own args, then is served **another user's rows** |
| server derives it from `(name, input, actor)` | a client must never choose its own fan-out key |
| canonical JSON: keys sorted at every depth, `undefined`-valued keys dropped, typed tokens for dates/bigints/bytes | two spellings of one input must hash equal; two copies of the hasher already disagreed on `undefined` |
| one derivation, one module | a second copy drifts |
| unkeyed hash is a sharing key, never stored beside low-entropy secrets | a 64-bit prefix of a known hash is an offline oracle — store a keyed fingerprint |

## 🚪 Deploys without a thundering herd

Closing 50k sockets = 50k simultaneous resubscribes during a deploy, when capacity is already down. Surviving nodes overload, drop sockets, and the herd re-forms — fractal.

**Shutdown is two phases.**

| Phase | Does | Never |
|---|---|---|
| 1 — stop accepting | `/readyz` → 503; a late upgrade is shed with `retry-after-ms`; **existing sockets keep receiving patches** | closing sockets yet — they are still owed their frames |
| 2 — drain | send each client `reconnect { afterMs, resumeFrom }`, wait the grace window, close; release the change subscription | registering both hooks in one phase — `fetch` keeps upgrading onto a dying process |

```json
{ "type": "reconnect", "afterMs": 1830, "resumeFrom": "<cursor>", "reason": "drain" }
```

```ts
// spread the herd over what the fleet can admit
const windowMs = clamp((liveConnections / admitPerSecond) * 1000, 1_000, 300_000);
const afterMs = Math.floor(Math.random() * windowMs);
```

| Lever | Effect |
|---|---|
| server-directed `afterMs`, sized from live connections | 500 clients drain in ~1 s; 500k spread over minutes |
| `resumeFrom` | the reconnect is a ring delta, not resubscribe-and-refetch |
| stateless socket tier, no sticky sessions | the LB spreads clients over the remaining nodes |
| `AcceptBudget` — token bucket on the upgrade path (default `perSecond: 500`, `burst: 2000`) | over budget → `503` + jittered `retry-after-ms`, decided **before any query runs** |
| client backoff is a **floor**, not the mechanism | covers the socket lost without a frame |

- **Refuse with a delay, or the herd moves next door.** A bare refusal sends the client straight to the next node.
- **The browser curve is short.** Base 500 ms, factor 2, equal jitter, cap ~4 s. A server-style curve (full jitter, 30 s cap) left a returning node unreached for 27 s after a deploy.
- Validate bucket options as finite: `perSecond: NaN` makes `tokens < 1` false forever — a bucket that admits everything, and `afterMs: null` on the wire.
- Probes, grace period and bounded drain in general: [../architecture/resource-lifetimes.md](../architecture/resource-lifetimes.md), [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md).

**Measured, As of 2026-08** — one node, in-process transport, no database in the path:

| Run | Result |
|---|---|
| 50,000 sockets, forced `SIGKILL` restart | all 50,000 reconnected; **156,851 connect attempts shed by the bucket before any query path**; p50 54 s / p90 105.5 s to a patch |
| 10,000 clients, delivery | 1,666,882 patches, 0 observed seq gaps (a lower bound) |

Recovery is bounded by **admission**, not the matcher — size the bucket, not the CPU. A bench with no live query and no DB measures reachability, not DB load: say which one your number is.

## 🖥️ The client side

| Rule | Why |
|---|---|
| **One socket per origin + principal**, held in a `SharedWorker`; tabs talk over `MessagePort` | 10 tabs = 1 connection, 1 set of subscriptions on the server |
| ref-count wants; reap a port silent for N beats | a closed tab must release its subscriptions |
| each tab resubscribes from **its own** cursors | tabs are at different positions |
| no `SharedWorker` → same engine in-page over a `MessageChannel` | one code path |

## 🛰️ Run the socket tier

| Concern | Answer |
|---|---|
| autoscale signal | **connection count** (`connections` gauge) — rungs and signals: [scale-ladder.md](scale-ladder.md) |
| `/healthz` vs `/readyz` | liveness never checks the DB; readiness goes 503 while draining |
| per-socket memory | single-digit KB with native sockets; grows with subscribed result size |
| local fan-out | own the delivery loop: a native pub/sub publish can't refuse per socket, report a drop, or mark a subscriber for repair |
| re-auth | on a timer; a **denial** unsubscribes, a policy that **errored** suspends the seat (no frames) until a pass, then `replay-gap` |

## 🚫 What an agent gets wrong

| Wrong | Right |
|---|---|
| "Reconnect = resubscribe and refetch everything" | cursor + ring delta; snapshot only on miss |
| Replay the WAL / event log from the client's position | one bounded snapshot at a current position |
| A snapshot query per reconnecting client | one shared in-flight read per (window, node) |
| Sharing key = `name + input` | `[hash(name, input), tenant]` — tenant from the actor, same key for snapshot, ring, cursor |
| `limit` on the shared read, row policy filtered after | visibility in the read's `WHERE` and key; post-filter is only a leak guard |
| `if (subs < max) await add()` | synchronous reservation counting in-flight claims |
| One ordering lane per socket | lane per subscription / query; empty map when idle |
| 32-bit hash as the subscription-sharing key | ≥64-bit SHA-256 prefix over canonical JSON, server-derived |
| Silently dropping a frame under backpressure | mark gapped, one `replay-gap`, client re-reads |
| Treating any seq hole as a gap | only an explicit `replay-gap` (or new epoch) is a gap |
| On SIGTERM: close all sockets | stop accepting → `reconnect` with jittered `afterMs` → grace → close |
| Refusing an upgrade with no delay | 503 + jittered `retry-after-ms` from a token bucket |
| Exponential client backoff as the herd control | server-paced `afterMs`; client backoff is a floor |
| Sticky sessions to keep the ring warm | stateless tier; accept one shared snapshot per node |
| Policy error = deny (or = allow) | error suspends delivery; denial unsubscribes |
| CRDTs for a list that updates live | tier 2: server-authoritative live queries |
| Scaling sockets on CPU | scale on connection count |
| A restart bench with no DB called "DB load proven" | name what was measured: reachability ≠ consistency ≠ DB cost |

## 🔗 Related

| Doc | For |
|---|---|
| [change-feeds.md](change-feeds.md) | gap-free positions and seq gap detection on the source bus |
| [backpressure-and-limits.md](backpressure-and-limits.md) | serial lanes, token buckets, backoff curves, check-then-act limits |
| [caching.md](caching.md) | fill fence — the same shared-read move |
| [scale-ladder.md](scale-ladder.md) | autoscale signals per role |
| [replicas-and-singletons.md](replicas-and-singletons.md) | why a per-node window is per node |
| [../architecture/resource-lifetimes.md](../architecture/resource-lifetimes.md) | bounded drain on shutdown |
| [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md) | probes and grace period |
| [../frontend-craft/pwa-offline.md](../frontend-craft/pwa-offline.md) | offline client outbox, SharedWorker / Web Workers |
