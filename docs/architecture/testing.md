# 🧪 Testing

Tests are non-negotiable in AI-first development — they're how the agent **verifies its own work**. No tests = the agent is flying blind on every refactor.

Three jobs tests do for an agent:
- **Confidence** — catch regressions from aggressive refactors.
- **Specification** — document expected behavior the agent reads.
- **Verification** — a command that proves "done" after every change.

## The pyramid
| Kind | Hits | Use for | Speed target |
|---|---|---|---|
| **Unit** | pure logic, no I/O | validators, formatters, domain logic | < 10s suite, < 3s file |
| **Integration** | real services (DB, cache) | queries, jobs, API endpoints | minutes OK |
| **Property** | generated inputs | invariants ("most restrictive grant wins") | as needed |
| **E2E** | real browser → real stack | the handful of journeys that make money or lose data (sign up, pay, core create/edit) | minutes; parallel per worker |

## Unit — Bun's native runner
```ts
import { describe, expect, it } from "bun:test";
import { validateHandle } from "./handle";

describe("validateHandle", () => {
  it("accepts lowercase with hyphens", () => {
    expect(validateHandle("my-handle")).toBe(true);
  });
});
```
Solid components test with `@solidjs/testing-library`:
```ts
import { render } from "@solidjs/testing-library";
const { getByText, unmount } = render(() => <Onboarding />);
expect(getByText("Get started")).toBeTruthy();
unmount();
```

## Integration — real services via TestContainers
Don't mock the database — mocks pass while production breaks.
```ts
import { PostgreSqlContainer } from "@testcontainers/postgresql";
import { RedisContainer } from "@testcontainers/redis";

const pg = await new PostgreSqlContainer().start();
const redis = await new RedisContainer().start();
// run migrations against pg.getConnectionUri(), then assert
await pg.stop(); await redis.stop();
```
For Rust: integration tests boot the service against a real Postgres CI service container and issue real requests.

## 🐘 Long-lived test services — in RAM, beside dev

**Rule: one compose file holds the test datastores; the laptop and CI bring it up with the same two lines.** The compose block and the measured settings (tmpfs, durability off, `--wait`, `jit`/`autovacuum` off) → [toolbox: testing & verification](../system-design/toolbox.md#-testing--verification). As of 2026-12, `jit=off` and `autovacuum=off` measured **no** wall-clock change on serial live suites; they stay for what they remove (JIT compile on a 1 ms query, an autoanalyze racing a suite's own `analyze`).

| Rule | Breaks when skipped |
|---|---|
| Own compose project name (`name: <app>-test`) | Compose reconciles by project name — `up` on the test file recreates the dev stack's containers |
| Host ports off the defaults (`15432`, `16379`), bound `127.0.0.1` only; container side stays default | the test stack can't start while dev holds `5432`; the creds in the file face the network |
| Silent: server log levels at `fatal`, log driver `none` | the daemon keeps a JSON log of every failing statement a negative test runs; debug a dead server with `up <service>` attached |
| No `TEST_*_URL` set → the live suite **skips on a laptop** and says so in the last line; **in CI a skip is a failure** | a laptop with no Docker reads the gate as red; a CI job missing its database passes having run nothing |
| Every `CREATE DATABASE` a test runs is named by **one helper** carrying pid + time + random; a guard refuses a literal name | fixed names (`x_jobs_probe`): two runs on one server, the first `afterAll` drops the DB under the other's running tests. Pid alone collides — two containers run pid 1 |

```ts
// <prefix>_<pid>_<seconds base36>_<8 hex> — the second lets a sweeper spare a DB created a moment ago
export const probeDatabaseName = (prefix: string): string =>
  `${prefix}_${process.pid}_${Math.floor(Date.now() / 1000).toString(36)}_${crypto.randomUUID().replace(/-/g, "").slice(0, 8)}`.slice(-63);
```

As of 2026-12, one framework had eleven live suites on fixed DB names; CI ran them in one job and never saw the race.

## ⏱️ Never `sleep()` in a test — inject the timer

A real wait tests the host's scheduler, not your code. Under load — a coverage run, a CI box with N suites on it — timers coalesce, so a `sleep(3 × interval)` observes 2 beats and the suite goes red for nothing. Then someone "fixes" it with `toBeGreaterThanOrEqual` and the assertion stops meaning anything.

Take the clock as an injectable, next to the other seams, and **drive** it:

```ts
interface IntervalScheduler { every(ms: number, fn: () => void): () => void }

export class Liveness {
  constructor(private deps: { now?: () => number; schedule?: IntervalScheduler } = {}) {}
}

// test: n ticks → n beats. Exact equality. Microseconds, not seconds.
const clock = fakeScheduler();
const l = new Liveness({ now: clock.now, schedule: clock });
clock.tick(3);
expect(beats).toBe(3);
```

Same rule for waiting on **state**: assert the observable value (`client.status === "end"`), never "await this rejects eventually" — a client configured to retry forever never rejects at all, and the test just hangs until the runner's timeout.

If a test needs `sleep`, the code under test is missing a seam. Fix the seam, not the test.

**Two stamps can be equal.** A test that needs B *after* A, on columns kept to the millisecond, ties on a fast runner: green on 15 of 15 local runs, red twice on `main`. Give both rows explicit stamps. Letting the clock pass A before B is written works only for a source that moves between writes (`clock_timestamp()`): `now()` stands still for a whole transaction. To prove the cause, force the tie and see the same line fail.

**A product timeout is a wait too.** A test that proves "gives up after 30 s" takes 30 s, unless the limit is a parameter whose default is 30 s. In one suite, tests of 2 s or more were 62% of all test time: start there.

**Put test files on tmpfs** (`TMPDIR=/dev/shm/…`, after checking it is writable and has room): ten disk-bound tests went from 137 to 88 s, a 2,000-file one from 11 to 1.5 s.

## 🧵 Concurrency tests — gate the background, never time it

**Rule: the test decides when background work ends, when a call is parked, and when a cancel lands.** A fixed sleep ("the background command ends later") ends inside the wrong step once a sanitizer or a loaded CI box stretches the timeline. As of 2026-12, the flaky tests of one large C++ PR (a C++23 coding-agent CLI) had this shape: green alone, red on a sanitizer leg in CI.

| Need | Don't | Do |
|---|---|---|
| Background work that finishes *after* step N | `sleep 0.5; echo done` in the command | block it on a fifo the test writes to after step N |
| A call parked on a lock before cancelling it | sleep, then cancel and hope it was waiting | a test hook on the lock (`waiting_count()`); wait until it reads 1, then cancel |
| A cancel and a release that must not interleave | two posts, or one post from each thread | post both in **one** handler on the session's strand; on a multithreaded executor without a strand, run the test on a single-threaded one |
| Proof it is deterministic | one green run | `--repeat until-fail:N` with every core busy |
| A genuine timing assertion | a tight bound | a margin of ×10 or more, with a comment naming what it guards |

```bash
# the background command waits for the test, not for the clock
fifo=$(mktemp -u) && mkfifo "$fifo"
bg_cmd="read -r _ < '$fifo'; echo finished"   # handed to the code under test
# ... drive step N, assert the "still running" state ...
echo go > "$fifo"                             # release exactly here
```

```cpp
// park, then cancel: the hook turns "is it waiting yet?" into a fact
// every handler of the session runs on one strand: "one turn" means nothing else of it runs in between
auto strand = make_strand(ex);
auto call = co_spawn(strand, session.run_tool(req),
                     bind_cancellation_slot(cancel.slot(), use_future));  // the emit below reaches this call
wait_until([&] { return lock.waiting_count() == 1; });   // test hook, compiled into test builds
post(strand, [&] { cancel.emit(cancellation_type::terminal); release_fifo(); });  // one handler, no interleaving
```

```bash
# prove it under load: busy loops on every core, the tag's tests until one fails
for _ in $(seq "$(nproc)"); do (while :; do :; done) & done
trap 'kill $(jobs -p)' EXIT
ctest --test-dir build/debug -L concurrency --no-tests=error --repeat until-fail:200 --timeout 60  # 0 matched = red, not green
```

A test that only passes on an idle machine is red; the load run is part of writing it, not a later hardening step. Shared fixtures that make parallel suites fail look the same → [hive-mind](../ai-agents/hive-mind.md#-who-runs-which-checks).

## 🎭 Fake the outside, run the inside for real

| Dependency | In tests | Why |
|---|---|---|
| Your DB, your cache, your queue | **real** (containers / a test DB) | mocks pass while production breaks — the query is the thing under test |
| Third-party HTTP APIs, LLM providers, payment/email/SMS | **fake**, injected at the seam | you can't assert on someone else's uptime, rate limits, or bill |
| Clock, randomness, uuid, filesystem paths | **injected fakes** | determinism |
| Your own other service, over the network | fake the client interface; test the contract separately | keeps the suite fast and hermetic |

Rules that make faking cheap:
- **Constructor/factory DI everywhere.** Tests pass plain-object fakes; nothing patches globals or module registries. **If something is hard to fake, the design is wrong** — move the seam.
- **Fakes, not mocks.** A small real implementation (an in-memory store, a scripted HTTP responder) beats a pile of `expect(spy).toHaveBeenCalledWith(...)` assertions that pin call shapes instead of behavior.
- **One fake per external system, shared across the suite** — in `test/fakes/`, typed by the same interface production implements, so a signature change breaks the fake at compile time.
- **Record real payloads once**, then replay them from a fixture. Fakes drift; a fixture captured from the real API and a periodic contract test against the live sandbox keep them honest.
- **A recorded fixture is a fragment** — only the sub-tree the parser reads (one table, one form), synthetic values, cut from a failed run's debug dump. A whole page is slow to load and turns an upstream change into a noisy diff → [fixtures from real failures](../system-design/reconciliation-and-ingestion.md#-fixtures-from-real-failures).
- **Never let a test hit the network by default.** Fail loudly if it tries — an accidentally-live test is flaky, slow, and occasionally expensive.

## 🤝 Conformance suites — the fake passes the real thing's suite

**Rule: an interface with more than one implementation ships one contract suite, and every implementation runs it** — the in-memory fake, the real database, a third-party driver. A fake that skips the suite drifts: green unit tests, red production.

```ts
// one suite, a factory per implementation
export function storageConformance(name: string, make: () => Promise<Storage>) {
  describe(`${name} conforms`, () => {
    it("a patch key present as undefined is absent; only null clears", async () => { /* … */ });
    it("a duplicate unique key fails with the same error code", async () => { /* … */ });
  });
}
storageConformance("memory", async () => memoryStorage());
storageConformance("postgres", async () => pgStorage(await testDb()));
```

| Rule | Why |
|---|---|
| Assert error **codes**, not messages | every driver phrases it differently |
| Where two implementations genuinely cannot agree, pin the **divergence** with its reason | a silent skip lets one move alone; the pin fails when they converge |
| A new driver (yours or a plugin's) imports the same suite | the contract is the spec, not the first implementation |

## 🧷 Invariants and crashes

| Test | Rule | Where |
|---|---|---|
| Property | assert an invariant over generated inputs — conservation, merges never widen a limit, round-trip; **commit the failing seed** as a regression case | [conservation laws](../system-design/money-and-ledgers.md#-conservation-laws-as-property-tests) · [testing the contract](../system-design/deterministic-simulation.md#-testing-the-contract) |
| Crash | a durable job is killed at every step boundary, then with the write's answer lost; effect counts match the clean run | [kill at every boundary](../system-design/outbox-and-delivery.md#-prove-it-kill-at-every-boundary) |

## 🔥 Use every core

The suite is the agent's inner loop — it should saturate the machine, not one core of it.

- **Run test files in parallel by default** (Bun: `bun test --parallel`; most runners need a flag). Workers = **min(CPU side, memory side)**, read from the cgroup and the measured per-worker peak, never `nproc` or host RAM alone; on a dedicated CI runner that is the whole runner → [worker count](../ai-agents/multi-agent-ops.md#-worker-count-the-smaller-of-cpu-and-memory).
- **Fan out workspaces too**, not just files: run each package's suite concurrently rather than sequentially. On a 14-workspace monorepo that alone is most of the win.
- **Unit tests must be embarrassingly parallel** — no shared files, no fixed ports, no global singletons, no order dependencies. Any test that only passes when it runs first is a bug.
- **Start the slowest files first.** A long file that starts last runs alone at the end. Bun: `--parallel --timings=<file> --update-timings` records each file's time and starts the slowest first; it balances `--shard` too.
- **Rerun changed test files five times on the PR** (`bun test --rerun-each 5 <files>`, capped at ~40 files): a flake is caught in the PR that adds it.
- **Shard across CI runners** for the long tail, and **size the runner to the job** (a formatter on 2 vCPU, the full suite on 8–16) → [smart-builds](../developer-experience/smart-builds.md#4-cache-everything-that-didnt-change).

**Parallel is only safe with per-worker isolation** — otherwise suites truncate under each other and you get wandering failures naming tables the suite never wrote (sometimes even a mid-run auth error):

| Shared thing | Per-worker fix |
|---|---|
| Database | one DB per worker — Postgres clones a migrated template in milliseconds (`CREATE DATABASE … TEMPLATE`) |
| Redis-wire cache | a numbered DB index per worker, flushed in teardown |
| Ports | a base port + worker index, never a constant |
| Build/`target`/browser-profile dirs | a per-worker dir |

Give the harness the worker count and let it provision (`TEST_DB_WORKERS=8`) — an agent should **never** hand-write a connection string. If it's doing that, that's a harness bug.

**The exception: many agents in one checkout.** Then the box is *already* saturated by N agents, and each one fanning out oversubscribes it — the timeouts that follow read as real test failures. Inside a hive: concurrency 1 per agent, explicit file paths, and the coordinator saturates the machine once at the end → [../ai-agents/hive-mind.md](../ai-agents/hive-mind.md).

## 🧭 E2E — committed journeys, not ad-hoc clicking

An agent poking the UI through Playwright MCP *sees* a bug once; a committed spec catches it forever. Every key journey is a Playwright spec in the repo, run by the gate.

| Rule | Do | Never |
|---|---|---|
| Locators | `getByRole("button", { name: "Pay" })`, `getByLabel("Email")` — doubles as an a11y check → [../frontend-craft/accessibility.md](../frontend-craft/accessibility.md) | CSS paths, `nth-child`, text that changes with copy |
| Waiting | wait for the **thing**: `await page.waitForResponse(r => r.url().includes("/api/orders") && r.ok())`, `await expect(locator).toBeVisible()` | `page.waitForTimeout(…)` — same disease as `sleep()` above |
| Failure output | `trace: "retain-on-failure"` + screenshot, saved as a CI artifact the agent opens (`npx playwright show-trace`) | a red line with no artifact |
| Visual check | compare to a committed baseline; **no baseline = INCONCLUSIVE**, never PASS | auto-accepting the first screenshot as truth |
| Flakes | fix the wait or the race; flaky policy → [../developer-experience/ai-first-cicd.md](../developer-experience/ai-first-cicd.md) | `retries: 2` in CI — it hides the race the user will hit |

```ts
// playwright.config.ts
export default defineConfig({
  retries: 0,
  use: { trace: "retain-on-failure", screenshot: "only-on-failure" },
});
```

**Post-deploy smoke** — the same journeys, read-only, against the live URL after every rollout. Fail on: any `console.error`, any `pageerror`, any 4xx/5xx from your own origin.
```ts
page.on("console", m => m.type() === "error" && errors.push(m.text()));
page.on("pageerror", e => errors.push(e.message));
page.on("response", r => r.url().startsWith(BASE) && r.status() >= 400 && errors.push(`${r.status()} ${r.url()}`));
// … journey …
expect(errors).toEqual([]);
```

**Click-path audit** — for bugs where "the button does nothing". Per touchpoint, trace each store action the handler calls and what it **sets and resets**:
```
selectThread(t) → sets {selectedThread} RESETS {composeMode}
"New email" onClick: setComposeMode(true); selectThread(null)  ← second call undoes the first
```
Hunt: a later call resetting an earlier one · two async results racing on one field · an effect that reverts the state just set · a handler whose name promises an API call it never makes · a branch guarded by state that is always false there. The fix lands with an E2E spec for that journey.

## TDD where it fits
Convert the task to a failing test first:
- "Fix the bug" → reproducing test → make it pass.
- "Add validation" → tests for invalid inputs → make them pass.
- "Refactor X" → tests green before AND after.

**A reproducing test counts only once it ran RED on the unfixed code** — executed, and failing for the bug's reason (not a typo, a missing import, a broken fixture). Written-but-never-run, or first run after the fix, proves nothing: it may pass on the old code too. Paste the red run in the PR. A test written after the fix earns the same proof: restore the old behaviour (or mutate the fix) and watch it go red for the bug's reason, then put the fix back.

This is the engine behind [goal-driven execution](../writing-for-agents/behavioral-rules.md) — the agent loops edit→run→check until green.

Reviewing the tests themselves (untested error paths, assertions that only check "doesn't throw", mocks of the thing under test) → test-quality lens in [../writing-for-agents/reviewer-agents.md](../writing-for-agents/reviewer-agents.md#-specialist-lenses-run-them-in-parallel).

## 🤥 Tests that lie — gate the shapes, not the reviewer

**Rule: a defect class found twice in tests gets a script in the gate**, not a review note. Each row below was measured in one agent-built framework, as of 2026-12.

| Lie | Gate | Measured |
|---|---|---|
| Order asserted with `indexOf`/`findIndex`, presence never asserted: `-1` is less than every index, so `a.indexOf(x) < b` passes when `x` is missing | refuse it unless the same test proves the needle present (`toContain(x)` on the same haystack, `>= 0`, `not.toBe(-1)`). At risk: the **left** operand of `<`, the **right** of `>` | deleting the emitted statement left the test green; a sweep found 6 tests that could not fail |
| A diff drops test titles while its directory's source didn't change | per directory, base titles minus head titles (a multiset); a loss beside no source change is red; a rename declares itself with `// was: "<old title>"` | a suite split silently deleted 19 cases |
| One file sets the CI shard's wall time | per-file times from a CI run, committed; a file over the budget (20 s) carries `// slow: <reason>` in its header; a reason on a file now under half the budget is **stale** and fails | slowest files 21–41 s inside 238–415 s shards |
| Flakes hide behind order | a weekly shuffled run (`--randomize --seed=N`), seed recorded, one issue per failing test with the rerun command — **never a merge gate** | a red round is a lead, not a block |
| A "known gaps" list that rots | every open row links a test pinning **today's** behaviour (`[pin](…/x.test.ts#<test title>)`), so closing the gap fails the pin and sends its author back to the row; an untestable row writes `pin: none` + why | 15 of 25 rows checked were false |

```ts
// lies: green when "drop" was never emitted
expect(sql.indexOf("drop constraint")).toBeLessThan(sql.indexOf("alter table"));
// tells the truth
expect(sql).toContain("drop constraint");
expect(sql.indexOf("drop constraint")).toBeLessThan(sql.indexOf("alter table"));
```

Guard mechanics (allowlists that only shrink, a scan that proves it read a file) → [guards-and-gotchas](../writing-for-agents/guards-and-gotchas.md#-dont-weaken-the-gate--a-ratchet-not-a-rule).

## Coverage as a gate (optional)
Where it matters, block merges under a threshold (e.g. line + branch ≥ 90%). Keep it honest — coverage is a floor, not a goal.

## Document the commands in CLAUDE.md
```bash
bun test                       # all unit tests
bun run test:integration       # integration (after bin/dev)
bun test path/to/file.test.ts  # one file
bunx playwright test           # E2E journeys (after bin/dev)
```
If running a single focused test is slow or awkward, fix that — the agent runs it constantly. See [DX](../developer-experience/dx-scripts.md).
