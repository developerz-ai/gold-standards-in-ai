# 🐝 Hive Mind — many agents, one file-set lock

A big task is not one agent doing more. It is a **team sharing one working tree**, with you as coordinator. The file set is the only lock.

This is the *interactive* pattern — you, in a session, spawning subagents (`Agent`, `SendMessage`). For a built orchestrator that turns a goal into PRs unattended, see [orchestration.md](orchestration.md); that machine spawns process-level Workers on their own branches and the rules below do not apply to it.

## 🎯 When to hive at all

Hiving is a judgement call, not a ritual. **Two things justify it. Nothing else does.**

| Justifies a hive | Why |
|---|---|
| **Searching** — a broad sweep across many files/dirs/naming conventions | You want the *conclusions*, not the file dumps. Reading it yourself burns the one context that must survive. |
| **Scale** — enough independent, **path-separable** work that serialising it costs hours | Real parallelism, no shared file, no shared lock. |

| Do it yourself | Why |
|---|---|
| A single-file fix | Briefing + collision management + report-reading costs more than the change. |
| One bug with one obvious home | You already know the file. Fan-out adds a round trip and a report. |
| A change you already understand | Nothing to discover; a hive only re-derives it. |

You pay the overhead **in the coordinator's context** — the one participant that must survive to the merge. Three agents on a two-file change is a net loss, every time.

## 🌳 Worktrees: when

**Default: one checkout, many hands — the file set is the lock.** A worktree is earned by one named need: **a second branch in flight at the same time.** One checkout holds one branch; two independent PRs in flight need two trees.

| Situation | Checkout |
|---|---|
| One team, one PR at a time — and every docs/markdown repo, where every slice ends in the one shared index file, so two PRs are never independent | **one checkout.** No `isolation: "worktree"`, no `git worktree add`, no per-agent directories |
| A product monorepo with two **independent** PRs in flight ([PR cap and in-flight rule](../writing-for-agents/workflow-commands.md#-pr-cap-by-repo-kind)) | **one worktree per branch**, created by the coordinator; several seats share each tree |
| A follow-up feature while a big PR sits in review | **one worktree for the follow-up**, under the repo's tool dir (`.claude/worktrees/<branch>`, git-ignored), removed when it merges; the big PR keeps the main checkout for its review fixes |
| A second coordinator working the same repo | its **own** worktree or clone — never a second branch switched in under the first team |
| An unattended orchestrator, one branch + PR per worker | a worktree per worker → [orchestration.md](orchestration.md) |
| Genuine isolation — a destructive migration rehearsal, a dependency bump you expect to explode | a container or a throwaway clone |

When worktrees are in play, the costs they carry become rules:

| Cost | Rule |
|---|---|
| `git status` reads clean in one tree while real work sits in another | the coordinator alone runs `git worktree`; seats run no git at all; the gate runs in **every** tree before its PR |
| Each tree pays a dependency install, copied `.env*`, its own test DB | count trees against box RAM/disk; fixtures per tree, never shared |
| A removed tree strands unpushed commits | clean up with a command that archives a dirty tree (commits, diff, untracked files) and verifies the archive **before** removing it; never touches a tree with a live seat or an open PR |
| Disjointness is per tree, not per repo | two seats in one tree writing one file: the last writer silently wins — a worktree separates trees, not the merge |

State the rule inside the command file that spawns the fan-out, not only in `CLAUDE.md` — the agent reading `/feature` is the one about to spawn it.

## 👑 The coordinator coordinates; it does not code

- Owns **git, the ledger, and the merge**. Nobody else runs a git command.
- The **only participant that must survive to the end** — so spend that context on routing and judgment, not on reading files an agent will report back.
- Editing app code yourself means you took a slice from someone who had room for it.
- Keep the ledger visible (`TaskCreate` / `TaskUpdate`) so ownership survives a context handoff.

## 🔒 The file set is the lock

- Every brief names **that agent's exclusive paths** *and* **what every other live agent holds**.
- An agent needing a file it does not own **stops and reports the collision**. Never edits across the line. Never negotiates peer-to-peer.
- You mediate: hand the change to the owner, or re-cut the boundary.
- **Two agents that must edit one file are ONE slice**, not two. Combining is honest; splitting invents a boundary that does not exist.
- Branch **before** the fan-out, while the tree is clean. Nobody should ever be writing into `main`.
- Multi-surface sweep: land **one reusable primitive first**, then every surface adopts it. Never convert N surfaces N ways.

## 🧬 Agents are long-lived teammates, not one-shot jobs

- New work in an area someone holds → `SendMessage` to **that** agent. It keeps its context, its reasoning, and its file lock.
- A second agent on the same paths = **two writers and a lost fix**.
- **Two or more workers go to the background.** In the foreground the coordinator waits for the slowest, and cannot hear the user meanwhile. Act on each report as it lands.
- **Keep one slot free** for the surprise: a break to fix, a finding nobody owns.
- A mid-run user report (a console trace, a transcript) is *confirmed in production* and outranks read-only findings — route it to the agent that already owns those files.

## 🌊 Work in waves

```
wave 1: explore  ─▶ reports ─▶ wave 2: fix ─▶ reports ─▶ wave 3: assemble
        (read-only,          (each wave re-tasks the next)
         disjoint areas)
```

**Do not plan wave 3 before wave 1 reports** — it will be wrong. Wave 1's findings decide wave 2's slices.

## ✅ Who runs which checks

**An agent checks only its OWN files. Whole-repo green is the coordinator's job — once, at the end, in the background.**

| | Agent (per iteration) | Coordinator (once, at the end) |
|---|---|---|
| lint/format | the formatter/linter, **on the paths it edited** | the repo-wide lint task |
| tests | **its own test files, named explicitly** | the full suite, in the **background** |
| typecheck/compile | project-wide by nature — run it **once, when otherwise done** | covered by the full gate |

- Never N agents running the full suite. That is the single biggest time sink in a parallel run.
- **Concurrency 1, per agent.** No `--parallel`, no raised `--concurrency`, no multi-worker test flag. Five agents each fanning out across the cores oversubscribes the box, and the timeouts that follow read as *real test failures*. Saturating the machine is the coordinator's job, once, at the end.
- **Heavy commands queue for the machine, not just the repo.** Other sessions share the box: every worker check and the final gate go through [one memory ledger and a core cap](multi-agent-ops.md).
- **Read-only agents have their own limit.** They write nothing, so they do not count as writers, but each is a session no ledger sees. Brief them: one command at a time, bounded output, no build, test, typecheck or index run.
- **Working-tree-diffing "changed"/"affected" commands are WRONG inside a hive.** They diff the tree against `origin/main` — and that tree holds *every* agent's uncommitted work. Each "scoped" run expands to nearly the whole repo, N of them run at once, and they contend on one test DB. As of 2026-07 this turned 2-minute checks into 30-minute ones on a real sweep. Use an explicit path-scoped command instead (`check <files>`, `test <file>`).
- **Shared fixtures bite.** One test DB, one port, one build/`target/` dir, one browser profile: concurrent suites `TRUNCATE` under each other and surface as wandering failures naming tables the suite never writes — even a mid-run auth 401. Read any such failure with this in mind *before* believing it, including in your own final gate.
- **The coordinator proves one agent's change against a clean tree, without a worktree.** A local clone, not `git archive`: that one leaves out `export-ignore` files, and a gate that lists files with git sees none.
  ```bash
  # once, from the repo root; the base stays pinned when HEAD moves
  base="$(git rev-parse HEAD)" && dir="$(mktemp -d)" &&
    git clone -q --shared . "$dir" && git -C "$dir" checkout -q --detach "$base"
  # every run: back to the base (ignored build output stays), then the whole change, deletions included.
  # `&&`, not `set -e`: a harness that runs your lines inside `… && …` switches `set -e` off
  ( set -o pipefail
    : "${base:?}" "${dir:?}" &&     # never drop this line: `git -C ""` is the checkout you stand in
    git -C "$dir" reset -q --hard "$base" && git -C "$dir" clean -fdq &&
    git diff --binary "$base" -- src/billing | git -C "$dir" apply --allow-empty &&
    git ls-files -o --exclude-standard -z -- src/billing | tar c --null -T - | tar x -C "$dir" &&
    git -C "$dir" add -A && cd "$dir" && bin/check )
  ```
- **Give each agent its own fixture — it is usually nearly free.** Postgres clones a migrated database via `CREATE DATABASE … TEMPLATE` in milliseconds; Redis-wire stores hand out numbered DBs. Put the per-agent `DATABASE_URL` / port / dir **in the brief**, rather than letting N agents share one and clear it under each other. Cheaper than debugging the wandering failure once.

## 💥 The failure modes, stated as rules

- **Every slice you NAME, you must DISPATCH.** Briefs tell each agent which teammates are live on which paths — so a named-but-unlaunched slice makes agents dutifully defer work to someone who does not exist, and it vanishes. *This really happened:* three briefs referenced an "agent C" that was never spawned; two finished agents left it a combined six items. Keep the roster and the dispatched set as **one list**, and reconcile them **before** reading reports.
- **Reserve an UNOWNED bucket, and expect to fill it mid-run.** The real fix often lands in a file no slice covers — a shared transport, a composition root, another workspace entirely. A homeless finding is the one most likely to be quietly dropped. When a report says "the real fix is outside my set", **assign it immediately**; do not file it.
- **Every agent at every depth: the final message IS the deliverable.** Never end a turn on "waiting for background agents" — a spawned task is not a finished one, and children that finish after the parent's turn ends are orphaned. Delegate → you collect, integrate, then return.
- **Don't re-delegate work that fits one context.** A subagent that spawns its own subagents for a one-context task adds a report layer and a round trip, and gains nothing. Depth is an outcome, not a plan.
- **Look for causal chains across reports.** Agents see their own surface; only you see all of them. One run: a missing tool in a background lane removed the very tool an agent used to *discover a response shape*, so it guessed wrong, and every dashboard tile then failed with a different error a *different* agent was independently investigating. Neither could see it. After the reports land, spend one pass asking **"does A explain B?"** — it changes what you fix and what you can drop.

## 📋 The 9-point agent brief

**Open with the WHY** — what the answer will be used for, which decision it feeds. Without it the agent answers the literal question and its summary drops exactly what you needed.

Then the nine. Omitting any one is how a run goes wrong.

| # | The brief must carry | Failure if omitted |
|---|---|---|
| 1 | Its **exclusive file set** + never edit outside it | Two writers, a lost fix |
| 2 | **Which other agents are live, on which paths** | Collisions get silently resolved instead of reported |
| 3 | Each finding: `file:line` + one-sentence defect + **concrete failure scenario** (inputs → wrong outcome) | Agent re-derives the bug, or fixes the wrong thing |
| 4 | **Permission to DROP findings the code contradicts** | It "fixes" working code to satisfy your brief |
| 5 | **Evidence first, diagnosis second** — symptom, fingerprint, failing input; *then* your hypothesis, explicitly labelled **unverified**, to confirm or kill before building | Confident briefs send agents to the wrong file. In one run 2 of 3 headline hypotheses were falsified, and both were stated too confidently to be cheap to abandon |
| 6 | The **house constraints binding its area** (from `CLAUDE.md`) | Work that fails the gate at merge time |
| 7 | **Tests ship with the code, failure case first** | A "fix" nobody can prove |
| 8 | **Checks narrowed to its own files**; never a repo-wide suite | N full gates, contention, 30-minute loops |
| 9 | **No git operations at all** — no branch, commit, checkout, stash. Work is left uncommitted | Interleaved commits, stolen branches, a shared stash stack |

**Never tell an agent to "ask me" — it has no channel to the user.** A question is a dead end: it blocks or it guesses. Give it exactly two legal moves:

| Move | When | What it does |
|---|---|---|
| **Decide and flag** | Proceeding either way is recoverable | Acts on the most defensible reading, states the assumption in its report, marks the artifact so you can overwrite it |
| **Stop and report** | Proceeding either way would be unsafe or wasted | Returns with the evidence |

Then *you* take the question to the user and re-task the agent with `SendMessage`, which resumes it with full context.

## 🔍 Interrogate the report before accepting it

The agent holds the details; you hold the purpose. A report is a first draft, not a verdict.

- Read it against the WHY. Gap, unsourced claim, hedge → **`SendMessage` a follow-up** to the same agent; it returns to the source with full context.
- Loop until the answer is sufficient. Stop on **non-convergence** — the follow-up returns nothing new — not on a round count. Then decide with what you have, or re-cut the slice.

## 🤜 Expect the hive to contradict you

Briefs built from a research sweep contain claims the code disproves. A good agent reports **"your premise H1 is false, here is the line."** Drop the premise — that is the agent working correctly, not going off-task.

**Findings that survive several agents reading independently are the ones worth shipping.** Distrust the paperwork the same way: check plan docs, status files and architecture docs against the code and `git log` before planning work off them, and state plainly which claims you falsified.

## 🧭 Running many agents: the rules that held

As of 2026-11, from runs of many parallel agents on one product.

| Rule | Fails when |
|---|---|
| **Reach for the existing primitive first** — a queue, a ledger, a wait command, a helper the repo already has | a seat builds a second one beside it; two queues on one box are two budgets |
| **Red-first means you saw it fail.** A test written after the fix proves itself by restoring the old behaviour (or a mutation of the fix) and watching it go red → [TDD](../architecture/testing.md#tdd-where-it-fits) | the test passes on the old code too and proves nothing |
| **A live-test fence is proved red/green locally per build, and graded in production after deploy** — the fence is a check script on the governing issue | the fence is first run by the post-deploy grader, and its first failure is its own typo |
| **One governing issue per change**, and the PR-open gate and the merge gate apply **the same exemption rule** | the two gates disagree about *which* PRs they check: a PR passes at open and is refused at merge |
| **After ~3 review rounds on one doc or feature, stop patching**: merge when every required gate passes, the review verdict included, and no open finding is a correctness or security bug; otherwise shrink or delete the feature and run the gates again | every round answers the last round's nitpicks and adds surface for the next → [review loop](../writing-for-agents/reviewer-agents.md#-the-review-loop-fresh-eyes-every-round) |
| **Report on state changes, not on every poll** — started, red, green, merged, blocked | the log fills with "still running" and the one line that mattered scrolls away |
| **Every agent stops the background work it started before its final report; the coordinator stops agents that finished** | a watcher or wait loop outlives its agent for hours → [hygiene](multi-agent-ops.md#-repo-and-box-hygiene) |

**`grep` in a fence lies in three ways.** The fence greps a live response for a literal:

| Pitfall | Do |
|---|---|
| A literal starting with `-` is read as an option | `grep -qF -e "$lit"` — `-e` marks the pattern, `-F` keeps it literal |
| A multi-line literal under `-F` is a list of **alternatives**: any one line matching passes | compare exact values inside the parser: `jq -e '.status == "merged"' <<< "$body"` (`$(…)` strips trailing newlines, so a shell `=` passes `"merged\n"`), or `diff` against the expected text |
| A regex metacharacter in a "literal" (`.`, `[`, `*`) matches more than it says | `-F` for every literal; a regex only when you mean one |

## 🏗️ One very large PR, ~10 agents

As of 2026-12, from one PR of ~430 files (+30k lines), ~10 agents in one checkout, 8 AI-review rounds and 4 CI compiler/sanitizer legs (lol, a C++23 coding-agent CLI). The rules above held; these are the ones it added.

| Rule | Fails when |
|---|---|
| **A shared brief file the coordinator appends to between rounds** (`tmp/brief.md`: house constraints, then one line per lesson — "GCC 14: no `{:?}`", "no sleep in concurrency tests"); every brief and every `SendMessage` re-task points at it | a lesson lives in one agent's context, and the next round another agent reintroduces the same break |
| **A build break in another agent's files goes to its owner**, through the coordinator; the agent that hit it reports the error line and keeps to its own set | two agents "fix" one break in a file one of them does not own: two writers, and the owner's next edit reverts it |
| **Each agent builds in its own build dir** (`build/<agent>`) **through the machine-wide queue** ([`box-run`](multi-agent-ops.md#-memory-one-ledger-per-machine)) | ten compilers share one object dir and one link step, and a half-written object reads as a compiler bug. One shared compiler cache behind all of them, sized for all: at 5 GiB it was cleaned 7,496 times and hit 63%. List and delete dirs unused for days; leftovers reached 15 GB |
| **Review threads are split by the same globs as the file sets** → [one reply per thread](../writing-for-agents/reviewer-agents.md#-answering-the-reviewer-at-scale-one-reply-per-thread) | an agent answers a thread on a file it does not hold, or nobody does |
| **Expect delayed starts; check in, don't re-spawn.** A queued agent can sit minutes before its first tool call; after a silence longer than its queue wait, `SendMessage` it for a status line | a second agent spawned on the same set: two writers on one file set |
| **Agents run no git; the coordinator commits** once per round, after reading every report → [the 9-point brief](#-the-9-point-agent-brief) | a commit lands half of a round, and `git status` stops meaning "this round's work" |

## 🧾 Report the deferred

A sweep that fixes 40 of 90 findings is a success **only if the other 50 are named**. Never omit the deferred line.

---

**Related:** [orchestration.md](orchestration.md) — the unattended Planner/Worker/Reviewer machine · [multi-agent-ops.md](multi-agent-ops.md) — memory, CPU, cleanup and post-merge checks · [../writing-for-agents/workflow-commands.md](../writing-for-agents/workflow-commands.md) — `/planx` + `/feature`, where this doctrine gets written into the command file · [../writing-for-agents/skills-commands-agents.md](../writing-for-agents/skills-commands-agents.md) — subagent mechanics
