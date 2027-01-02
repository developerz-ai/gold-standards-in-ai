# 🧮 Context Budget & Prompt Caching

Everything your agent carries into a step — system prompt, tool schemas, skill catalog, injected config — is **re-paid on every step, used or not**. It is the one cost that scales with how *hard* the agent works. Treat the standing context as a budget with an owner, a number, and a test.

> Two rules, and they're both true at once:
> **Optimize the standing context, aggressively. Never trade capability for tokens.**
> The way both hold is **lazy**: good information, loaded on demand. Never a smaller catalog. Never a truncated result.

## The three standing costs

| Surface | Grows when | Fix |
|---|---|---|
| **Tool schemas** | every feature adds a tool | fewer tools, more parameters; move connectors behind a constant-size gateway |
| **System prompt** | every incident adds a paragraph | rules only the model can't infer; move the rest into skills |
| **Skill catalog** | every domain adds a skill | one line per skill, body loaded on demand |

Measure them, don't estimate them. A measured example (2026): a first-party tool block at **~38k tokens per step**, versus **~800 tokens** for a gateway exposing a 47-tool connector lazily. That is a 47× difference paid on every single step of every turn.

**Guard the numbers with tests, and generate the inventory:**

```ts
// test/unit/tool-schema-budget.test.ts
it("standing tool surface stays under budget", () => {
  expect(serializedToolBytes()).toBeLessThan(TOOL_SCHEMA_BUDGET_BYTES);
});
```

```bash
bun scripts/docs/gen-tool-surface-inventory.ts --check   # committed doc must match reality
```

Never hand-copy a byte count into a doc — every copied instance is wrong within days. Generate it, `--check` it in lint, and let prose *point at* the live number.

## 💾 Order the prompt by what changes, not by what reads well

Providers cache a **matching prefix**. One variable value placed early invalidates every cached byte after it. So prompt order is a cache decision before it is a token decision:

```
[ static platform prose ]        ← never changes → cached for everyone
[ org / space configuration ]    ← changes rarely
[ per-turn state, timestamps ]   ← changes every turn → put it LAST
```

- A timestamp, counter, or freshly-serialized map near the top is **the single most expensive one-line mistake** available in an agent codebase.
- Serialize maps/sets deterministically (sorted keys) — non-deterministic ordering is a silent cache-buster.
- **Pin prefix stability with a test** that asserts the first N bytes are byte-identical across two builds with different per-turn state.
- Check your **cache hit rate per model** before optimizing anything else. A model at 0% hits re-bills every byte at full input rates on every step — there, the standing context *is* the bill.
- Send a stable cache key per conversation/tenant where the provider supports it.

### 🔌 Provider notes — what each host needs (as of 2026-11)

**Decide the hints per DIALLED HOST, never per provider name** — a credential called `anthropic` that dials a gateway is a gateway. One plan function, read by every loop that calls a model; two tables drift.

| Host kind | Send | Watch out |
|---|---|---|
| Anthropic wire, first party (`api.anthropic.com`) and facades known to accept marks | block-level `cache_control`: end of the stable system prefix + a moving mark on the newest tool results | **max 4 breakpoints** — a fifth is a refused request; at 4, no top-level automatic mark beside them |
| Anthropic wire, any other host (a customer proxy, a strict gateway) | nothing — a byte-identical request | a strict gateway answers an unknown `cache_control` with a 400 on every call |
| Hosts that cache a prefix on their own | nothing | measured on one org's coding runs (7d to 2026-10-08): 83–96% read from cache with no hints |
| OpenAI, Mistral | `prompt_cache_key` | — |
| xAI | the key as `x-grok-conv-id` | — |
| OpenRouter | the key as the `x-session-id` **header** (sticky routing to the upstream holding the cache); on a Claude upstream also the top-level automatic mark | header beat the body `session_id`: 85.0% vs 66.1% cache-read on 200k–1M-token runs (7d to 2026-11-07). Never mark Gemini 2.5+ — it caches implicitly, and a mark switches it to paid writes |
| A self-hosted multi-provider router | `x-session-id` **per conversation**, not per task — each agent loop mints its own | without a key the router fingerprints the opening bytes, and concurrent conversations collide. Check what it does with client marks: one router keeps block marks and adds its own automatic mark only to a request carrying none — header-only, its Claude-on-OpenAI-chat lane read 10.2% from cache vs 65.7% on its Anthropic wire (7d to 2026-11-14) |

- **Failover is a cold cache.** A step served by another account or key starts from an empty cache; sealed reasoning replays only to the account that minted it.
- **Pin it on the wire, per row:** a test that each request of one conversation is a full byte prefix of the next, and that every hint is a header, a key or a breakpoint — never a byte the model reads.
- **Compact while the summary call still fits:** at 60% of a very large window, otherwise when the next request would not fit (window − max output − 5%).
- **Compact on the same prefix.** The summary call sends the same tools, system prompt and model, with its instruction last; one harness sent it without tools and re-read the whole history uncached. Trim old tool results only when the cache is already cold → [long runs](long-runs.md#-keep-the-cache-warm).
- **TTL — unconfirmed here, check the provider's current docs before relying on it:** Anthropic documents a short default entry lifetime refreshed on each hit and an optional 1-hour TTL at a higher write price; a router may apply a 1-hour TTL itself on some lanes. A loop whose steps are minutes apart (a long test run between tool calls) is the case where the TTL choice decides the hit rate.

## ♻️ Hot-reload agent config without a cold cache

**Rule: reload each config surface at the cheapest point that keeps the cached prefix intact, and never rewrite the system prompt mid-run.** A user edits `CLAUDE.md`, a skill or an MCP entry while a long run is going; the agent should see it without a restart, and without re-billing the whole prefix on every following step.

**Detect by stat stamp, not by watcher.** Compare `(mtime, size, inode)` at each reload point: one `stat` per file, no thread, no descriptor per directory, and an editor's save-by-rename (new inode) still counts. An inotify watch is lost when the file it watches is replaced by rename, and costs a watch per directory.

```ts
import { statSync } from "node:fs";
// "absent" is a stamp too: a deleted file is a change
const stamp = (p: string) => {
  const s = statSync(p, { bigint: true, throwIfNoEntry: false });
  return s ? `${s.mtimeNs}:${s.size}:${s.ino}` : "absent";
};
const changed = (paths: string[], last: Map<string, string>) =>
  paths.filter((p) => last.get(p) !== stamp(p));
```

| Surface | Reload point | Why there |
|---|---|---|
| Slash commands | each user line | they are expanded into the user message, not the prompt: zero cache cost |
| Instructions (`CLAUDE.md`), skills index, sub-agent roles, user config | the **next run's start** | they sit in the system prefix: reloading there costs one cold prefix, and only when a stamp moved |
| MCP servers (`.mcp.json`) | each turn | the tool block stays static ([lazy gateway](#-lazy-on-both-surfaces)), so a changed server changes what a call reaches, not the prefix |
| An instruction edit **mid-run** | appended as a reminder after the newest message ("`CLAUDE.md` changed: <diff>") | it reaches the model now and keeps every cached byte before it |
| The system prompt, mid-run | **never** | a rewrite invalidates the whole prefix: every remaining step of the run re-bills it |

- **Only instruction files become reminders, never config files.** Config holds credentials; a config diff appended to the conversation sends a key to the provider and into the transcript.
- **Everything rendered from disk passes the secret scrubber with the keys known after the latest reload**, and the scrubber keeps the union of old and new keys for the rest of the run. A key removed from config can still sit in the transcript or a tool's output from before the reload; scrubbing only the new set leaks it.
- **Pin it with a test:** edit an instructions file mid-run, assert the next request is a byte prefix of the previous one plus the appended reminder ([prefix test](#-provider-notes--what-each-host-needs-as-of-2026-11)).

## 🎣 Lazy on both surfaces

**What you author** — tools, skills, prompts. Yours to shrink: list less, keep everything reachable by name or search.

- Discovery pattern: `discover → describe → dispatch → fetch`. The surface is constant; the catalog is not in context.
- The property that matters is **"none of the tools is per-connector"**, not the raw tool count.
- Skills: a one-line catalog entry + `load_skill(name)`. Pin a body inline only when it's needed on *most* turns.
- Prefer **fewer tools with more parameters** over a tool per verb → [tools-and-mcp](tools-and-mcp.md#designing-your-own-mcp-server--the-split-meta-tool-pattern).

**What comes back from outside** — MCP results, HTTP responses, data-source reads. **You don't control these payloads.** One connector call has been measured returning **28,181 bytes** into a single step, permanently polluting the turn.

The rule: **a small external result passes through unchanged; a large one gets split, and the agent pulls the chunks it needs.** Copy `web_fetch`'s shape — return a handle plus enough structure to navigate:

```json
{ "handle": "res_01H…", "bytes": 28181, "shape": { "rows": 412, "fields": ["id","name","balance_usd","updated_at"] },
  "preview": [ { "id": "…", "name": "…" } ],
  "next": "fetch_chunk(handle, offset=50, fields=['id','balance_usd'])" }
```

- **Never truncate silently.** Every byte stays reachable, one chunk at a time.
- **"It was too big" must never become a missing answer** — that's a capability regression wearing a cost-saving costume.

## 🧰 Writing lazy tools (Vercel AI SDK)

The tools you hand the agent are where laziness is actually implemented. Four patterns, all in plain `tool()` definitions:

**1. Constant-size gateway instead of per-connector tools.** Three tools cover any number of backends; the catalog lives *behind* them.

```ts
import { tool } from "ai";
import { z } from "zod";

export const discover = tool({
  description: "List available connectors/resources and their actions. Call before describe/dispatch.",
  inputSchema: z.object({ query: z.string().optional() }), // `{}`-callable: no required args
  execute: ({ query }) => registry.catalog(query),          // one line per resource + action names
});

export const describe = tool({
  description: "Full input schema for one resource+action. Accepts an array to batch.",
  inputSchema: z.object({ resources: z.array(z.string()).min(1) }),
  execute: ({ resources }) => registry.schemas(resources),  // cached per session
});

export const dispatch = tool({
  description: "Call a resource action with its params.",
  inputSchema: z.object({ resource: z.string(), action: z.string(), params: z.record(z.string(), z.unknown()) }),
  execute: (i) => registry.run(i),
});
```

**2. Make read verbs callable with `{}`.** A required argument the model can't guess turns a one-step read into a describe round-trip. Default sensible values server-side.

**3. Return handles for big payloads, never a truncated blob.**

```ts
execute: async (args) => {
  const rows = await source.read(args);
  const body = JSON.stringify(rows);
  if (body.length <= INLINE_LIMIT) return rows;                 // small → pass through unchanged
  const handle = await blobs.put(body);                          // large → split, stay reachable
  return { handle, bytes: body.length, rows: rows.length,
           fields: Object.keys(rows[0] ?? {}), preview: rows.slice(0, 3),
           next: `fetch_chunk({ handle, offset: 3, fields: [...] })` };
}
```

**4. Load knowledge on demand, never into the prompt.** Memory, skills, and docs are tools, not prompt sections: `search_memory(query)`, `load_skill(name)`, `read_doc(path)`. A one-line catalog entry is enough for the model to know a skill exists; the body arrives only when it's picked.

Wire-up rules:
- **Cache MCP `tools()` per session** — re-listing on every step is both slow and expensive.
- **`prepareStep` / dynamic tool sets:** narrow the *active* tool set per phase when the phase is unambiguous, but keep the discovery tool present so nothing becomes unreachable.
- **Descriptions are the routing signal.** They're the part you cannot cut — trim schemas and examples first, never the sentence that tells the model when to reach for the tool.
- **Every collapse is eval-gated.** If tool-selection accuracy drops, the byte saving doesn't count. It does drop: folding `send` into `task {id}` took one weaker model from 30/43 right first calls to 12/30, and the tools were split again (2026-12).

## 🪶 Four ways to carry fewer tool bytes

**Measure first: under ~10 tools or ~10k tokens of definitions, do nothing.** Numbers are Anthropic's own, on its own tasks (*as of 2027-01*). Repeat them on yours before believing them.

| Technique | Use when | Published result | Costs you |
|---|---|---|---|
| **[Tool search](https://platform.claude.com/docs/en/agents-and-tools/tool-use/tool-search-tool)**: definitions marked `defer_loading`, found on demand | 10+ tools, or definitions over 10k tokens. Choice gets worse past 30–50 loaded tools | 58 tools took ~55k tokens; search saves 85%. Right tool picked: Opus 4 49% → 74%, Opus 4.5 79.5% → 88.1% | one search step. Keep the 3–5 tools used most loaded |
| **[Programmatic calling](https://www.anthropic.com/engineering/advanced-tool-use)**: the model writes code that calls tools, and only the result returns | many calls whose raw output nobody reads: sums, filters, joins | 43,588 → 27,297 tokens (−37%) | a sandbox; tools whose output format is documented |
| **[Code execution over MCP](https://www.anthropic.com/engineering/code-execution-with-mcp)**: servers presented as files of code | very many servers, or large data moving between two of them | 150,000 → 2,000 tokens in one worked example (−98.7%) | a sandbox with limits and monitoring. One example, not an average |
| **Examples in the definition** | formats and optional fields the schema cannot explain | correct parameters 72% → 90% | **adds** tokens: for the tools that are called wrongly, not all of them |

- **Deferring keeps the prompt cache.** Deferred definitions are not in the cached prefix, and a found tool is appended after it. A deferred tool cannot carry `cache_control`: the request is refused with a 400.
- **Server or client?** You own the client: tool search. You own only the server: the [split meta-tool surface](tools-and-mcp.md#designing-your-own-mcp-server--the-split-meta-tool-pattern), because you cannot know what a client does.
- **Names and descriptions are now a search index.** `search_orders` is found by "find an order"; `exec_v2` is not.

## 🚫 What "never trade capability for tokens" forbids

Reducing the agent's *work* is always wrong. Reducing the *bytes it carries to do that work* is always right.

| ❌ Not allowed | ✅ Allowed |
|---|---|
| Capping steps or tool calls | Making the tool block lazy |
| Trimming context the agent needs | Reordering the prompt for cache hits |
| Dropping catalog entries | One-lining catalog entries, bodies on demand |
| Truncating a tool result | Chunking it behind a handle |
| Collapsing tools in a way that hurts routing | Collapsing tools that provably don't hurt routing |

The test is not "is the block smaller" but **"can the agent still find and use the thing."** Which means the gate is an eval, not a byte count.

For any bound, before adding or keeping it, answer in the PR: **what specifically breaks if it is absent?** "It costs more", "it's usually enough", "to be safe" → a cost cap; delete it. A named failure mechanism — a hang on a dead socket, a provider 400, one tenant draining another's quota → a guard; keep it, mechanism in the code. Order when they conflict: **good results > speed > token efficiency.**

## 📊 Tune by measurement — this part is not deterministic

Thresholds, budgets, how many catalog lines to render, what to inline vs load on demand: **none of these has a provably-correct value**, and a green typecheck tells you nothing. House rules:

1. **Every such number carries its derivation in a comment** — what was observed, when, and the multiple applied.
2. **Size from an observed healthy MAXIMUM × a comfortable multiple**, never from an average.
3. **Gate the change on [evals](evals.md)** — a tool-selection eval and a skill-pickup eval. A collapse or a lazy surface ships only if those are *no worse than baseline*.
4. **Re-measure before changing one.** A drifted number is worse than an untuned one, because it still looks deliberate.
5. **Ship one path** — never A/B a prompt in production: each arm doubles the untested combinations, and a bug report can't be reproduced without knowing which arm served it → [../workflow/shipping-doctrine.md](../workflow/shipping-doctrine.md).

```ts
// Derivation lives next to the number, or the number is folklore.
/** Observed healthy max silence between stream events, 30 days of prod turns: 95 s (p100).
 *  Stall fence = 95 × 2 = 190 s. Re-measure before touching. A progress fence, not a work budget. */
export const STREAM_STALL_SILENCE_MS = 190_000;
```

## 🗜️ Compact at phase boundaries — the coding session

Same budget, applied to the agent building your repo. Compact (or start fresh) when a phase ends, never in the middle of one:

| Moment | Compact? | Why |
|---|---|---|
| Research → plan written | yes | exploration is bulky; the plan is its distilled output |
| Plan → implementation | yes | plan is on disk; free the window for code |
| After a failed approach | yes | dead-end reasoning biases the next attempt |
| Debugging done → next task | yes | traces pollute unrelated work |
| Mid-implementation / mid-debug | **no** | loses paths, names, partial state you'll re-read at full price |

- **Write state to a file first** — plan + `tried_failed` + `next_step` into the plan's `status.yml` ([workflow-commands.md](../writing-for-agents/workflow-commands.md)). Survives compaction: files on disk, git, `CLAUDE.md`. Lost: everything you read, reasoned or were told in chat. An in-session task list is not a record.
- **Steer the summary:** `/compact focus on 03-api-routes.md next; see status.yml`.
- Phase boundaries are judgment, not a token threshold — compacting by percentage lands mid-implementation.

---

**Related:** [agent-work-limits.md](agent-work-limits.md) — why a *step* budget is a different thing from a token budget · [tools-and-mcp.md](tools-and-mcp.md) · [../writing-for-agents/compressed-config.md](../writing-for-agents/compressed-config.md) — the same economics, applied to the files *your* coding agent reads
