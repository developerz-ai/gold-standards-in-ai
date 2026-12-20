# 🚦 Backpressure and Limits — everything is bounded

> Every gate, queue, stream, retry loop and wait has a number and a declared answer past it. Past the bound the answer is a refusal, never a longer queue.

## 📏 The rules

| Rule | Instead of |
|---|---|
| In-flight work goes through a **gate**: a ceiling, a bounded wait queue, a refusal past it | an unbounded `Promise` pile or a queue that grows with load |
| Size a gate by the **resource the work consumes** (memory, connections, seats) | sizing by request count because that is what the rate limiter counts |
| Every queue and stream declares a **byte bound, a per-key bound and an overflow policy** — a test asserts all three | defaults (unbounded) and a full disk as the overflow policy |
| Declared budgets **sum to less than the real capacity** behind them | each budget sized alone, together over-committed |
| Pick the rate-limit **algorithm** by what the upstream actually counts | a token bucket for a calendar quota, or a fixed window for a "per any 60 s" rule |
| Retries spend a **budget** per dependency (≤ 20% of calls) | a per-call attempt cap as the only bound |
| **One** backoff function for the codebase, randomness injected | a curve-and-jitter copy per package |
| A **deadline** travels with the request; each hop gets the remainder, never a fresh budget | every hop starting its own 30 s clock |
| A late answer is **fenced** against the generation that issued it | the slower of two responses winning by landing last |

## 🚪 A gate that refuses

Three numbers and one answer: `maxConcurrent`, `maxQueued`, and a typed refusal (`overloaded`, mapped to `503` + `Retry-After` → [api-contracts.md](../architecture/api-contracts.md)).

```ts
export function flightGate({ maxConcurrent, maxQueued }: { maxConcurrent: number; maxQueued: number }) {
  // integers only: NaN wedges the gate, Infinity silently removes the bound
  if (!Number.isSafeInteger(maxConcurrent) || maxConcurrent < 1 || !Number.isSafeInteger(maxQueued) || maxQueued < 0)
    throw new Error("gate limits: integers, maxConcurrent >= 1, maxQueued >= 0");
  let active = 0;
  const waiters: Array<() => void> = [];
  const release = () => {
    const next = waiters.shift();
    if (next) next();            // hand the slot over: active stays the same
    else active -= 1;
  };
  return async function run<T>(work: () => Promise<T>, signal?: AbortSignal): Promise<T> {
    signal?.throwIfAborted();
    if (active < maxConcurrent) active += 1;
    else {
      if (waiters.length >= maxQueued) throw new OverloadedError("gate"); // refuse, never grow
      await new Promise<void>((admit, reject) => {
        const leave = () => {                  // gave up while queued: no slot was taken
          waiters.splice(waiters.indexOf(go), 1);
          reject(signal?.reason);
        };
        const go = () => { signal?.removeEventListener("abort", leave); admit(); };
        waiters.push(go);
        signal?.addEventListener("abort", leave, { once: true });
      });
    }
    try {
      signal?.throwIfAborted();                // aborted between hand-over and start: release, never run
      return await work();
    } finally { release(); }
  };
}
```

| Detail | Why |
|---|---|
| The slot is **handed over** on release, not decremented and re-acquired | decrement-first lets a caller arriving in the same tick past the ceiling while the waiter's continuation is still a queued microtask — the pool goes over its bound under exactly the load it exists for |
| Past `maxQueued` → refuse | an unbounded queue converts a load spike into a memory fault and answers it minutes late |
| Limits validated at **construction** as integers | `active < NaN` is always false → the gate wedges; `maxQueued: Infinity` passes a `>= 0` check and is the unbounded queue again |
| A queued wait takes an `AbortSignal`; re-checked before `work()` starts | a caller that gave up leaves the queue instead of holding a place, and a timed-out request never starts work nobody will read |
| `queued` is exported as a gauge | a count that never falls back to 0 is a leak |

### Size by the resource, not the request

Worked case (`As of 2026-12`): argon2id at the OWASP floor costs **~19 MiB per hash**.

| Bound that existed | What it capped | Why it did not protect memory |
|---|---|---|
| per-IP attempt limit | attempts per source network | a botnet of many networks mints a fresh key per attempt |
| HTTP `maxInflight` 1000 | requests per process | 1000 × 19 MiB ≈ 19 GB of hash arenas on one box |
| **KDF gate: width 8, queue 64** | hashes running + waiting | 8 × 19 MiB ≈ 152 MiB resident; 64 waiters ≈ 2 s of backlog — absorbs a login burst, refuses a spray while the process still answers |

Rule: multiply width by per-unit cost and check it against the smallest box the role runs on. The queue length is a latency budget: `maxQueued ÷ throughput` = the worst wait you accept.

### A pacer is not a gate

| Mechanism | Bounds | Ten concurrent calls |
|---|---|---|
| **Pacer** (start rate) | how often work starts | all ten run, merely staggered — no ceiling, no refusal |
| **Gate** (in-flight) | how many run at once + how many wait | N run, the rest wait or are refused |
| **Rate limiter** | operations per time per key | allowed or `429` — says nothing about memory held |
| **Load shed** (`maxInflight` with no queue) | requests per process | refused outright with `Retry-After`; nothing to bound because nothing queues |

Need two of these → use two. A fan-out that owes an outcome **per input** (a worker pool over a list) is not a gate: admitting every input means `maxQueued >= inputs.length`, the unbounded queue again. Bound the pool's width instead.

## 📦 Every queue and stream is bounded

| Bound | Declares | Asserted by |
|---|---|---|
| Bytes | `max_bytes` (stream), row cap (table queue), `depth` (in-memory lane) | a test over **every** declared stream, not one |
| Per key | `max_msgs_per_subject`, per-tenant row cap | same test, against the busiest subject seen in prod × headroom |
| Message size | `max_msg_size` < `max_bytes` | a stream smaller than one max-size message refuses every big one |
| Age | `max_age` | the stuck-work window, never later |
| Overflow | `discard: old` or `discard: new`, chosen and written down | the test pins the policy, not just the presence of a number |

**Sum the budgets.** A broker reserves each stream's `max_bytes` against its store; a sum over the store fails the stream update outright. The test: `Σ max_bytes ≤ store − spare` (one fleet: 8 GiB file store, 1 GiB spare, `As of 2026-12`). At the store wall the broker refuses **every** publish in the account, not just the stream that filled it — which is why an event stream there discards old rather than refusing new.

| Overflow policy | Pick it when |
|---|---|
| `discard: old` | a reader that falls behind may lose history; producers must never block (events, telemetry) |
| `discard: new` | losing an accepted message is worse than refusing the producer (commands, work items) — the producer handles the refusal |
| refuse at admission | the caller can retry later and the queue is the system of record → [postgres-job-queue.md](postgres-job-queue.md) |

### Never throttle a serial shard with a delayed NAK

A consumer with `max_ack_pending: 1` (a serial shard, ordered per partition) processes one message at a time. A rate limiter that answers "later" with a delayed NAK **stalls the whole shard** for the delay — every tenant on that shard waits behind one noisy one. A token bucket built for exactly this was deleted in review for this reason. Bound the producer instead (per-producer creds: `subs`, `payload`; a per-producer RPC cap, e.g. 250 per 10 s) and refuse at ingress, not in the ordered consumer.

### A serial lane is a queue too

Per-key ordering across `await`s (read-modify-write on one entity, fired as `void deliver()` with nobody awaiting) → one promise-chain FIFO per key:

```ts
class SerialLane {
  #tail: Promise<unknown> = Promise.resolve();
  depth = 0;
  run<T>(work: () => Promise<T>): Promise<T> {
    this.depth += 1;
    const result = this.#tail.then(work);
    const settled = () => { this.depth -= 1; };
    this.#tail = result.then(settled, settled); // chain on a settled shadow
    return result;                              // a rejection reaches only its own caller
  }
}
```

Each queued task is a closure holding its payload → cap `depth` at the call site and refuse past it, or one slow handler is memory nobody bounded.

## 🪣 Rate-limit algorithms

| Algorithm | Bounds | Pick it when | Trap |
|---|---|---|---|
| **Concurrent** | holders at the same time | N seats, connections, licences | a crashed holder → slot needs a lock TTL |
| **Fixed bucket** | ops per calendar period | upstream counts "1000 per clock hour" | 2× the limit can land across a boundary (end of one hour + start of the next) |
| **Sliding window** | ops in any window ending now | upstream says "60 in any 60 s" | memory per key grows with the limit (log) or approximates (counter pair) |
| **Leaky bucket** | burst size + steady drain | burst allowed, average must hold | queued work waits — bound the wait |
| **Token bucket** | burst = capacity, refill = rate | your own API: absorb bursts, hold an average | capacity = a whole window spent at once |
| **Points / cost** | weighted ops | calls differ in cost (credits, LLM tokens) | cost known only after the call → reserve, then settle |

Read time from the store (`TIME` in Redis), not from the caller — client clock skew pushes a limiter past its limit.

### Token bucket in Redis — one atomic script

```lua
-- KEYS[1] bucket; ARGV cap, refill/s, cost. Time comes from the store, never the caller.
local cap, rate, cost = tonumber(ARGV[1]), tonumber(ARGV[2]), tonumber(ARGV[3])
local t = redis.call('TIME')
local now = tonumber(t[1]) * 1000 + math.floor(tonumber(t[2]) / 1000)
local held = redis.call('HMGET', KEYS[1], 't', 'l')
local tokens, last = cap, now
if held[1] then tokens, last = tonumber(held[1]), tonumber(held[2]) end
tokens = math.min(cap, tokens + math.max(0, now - last) / 1000 * rate)
local allowed = tokens >= cost
if allowed then tokens = tokens - cost end
redis.call('HSET', KEYS[1], 't', string.format('%.17g', tokens), 'l', string.format('%d', math.max(last, now)))
redis.call('PEXPIRE', KEYS[1], math.max(1, math.ceil((cap - tokens) / rate * 1000)))
return { string.format('%.17g', tokens), allowed and 1 or 0 }
```

| Detail | Why |
|---|---|
| Refill + spend + expire in **one** script | read-then-write from the app races across replicas |
| Key **expires when it would be full again** | a missing key answers exactly as a full one → the store bounds itself, no purge job |
| Tokens returned as a **string** | Redis truncates a Lua number reply to an integer — 0.5 left is not 0 |
| `now` from `redis.call('TIME')`, not an `ARGV` | a caller clock ahead refills a bucket another replica just emptied. Needs effect replication (default since Redis 5, the only mode in 7). A caller-supplied `now` is the common copy of this script — and the trap |
| `last` only moves forward | a failover can promote a primary whose clock is behind |
| Refill of 0 refused before the script | a key that never refills is never expired |
| Redis, not a Postgres row, for hot keys | one NAT or one tenant serialises every request on a row lock → [../stack/databases.md](../stack/databases.md) |

**Store unreachable → degrade, don't refuse.** Fall back to a per-process bucket on **connection-class** errors only, behind a short store deadline (e.g. 250 ms), logged once per window. The weakening is bounded and stated: behind N replicas a key may spend N × capacity during the outage. A store that answers *wrongly* (bad SQL, missing table) still fails loud — silently switching it to memory hides the bug forever. Refusing on outage turns a cache blip into a 500 on every route.

### Nested buckets — size the outer from the inner

Outer bucket per API key (every path), then an inner bucket per caller per route. Check **both in one atomic step** and debit **both only when both allow** — one store script over both keys. Debiting the outer on an inner refusal lets a runaway poll loop, already refused at its own route, drain the key and refuse the caller's starts (seen shipped: "a refusal by a route bucket still spends one token here").

| Rule | Worked numbers (one ingestion API, `As of 2026-12`) |
|---|---|
| Size each inner cap from **measured cost per unit of work** × design point × ≥ 2× | ~20 reads/min per open run → 200 concurrent runs → events 4000, results 3000, run 1200 a minute |
| Separate buckets for **starts** and **polls** | a burst of polls never refuses a start |
| Outer ≥ **Σ inner caps** + room for un-declared routes | Σ = 10 900; outer leaves 1 100 for default-bucket routes → a caller inside every inner cap never drains the outer and refuses its own starts |
| The default per-route bucket is a cap too | before sizing: 120/min twice over held ~6 runs; a 28-run burst → 1 397 refusals in 7 minutes |

### Admission control on connect

A reconnect herd (deploy drops N sockets at once) is shed at the receiving node by a token bucket on accept — e.g. 500/s, burst 2000. One measured restart of 50 000 clients: all reconnected, 156 851 connect attempts shed before any query path. Recovery time is set by the admission rate, not the matcher. Herd spreading itself → [realtime-fanout.md](realtime-fanout.md).

## 💸 Retry budget

Per-call attempt caps do not bound **fleet** load. A vendor failing 30% of calls never trips a breaker (no run of *consecutive* failures), and every caller retrying 3× multiplies its load at the moment it is weakest.

```ts
// per breaker key, per process: a call earns 1, a retry costs 5 → retries ≤ 20% of calls
const CALL_CREDIT = 1, RETRY_COST = 5, RETRY_BURST = 10;
const BANK_CAP = RETRY_BURST * RETRY_COST;
function retryBudget() {
  let bank = BANK_CAP;                         // a quiet key can still retry a few times
  return {
    called() { bank = Math.min(BANK_CAP, bank + CALL_CREDIT); },
    spend() { if (bank < RETRY_COST) return false; bank -= RETRY_COST; return true; },
  };
}
```

| Detail | Why |
|---|---|
| Integer units (1 and 5), never 0.2 | no float drift in a long-lived counter |
| Keyed by the breaker **object** (`WeakMap`), not its name | two breakers may share a label; a dropped breaker takes its budget with it |
| Asked **before each retry's wait** | an exhausted budget ends the loop with the last error, not a sleep |
| Starts full (burst) | a low-traffic caller still gets its retries |

Breakers, outage classes → [failure-and-failover.md](failure-and-failover.md).

## ⏳ Backoff — one implementation

One `backoffDelay` for the codebase. One codebase found four: equal jitter, full jitter with `Math.random()` inline (the one engine with no test — no way to pin a number), full jitter with 0-based attempts, and none at all.

```ts
export function backoffDelay(o: {
  attempt: number; base: number; max: number; factor?: number;
  jitter?: "full" | "equal" | "none"; random?: () => number;
}): number {
  for (const n of [o.attempt, o.base, o.max, o.factor ?? 2]) if (!Number.isFinite(n)) throw new Error("backoff option must be finite");
  const step = Math.max(1, Math.trunc(o.attempt));                       // 1-based
  const capped = Math.min(o.max, o.base * (o.factor ?? 2) ** (step - 1)); // clamp BEFORE jitter
  const r = (o.random ?? Math.random)();                                 // injected
  const d = o.jitter === "full" ? capped * r : o.jitter === "equal" ? capped / 2 + (capped / 2) * r : capped;
  return Math.max(0, Math.round(d));
}
```

| Rule | Wrong version does |
|---|---|
| **Clamp before jitter** | jitter-then-cap folds the upper half of `full` onto a single value at `max` — the correlation jitter exists to remove |
| **`attempt` is 1-based** | a 0-based caller passing through unshifted doubles every delay |
| **Refuse non-finite options** | `Number(process.env.X)` on an unset var is `NaN`; `Math.min`/`max` propagate it; `setTimeout(NaN)` fires at once → a spin, the failure backoff exists to prevent |
| **`random` injected** (default parameter, never an inline call) | a delay provable only by observing a range is a delay no test pins |
| **`full` jitter in any loop** | `none` in production = every client retrying in lockstep |
| **Check the time budget before the wait** | sleeping, then discovering the deadline passed, spends the caller's budget on a wait nobody can use |
| **Re-throw the last error unwrapped** | a "retried 3 times" wrapper hides the code, cause and fix the original carried |
| **Read the classification** (`terminal` / `retryable` / `retry-after`), fail closed to `terminal` | the classifier existed; one of four loops consulted it |

Enforce the "one" with a check that matches **shape**, not name: a factor raised to an attempt (`**`) with a `Math.min` clamp nearby and a multiply by a roll → second curve; a **call** to `Math.random()` in shipped source → uninjected. A name-keyed check reads straight past a copy whose parameter is `r`. Client-side status table, full jitter, `Retry-After`, `Idempotency-Key` → [api-contracts.md](../architecture/api-contracts.md#-client-retries).

## ⌛ Deadlines propagate

| Rule | Why |
|---|---|
| One header carries the **remaining** budget in ms (e.g. `x-request-timeout-ms`), rounded **down** | a hop must never be told it has more time than the caller will wait |
| The callee takes `min(own budget, header)` — a caller may shorten, never lengthen | a 30 s gateway spent to t=29 otherwise hands the next service a fresh 30 s: work running, a pool slot and a vendor connection held 30 s after the user saw a timeout |
| Spent budget → send **no header**, and the caller decides (`throwIfAborted`) | `0` on the wire reads as "no budget given" → the callee falls back to its own full budget |
| Header name defined **once**, imported by reader and writer | two literals = propagation that silently stops the day one is edited |
| Retry loop budget = `min(policy budget, request deadline)` | retries outliving the request nobody waits for |

### A per-request signal, torn down on settle

`AbortSignal.any([AbortSignal.timeout(ms), outer])` on a long-lived `outer` (session, worker) leaks: one listener on `outer` per call, and a timer armed past the answer.

```ts
export function deadlineSignal(ms: number, outer?: AbortSignal) {
  const ctl = new AbortController();
  let fired = false;
  const timer = setTimeout(() => { fired = true; ctl.abort(new DOMException("timed out", "TimeoutError")); }, ms);
  const forward = () => ctl.abort(outer?.reason);
  if (outer?.aborted) forward(); else outer?.addEventListener("abort", forward, { once: true });
  return {
    signal: ctl.signal,
    timedOut: () => fired,                       // deadline vs caller cancel → different error code
    [Symbol.dispose]() { clearTimeout(timer); outer?.removeEventListener("abort", forward); },
  };
}
// using d = deadlineSignal(remaining, request.signal); await fetch(url, { signal: d.signal });
```

`using` releases on every exit → [resource-lifetimes.md](../architecture/resource-lifetimes.md).

## 🧱 Late and superseded work

A cancelled or replaced load can still answer. Fence it:

```ts
let current = 0;
const issue = () => current;                 // carry with work started now
const bump = () => ++current;                // everything issued before is superseded
const guard = (issued: number) => { if (issued !== current) throw new SupersededError(); };
```

- Compare `!==`, never `<`: a generation "from the future" means a token from **another** fence — landing it is strictly worse than refusing it.
- Classify `superseded` as **terminal** — a retry of superseded work is the bug again.
- A single-flight deadline frees the **key**, never the work; evict by identity, not key presence → [caching.md](caching.md).

## 🗓️ Long-horizon retries

Re-enabling something disabled for repeated failure (days, not ms): `wait = 2^clamp(failures, 1, 6) days + jitter`, jitter **derived from the row id** (`hash(id) mod 3` days), not rolled per evaluation. A random roll lets a row through early on a lucky draw; a per-row constant spreads a cohort disabled on the same day across mornings, forever. Auto-disable itself → [failure-and-failover.md](failure-and-failover.md).

## ❌ What an agent gets wrong

| Wrong | Right |
|---|---|
| `Promise.all(items.map(work))` over user-sized input | a pool of fixed width, or a gate with a refusal |
| A semaphore with an unbounded wait list | `maxQueued` + typed overload error → `503` + `Retry-After` |
| Release = `active--` then wake a waiter | hand the slot to the next waiter |
| Protecting a memory-heavy op with a per-IP rate limit | a gate sized by `width × per-op memory` |
| Calling a pacer a concurrency limit | pacer bounds starts; gate bounds in-flight |
| Stream / queue with only `max_age` | `max_bytes` + per-key cap + declared `discard`, asserted for every stream |
| Each budget sized alone | `Σ budgets ≤ capacity − spare`, in a test |
| Delayed NAK to rate-limit an ordered consumer | bound the producer at ingress |
| Fixed-window limiter for a "per any 60 s" upstream | sliding window |
| `GET` count, then `SET` in the app for a limiter | one atomic store script |
| Rate-limit store down → every route 500 | degrade to per-process buckets on connection errors only, logged |
| Outer key bucket smaller than the sum of its route buckets | outer ≥ Σ inner + headroom |
| Outer debited, then the route bucket refuses | check both atomically; debit both only on admission |
| `retries: 3` as the only retry bound | + a per-dependency retry budget ≤ 20% of calls |
| A new backoff helper in this package | import the one; a shape check refuses a second |
| `Math.min(max, jittered)` | clamp, then jitter |
| `setTimeout(fn, Number(process.env.DELAY_MS))` | validate finite at the boundary |
| `Math.random()` inside the delay function | `random` parameter, defaulted |
| Every hop with its own 30 s timeout | propagate the remaining budget; callee takes the min |
| `AbortSignal.any([AbortSignal.timeout(ms), sessionSignal])` per call | a per-request signal disposed on settle |
| Last response wins | generation fence, `!==` |

## 🔗 Related

| Doc | For |
|---|---|
| [failure-and-failover.md](failure-and-failover.md) | breakers, failure classes, auto-disable |
| [realtime-fanout.md](realtime-fanout.md) | reconnect herds, drain plans |
| [postgres-job-queue.md](postgres-job-queue.md) | the queue as a table, claim and park |
| [outbox-and-delivery.md](outbox-and-delivery.md) | delivery guarantees per hop, poison pills |
| [replicas-and-singletons.md](replicas-and-singletons.md) | why a per-process limit multiplies by replica count |
| [caching.md](caching.md) | single-flight, fill fences |
| [../architecture/api-contracts.md](../architecture/api-contracts.md) | `429` + `Retry-After`, client retries, `Idempotency-Key` |
| [../architecture/data-and-scale.md](../architecture/data-and-scale.md) | work per run bounded by a constant |
| [../architecture/resource-lifetimes.md](../architecture/resource-lifetimes.md) | `using`, bounded drain on shutdown |
