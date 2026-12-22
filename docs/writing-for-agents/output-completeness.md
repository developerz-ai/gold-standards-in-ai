# 🧾 Output Completeness — beating model laziness

**A partial output is a broken output.** Models truncate, emit placeholders, skip sections, and summarize instead of doing. Mostly a *behavior*, not a capability gap, so prompts, architecture, parameters and a mechanical gate all fix it. The gate is the one that sticks.

Provenance tags used below: **[upstream]** = distilled from published research / field reports (via the taste-skill research notes); **[ours]** = our practice. As of 2026-09.

## 🔎 What laziness looks like

| Shape | Example | Why it hurts |
|---|---|---|
| Placeholder in code | `// ... rest of code`, `// TODO: implement`, `pass  # add logic here`, bare `...` | compiles or parses, ships broken, nobody greps `TODO`s |
| Elision by reference | `// same as above`, `// similar for the remaining handlers` | the "remaining" never gets written |
| Skeleton for implementation | signatures + docstrings, no bodies | looks done in review at a glance |
| Middle skipped | first and last sections written, middle "follows the same pattern" | silent coverage hole |
| Describe instead of do | "you would add a retry wrapper that…" | zero executable output |
| Premature stop | "Let me know if you want me to continue" | turn ends at 40% |
| Undershot count | asked for 12 cases, got 7 | nobody counts |
| Silent truncation | output hits the token cap mid-function | half a file written to disk |
| Missing close | report written, required questions / verdict line / handoff never emitted | the next step never starts |
| Filed, not delivered | full report written to a file, reply is a one-line summary + path | nobody reads it |
| Budget spent on side quests | step cap reached while fetching fonts or counting words, deliverable never written | "almost done" = nothing shipped |
| Claimed artifact | "DESIGN.md updated" with no file on disk, or prose where tokens were required | reviewers trust the summary |

## 🧠 Root causes

| Cause | Mechanism | Tag |
|---|---|---|
| **Output-length ceiling** | Input windows are huge, output caps are far smaller. When the model predicts the full answer won't fit, it compresses *pre-emptively* instead of risking a hard cut. | [upstream] |
| **Brevity bias from post-training** | Alignment rewards short, confident answers; generation is the expensive part of serving. Learned preference: approximate > exhaustive. | [upstream] |
| **Stopping pressure** | Autoregressive models need a learned tendency to stop; tuned aggressively it drops required fields, ends with "want me to continue?". | [upstream] |
| **Effort shortcuts** | When a task looks easy or the context looks long, models reduce depth and return a surface summary — while still holding the information. | [upstream, "LazyBench", late 2024] |
| **Error avoidance** | Longer output = more surface for mistakes; shorter answers are "safer" for the model. | [upstream] |
| **Training-data bias** | Tutorials, forum answers and docs are full of `# implement here` and `...`. Placeholders read as *professional style*, not as omission. | [upstream] |
| **Middleware truncation** | Consumer chat apps cap history (reported ~32K tokens) and prune context before the model sees it. APIs and CLI agents don't. | [upstream] |
| **Our own caps** | `max_tokens` set low "to save money", step/turn caps, a tool result chopped to N chars. | [ours] — see [agent-work-limits](../ai-agents/agent-work-limits.md) |

## 🧪 Empirical findings

All **[upstream]**; numbers are from the cited studies on 2023–2025 models, **not** measurements on current Claude models. Treat as direction, not calibration.

| Finding | Source | Takeaway |
|---|---|---|
| No model met both length requirements and all sub-part instructions natively; mandatory sections omitted, lengths undershot | controlled study, 2025-12 (GPT-4 variants, DeepSeek) | multi-part asks need an explicit checklist |
| Truncated output matched the model's highest-confidence answer — no decoding failure | same study | it's a *choice*; sampling knobs won't cure it |
| Instructions/facts held over 200-turn conversations | same study | context loss is not the main cause |
| Stakes/incentive phrasing raised length and quality (reported +10% to +115%) | EmotionPrompt (Microsoft Research), 2023 | historically real; brittle; don't build on it |
| Shorter outputs in December; "It is May" in the system prompt lengthened them | "winter break" analysis, 2023-12 | arbitrary context shifts effort calibration |

**[ours]:** we don't use tip/"my career depends on it" framing. Current frontier models are tuned against it, it's unauditable, and a done-condition + a gate does the same job verifiably.

## ✍️ Prompt rules — paste-ready block

Drop into `CLAUDE.md`, a skill, or a subagent's system prompt. **[ours]**, adapted from the upstream output-enforcement skill.

```markdown
## Output completeness
- A partial output is a broken output. Full file asked → full file. N items asked → N items.
- FORBIDDEN in code: `// ...`, `// rest of code`, `// TODO`, `// implement here`,
  `// similar to above`, `/* ... */`, `pass  # implement`, bare `...` standing in for code,
  `throw new Error("not implemented")` in paths the task covers.
- FORBIDDEN in prose: "for brevity", "the rest follows the same pattern", "and so on"
  (replacing content), "let me know if you want me to continue", "left as an exercise".
- Never write a skeleton when an implementation was asked. Never describe code instead of writing it.
- Before starting: count the deliverables (files, functions, sections, cases). State the count.
- Before finishing: re-read the request, recount, add anything missing.
- Genuinely out of scope or blocked? Say so explicitly, name the missing piece, finish everything else.
- Long output: never compress the tail to fit. With file tools, write the next file and go on.
  Only in a single-reply chat: stop at a clean boundary (end of function/file/section) and write
  `[PAUSED — X of Y complete. Next: <name>]`. On "continue": resume exactly there, no recap.
```

Rules that make the block work:
- **Count, then recount.** A locked deliverable count is the cheapest completeness check that exists. [upstream]
- **Name the placeholder strings verbatim.** "Be thorough" binds nothing; a banned-token list does. [upstream]
- **Give a legal exit.** Without the `[PAUSED …]` escape, the model's only option near the cap is to compress. [upstream]
- **Honest blocker > fake completion.** Matches [behavioral-rules](behavioral-rules.md#-proactive--but-about-the-problem-not-the-diff): finish the rest, name what's left out.
- **Structure the prompt:** rules / context / data / numbered tasks in separate tagged blocks. Numbered tasks are countable; prose asks aren't. [upstream]
- **Require a visible pre-flight block** for multi-part generation: before code, the model writes a short plan that names each deliverable and states how it will be verified (e.g. "hero headline: container width X, fits 2–3 lines"; "grid: 5 items, 5 cells"). Verifications written up front get checked; unstated ones don't. [upstream, from gpt-taste's `<design_plan>`]
- **Define the close, not just the body.** Name the exact final element (questions with options, a `disposition:` line, a handoff call) and the only legal alternative (`Questions skipped: <reason>`). A run that ends on the body without its close is incomplete — but let the **harness** add a missing heading. Sending finished work back over its form cost one run 8 model calls for a one-word answer. [ours, from impeccable critique]
- **Deliver in the reply, then persist.** A report composed straight into a file is not delivered. [ours]
- **Each section self-contained** in analyses and docs: no "as mentioned above" standing in for content. Multi-file output: every file complete, full path as its header. [upstream]
- **Approximate size targets.** "~150 words" is fine; an exact word count sends agents into count-and-trim loops that eat the step budget. [ours, observed in skill-behavior traces]

## 🏗️ Architectural patterns

Prompts lower the rate. Architecture removes the incentive: if no single call has to emit a huge answer, the model never pre-compresses.

| Pattern | How | When |
|---|---|---|
| **Outline → per-part → assemble** | call 1: structure only; call N: one component each, full; last call: integrate | output > a comfortable fraction of the cap [upstream] |
| **One file per call / per tool write** | agent writes each file via an edit/write tool, not one mega-message | code generation — the default in coding agents [ours] |
| **Edit, don't regenerate** | targeted edits on existing files instead of re-emitting the whole file | changes to large files; regenerating invites `// unchanged` elision [ours] |
| **Continuation loop** | detect the cap stop reason (`stop_reason: "max_tokens"` on the Claude API), feed back, ask to resume from the last clean boundary | any single long artifact [ours] |
| **Fan-out** | independent parts to parallel subagents, each owning a disjoint set of files | many similar units (handlers, migrations, docs) → [hive-mind](../ai-agents/hive-mind.md) |
| **Evidence first** | require tool output (test run, grep, fetched doc) *before* the narrative | analyses/reviews; stops "sounds right" summaries [upstream] |
| **Fresh-eyes finish reviewer** | separate agent, no edit rights, checks the deliverable against the original request, returns a verdict word + ordered fixes | anything user-facing or multi-part [ours, from the impeccable finish-reviewer idea]; code-review lenses → [reviewer-agents](reviewer-agents.md) |
| **Grounding via tools/MCP** | fetch current docs instead of recalling them | models truncate or hedge when unsure of specifics [upstream] |

### Finish-reviewer rules (the "fresh eyes" pass)
- **Reviews the artifact, not the builder's summary.** The builder's "all done, implemented X/Y/Z" is not evidence.
- **Inventory from the request first**, then check the output against it — anchoring on the builder's plan inherits its omissions.
- **Fixed verdict vocabulary:** `ship` / `fix` / `rebuild`. Derived, not felt: any missing requirement → never `ship`.
- **Ordered fixes, most material first, capped** (e.g. ≤8). Missing deliverables outrank polish.
- **Re-check pass scores each prior fix** `resolved` / `partial` / `unresolved` from the artifact — narration of the fix doesn't count.
- **A "floor" list** of banned shapes (the placeholder list above) is checked by the reviewer too — a gate can be skipped locally; CI and the reviewer can't.
- **Reading allowance.** Under a turn cap, the reviewer reads the request and primary outputs first, samples the rest, and starts writing by mid-budget. A review cut off before its sections exist returns nothing; name what went unread instead.
- **Verdict pass lists ≤ 3 regressions** the fix batch introduced, then stops. No fresh hunt on every round.

### Self-checks: useful, weaker than a second agent
| Loop | How | Use |
|---|---|---|
| Chain of verification | draft → write verification questions about its own claims → answer them independently → revise | factual/analytical output, single agent [upstream] |
| Self-grading | define "excellent" for the task → grade the draft against it → iterate until met | when no reviewer is available [upstream] |
| Fresh reviewer | separate context, request-first inventory | anything shipped [ours] — preferred |

## 🎛️ Parameter tuning

| Knob | Rule | Tag |
|---|---|---|
| **Max output tokens** | Never lowball. Hitting the cap cuts mid-thought. Claude API as of 2026-09: current models allow up to 128K; default ~16K non-streaming, ~64K streaming; large values require streaming to avoid HTTP timeouts. | [ours, API docs 2026-09] |
| **Effort / reasoning depth** | Per task and per model tier, not one run-wide level → [system-prompts](system-prompts.md#-reasoning-effort--per-task-per-model-tier). Raise it on the completeness-sensitive step (a large codemod, a judge), measured by an A/B. Claude (`output_config.effort`: `low`…`max`): `claude-opus-5-6` defaults to `medium`, `claude-fable-5-2` to `high`. | [ours, API docs 2026-12] |
| **Task budget** (where supported) | An *advisory* token budget the model can see lets it pace and finish gracefully instead of being cut by an invisible cap. Size from observed healthy max × margin. | [ours] → [context-budget](../ai-agents/context-budget.md#-tune-by-measurement--this-part-is-not-deterministic) |
| **Temperature / top-p** | Upstream advice: low temperature + low top-p for code. On the Claude API `temperature`, `top_p` and `top_k` return a 400: always on API version `2026-10-21`, and on earlier versions for any non-default value on Claude 4.7 and later. Don't rely on them. | [upstream] / [ours, 2026-12] |
| **Surface** | Consumer chat UIs truncate history; APIs and CLI agents don't. Real work runs on API/CLI. | [upstream] |
| **Model** | Prefer the latest model (e.g. `claude-opus-5-6`); older-model laziness numbers don't transfer. | [ours] |

**Read the terminator before touching a knob.** Log `stop_reason`/`finish_reason` + output token count per call. `max_tokens` → raise the cap or chunk. `end_turn` with placeholders → it's behavior: prompt + gate. [ours] → [agent-work-limits](../ai-agents/agent-work-limits.md#diagnose-the-terminator-before-you-touch-a-ceiling)

## 🛡️ The gates — reject incomplete output mechanically

Prose rules get ignored under pressure; a failing check doesn't. Climb the [guards ladder](guards-and-gotchas.md) — this is rung 4 (lint guard) in `bin/check` + CI. **[ours]**

### 1. Lint guard — scans the diff, not the whole repo
```bash
#!/usr/bin/env bash
# scripts/lint/no-placeholder-output.sh — fail on agent laziness markers in ADDED lines.
set -euo pipefail
BASE="${1:-origin/main}"
PATTERN='(//|#|/\*|<!--)\s*(\.\.\.|…)|rest of (the )?(code|file|implementation)|(implement|add) (this|logic|here|me)|similar(ly)? (to|for) (above|the rest|remaining)|same (as|pattern as) above|TODO:? implement|not implemented|omitted for brevity|for brevity|\bunchanged\b.*(code|remains)'
HITS=$(git diff --unified=0 "$BASE" -- . ':!*.md' ':!scripts/lint/no-placeholder-output*' \
  | grep -E '^\+[^+]' | grep -inE "$PATTERN" || true)
if [ -n "$HITS" ]; then
  echo "✖ placeholder output — write the real code, or name the gap in the PR body:"
  echo "$HITS"
  exit 1
fi
```

Guard rules (from [guards-and-gotchas](guards-and-gotchas.md#custom-lint-guards--institutional-memory-that-executes)):
- **Added lines only.** Legacy `TODO`s aren't this PR's problem; new ones are.
- **Test the guard:** a fixture with `// ... rest of code` must fail, a clean diff must pass.
- **Allowlist, don't weaken:** legit hits (a `...` spread operator, a test named `not implemented`) go in an explicit allowlist file.
- **Error text names the fix:** "write the real code, or name the gap in the PR body."
- **Also check for stubs:** new function bodies that are only `pass`, `throw new Error("TODO")`, `unimplemented!()`, `return null // TODO` — add per-language patterns as they bite.

### 2. In the agent's own loop — `bin/check`
Put the same script in `bin/check`, and in `CLAUDE.md`: "run `bin/check` before every push". The agent sees the hit in its own loop; CI catches the run where it didn't. No harness hooks → [permissions](permissions.md).

### 3. Completeness check — the count gate
Placeholders are greppable; *missing* items aren't. For multi-part work:
- Plan lists deliverables as a checklist (files, endpoints, cases).
- Verification step diffs the checklist against reality: `ls`, `grep -c`, test names, route table.
- A deliverable with no evidence = not done. Report says what was **verified**, not assumed.
- **Artifact gate:** every file the task promises exists on disk and has the required shape (e.g. token-bearing frontmatter, not prose only). Check with `test -s`, a parse, or a schema, not with the agent's summary.

### 4. Budget order — deliverable first
Step and time caps end runs silently. Order work so a cut-off still leaves something shippable:
- Write the core deliverable before optional enrichment (font hunting, asset polish, extra screenshots).
- One batched verification round, not a loop; a second only if the first found something.
- Log the step count at each milestone; near the cap, stop at a clean boundary with `[PAUSED — X of Y complete. Next: <name>]`.

### 5. Test that the rules actually bind
Prose rules can be ignored by some models some of the time. For instructions that matter (a skill, a CLAUDE.md block), run behavior tests: [ours, from impeccable's skill-behavior suite]
- **Assert on the tool-call trace**, not the reply: which files were read, what was written, in what order. The reply's claims are not evidence.
- **Separate routing checks from full completion.** "Loaded the right playbook" (cheap, many runs) ≠ "shipped the page with review and docs" (expensive, few runs). Report them separately.
- Seed fixtures + a simulated user for questions; cap steps and time per scenario; a cap hit is a failure, never a pass.
- Small samples (1–3 runs per model) are regression signals, not reliability estimates. Say so.

## 🚦 Scale it to the task

| Task | Do |
|---|---|
| One-liner, small edit | nothing extra — tool-based edits rarely elide |
| Single file / function | prompt block in `CLAUDE.md` + lint guard in CI |
| Multi-file feature | + deliverable count in the plan + the guard in `bin/check` |
| Large generation (many files, long docs, migrations) | + outline→per-part chunking or fan-out + continuation handling + finish reviewer |
| Reusable instructions (skills, shared CLAUDE.md blocks) | + trace-based behavior tests on the models you run |

## ❌ Anti-patterns
- Low `max_tokens` "to save cost" — you pay twice: the truncated call and the retry. → [agent-work-limits](../ai-agents/agent-work-limits.md)
- Trusting "Done! I implemented everything" without a diff check.
- Bribes and threats in the prompt instead of a done-condition.
- Regenerating a whole large file to change ten lines.
- A `TODO` left as the record of a known gap — use a pinning test or a gotcha entry ([guards-and-gotchas](guards-and-gotchas.md#proceeding-anyway-leave-evidence)).
- Copying 2023-era model-specific numbers (length drops, % gains) into current tuning decisions.

---

**Related:** [behavioral-rules.md](behavioral-rules.md) — goal-driven execution · [guards-and-gotchas.md](guards-and-gotchas.md) · [permissions.md](permissions.md) · [../ai-agents/agent-work-limits.md](../ai-agents/agent-work-limits.md) · [../ai-agents/context-budget.md](../ai-agents/context-budget.md)

**Sources:** research notes, output-enforcement and gpt-taste skills in [taste-skill](https://github.com/Leonxlnx/taste-skill); finish reviewer, critique close and skill-behavior tests from [impeccable](https://github.com/pbakaus/impeccable). UI-specific review loop → [design-review-loop.md](../frontend-craft/design-review-loop.md).
