# 🤖 Building AI Agents

Patterns for building agents — the systems that *do the work* — with the AI Agent SDK. Vendor-neutral; defaults to the latest Claude models and an OpenAI-compatible provider layer.

| File | Topic |
|---|---|
| [agent-sdk.md](agent-sdk.md) | 🧬 The agent loop, tools, structured output, streaming, retries |
| [orchestration.md](orchestration.md) | 🎼 Multi-agent: Planner → Worker → Reviewer, autonomous loops, model tiers, z.ai subs |
| [hive-mind.md](hive-mind.md) | 🐝 Running a team of agents — when to hive, worktrees: when, the file set as the lock, the WHY + 9-point brief, rules from many-agent runs and one very large PR, interrogate the report |
| [multi-agent-ops.md](multi-agent-ops.md) | 🧰 Many agents on one machine — memory ledger, workers = min(CPU, memory), shared vs dedicated-CI mode, core cap, load and pressure, branch and image hygiene, verifying `main` after merge |
| [tools-and-mcp.md](tools-and-mcp.md) | 🔧 Tool design + MCP integration, what the 2026-07-28 spec changed, audited capability access |
| [mcp-docs-for-agents.md](mcp-docs-for-agents.md) | 📖 Teach *their* agent to use *your* MCP server — recipes as prose (branches, bounded loops, retries), the `docs` tool, editable markdown |
| [mcp-write-safety.md](mcp-write-safety.md) | 🛡️ MCP writes that hosts and directories trust — read/write/delete split + annotations, `live:false` previews, required `confirmed_by_user` on destructive commits, audited claims |
| [a2a.md](a2a.md) | 🤝 A2A — another company's agent hands yours work: sign-in, the public card, tasks, one permission system shared with MCP |
| [agent-work-limits.md](agent-work-limits.md) | 🔓 Freedom + access — never cap the work, wire it to everything, stall-fence instead |
| [maintainer-token-spend.md](maintainer-token-spend.md) | 🪙 AI-maintainer token spend — measure by lane, kill no-op schedules and same-input reruns, cadence over caps |
| [context-budget.md](context-budget.md) | 🧮 The standing context, prompt-cache prefix order, hot reload without a cold cache, lazy surfaces, tool search and programmatic calling, chunked external results |
| [harness-techniques.md](harness-techniques.md) | 🧰 Harness techniques — tokens saved and weak models finishing, meter first, every clip leaves a door |
| [evals.md](evals.md) | 📏 Evals — capability vs regression, pass@k vs pass^k, graders from code checks to LLM judge, run before merge |
| [untrusted-input.md](untrusted-input.md) | 🧪 Everything an agent reads is data — lethal trifecta, reader/actor split, repo config as executable surface |
| [done-judge.md](done-judge.md) | ⚖️ The done judge — a separate call grades tool results against the goal, gaps become the next turn, the judge itself is tested |
| [long-runs.md](long-runs.md) | 🌙 Long runs — outages as pauses, state on disk, a warm cache, loops told apart from work, the checklist before you walk away |
| [shell-tool.md](shell-tool.md) | 🐚 The shell tool — spawn it so it cannot ask, kill for silence, accept the calls models already make |
| [media-generation.md](media-generation.md) | 🎬 Images, video, music, speech — OpenRouter or Kubeez, one provider layer, every job polled and cached |

## Building blocks
- **SDKs:** the **Vercel AI SDK** (`ai` + `@ai-sdk/*`) for the loop and tools; the **Claude Agent SDK** / Anthropic SDK when you want Claude's native agent surface; `@openrouter/ai-sdk-provider` for provider routing.
- **Models:** prefer the latest Claude (Opus/Sonnet/Haiku/Fable) for the hard reasoning; cheaper tiers for mechanical steps.
- **Providers:** abstract behind one interface so you can swap providers per tier and per cost target. **OpenRouter** is the default router — one key reaches almost every model (LLMs *and* [generated media](media-generation.md)); **z.ai** subscriptions are great for the high-volume coding tier; Anthropic direct / OpenAI when you want first-party.

## Living examples (public org repos)
- [`ai-task-master`](https://github.com/developerz-ai/ai-task-master) — autonomous task orchestrator, Planner/Worker/Reviewer on the Vercel AI SDK + OpenRouter.
- [`claude-task-master`](https://github.com/developerz-ai/claude-task-master) — keep an agent working until a goal is met.
- [`db-mcp-gateway`](https://github.com/developerz-ai/db-mcp-gateway) — audited, SSO-gated DB access as an MCP server (Rust).
- [`ai-designer`](https://github.com/developerz-ai/ai-designer) — chat-to-redesign Chrome extension shipping real code via MCP (Bun + WXT + SolidJS + Vercel AI SDK).
- [`nexus-engine`](https://github.com/developerz-ai/nexus-engine) — AI-first, spec-driven game engine.

## The core idea
An agent is a **loop**: model → picks a tool → tool runs → result feeds back → repeat until a stop condition. Everything else (multi-agent orchestration, providers, memory, MCP) is structure around that loop. Start at [agent-sdk.md](agent-sdk.md).
