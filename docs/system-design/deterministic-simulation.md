# 🎲 Deterministic Simulation — same inputs, same bytes, forever

> `(content_hash, seed, input_stream)` → identical state on every platform. Integers in the tick, one seeded RNG, a total order on everything, a canonical hash per tick. Games are the loud case; any event processor you want to replay, verify or re-run for audit obeys the same contract.

## 📏 The contract

| Rule | Instead of |
|---|---|
| Identity of a run = `(content_hash, seed, input_stream)`; nothing else may reach the tick | "same code, roughly the same data" |
| **Fixed-point or integers in the tick** — never `float`/`double` | floats with strict compiler flags |
| Fixed timestep, `dt` constant; no wall clock, no env var, no I/O inside the tick | `dt = now() - last` |
| One seeded RNG, labelled sub-streams, advanced on a fixed schedule | `Math.random()` / `rand()` anywhere reachable |
| Every iteration is in a **total order** — ascending id, or sorted by a total comparator | hash-map iteration order, arrival order, "first result" |
| The system order is a **spec**: reordering a stage is a version bump | stages registered by whoever loads first |
| A canonical, **field-by-field** state hash every tick | `memcpy` the struct into the hasher |
| A replay is `(header, seed, inputs)` + the hash stream — never a snapshot sequence | recording output frames |
| Divergence produces a **bundle**: tick, first differing entity, replay command | a log line saying "desync" |

As of 2026-12, the contract holds bit-identically across compilers, optimisation levels, CPUs and three OSes in one agent-built RTS engine — because it is enforced by a banned-symbol check in CI, not by review.

## 🔢 Numbers: fixed-point, and floats only at bake time

IEEE-754 does not promise identical results across compilers, CPUs or optimisation levels — FMA contraction alone breaks it. The tick owns its own math.

| Quantity | Representation | Why |
|---|---|---|
| world position | Q16.16 in `int32` — envelope ±32,768 units, precision 1/65,536 | conversions are shifts; exact everywhere |
| multiply | widen to `int64` (Q32.32), shift back with a **named** rounding mode, saturate on narrow | overflow impossible, not merely unlikely |
| divide | widen to `int64`, scale by 2¹⁶, then `floor_div` — never bare `/` (C, C++, Rust, Go truncate toward zero) | truncation answers differently for `-x` and `x`: `-1 / 3` in Q16.16 → `-21845`, floor is `-21846` |
| HP, money, resources | `int32` milli-units | exact; damage is integer multiply + floor-divide |
| percentages | integer ten-thousandths | same |
| angles | 16-bit binary angle (65,536 per turn) + table `sin`/`cos` | wraparound is free and exact |
| `sqrt`, `sin`, `atan2` | owned integer implementations | libm differs between libc implementations |
| byte order | little-endian, declared | a new endianness is a version bump |

```cpp
int64_t floor_div(int64_t n, int64_t d) {          // d != 0
  int64_t q = n / d;                              // truncates toward zero
  return (n % d != 0 && (n < 0) != (d < 0)) ? q - 1 : q;
}
fx fx_div(fx a, fx b) {
  return saturate32(floor_div(int64_t(a) * 65536, b));  // widen before scaling
}
```

**Rounding is a design decision.** A floor-rounded unit conversion done once at load, integrated over 48,000 ticks, drifted ≈ 0.73 world units — a unit visibly in the wrong place. Round-to-nearest; prove no tie can occur (walk every residue in a test).

**Float tools live at bake time.** A float navmesh generator, a physics importer, an asset pipeline: run offline, **quantize the output to fixed-point**, content-hash it. The tick consumes the baked result and never calls the tool.

```
bake (float, offline) ──quantize──► content-hashed fixed-point data ──► tick (integers only)
```

## 🎰 Randomness: one master, labelled sub-streams

| Rule | Detail |
|---|---|
| master stream | xoshiro256++ seeded from the run seed; its state is hashed |
| advanced **once per tick, unconditionally** | a stream that moves only when drawn from hides "we forgot to draw" bugs from the hash |
| sub-streams by label | `rng.sub("crit")`, `rng.sub("loot")` — seeded `splitmix64(master_seed ^ hash64(label))` at start, advanced only by their own consumers |
| why labels | adding a draw to `loot` cannot shift every `crit` roll after it |
| cosmetic RNG | particles, audio, idle animation: seeded from wall clock, **never read by the tick** — the most common "harmless" desync |

## 🧱 Entities and ordering

| Rule | Detail |
|---|---|
| id = 20-bit index + 12-bit generation in a `uint32` | a recycled slot gets a new generation; stale handles fail instead of aliasing |
| iterate in ascending index | total, because live indices are unique |
| tie-break: lowest index, then a **spawn serial** | a monotonic `uint32`, never reused in a run, hashed — the name in desync reports |
| nothing depends on recycling | never assume ids contiguous, monotonic, or comparable across runs |
| component sets change in **one** stage | mid-stage add/remove invalidates the iteration in flight; defer creates/destroys to a commit stage |
| inputs ordered by `(player slot, command sequence)` | never arrival order |
| illegal input → dropped deterministically and recorded | never clamped silently |
| content referenced by dense integer ids, bound at load | no string compare, no name lookup in the tick |

**Parallel inside a stage only if invisible.** Workers write into per-worker buffers; a commit step drains them in index order. If the hash can tell how many threads ran, it is a bug.

## #️⃣ The state hash

| Rule | Detail |
|---|---|
| field by field into XXH3-64, declared order | `memcpy` hashes padding bytes, which are indeterminate and differ per compiler |
| order | tick, version, content hash → RNG states (labels sorted) → per-player state → per entity ascending index → derived caches' generation counters → pending lifecycle queue |
| **the line** | if the next tick reads it, it is hashed; if only the renderer reads it, it is excluded |
| two granularities | full 64-bit hash every tick (cheap); per-stage trace hash only under a debug flag, to bisect a divergence to a stage |
| snapshot invariant, tested | `hash(load(save(w))) == hash(w)`; load + tick N == tick N |

The same discipline applies outside games: a ledger replayer, a rules engine, an event-sourced aggregate — hash the canonical state after each event and a replay becomes a verification, not a hope.

## 🚨 Divergence: detect within a tick, ship a bundle

| Step | Mechanism |
|---|---|
| detect | every turn packet carries the low 32 bits of the previous tick's hash; the full 64-bit hash every 20 ticks. Caught within one tick — the only tick where the cause is still visible |
| report | divergent tick, disagreeing peers, both hashes, **first differing entity by spawn serial** |
| bundle | the replay, the two checkpoints bracketing the divergence, both hash streams, the content hash |
| reproduce | one printed command: `<tool> desync --replay <bundle> --from-tick <T-10>` |
| recover | mostly you cannot — refuse a reconnect whose hash at the join tick differs from the server's |

## 🌐 Topology: choose by state size and trust

| Model | Sim runs on | Wire carries | Bandwidth scales with | Hides fog/secrets? | Choose when |
|---|---|---|---|---|---|
| **Lockstep** (input delay) | every peer | inputs only | players × APM | **no** — inputs derive the whole world | huge state (thousands of units), trusted or casual play, replay = inputs |
| **Rollback** (predict + resimulate) | every peer | inputs only | players | no | **small state** — whole-world snapshot/restore under ~1 ms; fighting games, few entities |
| **Server-authoritative snapshots** | server only | per-client delta snapshots, interest-filtered | visible entities | **yes** — a client never receives what it cannot see | competitive, untrusted clients, MMO-scale worlds; client predicts + reconciles |

As of 2026-12, the arithmetic that decides it, for 4,000 units at 20 Hz: snapshots at 8 B per entity per tick ≈ **640 KB/s per client**; lockstep ≈ **320 B/s up, 6.4 KB/s down** in a 20-player lobby. Rollback at that size re-simulates the world × correction depth per misprediction — unaffordable.

**Authority is a role, not a location.** One deterministic sim, deployed three ways: on every peer (lockstep), on a dedicated server streaming per-seat filtered state (ranked), or on a server re-simulating clients' inputs for anti-cheat. Decide per mode; tell players which mode they are in.

| Lockstep rule | Detail |
|---|---|
| input delay `D` ticks | command stamped `execute_at = tick + D`; at 20 Hz, `D = 3` (150 ms) tolerates ~90 ms jitter |
| change `D` at an announced future tick | recorded in the replay; scheduling changes, the sim does not |
| send a packet every tick, even empty | silence is indistinguishable from loss |
| UDP, never TCP for the game socket | head-of-line blocking turns one lost packet into a stall for every peer |
| responsiveness lives in the unsynced layer | order marker, selection, acknowledgement play instantly; reverted if the tick rejects the command |
| reconnect | nearest checkpoint (every 600 ticks) + replay inputs at max speed; verify the hash at join |

| Authoritative-server rule | Detail |
|---|---|
| fixed tick: ingest → simulate → snapshot | 20–30 Hz |
| interest management | spatial grid cells around camera/selection; per-cell aggregate state at massive unit counts, not per unit |
| client never asserts state | it sends inputs; server corrects |
| shard handoff moves **transient** state only | durable state is already in the database; a shard can die and respawn |
| a slow shard never blocks the cross-shard bus | no blocking mutex on the tick path; the bus is async pub/sub |
| one logical world, variable shard count | merge low-population instances, split hot zones; no player-visible load |

## 💰 Authoritative state never lives in the cache

| Rule | Detail |
|---|---|
| the cache layer's API **cannot express** a write to anything ownable | a compile error, not a review convention |
| every ownership change = one DB transaction | debit + credit together, or neither |
| idempotency key on every mutating economy op | a retried packet cannot double-apply — dupe bugs end servers |
| cache may hold | position broadcast, chat, presence, read caches, rate-limit counters |
| property tests | item count conserved across any trade; currency ledger sums to zero |

Consistency tiers in depth → [money-and-ledgers.md](money-and-ledgers.md).

## 🗺️ Spatial structures that scale

| Need | Structure | Mechanism |
|---|---|---|
| fixed-radius neighbours (particles, crowds) | **uniform spatial hash**, cell = 2× query radius | O(N) build: parallel count-sort + prefix-scan; sort entries by `(cell_id, entity_id)` → deterministic neighbour order |
| broad-phase collision | **two trees**: dynamic (fat AABBs, refit when a body moves past its margin) + static (built once at load, never touched) | pairs deduped by `(id_lo, id_hi)` and **sorted** → deterministic narrow phase |
| open-world streaming | quadtree partition | zones stream in/out; also the shard boundary |
| interest / replication | coarse spatial hash (e.g. 256×256 cells) | clients subscribe to cells, not entities |
| many units, shared goal | **flow field** per destination, LRU-cached (e.g. 64 fields) | one integration per goal instead of one A* per unit; hierarchical A* fallback for narrow corridors |
| thousands of units per tick | batch by group: hero every tick, squad AI every 2, army block every 4 / AI every 16 | tick cost bounded regardless of unit count |

**Flow-field invariants, as property tests:**

| Property | Catches |
|---|---|
| every reachable cell has a strictly descending neighbour | local minima, units stuck |
| cost monotone along any produced path | cycles, oscillation |
| unreachable cell marked unreachable, never yields a step | units walking into walls |
| mirrored inputs → mirrored outputs (avoidance) | tie-break bugs |

## 🧪 Testing the contract

| Test | Shape |
|---|---|
| golden replays | fixed `(content, seed, inputs)` → recorded hash stream; any diff fails CI |
| cross-platform | same replays on every target OS/compiler in CI |
| fixed-point properties | mul/div within one ulp of a rational reference; no overflow inside the envelope; floor-consistent for negatives |
| hash properties | permuting operation order that yields identical state → identical hash; changing any hashed field → different hash |
| snapshot round-trip | `hash(load(save(w))) == hash(w)` |
| job-system concurrency | model-check submit/steal/shutdown with `loom` (Rust) — no deadlock, no lost wakeup |

More on test shape → [../architecture/testing.md](../architecture/testing.md).

## 🚫 What an agent gets wrong

| Wrong | Right |
|---|---|
| `float` position "with strict flags" | Q16.16 in `int32`, `int64` intermediates |
| `std::sin` / `Math.sqrt` in the tick | owned integer tables and routines |
| iterating a `HashMap` / `Map` / `unordered_map` in the sim | ascending id, or sort with a total comparator |
| `Math.random()` / `rand()` in a system | labelled sub-stream of the seeded master |
| cosmetic effect reading the sim RNG (or vice versa) | separate wall-clock-seeded stream; the tick never reads it |
| `dt` from wall clock; `now()` inside a stage | constant `dt`; time = tick number |
| `memcpy` / `bytemuck` the struct into the hasher | field by field, declared order |
| inputs applied in arrival order | `(slot, sequence)` order |
| parallel stage writing results as workers finish | per-worker buffers drained in index order |
| float navmesh query at runtime | bake offline, quantize, content-hash |
| rollback netcode for thousands of units | lockstep or authoritative snapshots; rollback is a small-state technique |
| lockstep promised to hide fog | lockstep cannot hide anything from a participant; authoritative per-seat streams can |
| one A* per unit to the same goal | one flow field per goal, cached |
| item grant written to the cache, synced later | one DB transaction + idempotency key |
| desync "fixed" by resyncing state silently | stop, bundle, reproduce from the replay |

## 🔗 Related

| Doc | For |
|---|---|
| [money-and-ledgers.md](money-and-ledgers.md) | consistency tiers, conservation invariants |
| [realtime-fanout.md](realtime-fanout.md) | fan-out to many subscribers, reconnect herds |
| [scale-ladder.md](scale-ladder.md) | when one box stops being enough |
| [algorithms-and-data-structures.md](algorithms-and-data-structures.md) | catalog index of the tricks above |
| [caching.md](caching.md) | what a cache may and may not hold |
| [../architecture/testing.md](../architecture/testing.md) | property tests, concurrency tests |
| [../architecture/data-and-scale.md](../architecture/data-and-scale.md) | bounded work per tick, idempotency keys |
