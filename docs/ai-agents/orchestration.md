# 🎼 Multi-Agent Orchestration

One agent loop is the atom. Orchestration composes loops into autonomous systems that turn a **goal into merged PRs** — with humans reviewing, not typing. Living example: [`ai-task-master`](https://github.com/developerz-ai/ai-task-master).

**Scope:** this is the *unattended machine you build*. Coordinating subagents yourself, in a session, in one checkout, is a different discipline → [hive-mind.md](hive-mind.md).

## Planner → Worker → Reviewer
```
goal ─▶ Planner ─▶ task groups (DAG) ─▶ Orchestrator ─▶ Worker ─▶ PR
         (read-only   (PR-sized,           (state +         (code +
          survey)      with deps)          concurrency)     commits)
                                              │                │
                                              ▼                ▼
                                          StateStore ◀── CI/Review ◀─ Reviewer
                                                      (auto-merge green / fix red)
```

### Planner — goal → task groups
Surveys the repo with **read-only tools** (grep, glob, read), then emits a Zod-validated DAG of ~PR-sized groups with `dependsOn` edges so independent work parallelizes.
```ts
const Plan = z.object({ groups: z.array(z.object({
  id: z.string(), title: z.string(),
  tasks: z.array(z.object({ description: z.string(), acceptance: z.string().optional() })),
  dependsOn: z.array(z.string()),
})) });
```

### Worker — group → branch + PR
Runs in an isolated **git worktree** (no branch trampling). For big PRs, two phases: (1) plan a file manifest via `submit`, (2) run per-file editors in parallel. Then format → run changed-file tests → push. The orchestrator opens the PR.

> ⚠️ **A worktree per worker fits this machine** — an unattended orchestrator whose workers each own a branch and a PR. Inside an interactive session the default is one checkout, the file set is the lock; when a tree is earned there → [hive-mind.md](hive-mind.md#-worktrees-when).

### Reviewer — threads → fixes
For each unresolved review thread: decide `fixed` (make the change, push), `replied` (answer), or `wontfix` (justify) — and resolve the thread via the platform API.

### Orchestrator — the glue
Owns a `StateStore` (resumable across crashes), spawns N workers concurrently (one per group, dependencies respected), watches CI per PR (green → auto-merge or hold for human; red → Reviewer loop), and handles retries.

## Autonomous loop patterns
- **Loop-until-goal:** keep working until acceptance criteria pass.
- **Loop-until-count:** accumulate to a target (e.g. find 10 bugs).
- **State machine:** `SETUP → PLANNING → CODING → REVIEW → COMPLETE/FAILED`, with progress-measuring stops (stall on silence, loop detector) and a count backstop only when an operator sets one ([agent-work-limits](agent-work-limits.md#unattended-runs-the-same-rule-no-exception)) that escalates instead of spinning forever.
- **Mailbox:** inject plan updates while it runs (mid-run guidance from [agent-sdk](agent-sdk.md#memory-across-turns)).

## 🎯 The loop's exit — "done" a machine can judge

The loop converges or spins on one thing: its exit condition. Write it before the loop.

| Rule | Why |
|---|---|
| **Done = yes/no by one command** ("`bin/check` green AND every group has a merged PR"). Never "make it good" | A vague goal never passes, or passes at random |
| **"Done" ships with "must not"**: no test deleted/skipped/weakened, coverage not lower, no acceptance file touched | "All tests pass" alone is a license to delete tests |
| **Prefer an external oracle over self-assertion** — diff vs a known-good sample, tie-out to upstream totals, a golden file | The agent's own asserts can be loosened; an outside number can't |
| **The builder never edits the acceptance checks.** Planner writes them; Worker writes code | Grading against a moved goalpost always passes |
| **A separate checker runs acceptance** — a different agent/process, deterministic tools (tests, diff, typecheck), not "looks right" → [the done judge](done-judge.md) | Grading your own homework inflates → [../writing-for-agents/reviewer-agents.md](../writing-for-agents/reviewer-agents.md) |
| **Every question answered before launch** — ambiguities resolved in the plan | An unattended loop never stops to ask; it runs the wrong reading to the end |
| **Stop only after N consecutive "done" signals** (e.g. 3 iterations in a row find nothing left) | One premature "done" ends a run with work left |
| **A fixer refused one file declines that item only** and keeps fixing the rest | a "stop the round" instruction on one refusal stalls every other item in the round |
| **A finding whose only fix is in a path the bot may not touch ends early**, filed as its own task for whoever owns that path | the bot loops on an unreachable fix until a timeout kills the run |
| **Non-progress kills it, not a retry count** — same failure fingerprint, no new state, identical calls → stop and report ([stall rule](agent-work-limits.md#the-one-bound-that-stays-lack-of-progress)) | A cap kills honest slow work and lets fast spinning through |

**The loop never signs off its own work**: a separate reviewer and CI do, and a green verdict merges. Kill the **whole process group**, never just the parent; a missed heartbeat = stall.

## 🛡️ The model proposes; the harness asserts

**A model may propose, classify, rank and choose. Only code asserts a fact the system acts on.** The test, per fact: *if the model lied or was wrong here, what would notice?* "A later step would fail" (it trusts prose too), "the prompt says not to" (a request), "it has always been right" (the setup) — none count. Nothing notices → the harness observes it.

| Seam | Model's part | Harness asserts |
|---|---|---|
| Task state | reports progress | only the harness moves `status`; every hop a compare-and-set on the expected status + lease epoch, so a stale worker's write loses |
| PR delivery | "I opened the PR" | a PR carrying this task's marker exists on the forge; none → the run's outcome is refused, not recorded |
| Dependencies | "group A is done" | a dependency counts done only on an **observed merge**, never on a claim of done |
| Exclusive answers | answers `blocked` | anything proposed alongside `blocked` (new groups, edits) is discarded — the exclusivity the prompt asked for is enforced |
| Plan graph | emits the DAG | a cycle **throws**, deliberately not fail-safed: a graph that cannot be scheduled is not scheduled |
| Admission | emits a confidence | thresholds applied by code; the model never admits its own work |
| Partition | picks the fan-out | the harness enforces one path, one writer — and invents no fallback for a missing field: a fallback runs only on the untested path |

Same shape everywhere: **let the model judge, enforce the invariant mechanically, refuse to default when the judgement is missing.** Tool-side enforcement (read-before-edit, schema-validated input) → [harness-techniques](harness-techniques.md#the-techniques-ranked) rows 8 and 17. A merge script that trusts `mergeable` as "reviewed" is the same bug → [maintainer-token-spend](maintainer-token-spend.md#-bursts-and-shared-keys).

**A runtime AI fallback is a cost to promote away**, not a feature: each heal the model performs at runtime is a fix that belongs in static code → [failure-and-failover](../system-design/failure-and-failover.md#-what-an-agent-gets-wrong).

## ✂️ Strip the harness as models improve

Every scaffold encodes "the model can't X alone": sprint decomposition, context resets between phases, a per-step evaluator, a file-manifest pre-pass. On every model change, **re-run the [evals](evals.md) with each scaffold removed** and delete the ones no longer load-bearing. A harness built for last year's model is a tax on this year's.

## Two-command surface, hidden complexity
Expose almost nothing:
```bash
aitm start "add password reset" --max-prs 3 --no-automerge
aitm merge-pr
```
Planning, branching, concurrency, review threads, retries — all inside those two commands.

## Provider abstraction & model tiers
Abstract behind one interface so you swap providers per tier and cost target (OpenRouter, Anthropic, **z.ai**, OpenAI — any OpenAI-compatible endpoint). A profile system works like `nvm use`:
```bash
aitm profile add zai --preset zai --api-key "$ZAI_KEY"
aitm profile use zai           # run the fleet on a z.ai coding subscription
```
**Work that fits one context goes to one strong model.** Splitting it is not automatically cheaper. One task, one try each, on one harness, 2026-12:

| Staffing | Cost | Time |
|---|---|---|
| strong planner + cheap workers | $1.75 | 30 min |
| one strong model alone | $1.02 | 3 min |
| one cheap model alone | $0.76 | 16 min |

A single run proves nothing in general; it does mean tiers are a claim you check on your own tasks, by cost per **finished** task → [evals](evals.md#-cost-per-successful-task). Price at the real token mix too: a long agent run is mostly cached reads, so a cheap input price with an expensive cache is not cheap.

Tiers pay on volume: many similar slices in parallel. Then pin a model per tier — a **z.ai subscription** for the high-volume worker tier, a top Claude model for planning and hard reasoning:
```json
{ "models": { "smart": "<top-claude-for-planning>", "coding": "<zai-coding-model>", "fast": "<cheap-fast-model>" } }
```

| Tier | Phase | Pick |
|---|---|---|
| smart | planning, hard fixes | latest Claude (Opus-class) |
| coding | the bulk of worker edits | z.ai coding model (volume-friendly) |
| fast | review, triage, mechanical | cheap fast model |

## Cost & safety
- **Admit workers; do not assume N fits.** Each heavy step takes a slot from [one machine-wide memory ledger and a core cap](multi-agent-ops.md). Auto-merge is not the end of a task: [verify the merge commit](multi-agent-ops.md#-merged-is-not-finished), and clean up what the worker left.
- **Track `totalUsage` per phase**, attach a cost table to the PR body.
- **Retry transient, fail fast on credits-exhausted** ([agent-sdk](agent-sdk.md#streaming-retries-cost-control)).
- **Read the repo's `CLAUDE.md`/`AGENTS.md`** and feed it to every sub-agent as a system-prompt prefix — the agent inherits your conventions for free.
- **A deploy is supervised by a probe, not a person** → [merge → deploy](../developer-experience/ai-first-cicd.md#6-merge--deploy-without-a-human-bottleneck).
