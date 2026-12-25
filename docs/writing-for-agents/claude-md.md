# 🗂️ CLAUDE.md — The Project Brain

`CLAUDE.md` is the single most important file in any repo. The agent reads it **every session**, and it shapes every decision. Get it right and everything downstream gets easier.

## What goes in it
- **Project structure** — directory tree, purpose of each folder.
- **Tech stack** — what each piece is and its non-obvious constraint. Versions live in pin files (`.tool-versions`, `package.json`, lockfile) and a command that reads them, never in prose → [facts-as-commands.md](facts-as-commands.md).
- **All runnable commands** — exact CLI, not descriptions.
- **Architecture decisions** — "business logic in `src/services/`, controllers are thin."
- **Auth model & roles.**
- **Database conventions** — ID types, naming, patterns.
- **Testing strategy** — frameworks, commands, what to test.
- **Infrastructure** — hosting, CI/CD, deploy flow.

## Actionable, not aspirational
Don't write "we value clean code." Write the constraint:

> Business logic belongs in `app/services/<domain>/` following the `Domain::Action` pattern. Controllers are thin — parse, call service, render. Models handle persistence only.

Lead with the constraint, not a tour. The agent reads it to decide the *next action*, not to learn history.

## Exact commands — the agent can't guess your CLI
```bash
bun test                     # unit tests
bun run test:integration     # integration tests
bun run lint:fix             # auto-fix lint
bun run typecheck            # type check
bin/dev                      # boot local stack
scripts/deploy production    # deploy
```

## Document the WHY when non-obvious
- "N+1 prevention: NEVER write manual eager loading — the ORM plugin handles it."
- "Always use domain-specific error classes, never generic `Error`/`Exception`."

## Two ceilings — know which one binds
It's read every turn, and two different limits cut it. Neither implies the other.

| Ceiling | Whose | Enforced by | Past it |
|---|---|---|---|
| **Lines per page** (e.g. 800, every agent page incl. `.claude/**`) | yours — an authoring budget | a script in the gate that fails the page | the check goes red |
| **Chars of the root brain file** (a loader's floor, e.g. 12,000) | the harness or platform that injects the file into a prompt | the loader, at read time | the file is **truncated** — silently, or behind a marker — mid-sentence |

- **Which binds first is a property of the page's shape.** Dense prose (~70 chars a line) hits a 12,000-char floor around line 170, hundreds of lines under an 800-line cap. A table of short rows does the reverse.
- **Measure the root file in chars**, with a test against the loader's constant — not by eye, not in lines.
- **Keep the root an index**; grow the linked page instead. A nested page loaded on demand pays only the line cap.
- **Never widen the loader's floor to fit your page** — it is the budget every session on the smallest context window runs on.

See [compressed-config.md](compressed-config.md) for how to compress without losing signal.

## ⚖️ A byte cap a script enforces
An authoring ceiling in bytes, per file kind, red in the gate — never one a loader truncates first, so pick it under any floor that [binds](#two-ceilings--know-which-one-binds). `As of 2026-12`, one agent-built framework holds:

| File | Cap | Enforced by |
|---|---|---|
| root `CLAUDE.md` | 16 KB | `bun run scripts/claude-md-size.ts` in the gate — red with an `OVERSIZE` code |
| each package `CLAUDE.md` | 24 KB, or a per-file pin with a reason | same script |
| a slash command file (`.claude/commands/*.md`) | 16 KB | same script — every invocation reads it whole |

What leaves when a file hits its cap:

| Cut | Goes to | Leaves behind |
|---|---|---|
| reasoning, decision history, "why we stopped doing X" | `docs/history/<topic>.md`, headed **"Nothing here is a current fact"** — every current fact is a command in the root fact table | the rule, plus a link |
| a rule's long form from a package file | `docs/history/<package>-<topic>.md`, verbatim | **a one-line rule**, marked (e.g. `†`) — the package file wins where they differ |
| incident narrative from a slash command | `docs/history/<command>.md`: a table, one row per rule → the incident that caused it | the rule alone |

- **Never cut the rule itself** — only its prose. An agent obeys the line in the file it loaded, not the history page it didn't.
- **The rule → incident table** stops a later edit "simplifying away" a rule that reads arbitrary: `never bare git remote -v` → a remote cloned by CI embeds a token and prints it. Rows are append-only.
- A history page is never quoted as current state; facts → [facts-as-commands.md](facts-as-commands.md).

Budget tests for the agent's other standing context (tool schemas, skill catalog): [context-budget.md](../ai-agents/context-budget.md#the-three-standing-costs).

## Keep it small — index, don't inline
The root file is a **router, not an encyclopedia.** Put the always-needed rules + exact commands inline; for everything deep, **point at where it lives** so the agent loads it *only when relevant*. `CLAUDE.md` is read every turn; `docs/` is read on demand — that split is what keeps it lean ([planning-and-docs](planning-and-docs.md)).

```markdown
## Where to look (load on demand)
- Architecture → `docs/architecture/` · decisions (why X, not Y) → `docs/decisions/` ([decision-records](../workflow/decision-records.md))
- API reference        → `docs/api.md`
- Deploy runbook       → `docs/deploy.md`
- Auth model           → `packages/auth/CLAUDE.md`
- Per-app specifics    → `apps/<app>/CLAUDE.md`
- Scripts catalog      → run `bun scripts/help.ts`
```

Rules:
- **Reference, don't paste.** `Webhook flow → src/payments/stripe_webhook.ts` beats pasting the code.
- **Push detail down to where it's used** — a per-subdir `CLAUDE.md` next to the code it describes; the root just names it. Same [layered pattern](#layered-claudemd-monorepo) as a monorepo.
- **One source of truth.** If it's in a doc, link the doc — don't duplicate it in `CLAUDE.md` (two copies drift).
- **A link earns its place** only if the agent will need that detail sometime. Otherwise drop it.

> **Same principle for scripts.** Don't list every script in `CLAUDE.md` — expose a `scripts/help.ts` catalog and a `scripts/lib/` of reusable modules; `CLAUDE.md` just says "run `bun scripts/help.ts`." The doc stays small, the agent discovers depth on demand → [../developer-experience/dx-scripts.md](../developer-experience/dx-scripts.md).

### CLAUDE.md vs AGENTS.md — symlink for one source of truth
Same file, two names — `CLAUDE.md` is read by Claude Code; `AGENTS.md` is the cross-tool convention other agents read. **Don't maintain two copies — symlink them** so there's exactly one source of truth:
```bash
ln -s CLAUDE.md AGENTS.md      # AGENTS.md → CLAUDE.md; edit one, both update
git add AGENTS.md              # git stores the symlink itself
```

### Symlink all shared AI config
Apply the same `ln` trick to anything an agent reads that should be identical across a project — so you edit once and every consumer sees it:
- **`AGENTS.md` → `CLAUDE.md`** (above).
- **Per-app files that mirror the root** in a [monorepo](../architecture/monorepo.md): if every app should see the org rules, symlink rather than copy.
- **Shared skills/commands:** keep canonical ones in a root `.claude/` and symlink the dir (or individual files) into apps that need them:
  ```bash
  ln -s ../../.claude/skills/deploy apps/web/.claude/skills/deploy
  ```
- **The gold standards themselves:** symlink this repo's docs into a project so the agent reads them in-tree:
  ```bash
  ln -s ../gold-standards-in-ai/docs docs/standards
  ```

Rules:
- **One real file, many symlinks** — never duplicate; copies drift, symlinks can't.
- **Use relative symlinks** inside a repo so they resolve after clone anywhere.
- **Symlinks-in-git just work** because [everyone's on a Linux dev VPS](../developer-experience/dev-vps.md) — no Windows checkout quirk. (Set `git config core.symlinks true`.)
- The content rules in this doc apply to whatever the canonical file is.

## Preventive rules — the section that earns its tokens

Beyond commands and layout, the highest-value block in a mature `CLAUDE.md` is a list of **rules that bite before any symptom appears** — the ones an agent would otherwise violate *while writing new code*, with no error message to warn it.

The test for inclusion: **"would an agent write this bug without the rule?"** If the answer is "no — it would only hit it while debugging," it belongs in `docs/gotchas.md` instead → [guards-and-gotchas.md](guards-and-gotchas.md#where-knowledge-lands-claudemd-vs-docsgotchasmd).

Write each as **mechanism + cost**, not manners, and name the guard that enforces it:

```markdown
## Preventive rules (these bite before any symptom appears)
- **No queue key may contain `:`.** It's the key separator: an id with one makes a sweep silently
  enqueue 0 jobs. Build ids with `-`, go through `QueueRegistry.enqueue`. Guard: `scripts/lint/no-unguarded-bullmq-id.ts`.
- **A migration is DDL.** It never seeds business rows and never rewrites existing ones — it applies
  once, forever, everywhere, and can't be taken back. Rows → the seed layer. Rewrites → a backfill.
- **Local is Postgres, production is Yugabyte** — a YSQL violation is green on BOTH gates and red in
  the deploy, after merge. Guard: `scripts/lint/migration-ysql-compat.ts`.
- **Never `git stash` here.** Agents share this checkout; the stash is one global stack.
```

Every entry that *can* be mechanized names its guard — the prose is then a shortcut, not the enforcement.

## Response rules belong at the top
Behavioral instructions shape output style across the whole session:

```markdown
## Response Rules
- Execute. No preamble. No "I'll start by…". No restating the task.
- Lead with action or answer. Reasoning after, only if non-obvious.
- Parallel tool calls when independent.
- Read before speculating.
- Disagree when the user is wrong. State the correction.
- Terse. Fragments OK. Code/commands/paths stay exact.
- End summary: 1–2 sentences max.
```

This alone cuts ~30% of output tokens. Add coding behavior rules too → [behavioral-rules.md](behavioral-rules.md). Autonomy, merging and reporting are the owner's, the same in every repo → [standing-orders.md](standing-orders.md), in `~/.claude/CLAUDE.md`.

## Layered CLAUDE.md (monorepo)
```
workspace/
├── CLAUDE.md              # org-level: stack, repo categories, cross-repo rules
└── repos/
    ├── backend/CLAUDE.md  # project: architecture, commands
    └── frontend/CLAUDE.md # different stack, same pattern
```
The agent loads both, root → project. Keep each layer to its own scope — no duplication. See [../architecture/monorepo.md](../architecture/monorepo.md).

## 📐 Rules scoped by file type — `.claude/rules/`
Directory layering scopes by *where* the code lives. Mixed-language repos (Rust core + Swift + Kotlin + TS) also need scoping by *what* the file is — the Swift rules are noise while editing a migration. Put them in `.claude/rules/*.md` with a `paths:` glob; Claude Code loads the file only when the agent Reads/Writes/Edits a match. As of 2026-10 ([docs](https://code.claude.com/docs/en/memory#path-specific-rules)).

```
.claude/rules/
├── common.md          # no paths → loads at launch, like CLAUDE.md
├── rust.md            # paths: ["**/*.rs", "**/Cargo.toml"]
├── swift.md           # paths: ["apps/ios/**/*.swift"]
├── kotlin.md          # paths: ["apps/android/**/*.{kt,kts}"]
└── typescript.md      # paths: ["**/*.{ts,tsx}"]
```

```markdown
---
paths:
  - "**/*.rs"
  - "**/Cargo.toml"
---

# Rust
- Errors: `thiserror` enums in libs, `anyhow` only in bins. No `unwrap()` outside tests.
  Overrides common.md "custom error classes" — Rust has no classes; the enum is the type.
- `cargo clippy -- -D warnings` + `cargo test -p <crate>` for the crate you touched.
```

| Rule | Why |
|---|---|
| `common.md` = language-agnostic principles, no code samples | loads every session; keep it as lean as root `CLAUDE.md` |
| One file per language/domain, extends common | specific detail loads only when relevant |
| Override stated explicitly in the language file ("common says X; here Y") | conflicting rules get followed arbitrarily — no implicit precedence |
| `paths` is the only frontmatter field read; bad YAML → loads unconditionally | check with `/context` that it's lazy |
| Subdirs fine (`rules/frontend/`), discovered recursively | |
| Still name the guard (`clippy`, `swiftlint`, `ktlint`, lint script) | prose is the shortcut, the gate is enforcement |

Choose: per-directory `CLAUDE.md` when the boundary is an app/package; `.claude/rules/` with `paths:` when it's a file type spread across the tree.

## Self-updating
Add an `/update-claude` slash command so the agent refreshes `CLAUDE.md` when features land. Stale docs are worse than missing ones — [planning-and-docs.md](planning-and-docs.md#docs-decay).

## Section order that works in production
A mature root `CLAUDE.md` in this house style, in this order — each section earns its place by changing the *next action*:

| # | Section | Holds |
|---|---|---|
| 1 | Response rules | how it talks: no preamble, lead with action, disagree when wrong |
| 2 | Coding rules | fail fast · simplicity · surgical · verifiable done · proactive · [how to say no](behavioral-rules.md#-proactive--but-about-the-problem-not-the-diff) |
| 3 | Project | what the product is, what it optimizes for, the doctrine decisions that outrank instinct |
| 4 | Monorepo table | one row per app/package: path · what · stack |
| 5 | Stack | runtime, framework, DB, queue — with the non-obvious constraint on each; versions as commands, not numbers ([facts-as-commands](facts-as-commands.md#-the-fact-table)) |
| 6 | The loop | the exact inner-loop and full-gate commands, and which to prefer |
| 7 | Commands | copy-pasteable, grouped by scope (root · per workspace · DB · infra) |
| 8 | Code patterns | layering, where SQL lives, DI, file-size limit |
| 9 | Hard boundaries | the handful of things that are never OK |
| 10 | **Preventive rules** | the bite-before-symptom list above |
| 11 | Docs index | one line per architecture doc: *read this before touching that area* |
| 12 | PR conventions | branch naming, commit format, one concern per PR |
| 13 | What NOT to build | deferred scope + **rejected** ideas, with the reason (a rejected idea keeps coming back without one) |

Sections 3, 9, 10, and 13 are what a generic "good practices" file lacks — they're the ones that stop an agent doing something locally reasonable and globally wrong.

## Minimal skeleton
```markdown
# <App>

<one line: framework · db · cache · what it is>

## Response Rules
- …

## Architecture
- Business logic → `src/services/<domain>/`
- Controllers: thin. Models: persistence only.
- Custom errors only. Files ≤800 lines.

## Commands
bun test            # tests
bun run lint:fix    # lint
bin/dev             # local stack

## Layout
- `apps/*`     user-facing apps
- `packages/*` shared domain + infra

## Rules
- SOLID/SRP. Tests required. Surgical diffs.
```
