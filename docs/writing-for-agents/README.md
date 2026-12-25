# ✍️ Writing for Agents

The highest-leverage thing you can do is make a repo a place where an AI agent does excellent work. This section is the playbook — distilled from running Claude Code in production every day.

The throughline: **an agent is only as good as the context and tooling you hand it.** Each file you make it read costs tokens every turn, so write dense; each command you document saves a guess; each rule you state prevents a class of mistakes.

## Chapters

| # | File | What it covers |
|---|---|---|
| 1 | [claude-md.md](claude-md.md) | 🗂️ `CLAUDE.md` — the project brain, read every session · path-scoped `.claude/rules/` |
| 2 | [skills-commands-agents.md](skills-commands-agents.md) | 🧩 Skills (domain expertise), slash commands (workflows), subagents (specialists) |
| 3 | [permissions.md](permissions.md) | 🔓 Full power, zero prompts — quality in `bin/check` + CI; when a hook is earned, incl. refusing wait loops that never end |
| 4 | [memory-and-mcp.md](memory-and-mcp.md) | 🧠 Cross-session memory · 🔌 MCP servers · the split meta-tool MCP pattern |
| 5 | [compressed-config.md](compressed-config.md) | 🗜️ Write config files that cost fewer tokens, same signal |
| 6 | [behavioral-rules.md](behavioral-rules.md) | 🎯 Steer *how* the agent codes (assumptions, simplicity, surgical diffs) |
| 7 | [planning-and-docs.md](planning-and-docs.md) | 📐 Plan before coding · docs vs CLAUDE.md · the initial idea |
| 8 | [workflow-commands.md](workflow-commands.md) | 🛠️ `/planx` + `/feature` — plans as files, idea-to-deployed, a `/feature` for any folder, the plan-slice→agent→PR seam, PR cap by repo kind |
| 9 | [mcp-json.md](mcp-json.md) | 🔌 `.mcp.json` — the repo's MCP servers, committed, secret-free, paired with skills |
| 10 | [guards-and-gotchas.md](guards-and-gotchas.md) | 🛡️ Make the machine careful — lint guards, doctor checks, preventive rules vs the runbook |
| 11 | [output-completeness.md](output-completeness.md) | 🧾 Beat model laziness — no placeholders, no truncation, a guard that rejects them |
| 12 | [reviewer-agents.md](reviewer-agents.md) | 🔎 Reviewer agents people trust — precision gate, false-positive skip list, silent-failure lens, parallel specialist lenses, fresh-eyes loop, one reply per review thread |
| 13 | [prompts-for-weak-models.md](prompts-for-weak-models.md) | 🪶 Prompts a cheaper model can follow — same rules, flatter shape, output contracts, before/after |
| 14 | [system-prompts.md](system-prompts.md) | 📜 System prompts you ship — value per dollar, orchestrator vs worker, asking per mode, byte-stable tool surface, effort per tier |
| 15 | [facts-as-commands.md](facts-as-commands.md) | 🧮 Facts as commands — no version, count or ordinal in prose; every fact names the command that answers it; claims labelled measured/unmeasured; measurements with query, window, denominator |
| 16 | [standing-orders.md](standing-orders.md) | 🫡 What nobody has to type again — full autonomy as the default, the block to install once, what done means, the report nobody has to ask for |
| 17 | [one-line-asks.md](one-line-asks.md) | 🔎 From a sentence to the whole job — reading a prompt, what "sign in" and "nice on phone" include, the 15-line brief, a worked example |

Building with a team of agents inside one of those commands? → [../ai-agents/hive-mind.md](../ai-agents/hive-mind.md).

## TL;DR — the quick wins
80% of the value, under an hour:

1. **`CLAUDE.md` with exact commands** — test, lint, build, deploy. The agent stops guessing your CLI.
2. **Full permissions + `bin/check` in CI** — zero approval friction; unlinted code can't merge.
3. **Response + coding rules** in `CLAUDE.md` — "no preamble, lead with action, disagree when wrong" + surgical-diff rules.
4. **One lint command** — `bin/lint` auto-fixes everything.
5. **[Standing orders](standing-orders.md)**, once per machine — a one-line prompt is then enough.
6. **A committed `.mcp.json`** — every agent on the repo reaches issues, errors, the DB and the browser with zero setup.

## Anti-patterns
- A root `CLAUDE.md` past its loader's char floor — truncated mid-sentence every session → [claude-md.md](claude-md.md#two-ceilings--know-which-one-binds).
- Pasting whole files into `CLAUDE.md` — reference paths instead.
- A skill for every task — only for repeated, complex workflows.
- No tests — the agent's biggest edge is verifying its own work.
- 20 approval prompts in a row — your permission setup is wrong.
- A rule that exists only as prose when a lint guard could enforce it → [guards-and-gotchas](guards-and-gotchas.md).
- A secret inlined in `.mcp.json` — it's committed; use `${VAR}`.
