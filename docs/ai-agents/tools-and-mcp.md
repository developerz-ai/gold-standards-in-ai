# 🔧 Tools & MCP for Agents

Tools are how an agent acts on the world. MCP is how it reaches systems you don't own the code for. [A2A](a2a.md) is how an agent you don't own hands yours work. The principle from the [philosophy](../00-philosophy.md): **the more the agent can reach, the more it solves end-to-end.**

**Every tool you define is re-sent on every step.** Design the surface lazily — constant-size discovery, `{}`-callable reads, chunked results behind a handle — with runnable `tool()` examples in [context-budget.md](context-budget.md#-writing-lazy-tools-vercel-ai-sdk). And never let a lazy surface cost the agent a capability → [agent-work-limits.md](agent-work-limits.md).

## Local tools vs MCP tools
- **Local tools** — file, git, shell, http — defined in-process with Zod schemas ([agent-sdk](agent-sdk.md#tools--zod-schemas)).
- **MCP tools** — issue trackers, browsers, error monitors, DB gateways — connected over MCP and merged into the tool set.

```ts
const localTools = { file, git, shell };
const mcpTools = await getMCPTools(mcp); // throws → the run fails loud, naming the server
const tools = { ...localTools, ...mcpTools };
```
Never swallow a failed MCP connect: the agent then runs without Sentry/DB/browser, guesses, and reports success. Retry transient errors (below), then fail fast → [../00-philosophy.md](../00-philosophy.md#-fail-fast--fix-fast--deploy-fast). A server the task genuinely doesn't need is not wired into that run — no optional-and-silent tools.

## 📨 What every tool result carries
The result is the agent's only view of what happened. Shape it so the next step is obvious.

| Field | Content |
|---|---|
| `status` | `ok` \| `warning` \| `error` |
| `summary` | one line: what happened, counts |
| `next` | the concrete follow-up call(s) — e.g. `fetch_chunk(handle, offset=50)` ([context-budget](context-budget.md#-lazy-on-both-surfaces)) |
| `artifacts` | ids, paths, handles, URLs it produced |

Errors add three more, so the agent recovers instead of guessing:

| Field | Content |
|---|---|
| `cause` | root-cause hint in domain terms (`payment is 142 days old; window is 90`) |
| `retry` | whether a retry is safe, and with what change (`same call` · `after re-auth` · `never — not idempotent`) |
| `stop` | when to stop and report instead (`any 4xx other than 409`) |

```json
{ "status": "error", "summary": "refund rejected",
  "cause": "payment is 142 days old; refunds are limited to 90 days",
  "retry": "never — refunds are not idempotent",
  "stop": "credit note also fails → stop and report",
  "next": "docs://recipes/issue-a-credit-note" }
```
**Bad arguments are a tool result with `isError: true`, not a protocol error.** The model reads a result and corrects the call; many clients keep a protocol error from it. Name the field, what came and one valid value.

**Bound the answer, and say how to get the rest.** Claude Code caps a tool result at 25,000 tokens by default. Page it, filter it, or offer `response_format: "concise" | "detailed"`: in [Anthropic's example](https://www.anthropic.com/engineering/writing-tools-for-agents) the concise answer is 72 tokens and the detailed one 206. Concise drops the ids the next call needs, so say that in the parameter's description.

When the server ships recipes, `next` on an error is the `docs://` URI that fixes it → [mcp-docs-for-agents.md](mcp-docs-for-agents.md).

## Connecting an MCP server (HTTP)
```ts
import { createMCPClient } from "@ai-sdk/mcp";
const mcp = await createMCPClient({
  transport: { type: "http", url, headers: { Authorization: `Bearer ${jwt}` } },
  name: "agent",
});
const tools = await mcp.tools();   // cache these; don't re-fetch every call
```
Retry the connection with backoff. Cache the tool list: for `ttlMs` when the server sends one, else for the session.

## 📡 What MCP 2026-07-28 changed
The [changelog](https://modelcontextprotocol.io/specification/2026-07-28/changelog), as it reaches a server author (*as of 2027-01*). Serve both eras until your clients have moved.

| Changed | Do |
|---|---|
| No sessions: `initialize` and `Mcp-Session-Id` are gone, each request names its version in `_meta` | keep no state per connection: any replica answers any new request, before and after a redeploy. A response still streaming is cut all the same, so drain it first |
| `server/discover` is required, and carries `instructions` | serve it beside `initialize`, from one source |
| Lists carry `ttlMs` and `cacheScope` | `private` whenever the list depends on the caller. A shared cache would show one user's tools to another |
| `tools/list` has a deterministic order | sort it. A shuffled list is a [cold prompt cache](context-budget.md#-order-the-prompt-by-what-changes-not-by-what-reads-well) for every client |
| `Mcp-Method` and `Mcp-Name` headers mirror the body | refuse a mismatch: a proxy may have routed on the header |
| Roots, sampling, logging and the HTTP+SSE transport are deprecated | build nothing new on them |
| Client ID Metadata Documents replace dynamic client registration | accept both for now; clients must check `iss` on the callback |
| Tasks moved to an extension | a tool that answers a handle to poll works in every client |

## High-value MCP servers to wire up
| Server | The agent gains |
|---|---|
| **Playwright** ([playwright-mcp](https://github.com/microsoft/playwright-mcp), headless) | drive a browser, screenshot, read the a11y tree — *see* the UI |
| **Sentry / error monitor** | read production errors + stack traces, triage, fix |
| Issue tracker | open/update issues, milestones |
| **DB gateway** | audited, SSO-gated, read-only DB queries — no credential ever on the client |
| Secrets broker | fetch a secret at call time, never store it |
| [ulsp](../developer-experience/ulsp.md) | the code graph: definitions, callers, what a change breaks, which tests cover it |

### Sentry → close the loop
With a Sentry MCP server the agent can pull the top production errors, read the stack trace, find the offending code, write a fix + a reproducing test, and open a PR — autonomously. Error monitoring isn't just for dashboards; it's a *work queue* for an agent. Wiring + SDK setup: [../infrastructure/observability.md](../infrastructure/observability.md).

## Designing your own MCP server — the split meta-tool pattern
Don't ship one tool per action (hundreds of tools = huge per-turn token cost). Expose a constant surface, with the dispatcher **split by effect** so each tool's annotations are true of every action it runs. A single read+write dispatcher is rejected by the Connectors Directory.

| Tool | Purpose |
|---|---|
| `list_resources` | catalog of resources + their actions + which tool runs each |
| `describe_resource` | lazy schema for one resource/action |
| `read_resource` | dispatcher for reads: `{resource, action, params}`, `readOnlyHint: true` |
| `write_resource` | creates/updates, `destructiveHint: true` |
| `delete_resource` | archive/cancel/merge/delete/send, `destructiveHint: true`, requires `confirmed_by_user` |

Annotations, `live: false` previews and the `confirmed_by_user` gate: [mcp-write-safety.md](mcp-write-safety.md).

Push composition into **params** (`filters`, `sort`, `fields`, `include`, `page`) not into more tools. Full rationale, the cost table, and auth/whitelisting rules: [../writing-for-agents/memory-and-mcp.md](../writing-for-agents/memory-and-mcp.md#building-mcp-servers--few-parameterized-tools-beat-many).

A constant surface isn't enough on its own — a weaker client still has to *figure out* which calls to chain. Ship one more tool, `docs`, that serves plain-text recipes: [mcp-docs-for-agents.md](mcp-docs-for-agents.md).

## Audited capability access (the gateway pattern)
Giving an agent access ≠ handing it credentials. Put a gateway between the agent and the sensitive system. Real example: a Rust DB-gateway MCP ([`db-mcp-gateway`](https://github.com/developerz-ai/db-mcp-gateway)) where:
- **Credentials never leave the gateway** — the agent sends a `(server, database, query)` triple + an SSO token, never a connection string.
- **Identity is end-to-end** — every query traces SSO user → group → grant → audit row.
- **Permissions are config-as-code** — grants in reviewed YAML; constraints (row limits, timeouts, time windows, allowed schemas) merged "most restrictive wins."
- **Audit is synchronous** — the audit row commits *before* the response; if the audit write fails, the response rolls back.

This is how you satisfy "give the agent maximum access" and "never leak a secret" at the same time. SSO wiring: [../infrastructure/sso-zitadel.md](../infrastructure/sso-zitadel.md).
