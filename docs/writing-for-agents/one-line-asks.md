# 🔎 One-Line Asks — from a sentence to the whole job

**The prompt names the destination. Everything between is yours to work out: who uses it, what makes it usable, what they would be annoyed to find missing.** Write that down in 15 lines, then build it. Do not send the questions back.

A senior engineer handed "build me X, sign in with GitHub, nice on phone" does not return with twelve questions. They know what a sign-in needs.

## 🎯 What goes in, what stays out

| Ask of each detail | Then |
|---|---|
| Would the owner be annoyed on day one that it is **missing**? | in, without asking |
| Would the owner be surprised that it is **there**? | out, one line under `Left out` |
| Neither | out. The [smallest thing that works](behavioral-rules.md) wins |

The first row is why "just what was typed" is a failure. The second is why inventing teams, roles and billing for a one-person tool is the same failure.

## 📖 Reading the prompt

| In the prompt | Read it as |
|---|---|
| A complaint: "I have nine windows open", "it doesn't work from my phone" | **the goal.** The features are guesses at a cure; the complaint is what must be gone |
| "My setup is…", names of servers, accounts | the first real user and the first test, never something to hardcode |
| "Like X" | the feeling and the main gesture of X, not its feature list |
| Something said three times | the priority; it goes live first |
| "Optional", "idk", "maybe" | left out, one line saying so |
| A named tool, stack or domain | a constraint. Follow it |
| It can be done two ways and they did not say which: "my accountant gets them" | the way that asks least of the people in it: an email beats an account they must open |
| "Simple", "not complicated" | fewer concepts on screen and fewer steps, not fewer states handled |
| Two parts that disagree | the later one wins |
| Typos, swearing, hurry | nothing. It is typing, not an emergency |
| "Is X faster?", "how does Y work?" | a question: answer it and change nothing |
| A long ramble | the same as a short prompt, with more evidence. Pull out goal, constraints and first user; drop the rest |

## 🧱 What the short words carry

Nobody types the right-hand side. Everybody notices when it is not there.

| They say | It includes | Detail |
|---|---|---|
| "sign in with GitHub", or Google | first visit creates the account · session survives a restart and lasts weeks · sign out · cancelled or failed sign-in lands on a page that says what to do · an agent can sign in on its own machine, never through a way in that production has | [accounts](../architecture/customer-accounts.md) |
| "nice on phone and desktop" | designed at 390 px first · thumb-sized targets · the keyboard does not cover the input · no hover-only action · installable · dark and light | [adaptive UI](../frontend-craft/adaptive-ui.md) · [PWA](../frontend-craft/pwa-offline.md) · [taste](../frontend-craft/design-taste.md) |
| "see the progress" | live without a reload · correct again after the connection drops · still running when the tab closes · a clear "done" and a clear "stuck" | [realtime](../system-design/realtime-fanout.md) |
| "easy to set up" | one command to paste · it checks its own result · it can run twice · its error says the next command | [errors as instructions](../architecture/errors-as-instructions.md) |
| "add my keys" | tested on save, stored encrypted, never shown again after that, one click to remove, absent from logs | [log redaction](../architecture/app-security.md) |
| "shared with my team" | what is shared and what stays private, with a test that A cannot reach what is B's | [app security](../architecture/app-security.md#-authorization-lives-in-the-data-layer) |
| "take payments" | a refund, a failed card, access that follows the money | [payments](../architecture/payments.md) |
| "fast" | a number, measured before and after | [perf gates](../developer-experience/perf-regression-gates.md) |
| any screen | empty, loading, error and too-much-data states · words a stranger understands · keyboard and screen reader | [UX copy](../frontend-craft/ux-copy.md) · [accessibility](../frontend-craft/accessibility.md) |
| "deploy it" | domain, TLS, a way back, a backup that restored, one alert | [one VPS](../infrastructure/single-vps.md) · [deploy contract](../infrastructure/deploy-contract.md) |

## 🔦 Find it out, in this order

**Access replaces the long prompt.** An agent that can open the repos, the servers, the logs and a browser finds most answers faster than the owner can type them. A question it could have looked up is usually a missing grant: fix the [access](../ai-agents/agent-work-limits.md), not the prompt. Stop at the first source that answers.

1. **This repo**: its `CLAUDE.md`, the code, merged PRs.
2. **The owner's other repos**: the same question was probably answered there. Copy the pattern.
3. **These docs**: the [defaults](../architecture/tech-stack.md) and the [tools we already ship](../stack/our-open-source.md).
4. **The web**: the vendor's own docs, and how the best two products of this kind do it.
5. **Your judgement**: the most defensible reading, marked `ASSUMPTION:` in the brief.
6. **The owner**: only for [the acts that stay human](standing-orders.md#-stop-only-for-these), and for a fact nobody else has, such as their accountant's address. That fact is a setting in the product, so it blocks nothing. One message, every item in it, while the rest gets built.

Never ask for a name, a repo, a host you already have access to, or which of two designs. Those are step 5.

## 📝 The brief

Written before the first line of code, never sent for approval. New project → `docs/spec.md`, and it grows into [the full spec](../workflow/project-kickoff.md#idea--spec) only if the project does. Existing repo → the top of the PR body.

```text
Goal        the complaint that must be gone
For         who, and the first real user
Flow        the one path that has to work, start to result
Includes    what they did not say and would miss
Left out    what you chose not to build
Decided     choice, one-line reason
ASSUMPTION  what you took as true, and what would change it
Needs you   the human acts only, or "nothing"
Done when   the flow, run on the real URL, by a command or in a browser
```

## 🧪 Worked example

> `/feature build me agents.example.com: run coding agents on my own servers from the browser. sign in with github, nice on phone and desktop`

```text
Goal        work from anywhere; no wall of terminal windows, no being tied to one computer
For         one developer with several servers and one or two agents on each
Flow        sign in → add a server with one pasted command → pick a repo → type a goal → watch it → see it done
Includes    the run goes on when the browser closes, and is there again on the next device
            each session shows state, progress and its PRs; "done" and "needs you" stand out in the list
            a plain terminal beside the agent, on the phone too
            CPU, memory and disk per server; a warning before the disk fills or memory runs out
            sign-in lasts 90 days; model keys encrypted, tested when saved
Left out    teams, roles, billing, a file tree, a code editor
Decided     servers dial out to a relay: nothing to open in a firewall
            at most two heavy runs per server, the rest queue: the server is the bottleneck, not the model
            a relay can serve many people, but a server belongs to one account; checked on every message
ASSUMPTION  servers run Linux and reach the internet; a Mac as a server would change the installer
Needs you   the domain, a GitHub OAuth app, one server for the relay
Done when   from a phone: sign in, start a goal on a real server, close the tab, reopen, read "done" and open
            the merged PR. A second account cannot see that server
```

The prompt had 22 words. No line under `Includes` or `Decided` is a new product; each is what the one sentence needs to be true. The line about the second account is the one a hurried build forgets.

## 🚫 Three ways to get it wrong

| Looks like | Instead |
|---|---|
| **The clerk**: builds the words and nothing else. Sign-in works, a cancelled sign-in shows a stack trace | run the table above over each phrase |
| **The consultant**: a four-page spec, twelve questions, waiting for a yes | 15 lines, go; the live result is the question |
| **The gold-plater**: teams, roles, themes, an admin area | the second row of [the first table](#-what-goes-in-what-stays-out) |

---

**Related:** [standing-orders.md](standing-orders.md) — how to work once you know the job · [planning-and-docs.md](planning-and-docs.md) · [../workflow/steps-for-a-new-repo.md](../workflow/steps-for-a-new-repo.md) — a new project, step by step
