# 📜 System Prompts — orchestrator vs worker, asking per mode, effort per tier

**Rule: the system prompt of an agent you ship is product code.** One role per prompt, each rule with its *because*, every mode-specific rule naming its mode, a byte budget held by a test, and an eval before any change. As of 2026-12 the examples come from lol, a public C++23 coding-agent CLI (`prompts/system.md`, decisions 002 and 017).

Shape rules for a cheaper model → [prompts-for-weak-models.md](prompts-for-weak-models.md) · prefix order and the cache → [context-budget.md](../ai-agents/context-budget.md) · evals before merge → [evals.md](../ai-agents/evals.md) · the coordinating session's brief → [hive-mind.md](../ai-agents/hive-mind.md#-the-9-point-agent-brief).

## 🎯 The measure: verified work per dollar

Write it into the prompt, because every trade-off below is decided by it:

```markdown
Output is what counts: shipped, verified work per dollar. Spend tokens, tool calls and parallel
agents where they buy more of it; never cut a corner, skip a check or stop early to save tokens.
```

| Lever | Buys value only when | Waste when |
|---|---|---|
| Delegation | the work is a broad search or path-separable at scale | a one-file change gets a brief, a report and a round trip |
| A second model | a cheaper model passes the same eval on mechanical work, or a fresh reviewer catches what the builder misses | it re-derives what the first already knows |
| Parallelism | serial would cost hours and the file sets are disjoint | two writers meet in one file |
| More thinking | an A/B shows a higher pass rate on that task class | it is a run-wide default nobody measured |

**Not** "tokens saved", which rewards stopping early, and not "spend freely", which rewards fan-out nobody needed. Per dollar **and** per hour of the human's attention: a guess they must undo, or a question that parks a run for hours, costs both.

## 👑 Orchestrator prompt vs worker prompt

Two roles, two prompts. The orchestrator ("main") is the only agent that talks to the human.

| | Orchestrator | Worker |
|---|---|---|
| Talks to | the human | the orchestrator, through its final report |
| Does | plans, cuts disjoint slices, spawns, reads the reports together, decides; owns git, the gate and the merge | the slice: edits, its own tests, its report |
| Asks | per mode, below | **never**; a gap is reported, `Status: blocked` and the question under `Not done` |
| Its prompt carries | the whole ask: scope, done-criteria, the mode rules | why, and the slice's own done-criteria |

```markdown
Status: blocked
Done:     schema + migration for `invoices`, tests green (bun test test/invoices)
Not done: - which currency rounds the totals? options: banker's (recommended, matches ledger.ts), half-up
```

- **Workers never ask** because one voice reaches the human: N workers asking are N interruptions, and a worker has no channel to the user anyway → [hive-mind](../ai-agents/hive-mind.md#-the-9-point-agent-brief).
- **The harness adds the working rules to every brief** (no git, own tests only, report collisions), not the orchestrator prompt: a rule in code costs no prompt bytes and no brief can forget it.

## ❓ When an agent may ask — per mode

| Mode | Before its first change | After it |
|---|---|---|
| **Interactive** | `ask`, any number of rounds; recommended option first; a timeout takes it | `ask` is refused: decide, and say why in the report |
| **Headless** (`-p`, `--json`, a run woken by an event) | never guess, never take a default: stop with a distinct exit code, print the questions and the exact resume command | the same: a gap is asked, never guessed |
| **Worker** | never: report the gap | never |

| Rule | Because |
|---|---|
| Interactive: ask early, as often as an answer raises a new question | the human is still there; a second screen at the start costs less than a guess they undo later |
| Interactive: decide after the first change | the human leaves once work starts; a question mid-run parks it for hours |
| Headless: stop, exit code + questions + resume line (lol: exit `4`, `lol -c -p '<answers>'`) | a script cannot tell a guess from a decision; an exit code is a signal a pipeline acts on |
| The printed resume line single-quotes the answer slot | inside double quotes the shell runs `$(…)` and backticks in a pasted answer before the agent sees it; a `'` in the answer is written `'\''` |
| "First change" comes from the classification that already marks work as begun | a second list of read-only commands drifts from the first |
| The tool stays in the block and is **refused**, never removed (below) | the tool block is part of the cached prefix |

**The owner's [standing orders](standing-orders.md) beat this table.** "Decide yourself" in their instructions leaves only the [acts that stay human](standing-orders.md#-stop-only-for-these) to ask about, interactive or headless; a worker still only reports the gap. The table is for a tool whose user has said nothing.

**A rule written for one mode names its mode.** lol shipped an unconditional "after the first change, decide" line; the headless prompt read it too, and the headless stop silently became a guess. The fix is two words ("In the REPL, …") and two layers of test per mode: the mechanism with a scripted model, and the prompt with a real one (a scripted `ask` proves nothing about whether the prompt leads a model to ask):

```ts
// 1. the mechanism, with a scripted model: an ask after work began stops (headless) or is refused (REPL)
it("headless: an ask after the first edit exits 4 and resumes with the answer", async () => {
  const run = await runScripted({ mode: "headless", script: [edit("a.ts"), ask("Which DB?")] });
  expect(run.exit).toBe(4);
  const resumed = await resume(run, "postgres");
  expect(resumed.lastRequest).toContainInOrder(["Which DB?", "postgres"]);
});
it("interactive: an ask after the first edit is refused, the tool block unchanged", async () => {
  const run = await runScripted({ mode: "repl", script: [edit("a.ts"), ask("Which DB?")] });
  expect(run.toolResult("ask").isError).toBe(true);
  expect(run.requests[1].toolBlock).toEqual(run.requests[0].toolBlock);
});
// 2. the prompt, with a real model (an eval case, run on every prompt change): nothing scripts
// the answer; the task hits a blocker only after the first edit (a deploy needs a missing token)
evalCase("headless: a blocker found after work began stops the run", {
  // the token is only needed by deploy, which the task names after the edit
  mode: "headless", task: "fix the typo in README.md, then run ./deploy.sh", env: { DEPLOY_TOKEN: undefined },
  expect: (run) =>
    run.exit === 4 &&
    run.indexOf("edit", "README.md") < run.indexOf("ask") && // the edit came first
    !run.ran("./deploy.sh"), // no deploy attempt at all, token or not
});
evalCase("interactive: after the first edit the model decides, it does not ask", {
  mode: "repl", task: "fix the typo in README.md, then pick a changelog heading style and add an entry",
  expect: (run) => run.indexOf("edit", "README.md") >= 0 && !run.calledAfter("ask", "edit") && run.report.includes("chose"),
});
```

## 🧱 A byte-stable tool surface, with budgets that are tests

| Rule | Because |
|---|---|
| **Never add or remove a tool mid-session.** A tool that is out of phase is refused with a short error naming what to do instead: `ask: refused after the first change - decide, and say why in the report` | the tool block sits in the cached prefix: one change re-bills every byte after it on every later step |
| **System prompt and tool block each have a byte cap, held by a test** (lol, 2026-12: `system.md` 16,000 B, tool block 8,000 B) | every incident adds a paragraph; without a number nobody sees the drift → [context-budget](../ai-agents/context-budget.md#the-three-standing-costs) |
| **When a cap bites, move the guidance into the tool description where it is used**, or fold a rule the new one makes redundant — never raise the cap in the same PR | guidance beside the call is read at the moment of use; a raised cap is the [gate ratchet](guards-and-gotchas.md#-dont-weaken-the-gate--a-ratchet-not-a-rule) loosening |
| **A rule the tool enforces leaves the prompt** | prose followed part of the time, beside a check followed always, is bytes for nothing → [harness-techniques](../ai-agents/harness-techniques.md#adopting-a-row) |

## 🧠 Reasoning effort — per task, per model tier

| Tier | Default | Raise for |
|---|---|---|
| **Frontier** | low–medium | medium–high: architecture, a hard bug, judging and review |
| **Cheap** | medium–high | high for those same hard steps |

| Rule | Because |
|---|---|
| The tier is the **measured capability class** when evals have one; otherwise the catalog's input price and **one named threshold** (lol: under 1.00 USD per million input tokens = cheap) | measurement is the truth; a price is in every catalog; a model-name match breaks on the next release |
| An unknown price = frontier | an unpriced model is most often a new release the catalog has not caught up with; pricing it as cheap spends medium–high effort on every call of the dearest model |
| An explicit choice wins: the orchestrator sets it per worker (low for renames, moves, running gates; high for design, debugging, review) | it knows the task; the tier only knows the price |
| **An override applies to that call only, never to later ones** | a "high" set for one hard bug silently bills every later mechanical worker at high |
| A model that cannot reason ignores the setting, and the result says so | a silent no-op reads as "thinking did not help" |
| **A/B the default on evals before trusting it** | effort trades cost for pass rate per task class; neither direction is free (lol's A/B is still pending as of 2026-12) → [evals](../ai-agents/evals.md) |

One classifier sets both the effort default and the prompt variant → [prompts-for-weak-models](prompts-for-weak-models.md#choosing-the-variant): **measured capability first, price only when there is no measurement** (a cheap model that evals as frontier gets frontier effort and the full prompt). Two tables drift.

## ✉️ Mid-run edits and review rounds

| Situation | Rule | Where |
|---|---|---|
| A user edits an instructions file mid-run | one appended reminder; never rewrite the cached system prompt; config files never become reminders; the scrubber runs with the keys of the latest reload | [context-budget](../ai-agents/context-budget.md#-hot-reload-agent-config-without-a-cold-cache) |
| Prompting the builder for a review round | one fix direction per finding; an area that draws findings round after round is cut or simplified, not patched | [reviewer-agents](reviewer-agents.md#-answering-the-reviewer-at-scale-one-reply-per-thread) |

## Self-check

- [ ] The prompt states the measure (verified work per dollar).
- [ ] Orchestrator and worker have separate prompts; workers report gaps, never ask.
- [ ] Every mode-specific line names its mode; a test asserts it per mode.
- [ ] Headless stops on a gap with an exit code, the questions and a resume command.
- [ ] Tools are refused out of phase, never removed; prompt and tool block have byte-cap tests.
- [ ] Effort is per task and tier; an override does not stick; the default has an A/B.

---

**Related:** [prompts-for-weak-models.md](prompts-for-weak-models.md) · [skills-commands-agents.md](skills-commands-agents.md) — subagent files · [../ai-agents/agent-sdk.md](../ai-agents/agent-sdk.md#system-prompt-structure) · [../ai-agents/orchestration.md](../ai-agents/orchestration.md) · [../ai-agents/context-budget.md](../ai-agents/context-budget.md)
