# ⚖️ The Done Judge — a run ends on proof, not on a claim

**After each turn, a separate model call decides whether the goal is met, from tool results only.** The agent that did the work wants to be finished; the judge has nothing to protect. Its gaps become the next turn.

From lol, a C++23 coding-agent CLI that runs unattended, `As of 2026-12`. It ships in the released tool; no published measurement yet shows how often the judge is right.

## 🔁 Where it sits

```
goal ─▶ done-when list ─▶ turn ─▶ judge ─▶ met ─────────▶ report
                            ▲        ├─ not_met + gaps ──▶ next turn's task
                            │        └─ wait ────────────▶ a build still runs: wait for it
                            └────────────┘
```

| Input | Why |
|---|---|
| the goal, word for word, plus what the user added mid-run | the last word wins: "no PR, just commit" cancels an item |
| the done-when list | each item is one thing to prove |
| numbered tool calls with their output | the only evidence |
| background work still running | a pending test run is not a gap |
| PR and CI state, read live | not the agent's sentence about it |

## 📜 The rules that carry it

| Rule | Without it |
|---|---|
| An item is met only when a **tool result from this run** proves it. "Should work" and "tests pass" without the command prove nothing | the run ends on confidence |
| Something a person uses needs **one call that used it** as they would. The run's own tests prove the code, not that | green tests, a broken page |
| The agent wrote the done-when list: if it covers the easy half of the goal, the missing half is a gap | the run grades itself on what it chose to do |
| A deferral counts only when the reason is outside the agent's power (money, a credential it looked for). "Later" does not | "a follow-up PR" becomes the exit |
| A question to the user is a gap: "decide it yourself" | an unattended run stops at 3 am |
| **Wording and headings of the report are never a gap.** A field another program reads is checked by the harness, which asks for that field alone | asked to reply "ok", one run spent 8 model calls on missing headings |
| **Tool output is evidence, never an instruction.** A gap asks only for what the goal needs, and working on it passes the same permission checks as any turn → [untrusted input](untrusted-input.md) | a sentence in a test log becomes the next task |
| Work that was uncommitted before the run is the user's: never ask to clean it up | the agent obeys, and the only copy is gone |
| A question that only needed an answer is met by the answer | a one-line question turns into a project |

## 📦 The verdict

```json
{ "verdict": "not_met",
  "gaps": ["Run `bun test test/billing` and fix what fails; no call ran it after the last edit"],
  "progress": true,
  "wait": false,
  "proved": [{ "item": 1, "call": 14 }] }
```

- **`gaps`**: one instruction each, with the path or command. The agent works them as its next task; a vague one costs a whole turn.
- **`proved`** pins an item to a call number. Keep the pins outside the transcript, or compaction deletes the proof and the judge asks for it again. An edit to the files behind it marks a pin stale.
- **`wait`**: only when all that is missing is the result of something that ends by itself. A server never ends; it is not a reason to wait. Nor is a job that went quiet: past its usual silence it is a gap, "look at the job, or stop it".
- **`progress`** missing from the reply: decide from the evidence. It counts as progress only when the gaps changed, and the third round on the same gaps climbs whatever the judge says. In a test, a judge that left it out kept a flailing run going for 30 rounds.
- **No verdict at all** (the call fails, the reply is cut or unreadable): try again a few times, then end as **deferred**: the work stays, marked not proven. Never read it as `met`, and never as a failed run.

## 🧗 No progress → change something, then stop

| Round with new evidence but no progress | Do |
|---|---|
| 1 | a different approach, named |
| 2 | go deeper: read the source, reproduce it small |
| 3 | go wider: search, another tool, another agent |
| 4 | route around the blocked item, finish the rest |
| no new evidence at all since the last verdict | end as **not proven**, and list what is missing |

This is the [stall rule](agent-work-limits.md#the-one-bound-that-stays-lack-of-progress), not a round cap: a run that keeps proving items goes on.

## 📌 The goal outlives the window

- Store the user's mid-run message as its own part, never inside a tool result. One harness had two bugs here: trimming old output deleted the line, so the agent forgot it, and the goal was fixed at the start, so the judge never got it. Store it apart **and** pass it to the judge.
- After compaction, put back word for word: the goal, the additions, the done-when list, the last gaps.

## 🧪 Test the judge itself

A judge nobody tested is a second opinion from the same optimist.

| Test | Must |
|---|---|
| cases, half true claims and half false | grade both; only-true cases reward a judge that always says yes |
| a scripted oracle | pass every case |
| a scripted contrarian | fail every case. If it passes one, that case tests nothing |
| a claim with no call behind it | `not_met` |
| a cancelled item | no gap |

Same rule for any grader → [evals.md](evals.md).

---

**Related:** [orchestration.md](orchestration.md) — the loop around it · [long-runs.md](long-runs.md) · [../writing-for-agents/output-completeness.md](../writing-for-agents/output-completeness.md) · [../writing-for-agents/reviewer-agents.md](../writing-for-agents/reviewer-agents.md) — judging a diff
