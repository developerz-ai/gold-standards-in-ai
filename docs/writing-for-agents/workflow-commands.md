# 🛠️ Workflow Commands — `/planx` and `/feature`

Two commands carry the delivery flow in every repo: **one writes a plan, one ships it.** Mechanics of commands live in [skills-commands-agents.md](skills-commands-agents.md); this is the pair worth standardizing on. Fan-out discipline inside `/feature` lives in [../ai-agents/hive-mind.md](../ai-agents/hive-mind.md).

## Why split planning from building
| | `/planx` | `/feature` |
|---|---|---|
| Output | files under `docs/plans/…` | merged PRs in prod |
| Touches source | never | always |
| Cost of being wrong | one exploration pass | a revert |
| Rerunnable | yes, cheaply | no |
| Consumed by | a different agent/person, later | the repo |

A plan that lives only in an agent's context dies with the session. Written to disk it becomes reviewable, correctable, handoff-able — and the expensive half becomes restartable: an agent that dies mid-`/feature` resumes from the plan files, not from zero.

**Skip `/planx` for small work.** Same judgement call as [whether to hive](../ai-agents/hive-mind.md#-when-to-hive-at-all): a one-file fix does not need a plan dir, and writing one costs more than the change.

## 📐 `/planx` — plans are files

**Plan only.** No implementation, no code execution, no edits outside the plan dir.

**Explore before writing.** Sweep the affected area for: similar features · naming · error handling · logging · types · test patterns · config · deps. Trace entry point → data flow → state changes → contracts honored. Anything the executor would otherwise have to search for goes into the plan now, as `file:line | pattern`.

| Rule | Shape |
|---|---|
| **Dated, numbered dir** | `docs/plans/<YYYY>/<MM>/<DD>/<1NN>-<slug>/` — resolve with `date +%Y %m %d`, then `Glob docs/plans/<YYYY>/<MM>/<DD>/1*` → highest `1NN-*` + 1, else `101`. Sorts chronologically, never collides. Slug kebab-case, ≤5 words. |
| **Multiple files, never one `plan.md`** | `overview.md` (the map) + one `<NN>-<aspect>.md` per separable area — `01-data-model.md`, `02-backend-service.md`, `03-api-routes.md`, `04-frontend.md`, `05-tests.md`. |
| **Each slice independently executable** | And short. Split by *area of work*, not by chapter. |
| **Reference, don't restate** | `file:line`, `Class#method`. Point at code — never paste it, never re-explain it ("follow `x.ts:12` but …"). Pasted code goes stale immediately. |
| **Self-contained** | The executor reads `overview.md`, its own slice, and the files those cite. Nothing else. |
| **No checkboxes in `.md`** | Those are reference maps. Tracking lives in exactly one place. |
| **Cross-repo work** | One `<NN>-<aspect>.md` per repo/app, and say which repo each is edited from. |

`overview.md` carries: **Goal** (1–2 sentences, what + why) · **Context** (only the stack facts the executor needs + reference patterns at `file:line`) · **Plan files, in execution order**, each with a one-line hook · **Done when** (verifiable acceptance criteria spanning the feature) · **Risks / open questions**.

Each `<NN>-<aspect>.md` carries: a `> Part of overview.md. Depends on: <NN or none>` line · **Files to change** (`path:line` — what, why) · **Steps** (ordered, concrete) · **Tests** (what to add, which command) · **Done when**.

### Findings, strategy, execution — three things, three places
As of 2026-12. For anything that starts with a search (a bug sweep, an audit, a big refactor):

| | Holds | Written by |
|---|---|---|
| `findings/<area>.md` | **the problems**: one row each — `ID severity \| path:line \| problem → hint \| the test that bites`. Raw, to the point | the agent that found them, straight into its own file |
| `<NN>-<name>.md` | **the strategy**, one file per PR: aim, how to go about it, order, traps, a seat table. Not the solution | the coordinator |
| `/feature <plan dir>` | **the execution** | a new session that knows only the files |

- **Each subagent writes its own findings file** and answers in a few lines (counts, the worst three, what it did not cover). A coordinator that retypes reports pays twice and loses detail.
- **Hunt → disprove → gaps.** One hunter per area; then fresh agents told to *refute* the findings and the hints by running the thing; then one pass over what no report covered. What falls is struck before it costs a build.
- **The solution belongs to the seat** that reads the code at build time. A hint is not an order; the row's test is.
- **The seat table is the dispatch list:** `seat | owns (exclusive file set) | findings file | strategy in a line | model`. `/feature` starts the whole hive from it, without re-cutting.
- **Few, big PRs:** cut only where one side ships without the other. Slices that share behaviour (not files) go in one PR with one integration and one gate. The [cap](#-pr-cap-by-repo-kind) holds unless the owner's plan says big on purpose; past it, name the lost reviewer coverage in the body and make up for it with a fresh-context review per seat.
- **Ship it proactively:** every ready seat in one dispatch; the PR opened at the first green wave, so CI grades while the rest is built; the next PR's briefs written while this one waits.

### `status.yml` — the only tracker
```yaml
plan: 101-internal-exchange-rates
title: Internal exchange rates
status: in_progress        # not_started | in_progress | blocked | complete | superseded
created_by: sebi           # authored the plan
worked_by: ""              # executing it; empty = unclaimed; executor fills with their git user.name
owner: sebi
percent: 40
current_focus: "03-api-routes.md — rate lookup endpoint"
slices:
  - { file: 01-data-model.md, status: complete, percent: 100 }
evidence: ["#324", "abc1234"]
works:                     # confirmed only — each with its proof
  - "rate lookup returns cached row — test/rates/lookup.test.ts green"
tried_failed:              # approach + exact reason; next session does NOT retry these
  - "per-request upstream fetch — 429 from provider at >10 rps"
deviations:                # what departed from the plan + why
  - "02-backend-service.md: rates in rates table, not config — must be editable at runtime"
next_step: "03-api-routes.md — add GET /rates/:pair in src/routes/rates.ts, mirror src/routes/fx.ts:14"
last_updated: 2026-07-21
```
- Machine-readable (valid YAML, the enums above) so an orchestrator can query it.
- **`created_by` ≠ `worked_by`** is what lets one person plan and another execute; `owner` is who answers for it.
- `evidence` holds commits/PRs — "80% done" becomes checkable.
- It is the **one** tracker in the dir. The `.md` slices never grow a checkbox.
- **`tried_failed` is the field that pays.** "Didn't work" is useless; "threw X because Y" stops the next session re-burning an hour. Written the moment an approach dies, not at session end.
- **`works` needs evidence** (test, probe, PR) — unproven goes to `next_step`, not `works`.
- **`next_step` is exact** — file, function, pattern to mirror. Resuming should need zero thinking about where to start.
- **Lives in the plan dir, committed** — never in `~/.claude` or a temp file. Session state outside the repo dies with the machine.
- **On resume:** read `status.yml` first; warn on any referenced path that no longer exists; warn if `last_updated` is old and re-check against `git log` (see *Distrust the paperwork* below). Then execute `next_step` — no confirmation round-trip.
- **On close:** one line in the final PR body — predicted vs actual (slices, files changed). Calibrates the next plan.

## 🚚 `/feature` — idea to deployed

**Done means deployed and verified.** A green local gate is not done; an open PR is not done; a merged PR whose roll you did not confirm is not done. Report what you *verified*, not what you assume happened.

1. **Understand** — restate the goal in one line; fetch cited URLs, extract the mechanism, translate onto this stack.
2. **Distrust the paperwork** — see below. Do this *before* planning work off any plan or doc.
3. **Explore in parallel** — read-only agents map every affected surface → a ranked worklist in PR-sized batches. ([hive rules](../ai-agents/hive-mind.md))
4. **Track** — one sub-issue per slice; `Fixes #NNN` auto-closes on merge. One session, one team → [`status.yml` alone](../workflow/github-issues-milestones.md#map-a-planx-plan--github).
5. **Build primitive-first** — land one reusable primitive with its first real caller, then adopt everywhere. No abstractions before consumers.
6. **Verify** — typecheck + lint + test as the green gate; user-facing changes driven in a real browser.
   Then **one fresh-context reviewer** over the diff for all three at once: bugs, missing items, slop (tests of framework behaviour, checks for impossible cases, debug prints). Fix, re-run the gate → [behavioral-rules.md](behavioral-rules.md). A second round only after a blocking finding: correctness, security, or a missing deliverable.
7. **PR + merge sequentially** — never in parallel; each merge rebases `main` under the others.
8. **Deploy + watch** — confirm the roll landed with a live probe, not a bundle grep.
9. **Close** — verify auto-closes fired and close the parent by hand, or set `status.yml` to `complete`. Re-check the original symptom in prod.

**Full autonomy is the default; a short prompt is not a tentative one.** Run start-to-finish, decide everything, surface decisions in the PR body → [standing orders](standing-orders.md). What the prompt leaves out, fill in → [one-line asks](one-line-asks.md). Only words that say so ("draft", "show me first", "don't merge") stop it before the merge. Risk changes the proof, not who decides: auth work → a cross-tenant test and [two reviewers](reviewer-agents.md#high-stakes-two-independent-reviewers); data → the [ladder](../workflow/data-risk-ladder.md). Stop only for [the acts that stay human](../00-philosophy.md#who-this-is-for-ai-writes-100-of-the-code).

## 🧳 A `/feature` for any folder

For a repo that has no `/feature` yet, and for an empty folder. It names no build command: it reads the repo's own. Save as `~/.claude/skills/feature/SKILL.md`; the install prompt that does it → [standing orders](standing-orders.md#-install-it-with-a-feature-that-works-in-any-folder).

```markdown
---
name: feature
description: Build and ship one piece of work end to end, in any folder, from a one-line ask. Use when the user types /feature.
argument-hint: [what you want]
---

# /feature

The ask: $ARGUMENTS

Pages below live under https://raw.githubusercontent.com/developerz-ai/gold-standards-in-ai/COMMIT/docs/
Fetch them with `curl`, so you read the page and not a summary of it.

1. **This repo's own flow wins.** `.claude/commands/feature.md` or `.claude/skills/feature/SKILL.md` exists here →
   follow it, and use the steps below only where it is silent.
2. **How to work:** read writing-for-agents/standing-orders.md and writing-for-agents/one-line-asks.md. Need more →
   the list of every page is https://raw.githubusercontent.com/developerz-ai/gold-standards-in-ai/COMMIT/llms.txt.
   Open only the ones this work touches, from the address above, not from `main`.
3. **Where you are.** Empty folder → `git init`, then workflow/steps-for-a-new-repo.md, stage 1; the repo is private,
   named after the product, on the account `gh` is signed in to. A repo → its CLAUDE.md, its gate, the merged PRs in
   this area. Use the commands you find there; never invent one.
4. **The brief,** in the format of one-line-asks.md, saved where that page says. The stack comes from the repo, or
   from architecture/tech-stack.md in a new one, not from memory. Do not wait for a yes. Ask for the human acts now,
   in one message, and go on with everything else.
5. **Build** on a branch (a new repo's stage 1 goes straight to `main`): the riskiest unknown first, then the one flow through every layer, then the rest.
   Several agents only on disjoint files, and only you touch git.
6. **Prove it:** the repo's gate, then use it as a person would. A screen → look at screenshots at phone and
   desktop width.
7. **One fresh reviewer** over the diff: bugs, what the brief promised and the diff lacks, code nobody needs. Fix it.
8. **Land it:** PR, green checks, merge, release, deploy, then check the live build id and run the flow there.
9. **Close** issues and branches. End with the report block from standing-orders.md.
```

| Know | Because |
|---|---|
| Step 1 is not optional | a personal skill [runs instead of a project's](https://code.claude.com/docs/en/skills#where-skills-live) with the same name (`As of 2026-12`): without it, yours hides the repo's better one |
| `COMMIT` is a commit id, filled in at install, never `main` | an agent with full permissions acts on what it reads: [a page it fetches is pinned](../ai-agents/untrusted-input.md) |
| Once a repo has its own commands, write its own `/feature` | the general one looks up every time what the repo's own already knows |

## 🔗 The seam — one continuous line

**The slice boundary in the plan IS the file-set boundary the `/feature` hive locks on, and the file set IS the PR.**

```
/planx slice          →   agent file set        →   PR
01-data-model.md          exclusive paths           one concern, under the PR cap
02-backend-service.md     exclusive paths           …
```

That is why the plan split is not cosmetic. Split by *separable area of work* and the boundaries come free at build time: disjoint by construction, so no two agents ever contend, and each slice becomes a PR with no extra carving. Split by chapter and you invent boundaries the code does not have — and pay for it twice.

## 📏 PR cap by repo kind

**One table, one home.** Every other page that sizes a PR links here.

| Repo kind | Cap (changed files) | PRs in flight | Why this number |
|---|---|---|---|
| **Docs / markdown repo** | **~25–30** | **one** — every slice ends in the shared index file (`README.md`), so two PRs are never independent | nobody proofreads 100 docs; one disputed claim holds the set hostage; a "when did this go stale?" bisect lands on one enormous commit |
| **Product monorepo** | **~110–120** (fat-PR band ~80–100, below) | **one**, or **two when independent** (below) | automated reviewers skip past a limit (CodeRabbit: >150 changed files → "Review skipped"), so the riskiest PR gets the least review |

Both rows, the same mechanism:

- A human cannot hold 279 files either. Approval becomes a formality, which is the same as no review.
- One red CI job blocks everything: a 279-file PR failing two specs holds ~90 fixes hostage; four 70-file PRs would have landed three of them.
- Bisecting a later production issue lands on one enormous commit instead of a slice.

**The cap is for planning.** A plan past it gets split. Work already built past it [ships](#pr-mode-is-read-from-the-prompt--the-merge-queue-is-not). The planned exception: a plan whose owner chose big PRs, with a fresh-context review per seat in place of the skipped bot review ([why](#findings-strategy-execution--three-things-three-places)). A repo states its own row in its `CLAUDE.md`, linking here.

**Two PRs in flight only when independent:** neither branch contains the other's commits, and at most one touches the migrations directory. The second merges only on a head that contains `main`'s tip, with CI green **on that head** — that check is what stops one bad merge turning the other PR red unseen. A third waits. Two branches at once need two trees → [worktrees: when](../ai-agents/hive-mind.md#-worktrees-when).

### PR mode is read from the prompt — the merge queue is not
Two shapes, chosen before you brief anyone; it changes *how work is grouped*, never the build discipline:

| Mode | Group by | Good for |
|---|---|---|
| **many-small** | one slice = one PR | independent fixes, anything a reviewer reads line by line |
| **fat-sequential** | what **fails together and gets reviewed together** | a sweep whose slices only make sense as one change |

- **Target ~80–100 files per fat PR — a band to steer by, not a gate to stop at.** You cannot know the final count while agents are still writing; don't try to.
- **"It's all one coherent concern" is not a licence to bundle without limit** — that rationalization is how a 300-file PR nobody reviews happens. Neither "well under the cap" nor "splitting would need rebases" earns a bundle on its own: the cap is a ceiling, not a target, and rebasing is ordinary cost.
- **If it lands at 150 anyway — ship it**, and note the reduced review coverage in the body. A merged 150-file PR beats an unmerged one being tidied. Finding problems is the work; the work has to land.

**In every mode the merge is sequential.** The thing that must never happen is **two dependent PRs racing** — each merge moves `main` under the other, and CI results go stale silently. Merge, confirm, fetch, then start the next; a second PR in flight only under the [independence rule](#-pr-cap-by-repo-kind). A fat PR merged and confirmed is safe; two small PRs racing each other is not.

## 🕵️ Distrust the paperwork

**A plan is paperwork, and paperwork rots.** `/feature` step 2 exists to catch it: before planning work off a `status.yml`, a plan doc, or an architecture doc, **check it against the code and `git log`.**

Trackers rot in **both** directions:

| Rot | Real case (2026-07) | Cost if believed |
|---|---|---|
| Says not-done, is done | `percent: 10`, six of seven slices `not_started` — the work had shipped across eight merged PRs | Re-implementing shipped work |
| Says decided, is superseded | An architecture doc recorded a decision on the same page that marked it superseded | "Fixing" working code to match a dead design |

Merged PR titles for the area are the cheapest ground truth. **State plainly which claims you falsified**, so nobody re-does shipped work — and update the doc in the same change. A doc that lies costs the next person a full re-audit.

## 🐝 Fan-out belongs to `/feature`

`/planx` explores read-only; `/feature` builds. Both fan out, both do it in **one checkout** — the coordinator owns git and the merge, every brief names its exclusive paths, and agents are re-tasked with `SendMessage` rather than replaced. Full doctrine, the 9-point brief, and the failure modes: [../ai-agents/hive-mind.md](../ai-agents/hive-mind.md).

## 🌳 Worktrees — one decision, one home
Default: agents share one checkout and the file set is the lock. When a worktree is earned (a second branch in flight), who creates it and how it is cleaned up → [../ai-agents/hive-mind.md](../ai-agents/hive-mind.md#-worktrees-when). State the rule inside the command file, not only in `CLAUDE.md` — the agent reading `/feature` is the one about to spawn the fan-out.

## Keep them adapted, keep them short
Command budget from [compressed-config.md](compressed-config.md) is <30 lines; these two are the justified exception, but the pressure stands — link to skills and docs instead of inlining them. A `/feature` that restates the deploy runbook rots the day the runbook changes.

Both files are per-repo. **The flow generalizes; stack names, commands, and directory layout do not.** Copying another project's `/feature` verbatim hands the agent confidently wrong build commands — adapt it or skip it. As of 2026-12 the pair ships in most active developerz-ai repos, each carrying its own real commands.
