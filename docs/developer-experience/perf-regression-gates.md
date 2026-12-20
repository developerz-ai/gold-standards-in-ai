# 📉 Perf Regression Gates — gate on counts, trend the clock

> A PR gate fails on a deterministic count: instructions, allocations, bytes per item, commands per operation. Wall-clock is a nightly trend, never a required check.

## 🎯 What gates, what trends

| Measure | How | Gate | Why |
|---|---|---|---|
| **Instructions** per bench | `valgrind --tool=cachegrind`, the `I refs` line | **PR gate, ±3%**, affected benches only, under a pinned image and CPU feature profile | same binary, input and CPU features → same count; a library picking a vector or scalar path by CPU changes it |
| **Allocations** per op | allocation counter around a fixed workload | **PR gate, ±2%** | deterministic; moves when the code moves, not when the runner is busy |
| **Bytes per item** | bytes/node, bytes/edge counted by the code (instrumented), fixed seed | **PR gate, ±2%** | memory growth a timing bench never shows |
| Peak RSS | kernel's number, fixed seed | **trend** unless the memory policy (transparent huge pages) is pinned | page policy moves it with no code change |
| **Commands / round trips per op** | a counting client in the test, exact number | **exact assert** in the unit suite | an extra network hop is a design change, not noise |
| **Wall-clock** throughput, latency | `hyperfine`-style repetitions | **advisory**: PR comment beyond both runs' error bounds + a threshold (5% default); nightly trend, alert at ±10% | runner noise; a red build nobody can reproduce teaches re-running |
| Profiles | `perf record` + flamegraph, `heaptrack` | on demand (`bin/dev profile <bench>`), never CI | a profile is evidence for a fix, not a verdict |

As of 2026-12. Tool rows → [toolbox](../system-design/toolbox.md#-performance).

**A green wall-clock check proves nothing about competitors.** It compares the code to its own past; a "faster than X" claim needs a separate, paired benchmark (per-run ratio `ours_i / theirs_i` in the same run cancels host drift) and a date.

## 🔢 Record the operations, assert the trace

**Rule: a hot path's network cost is an exact command trace in a test.** Inject a recording client; assert the whole trace, not a count of one command, on a fixture with several keys or sets so per-item work shows.

```ts
it("an idle two-set sweep is exactly two script calls", async () => {
  const redis = recordingClient(realRedis);
  const scheduler = new Scheduler({ redis, sets: ["scheduled", "retry"] });
  await scheduler.sweep();              // warm: script load, first-call setup
  redis.reset();
  await scheduler.sweep();
  expect(redis.trace()).toEqual(["EVALSHA", "EVALSHA"]); // no TIME, no GET: the clock rides inside the script
  expect(redis.roundTrips()).toBe(2);
});
```

Real catch: a clock-skew fix read server time with a standalone `TIME` call per sweep, and idle throughput regressed. The exact-trace test named it; the fix moved `TIME` into the existing script call — same correctness, two calls again.

| Rule | Fails when |
|---|---|
| Count **commands and round trips** separately | `INFO commandstats` counts commands; a pipeline is 3 commands in 1 round trip, invisible to it |
| Write the floor down when a count cannot drop without a guarantee | a later "optimization" deletes the command that bought the guarantee (a reliable fetch: 3 commands/job, 1 round trip; ≤2 would drop the poison-pill guard) |
| Allocation gate reported as a rate (`jobs per 1,000 allocations`) | a raw total moves with the workload size, not the code |

## 📁 Baselines are code

- Commit them: `bench/baselines/*.json`, one file per bench family.
- A baseline changes **only in a PR that says why** — the number, the cause, the bench that moved.
- Never regenerate baselines to make a red gate green. Same shape as the [gate ratchet](../writing-for-agents/guards-and-gotchas.md#-dont-weaken-the-gate--a-ratchet-not-a-rule).
- Gate only the benches the diff can affect; a whole-suite cachegrind run on every PR is minutes nobody waits for → [smart-builds](smart-builds.md).

```json
{ "interner/insert_1m": { "instructions": 412883120, "tolerance": 0.03 },
  "graph/bytes_per_edge": { "bytes": 18.0, "tolerance": 0.02 } }
```

## ⚖️ Useful, then efficient — a budget is a measurement

**Rule: working function first; bytes and milliseconds second.** A byte or ms budget measures what the function costs. When real function costs more, **raise the budget by the measured amount, with the number and the reason in the same diff.**

| Never | Instead |
|---|---|
| cut or stub a feature to hold a figure | raise the budget, state the measurement |
| ship `NOT_IMPLEMENTED` behind a green budget | ship the feature; the budget follows |
| raise silently | `measured:` + `why:` directly above the budget line |
| treat a raise as permission | bytes that buy no function are still a defect — cut those |

```ts
export default defineRoute({
  // measured: 48213 B — why: date-range picker on the booking form
  budget: { js: "50kb" },
});
```

The gate that holds it, as a build error:

| Check | Refuses when |
|---|---|
| Compare each budget to the **tip** of `origin/main`, not the merge base | — (the tip is the number the merge changes; a shallow CI checkout needs one commit: `git fetch --depth=1 origin main`) |
| A raised budget carries a **new** comment directly above it with `measured: <N>` and `why:` | the comment is missing, or is the one the base already had (it measured the old number) |
| `measured` fits the new budget | the stated number exceeds the budget it justifies |
| A budget removed or made non-literal counts as an **unlimited raise** | it is unstated — and with no `budget:` key left, it cannot be stated |
| No base ref fetchable | **refuse** with a named code; never pass with "nothing compared" — a green step that checked nothing |

## 🚫 What an agent gets wrong

| Wrong | Right |
|---|---|
| Wall-clock bench as a required check | instruction / allocation count gates; wall-clock is advisory |
| `expect(calls).toBeLessThanOrEqual(3)`, or one command's count | the whole trace with `toEqual` — a drop is news too; update it on purpose |
| Re-baseline in the same commit as the slowdown, no reason | baseline change in a PR that says why |
| Stub the feature to stay under budget | raise by the measured amount, `measured:` + `why:` |
| Raise the budget "for headroom" | the number is a measurement; headroom hides the next regression |
| Optimize without a profile | `bin/dev profile <bench>`; fix the measured hotspot only |

---

**Related:** [toolbox](../system-design/toolbox.md#-performance) — the tools · [algorithms-and-data-structures](../system-design/algorithms-and-data-structures.md) — what the counts measure · [context-budget](../ai-agents/context-budget.md) — byte budgets on prompts · [ai-first-cicd](ai-first-cicd.md#3-gates-that-arent-tests) — the other non-test gates · [inner-loop](inner-loop.md)
