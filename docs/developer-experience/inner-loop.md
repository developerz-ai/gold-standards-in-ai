# ⏱️ The Inner Loop — scoped checks, not the full gate

The agent runs checks **dozens of times per task**. If the only gate you expose is the whole-repo one, every one of those runs pays for 14 workspaces it didn't touch — and a multi-minute foreground command *looks hung*, so the agent starts guessing instead of verifying.

**Ship three tiers, and say in `CLAUDE.md` which is which.**

| Tier | Command | Scope | Budget | When |
|---|---|---|---|---|
| **Tightest** | `bun run check:files <paths>` | only the files you edited: formatter + every path-scoped guard | < 3s | after each edit |
| **Scoped** | `typecheck:changed` · `test:changed` | only the workspaces your diff touches | < 30s | after a slice compiles |
| **Full gate** | `bin/check` / `bun run verify` | every workspace + every compiled language — the CI mirror | minutes | **once**, before push, in the **background**; CI's job alone where [it is slower than CI](#-from-push-to-verdict) |

State the anti-rule explicitly, because the agent's instinct is to reach for the biggest hammer:

```markdown
Prefer the scoped, separate commands. Do NOT reflexively run `bun run verify` —
it typechecks + tests all workspaces AND compiles the Rust services. Run it once,
right before pushing, in the background. (Local gate slower than CI? Drop this
sentence and write: push on the scoped checks, CI runs the full gate.)
```

## How "changed" is computed

Diff the working tree against the merge base and map changed files → workspaces, with one shared helper — the **local twin of CI's `detect` job**:

```ts
// scripts/dev/affected.ts — used by typecheck:changed, test:changed, and CI
// quotePath off: a quoted non-ASCII path maps to no workspace and its tests are skipped
// one revision, not `origin/main...`: that compares with HEAD and misses uncommitted edits
const base = await git("merge-base origin/main HEAD");
const files = [
  ...(await git(`-c core.quotePath=false diff --name-only ${base}`)),
  ...(await git("-c core.quotePath=false ls-files --others --exclude-standard")), // new files
];
const workspaces = files.map(toWorkspace).filter(Boolean);
```

One implementation, two consumers. If local scoping and CI scoping drift, "green locally" stops meaning anything → [ai-first-cicd.md](ai-first-cicd.md#the-parity-test).

A TS-only change must never trigger a Rust compile, and vice versa. That single rule is most of the speedup on a polyglot [monorepo](../architecture/monorepo.md).

## Name the blind spots — scoping hides real breakage

`:changed` is **scoped and unit-only**. Say so where the agent reads it:

- A break in an unaffected workspace won't show.
- A break only an **integration** test covers won't show — run those explicitly for what you touched.
- A break in the compiled languages won't show unless their files changed.

That's an acceptable trade *because* the full gate still runs before merge: locally before push, or in CI where [CI is the faster gate](#-from-push-to-verdict). Undocumented, it's a trap.

## 🚨 Scoped ≠ safe when agents share the checkout

`:changed` diffs the **working tree**, and in a [hive](../ai-agents/hive-mind.md) that tree holds *everyone's* uncommitted work. Each "scoped" run expands to nearly the whole repo, N of them run at once, and they contend on one test DB. (2026-07, real sweep: 2-minute checks became 30-minute ones.)

Inside a hive, the legal commands are **explicit paths only**:

```bash
bun run check:files apps/api/src/routes/foo.ts apps/api/test/unit/foo.test.ts
bun test apps/api/test/unit/foo.test.ts
```

Concurrency 1 per agent; the repo-wide gate runs once, at the end: the coordinator's, or CI's where CI is the faster gate.

## ✅ Preflight — one command before "done"

**Rule: a worker runs one command before it reports done, and reports its verdict.** It asks, for the worker's own diff, the questions CI's slow shards would ask later. Real gap it closes: a worker dropped one package's coverage to 94.44%, and it surfaced only in CI's per-package coverage shard.

```bash
bun run preflight apps/api/src/routes/foo.ts apps/api/test/unit/foo.test.ts --json
```

| Step | Scope | Runs |
|---|---|---|
| Path-scoped guards (formatter, custom lint guards) | the worker's paths | in parallel, a few at once |
| Coverage | each **unit** (package) the diff touched | one at a time, after the cheap ones |
| One structural test (module graph, routing table) | only when a source file **moved** | once |
| Vanished tests | a test case gone from a directory whose code did not change | always |

| Rule | Fails when |
|---|---|
| Paths narrow the diff to what they prefix — the worker names its own file set | a teammate's half-written unit is run and counted against this worker |
| Findings outside the worker's paths are **printed beside** the verdict, never decide it | a worker "fixes" another writer's file in a shared checkout |
| Needs a base ref (`origin/main`); **refuses** without one, with a named code | a missing base diffs nothing and passes |
| `--json` — one document, one line per step on stderr | the coordinator greps prose |
| Plan is a pure function of the diff (`preflight-plan.ts`), runner separate | the step list can't be unit-tested |

Preflight is not the full gate: it skips integration, whole-tree guards and the untouched units — N workers each scanning the whole tree at once is the [contention above](#-scoped--safe-when-agents-share-the-checkout). The full gate still runs once at the end, by the coordinator or in CI where CI is the faster gate → [who runs which checks](../ai-agents/hive-mind.md#-who-runs-which-checks).

## ⚡ From push to verdict

**An agent waits for CI more than it types.** Shorten the wait for a red answer first, then the wait for green.

| Rule | Measured (2026-12) |
|---|---|
| Scoped typecheck **before** the push | the first failure of 8 of 17 red runs was a type error, told 83–111 s after the push |
| The wait command ends at the **first** red part, not when the aggregator reports. A skipped leg is not red | known at 2.4 min, told at 7.3 |
| Where the local full gate is slower than CI, push on the scoped check and let CI be the full gate | 17–47 min per push in one repo |
| Every wait has a deadline and stops on an error answer | a loop waited 27 min for data in a file that held an API error |
| Rerun a red test **once**. Red twice is a bug: read it | a "flaky" test on `main` failed twice; it was a real tie in the test, and releases waited on it |

Why the full suite still gates, and what a red one costs → [cheap-cicd](cheap-cicd.md#-measured-and-rejected).

## Make a single test cheap

The agent runs one test file more often than any other command. If that path is awkward, everything downstream is slower.

- **One file, from a cold shell, no ceremony**: `bin/dev test path/to/x.test.ts` loads the dev env for you.
- **Run workspace commands from the repo root** so root-level `.env.test` loads — otherwise the agent debugs a missing env var instead of its change.
- **Self-provisioning stores.** The test harness creates/migrates its own database; an agent should never hand-write a `DATABASE_URL`. If it's doing that, that's a harness bug.
- **Isolate per worker** (`TEST_DB_WORKERS`, numbered cache DBs) or parallel suites truncate under each other and surface as failures naming tables the suite never wrote → [../architecture/testing.md](../architecture/testing.md).
- **Frontend needs its own conditions flag?** Put it in the workspace script, not in the agent's head — a raw runner invocation showing ~90 phantom failures burns a whole turn.

## 🤫 Quiet when nobody is watching

No TTY → print failures only (do not key on `CI`: agent harnesses [set it](../ai-agents/shell-tool.md#-spawn-it-so-it-cannot-ask); full output is a flag), one line per stage, full output just for the stage that failed. A green run of one suite was ~13,000 lines, and an agent pays for each of them. A long run still says it is alive: one line per finished step, a heartbeat every 60 s.

## 🔬 Prove a refactor changed nothing

For anything deterministic — a generator, a compiler, a renderer: hash every output before, compare after, exit `1` naming each one that moved. Minutes of careful reading become one command.

## Fail one, fix one

Run the tiers **in order, stop at the first failure, fix, re-run only that command.** Chaining everything with `&&` and re-running the chain wastes the fast tiers on a known-failing state.

And never trust a piped exit code — `cmd | tail; echo $?` reports `tail`'s status. Run the tool directly, or check `${PIPESTATUS[0]}`.

## Put the loop in a slash command

Wrap the tiers in `/check` so it's one keystroke and the *report format* is fixed:

```markdown
---
description: Run the fast scoped checks. Report failures concisely and fix them.
---
1. `bun run typecheck:changed`
2. `bun run test:changed`
3. `bun run lint`
Stop at the first failure, fix it, re-run only that command.
Report: one line per command — `✓ typecheck:changed` or `✗ typecheck:changed — <error summary>`.
Fix rules: type errors → fix the source, never cast to `any`. Lint → `lint:fix` first, then fix what remains by hand.
```

---

**Related:** [dx-scripts.md](dx-scripts.md) — the `bin/` trio · [ai-first-cicd.md](ai-first-cicd.md) — the same commands in CI · [linting-ci.md](linting-ci.md) — Biome + guards
