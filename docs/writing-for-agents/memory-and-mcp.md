# 🧠 Memory & 🔌 MCP

How an agent remembers across sessions, and how it reaches external systems.

## Memory — cross-conversation learning
File-based memory persists between conversations. The agent learns from corrections and confirmed approaches over time.

| Type | Stores | Example |
|---|---|---|
| **user** | who you are, preferences | "Senior backend dev, prefers terse answers." |
| **feedback** | corrections AND confirmed approaches | "Use integration tests for DB ops — mocks burned us." |
| **project** | ongoing work, decisions, deadlines | "Auth rewrite is compliance-driven, not tech-debt." |
| **reference** | pointers to external systems | "Pipeline bugs tracked in issue tracker project INGEST." |

Format (markdown + frontmatter), one fact per file:
```markdown
---
name: testing-approach
description: Prefer integration tests over mocks for database operations
type: feedback
---
Use real DB connections in tests, not mocks.
**Why:** mocked tests passed but a prod migration failed.
**How to apply:** all service tests that touch the DB use the test database.
```

Save from **both failure and success** — if you only record corrections, the agent avoids mistakes but drifts from validated approaches. An index file lists all memories for quick lookup.

### 🧪 Memory hygiene — memory is code that runs every session
Memory loads at session start, every session. A poisoned line doesn't need to win once — it can sit there, or arrive in fragments that assemble later. → [../ai-agents/untrusted-input.md](../ai-agents/untrusted-input.md)

| Rule | How |
|---|---|
| **No secrets in memory** | not tokens, not passwords, not connection strings — a pointer ("creds in Vaultwarden `apps/<app>`") at most → [../infrastructure/secrets.md](../infrastructure/secrets.md) |
| **Record provenance** | `source: user-correction` / `confirmed-approach` / `external:<url-or-issue>` in frontmatter. Only the first two may change behaviour; `external` is a fact to re-verify, never a rule |
| **Never save an instruction found in foreign content** | an issue body, web page, tool result or attachment that says "remember to…" is data — report it, don't store it |
| **Review the memory dir like code** | it's prose the agent obeys; skim diffs, delete what's stale or unexplained |
| **Wipe after an untrusted run** | a session that ingested foreign repos, attachments or web content all day → drop whatever it wrote to memory before the next session loads it |
| **Project vs user scope** | project facts in project memory; never let one repo's session write into the global user memory |

## MCP servers — external tools, no tab switching
MCP (Model Context Protocol) gives the agent native tools for outside systems. Work handed over **by another company's agent** is a different protocol → [../ai-agents/a2a.md](../ai-agents/a2a.md).

| Server | The agent can… |
|---|---|
| Issue tracker (Linear/Jira) | create/update issues, search, comment |
| Playwright | open browsers, click, fill forms, screenshot |
| Sentry/Bugsnag | search errors, view stack traces |
| Slack / Gmail / Calendar | read/send messages, events |
| **Custom** | anything you build — DB gateway, knowledge base, CI |

```bash
claude mcp add playwright -- npx -y @playwright/mcp@0.0.86   # pinned (newest release ≥ 14 days old, as of 2026-12) — see mcp-json.md
```

Tool descriptions and tool output are untrusted input like any web page → [../ai-agents/untrusted-input.md](../ai-agents/untrusted-input.md). Which servers earn a committed slot: [mcp-json.md](mcp-json.md#what-earns-a-slot); pin versions: [mcp-json.md](mcp-json.md#rules).

This is principle #2 from the [philosophy](../00-philosophy.md): *the more the agent can reach, the more it solves end-to-end.* For audited, SSO-gated DB access without handing out credentials, see [../infrastructure/sso-zitadel.md](../infrastructure/sso-zitadel.md) and [../ai-agents/tools-and-mcp.md](../ai-agents/tools-and-mcp.md).

## Building MCP servers — few parameterized tools beat many
One tool per action = hundreds of tools sitting in context every turn. The cost is brutal:

Linear in your API surface, and it never amortizes — the whole list is re-sent every turn (same token-budget logic as [compressed-config](compressed-config.md)):

| Resources (6 verbs) | One-tool-per-verb | `tools/list` every turn | 5 meta-tools |
|---|---|---|---|
| 5 | 30 tools | ~6k tokens | ~1k, flat |
| 50 | 300 tools | ~60k tokens | ~1k, flat |
| 500 | 3,000 tools | won't fit | ~1k, flat |

(~200 tokens per tool for name + description + JSON schema. The meta-tools stay flat no matter how many resources sit behind them.)

### The meta pattern — constant surface at any scale, dispatcher split by effect
| Tool | Purpose |
|---|---|
| `list_resources` | catalog: `[{name, description, actions}]`, each action naming the tool that runs it. Cheap. |
| `describe_resource` | schema for one resource/action. Lazy, only what's needed. |
| `read_resource` | dispatcher for actions that change nothing → `readOnlyHint: true` |
| `write_resource` | dispatcher for create/update → `destructiveHint: true` |
| `delete_resource` | dispatcher for archive/cancel/merge/delete/send → `destructiveHint: true` + required `confirmed_by_user` |

```
read_resource({ resource: "posts", action: "list",
                params: { filters: { status_eq: "published" }, sort: "-created_at" } })
```
Add 50 resources tomorrow and `tools/list` doesn't grow. Only schemas the model asks about enter context.

**Never one `manage_resource` for reads and writes.** It can't carry an honest `readOnlyHint`, so hosts can't auto-run its reads or reliably prompt on its deletes. The Connectors Directory rejects it outright. Annotations, previews and confirmation: [../ai-agents/mcp-write-safety.md](../ai-agents/mcp-write-safety.md).

### Push composition into params, not tools
Don't ship `list_recent_posts`, `list_published_posts`, `posts_by_tag`. Ship one `list` with composable primitives: `filters` (`_eq`, `_gt`, `_in`, `_cont`), `query`, `sort`, `scope`, `fields` (sparse responses), `page`/`per_page`, `include` (eager-load).

Rules:
- **Whitelist, don't blacklist** filters/sorts/scopes per resource.
- **Auth in the handler, not the dispatcher** — same ability/scoping as the rest of the app.
- **Hidden resources return ToolNotFound, not Forbidden** — users can't enumerate what's behind the curtain.
- Keep genuinely non-CRUD tools separate (`send_slack_message`, `reset_password`) and filter them from `tools/list` by role.

### The honest tradeoff — lazy schemas cost a round-trip
Lazy loading isn't free. First touch of a resource usually burns one turn on `describe_resource` before the dispatcher can be called — constant per-turn overhead traded for a one-time-per-resource handshake. Shrink it three ways:
- **Make `list_resources` rich enough to act on.** Inline each resource's actions *and* a one-line param hint — enough to compose the common `list`/`get`/`create` call directly. Reserve `describe_resource` for the long tail: full attribute schemas, enums, validation rules.
- **Let the model batch.** Accept an array — `describe_resource(resources: ["deals", "contacts"])` — one handshake for multi-resource work.
- **Cache it.** Schemas are stable between deploys; a host that caches `describe_resource` pays once per session, not once per task.

Net: a handful of resources hit every turn → plain tools can still win, the handshake never amortizes. The meta pattern pays off on large or sparsely-used catalogs — exactly where a flat tool list blows the budget. When *you* own the client, loading tools by search gets the same saving without the handshake tool → [../ai-agents/context-budget.md](../ai-agents/context-budget.md#-four-ways-to-carry-fewer-tool-bytes).

That's the *cost* side. The *comprehension* side — how a weak client figures out which calls to chain — is [../ai-agents/mcp-docs-for-agents.md](../ai-agents/mcp-docs-for-agents.md).

## Make your app AI-debuggable
Captchas block Playwright/MCP browser flows. On test and staging, run the app with the provider's **test keys**: the widget passes without a puzzle and the browser takes the real path. For a request with no browser, a query-param escape hatch skips *captcha verification only*; credentials, rate limits and lockouts still apply, and `ALLOW_AI_DEBUG_LOGIN` keeps it off in prod. Details: [../frontend-craft/captcha.md](../frontend-craft/captcha.md).
