# 🌙 Long Runs — survive the night

**An outage is a pause, not a failure.** A run that lasts hours meets a provider that is down, a reply cut in half, a usage limit, a reboot. Each has one correct answer, and none of them is "end the run and wait for a person".

From lol, a coding-agent CLI built for unattended runs, `As of 2026-12`. Its soak test plays a run of days in minutes: a clock 2,000 times faster, outages, cut replies, dozens of compactions, one `kill -9`. No real multi-day run has been published.

## 🧯 What goes wrong, and the answer

| Event | Answer |
|---|---|
| `5xx`, `408`, no connection, `429` without a reset time | quick retries at 1, 2, 4, 8 s; then 15 s, 30 s, 1, 2, 4 min; then every 5 min with jitter, **no last try** |
| a usage limit with a reset time | one timer until then, no polling |
| the connection drops halfway through a reply | run none of its tool calls; ask the same request again |
| the reply hit the **output limit** | the same request ends the same way: "continue exactly where it stopped", twice at most. A tool call that was cut → ask for it in smaller pieces |
| the sixth dropped reply in a row | end the run: each one costs tokens |
| `401` | fetch the key again from its source; the same key back → end |
| `400` or `413` that says the context is too long | compact, send once more. History too big for one summary → summarise it in parts, then merge |
| any other `400`, unknown model, `402` without a reset | end now, with the reason. Waiting cures none of them |
| `kill -9`, a reboot | resume from the last complete step. A command that was running then has no result: check what it did before running it again → [steps you cannot repeat](../system-design/outbox-and-delivery.md#-steps-you-cannot-repeat--record-then-act) |
| the laptop slept | waits follow the wall clock: one that passed is over |

- **Wait only for a provider that has already answered.** A URL typo looks exactly like an outage; on the first contact, fail after the quick retries and print the host.
- **Run tools only from a complete reply.** That is what makes a repeat safe.
- Show the pause: `waiting for <provider> since 14:05` in the status line, and as an event in the JSON stream. Silence reads as hung.
- An outage is never charged to the task's own attempts → [harness-techniques.md](harness-techniques.md).

Services that route between providers fail over instead → [failure and failover](../system-design/failure-and-failover.md).

## 💾 State on disk, not in the window

| Keep | Where |
|---|---|
| each step, once it is complete | a local database, one transaction per exchange |
| goal, additions, done-when list, last gaps, todo | word for word, put back after every compaction |
| what was tried and why it failed | the plan's `status.yml` → [workflow commands](../writing-for-agents/workflow-commands.md) |
| the code | commits on the branch, pushed after each green slice. A dead disk costs one slice |

## 🔥 Keep the cache warm

A long run re-reads its history on every step, so the cache decides the bill. Prefix order and marks → [context-budget.md](context-budget.md).

| Rule | Found by looking at real requests |
|---|---|
| the compaction call uses the **same** tools, system prompt and model, with the instruction last | sent without tools, it re-read the whole history uncached |
| do not trim old tool results while the cache is warm | trimming early kept 18,156 of 134,896 prefix bytes |
| date, git state and scratch paths go **after** the cached block | one changing byte at the front re-bills everything behind it |
| pay for the longer cache lifetime once an agent has had a gap over 4 min | the short one is 5 min on Anthropic: a CI wait or a subagent outlasts it, and the whole history is written again |

## 🚧 Loops, told apart from work

| Signal | Answer |
|---|---|
| 3rd identical call with the same result, clocks and heartbeats left out; a count of finished work is progress | a reminder in the result |
| 8th | refused |
| a real change of state, any file edited, a new commit, a user message, a compaction | **the count starts over**: a coordinator running the same check after each worker is not stuck |
| a **foreground** command with no output for 2 min, or for the limit its call set | killed for silence, never for total time; a background one is reported as quiet, not killed → [shell-tool.md](shell-tool.md) |
| an item at 3× the run's median time | change the approach |

A guard that only refuses never ends the turn. After a handful of refused steps, end it and say why.

## ✅ Before you walk away

- [ ] The done-condition is a command → [done-judge.md](done-judge.md)
- [ ] First item on the list: every key, service and tool the work needs up to landing, **each with the command that showed it is there**. A name in `.env.example` proves nothing
- [ ] Credentials renew themselves; a token minted at the start dies in an hour → [secrets](../infrastructure/secrets.md#-agent-identities--its-own-accounts-never-yours)
- [ ] The machine stays up: a VPS or tmux, not a laptop lid
- [ ] A spend limit only if you set one on purpose → [agent-work-limits.md](agent-work-limits.md)

The second item has a probable effect, not a proven one: with it and one more item in the list, a cheap model named a missing token before touching code in 8 of 10 tries, against 4 of 12 without them. A second model did not improve, and without the "command that showed it" part it claimed the token was there.

---

**Related:** [orchestration.md](orchestration.md) · [multi-agent-ops.md](multi-agent-ops.md) — many agents on one machine · [../workflow/bug-sweep.md](../workflow/bug-sweep.md#running-unattended) — unattended sweeps
