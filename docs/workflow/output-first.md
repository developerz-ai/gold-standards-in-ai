# 🏁 Output First — we are the doers

**The product is finished work that runs.** Not a plan, not a passing review, not a safe-looking process. Judge a day, an agent and a rule by what it put in front of a user.

## 🥇 The order, when two rules pull apart

| # | Value | Means | Loses to |
|---|---|---|---|
| 1 | **Output** | it is merged, live, and does what was asked | nothing |
| 2 | **Quality** | it stays working: tests, types, clear code | output, only when the debt is written down |
| 3 | **Speed** | the shortest path to 1 and 2: fast loops, parallel work, no waiting | both |
| 4 | **Cost** | tokens, minutes, machines | all three: finished work is worth more than the tokens |

**Three things are never traded**, because no later output buys them back:

1. Authorization inside the data layer → [app-security](../architecture/app-security.md)
2. A backup proven by a restore, before a step that destroys data → [data-risk ladder](data-risk-ladder.md)
3. Secrets out of git and out of logs → [secrets](../infrastructure/secrets.md)

Everything else is a trade. Make it, say it in one line, move on.

## 🧪 The test for every step in the process

Ask of each step that **a person or an agent must perform or wait for**: a form, an approval, a second review round, a meeting, a checklist line.

| Question | Answer that kills it |
|---|---|
| What did it catch in the last 90 days? | nothing, or nobody knows |
| What does it cost per change, in minutes? | more than the damage it prevents |
| Can the shape of the system do the job instead? | yes: a type, a constraint, a role, an undo |
| Who waits on it? | a person asleep |

A step that fails is deleted, not made optional. An optional step is still read by every agent, every time.

**This test does not apply to:**

| Kept | Because |
|---|---|
| a machine gate that guards a named failure: a test, a type check, a scanner, a restore check | quiet is what it looks like when it works. Too slow → make it fast. Remove it only when something else already refuses the same failure |
| the three things above | no quiet quarter makes a lost database cheap |
| [the acts that stay human](../00-philosophy.md#who-this-is-for-ai-writes-100-of-the-code): spend, the last backup, a key in live use | waiting is the point |

## 🛡️ Security is a property of the design, never a queue

Good security costs nothing per task: built once, always on. Theatre costs every task and stops nobody.

| 🎭 Theatre | ✅ The same risk, handled by shape |
|---|---|
| an approval prompt on each command | a disposable box, scoped credentials, a gate before `main` |
| a person signs off each deploy | a probe, a one-command way back, small changes |
| "be careful with production" in a prompt | a read-only role: the write is impossible |
| a review checklist line "checked tenant access" | one repository function that needs a tenant to compile, one cross-tenant test |
| a security review stage before release | validation at the edge, a scanner in CI, dependency fixes merged the same day |
| no agent may touch the database | an audited gateway with per-table grants |
| a wiki page of forbidden actions | the tool refuses, and prints the command that is allowed |

Found a real hole? It outranks features. Fix it now, with its test. Speed is what makes that possible: a team that ships in ten minutes patches in ten minutes.

## 🏃 How doers work

| Habit | In practice |
|---|---|
| **One real flow, live, first** | sign up → do the one thing → see the result, on a real URL, before the second feature exists |
| **Riskiest unknown first** | the integration nobody has tried goes before the screens you know how to build |
| **Decide and write it down** | two-way door → pick, one line why, go. One-way door → [a decision record](decision-records.md), then go |
| **Never wait idle** | CI runs, a deploy rolls, a review is pending: start the next slice on other files |
| **Fix the slow thing the second time it hurts** | a 40-second gate run 50 times a day is 33 minutes; an hour spent on it is back in two days |
| **Delete** | the fastest code to test, review and run is the code that left |
| **Finish** | nine things at 90% are worth zero; one at 100% is worth one |
| **Prove, don't announce** | the report is a command and its output, a URL, a screenshot |

## ⚡ Work smart: where the hours really go

| Drain | Cure |
|---|---|
| waiting on a full suite after every edit | [three tiers of checks](../developer-experience/inner-loop.md): files, workspace, all |
| re-reading the codebase each session | a router [`CLAUDE.md`](../writing-for-agents/claude-md.md) and an index |
| one agent doing five independent things in a row | five agents on disjoint files; [one agent](../ai-agents/hive-mind.md#-when-to-hive-at-all) when the work is one thing |
| review rounds that trade taste | reviewers report bugs; style belongs to the formatter |
| rework after building the wrong thing | the done-condition as a command, before the first line of code |
| polishing what nobody uses | ship it, look at the numbers, then polish |

## 📏 Measure output, not motion

| Count | Never count |
|---|---|
| changes live and verified, per day | commits, lines, PRs opened |
| hours from ask to live | hours busy |
| share of merges that needed a follow-up fix | review comments |
| dollars per finished change | tokens saved |

The third row keeps the first honest. Rising together → slow down and fix the gate, not the people.

## 🤥 "Fast" that is really slow

| Looks fast | Costs |
|---|---|
| skipping the test for a bug you just fixed | the same bug, next month, with a customer |
| `--no-verify`, a muted check, a rerun until green | the next ten people debug your red |
| a second path beside the old one | every later change is made twice → [shipping doctrine](shipping-doctrine.md) |
| "done" without running it | the user finds out first |
| a retry around a failure you do not understand | an outage with better hiding |

---

**Related:** [../00-philosophy.md](../00-philosophy.md) · [shipping-doctrine.md](shipping-doctrine.md) · [opportunistic-improvement.md](opportunistic-improvement.md) · [../writing-for-agents/behavioral-rules.md](../writing-for-agents/behavioral-rules.md)
