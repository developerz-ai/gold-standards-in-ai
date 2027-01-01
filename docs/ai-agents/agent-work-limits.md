# 🔓 Give the Agent Freedom and Access

An agent produces value in proportion to what it is **allowed to do** and what it can **reach**. Most "the AI isn't good enough" reports are actually one of two self-inflicted wounds: a limit that stopped it mid-thought, or a missing capability it couldn't route around.

> **Value produced > price of tokens.** A limit does not make the agent cheaper — it makes it dumber. The human finishes the half-done work anyway, and stops trusting the tool.

Two halves, and you need both:

| | Freedom | Access |
|---|---|---|
| What it means | no cap on how much work one turn may do | every system it needs, reachable as a tool |
| Failure if missing | half-finished answers, silent truncation | "I can't check that" → guessing |
| Where it's decided | the agent loop | the tool surface + permissions |

## 🚫 Freedom: never cap the work

**Not a tradeoff to weigh — settled.** No step cap, no tool-call cap, no per-turn token cap, no per-turn cost cap, no duration cap. Solving the problem beats saving tokens; an agent doing *more* work is the feature, not the cost.

For the **attended** lane — a human is waiting on that turn — make it a compile error to reintroduce one:

```ts
export const ATTENDED_TURN_WORK_BOUNDS = {
  maxSteps: undefined,      // typed `undefined` on purpose:
  maxToolCalls: undefined,  // adding a number here does not compile.
  maxCostUsd: undefined,
} satisfies WorkBounds;
```

An explicitly authorized, operator-set cap wins in either lane. **An explicit config value is never silently reduced** — honor it, or throw. (Real incident: a platform ceiling quietly rewrote an org's deliberate `1_000_000_000` budget down to `5_000_000` every turn and only `console.warn`ed.)

### The one bound that stays: lack of progress
A turn dies when it **stops getting anywhere**, never because honest work took a while. Fence on *stall*, not on volume — no new information, no state change, repeated identical calls.

And an agent that cannot finish **stops itself and names what it is missing** — missing access, missing tool, ill-posed task. That is a successful outcome. Grinding, guessing, or fabricating an answer is not.

**Warn, then refuse, and start over when the world changes.** The 3rd identical call **with the same result** gets a reminder, the 8th is refused. Compare results without timestamps, durations and heartbeats: `running` with a fresh clock is the same result, `40 of 90 done` after `38 of 90` is not. A real change of state, any edited file, new commit, user message or compaction resets the count: polling a job that moves is not a loop, and neither is a coordinator running the same check after each worker → [long runs](long-runs.md#-loops-told-apart-from-work).

### Unattended runs: the same rule, no exception
Nobody is watching a background run, so its stops must measure **progress**, not volume: a stall fence on *silence* (no stream event for a measured interval — not elapsed time), a loop detector on byte-identical repeated tool-call signatures. No count ends the work by default. A step/turn count backstop exists only when an **operator sets it** — off when unset, sized from an observed healthy **maximum × a margin** with its derivation beside it, never from an average → [context-budget](context-budget.md#-tune-by-measurement--this-part-is-not-deterministic). A removed bound stays auditable: the run record carries the key with `null`, not a missing key.

### Diagnose the terminator before you touch a ceiling
Every visible number can point at a wall the agent never hit. A real production turn died after **2 steps of 60, 2 tool calls of 100, $0.053 of $4.00** — no ceiling was involved. The terminator was an upstream error: `finish_reason=error`, **0 tokens in and out**, i.e. the call failed before the model saw it.

Instrument for this: persist `finish_reason`, token counts, and step spans per turn, and read them **first**. A correlation in time is not a mechanism — the first, very convincing hypothesis in that incident ("a deploy rolled the single-replica gateway") was falsified by the rollout config.

## 🔑 Access: wire it to everything, safely

The agent that can read prod (read-only), query the DB, drive a browser, read the error tracker, trigger a build, and call your own admin API solves problems end to end. The one that must ask a human for each step is autocomplete with extra latency.

| Give it | Via | Guardrail that makes it safe |
|---|---|---|
| Real data | DB gateway MCP | read-only role, per-grant scoping, synchronous audit |
| Production truth | error monitor, log/metric queries | read-only tokens |
| The UI | headless browser MCP | test/staging creds; the captcha's [test keys](../frontend-craft/captcha.md#-ai-testability-escape-hatch) |
| Your product itself | your own admin/first-party MCP | scoped tokens, audited writes |
| The codebase's structure | [ulsp](../developer-experience/ulsp.md) | answers from the checkout, no network; its two edit tools write only with `apply: true` |
| Every external system | a `scripts/<domain>/<verb>.ts` wrapper | mutations plan first and act only on `--apply`; a few verbs act on a bare run — read the exception list before running one to inspect → [ops-scripts](../infrastructure/ops-scripts.md#-plan-by-default-act-on---apply) |

Rules that keep "maximum access" and "no leaked credentials" true at the same time:

- **Safety lives in the tool, not in withholding the tool.** Read-only roles, audited gateways, `--apply`-gated scripts, reviewed PRs.
- **Credentials never reach the agent.** It sends a request + an identity token to a gateway; the gateway holds the secret → [tools-and-mcp](tools-and-mcp.md#audited-capability-access-the-gateway-pattern).
- **No approval prompts.** Full permissions; irreversible prod writes are made safe by the tool (gateway, audit, backups), not by a human click → [../writing-for-agents/permissions.md](../writing-for-agents/permissions.md).
- **A missing capability is a bug in your setup**, filed against the repo — not a thing to tell the agent to work around.
- **Hidden capability is worse than missing capability**: a tool the agent can't discover reads as "impossible" and it invents a workaround. Keep everything *reachable by name or search* even when it's not listed → [context-budget](context-budget.md#-lazy-on-both-surfaces).

## 🔭 Reading production

Prod is reachable — through a read-only door, never a login. The door is the access; it is not a cap. As of 2026-12.

| Rule | Fails when |
|---|---|
| Prod data only through an audited read-only gateway (MCP server or a script) behind SSO, per-person grant | an agent opens a console or `exec`s into a prod container "just to look" |
| No direct DB login exists for the agent to fall back to | the gateway is down and the agent finds a side door |
| The script's own guards: read-only role **and** `BEGIN TRANSACTION READ ONLY … ROLLBACK`, statement + lock timeouts | a role misgrant turns a read into a write |
| The script refuses what can escape one read: `;`, comments, `COPY`, write verbs, sealed columns, `*` over a table | a second statement rides in behind the first |
| Every prod read carries `--reason "<why>"` | the audit row says who, not why |
| Ask for **counts and shapes** (`count(*)`, `count_over_time`, key names), never rows of customer data | phone numbers or account data land in a PR, an issue or a chat |
| Read verbs never take `--apply`; a question that seems to need `--apply`, a superuser or a live patch is no longer a read | an investigation quietly becomes a change |
| A prod data write takes its own audited write path (gateway write grant, migration, reviewed PR), never the read door | "fix it while I'm in there" |

```bash
bin/dev prod-sql "select status, count(*) from jobs group by 1" --reason "triage failed-job spike" --json
```

Gateway design → [tools-and-mcp](tools-and-mcp.md#audited-capability-access-the-gateway-pattern) · write-side preview and confirmation → [mcp-write-safety](mcp-write-safety.md) · the `--apply` rule → [ops-scripts](../infrastructure/ops-scripts.md).

## The pairing

Freedom without access = an agent free to spin on a question it can't answer.
Access without freedom = an agent that reaches the right data and gets cut off before it can use it.

Ship both, and the remaining failure mode is an honest one: the agent says what it's missing, and you fix the environment.

---

**Related:** [context-budget.md](context-budget.md) — shrink the *bytes*, never the work · [orchestration.md](orchestration.md) · [../00-philosophy.md](../00-philosophy.md#2--freedom-and-access--the-agent-must-be-able-to-do-the-work)
