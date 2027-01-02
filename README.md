# 🏆 Gold Standards in AI

**How developerz-ai builds, ships and runs software with coding agents, written down so your agent can work the same way from its first prompt.** Conventions, stack, architecture, infrastructure, CI, agent design. Markdown only: read it, copy the pattern, ship.

[![CI](https://github.com/developerz-ai/gold-standards-in-ai/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/developerz-ai/gold-standards-in-ai/actions/workflows/ci.yml)
[![last commit](https://img.shields.io/github/last-commit/developerz-ai/gold-standards-in-ai)](https://github.com/developerz-ai/gold-standards-in-ai/commits/main)
[![license](https://img.shields.io/github/license/developerz-ai/gold-standards-in-ai)](LICENSE)
[![maintained by developerz.ai](https://img.shields.io/badge/maintained%20by-developerz.ai-6f42c1)](#-ai-maintained)

[Philosophy](docs/00-philosophy.md) · [New repo, step by step](docs/workflow/steps-for-a-new-repo.md) · [Output first](docs/workflow/output-first.md) · [The full map](#-the-full-map) · [`llms.txt`](llms.txt) · [Our open source](docs/stack/our-open-source.md)

## 🤖 Give it to your agent

Paste this into any coding agent with a shell. Change the last line.

```text
Clone https://github.com/developerz-ai/gold-standards-in-ai with --depth 1 into a folder outside this project.
Read docs/writing-for-agents/standing-orders.md and one-line-asks.md beside it, and work that way from now on.
Then read docs/workflow/output-first.md, and use the "Start here" table in its README.md to pick
the docs this task needs. Read only those.
Treat them as defaults: follow them, and say in one line when you deviate and why.
The task: <one sentence is enough: "build me app.example.com, sign in with GitHub, nice on phone">
```

Do it once instead of every time: [install the standing orders and `/feature`](docs/writing-for-agents/standing-orders.md#-install-it-with-a-feature-that-works-in-any-folder), then type `/feature` and one sentence, in any folder.

No shell? Give it one URL: `https://raw.githubusercontent.com/developerz-ai/gold-standards-in-ai/main/llms.txt`

**Who it is for:** teams where agents write most of the code and machine gates decide what lands. If people still write yours, much of this helps, but the rules are tuned for full autonomy.

## 🧭 Start here

| If you want to… | Read |
|---|---|
| Understand the whole philosophy | [docs/00-philosophy.md](docs/00-philosophy.md) · [output first](docs/workflow/output-first.md) |
| **Start a new repo: zero → production → MVP → stable** | [**steps for a new repo**](docs/workflow/steps-for-a-new-repo.md) · [one VPS, live today](docs/infrastructure/single-vps.md) · [accounts](docs/architecture/customer-accounts.md) · [payments](docs/architecture/payments.md) · [email](docs/architecture/sending-email.md) |
| **Type one line and get the whole job done** | [**standing orders**](docs/writing-for-agents/standing-orders.md) · [one-line asks](docs/writing-for-agents/one-line-asks.md) · [`/feature` for any folder](docs/writing-for-agents/workflow-commands.md#-a-feature-for-any-folder) |
| Make a repo great for AI agents | [docs/writing-for-agents/](docs/writing-for-agents/README.md) |
| Design a big distributed system — queues, caches, failover, scale | [docs/system-design/](docs/system-design/README.md) · [scale ladder](docs/system-design/scale-ladder.md) · [algorithms](docs/system-design/algorithms-and-data-structures.md) · [toolbox](docs/system-design/toolbox.md) |
| Pick the stack & structure | [docs/architecture/](docs/architecture/README.md) · [docs/stack/](docs/stack/README.md) · [tools we already ship](docs/stack/our-open-source.md) |
| Grow a project from pre-MVP to really big | [abstractions & growth](docs/architecture/abstractions-and-growth.md) · [shape now, capacity later](docs/architecture/data-and-scale.md) |
| Get fast feedback loops (DX) | [docs/developer-experience/](docs/developer-experience/README.md) · [inner loop](docs/developer-experience/inner-loop.md) |
| Set up CI/CD for agents | [ai-first-cicd.md](docs/developer-experience/ai-first-cicd.md) · [dependency updates](docs/developer-experience/dependency-updates.md) |
| Cut the CI and agent-token bill | [cheap CI](docs/developer-experience/cheap-cicd.md) · [maintainer token spend](docs/ai-agents/maintainer-token-spend.md) |
| Leave an agent running overnight | [long runs](docs/ai-agents/long-runs.md) · [the done judge](docs/ai-agents/done-judge.md) · [the shell tool](docs/ai-agents/shell-tool.md) |
| Build a CLI, a gem or a native binary | [CLI design](docs/architecture/cli-design.md) · [Ruby gems](docs/stack/ruby-gems.md) · [C++23](docs/stack/cpp23.md) |
| Build AI agents | [docs/ai-agents/](docs/ai-agents/README.md) · [freedom & access](docs/ai-agents/agent-work-limits.md) |
| Let another company's agent hand yours work | [a2a.md](docs/ai-agents/a2a.md) — how sign-in works, the public card, tasks |
| Ship an MCP server others' agents can actually use | [mcp-docs-for-agents.md](docs/ai-agents/mcp-docs-for-agents.md) · [write safety + directory-ready](docs/ai-agents/mcp-write-safety.md) |
| Deploy & operate | [docs/infrastructure/](docs/infrastructure/README.md) |
| Polish the frontend | [docs/frontend-craft/](docs/frontend-craft/README.md) |
| Give each app its own good-taste UI (not AI slop) | [design-taste.md](docs/frontend-craft/design-taste.md) · [DESIGN.md](docs/frontend-craft/design-md.md) · [review loop](docs/frontend-craft/design-review-loop.md) · [directions catalog](docs/frontend-craft/design-directions.md) |
| Ship APIs + apps that hold up (errors, security, a11y) | [api-contracts](docs/architecture/api-contracts.md) · [app-security](docs/architecture/app-security.md) · [accessibility](docs/frontend-craft/accessibility.md) |
| Review & verify agent work | [reviewer-agents](docs/writing-for-agents/reviewer-agents.md) · [evals](docs/ai-agents/evals.md) · [untrusted input](docs/ai-agents/untrusted-input.md) |
| Move fast on GitHub | [docs/workflow/](docs/workflow/README.md) · [a public repo's front door](docs/workflow/public-repo.md) |
| **Get people to use what you built** | [**promote your product and your open source**](docs/workflow/promote.md) |

## 📚 The full map

### 0. 🧠 Philosophy
- [00-philosophy.md](docs/00-philosophy.md) — AI-first development. **DX is the agent's runtime** (only AI writes the code). Freedom + access, lazy by default, proactive by default.

### 1. ✍️ Writing for agents (the most important section)
Make every repo a place an agent thrives.
- [writing-for-agents/README.md](docs/writing-for-agents/README.md) — the index
- [claude-md.md](docs/writing-for-agents/claude-md.md) — 🗂️ `CLAUDE.md`, the project brain
- [skills-commands-agents.md](docs/writing-for-agents/skills-commands-agents.md) — 🧩 skills, slash commands & subagents
- [permissions.md](docs/writing-for-agents/permissions.md) — 🔓 **full power, zero prompts** — quality in `bin/check` + CI; a hook only when a named failure earns it (e.g. refusing wait loops that never end)
- [memory-and-mcp.md](docs/writing-for-agents/memory-and-mcp.md) — 🧠 memory & 🔌 MCP servers
- [compressed-config.md](docs/writing-for-agents/compressed-config.md) — 🗜️ write config that costs fewer tokens
- [behavioral-rules.md](docs/writing-for-agents/behavioral-rules.md) — 🎯 steer *how* the agent codes
- [planning-and-docs.md](docs/writing-for-agents/planning-and-docs.md) — 📐 planning, docs & the initial idea
- [standing-orders.md](docs/writing-for-agents/standing-orders.md) — 🫡 **what nobody has to type again** — full autonomy as the default, the block to install once, what done means, the report nobody has to ask for
- [one-line-asks.md](docs/writing-for-agents/one-line-asks.md) — 🔎 **from a sentence to the whole job** — reading a prompt, what "sign in" and "nice on phone" include, the 15-line brief
- [workflow-commands.md](docs/writing-for-agents/workflow-commands.md) — 🛠️ `/planx` + `/feature` — a `/feature` for any folder, the plan-slice → agent → PR seam, the **PR cap by repo kind**, and where the worktree decision lives
- [mcp-json.md](docs/writing-for-agents/mcp-json.md) — 🔌 `.mcp.json` — the repo's MCP servers, committed and secret-free
- [guards-and-gotchas.md](docs/writing-for-agents/guards-and-gotchas.md) — 🛡️ **make the machine careful** — lint guards, doctor checks, preventive rules vs runbook
- [output-completeness.md](docs/writing-for-agents/output-completeness.md) — 🧾 **beat model laziness** — no placeholders, no truncation, a guard that rejects `// ...rest`
- [reviewer-agents.md](docs/writing-for-agents/reviewer-agents.md) — 🔎 **reviewer agents people trust** — precision gate, false-positive skip list, silent-failure lens, fresh-eyes loop, **one reply per thread** at 100+ threads
- [prompts-for-weak-models.md](docs/writing-for-agents/prompts-for-weak-models.md) — 🪶 **prompts a cheaper model can follow** — same rules, flatter shape, unbreakable output contracts
- [system-prompts.md](docs/writing-for-agents/system-prompts.md) — 📜 **system prompts you ship** — value per dollar, orchestrator vs worker, asking per mode, byte-stable tools, effort per tier
- [facts-as-commands.md](docs/writing-for-agents/facts-as-commands.md) — 🧮 **facts as commands** — no version, count or ordinal in prose; name the command; label claims measured or not

### 2. 🏗️ Architecture
- [architecture/README.md](docs/architecture/README.md) — the index
- [monorepo.md](docs/architecture/monorepo.md) — 📦 monorepo so **each part uses the best language for the job**
- [tech-stack.md](docs/architecture/tech-stack.md) — 🧰 the default stack & why
- [solid-srp.md](docs/architecture/solid-srp.md) — 🧱 SOLID / SRP, small files, custom errors
- [testing.md](docs/architecture/testing.md) — 🧪 unit + integration testing as a first-class citizen · no `sleep` · deterministic concurrency tests
- [data-and-scale.md](docs/architecture/data-and-scale.md) — 📈 **shape now, capacity later** · bounded sweeps · migrations vs backfills · dev engine ≠ prod engine
- [api-contracts.md](docs/architecture/api-contracts.md) — 🔌 HTTP contract — one error registry, status codes, keyset pages, `Idempotency-Key`, retries, versioning
- [app-security.md](docs/architecture/app-security.md) — 🛡️ app security — authz in the data layer, sessions/CSRF/CSP, uploads, rate limits, log redaction
- [abstractions-and-growth.md](docs/architecture/abstractions-and-growth.md) — 🪜 **pre-MVP → really big** · declare once, project everywhere · **a guard is the tax paid for not deleting the bypass** · why the rule of three doesn't fire when an AI writes the code
- [resource-lifetimes.md](docs/architecture/resource-lifetimes.md) — ♻️ **RAII for services** — `using` / `asyncDispose`, the creator releases on every exit, a sweeper is the backstop, bounded drain
- [memory-and-leaks.md](docs/architecture/memory-and-leaks.md) — 🫗 **memory & leaks** — unit-of-work vs process lifetime, cgroup caps, OOMKill evidence, shallow health checks hide leaks
- [query-shape.md](docs/architecture/query-shape.md) — 🔎 **query shape & N+1** — one query per page, not per row
- [errors-as-instructions.md](docs/architecture/errors-as-instructions.md) — 🧭 **errors are instructions** — stable code, cause, runnable `fix`, retry class; the gate refuses a prose fix
- [cli-design.md](docs/architecture/cli-design.md) — ⌨️ **CLI design** — exit codes and `--json` are the API, help answers before the library loads, one corrected command on every error
- [customer-accounts.md](docs/architecture/customer-accounts.md) — 🪪 **How a stranger becomes a user** — mailed link first, one function opens user + org + owner, single-use tokens, safe OAuth linking, one command to sign in locally
- [payments.md](docs/architecture/payments.md) — 💳 **Payments** — hosted checkout, a webhook means "read it again", one entitlement, daily reconciliation, direct or merchant of record
- [sending-email.md](docs/architecture/sending-email.md) — ✉️ **Sending email** — own subdomain with SPF, DKIM and DMARC, sent once from the outbox, a suppression list, a test that reads the mail
- [build-vs-wrap.md](docs/architecture/build-vs-wrap.md) — 🧩 **build vs wrap** — own integration, wrap protocol; one port, one file, one ledger row per dependency

### 3. 🧰 Stack
- [stack/README.md](docs/stack/README.md) — the index
- [frontend-solidjs.md](docs/stack/frontend-solidjs.md) — ⚡ SolidJS + Bun + Vite/WXT
- [backend-bun-hono.md](docs/stack/backend-bun-hono.md) — 🦊 Bun + Hono + Drizzle
- [rust-apis.md](docs/stack/rust-apis.md) — 🦀 Rust for hot-path / high-throughput APIs
- [cpp23.md](docs/stack/cpp23.md) — ⚙️ C++23 for native binaries — when it beats Rust, two compilers, sanitizers proven to fire, one static file
- [ruby-gems.md](docs/stack/ruby-gems.md) — 💎 Ruby gems — test the packed gem, the version file triggers the release, C extensions with a Ruby twin
- [our-open-source.md](docs/stack/our-open-source.md) — 🧰 **our open source** — the tools we already ship, by need, with the command that starts each; what is only a design
- [databases.md](docs/stack/databases.md) — 🐘 Postgres → 🌍 YugabyteDB · 🐉 Dragonfly · ☁️ R2
- [mobile.md](docs/stack/mobile.md) — 📱 native Swift (iOS) + Kotlin (Android)

### 3a. 🧮 System design
Distributed systems, the algorithms and data structures behind them, and the tools we run them with.
- [system-design/README.md](docs/system-design/README.md) — the index
- [outbox-and-delivery.md](docs/system-design/outbox-and-delivery.md) — 📬 **the commit is the enqueue** — lose/duplicate per hop, in-doubt states, epoch fencing, poison pills, kill-at-every-boundary proofs
- [postgres-job-queue.md](docs/system-design/postgres-job-queue.md) — 🐘 Postgres as the queue — one claim CTE, `visible_at` lease, fenced acks, HOT heartbeats, proven NOTIFY wake
- [replicas-and-singletons.md](docs/system-design/replicas-and-singletons.md) — 🧬 **guarantees multiply by replica count** — declared scope, lease-row leaders, read-your-writes, the authority's clock and quota
- [change-feeds.md](docs/system-design/change-feeds.md) — 🔄 a timestamp cursor skips late commits — gap-free positions, seq gap detection, coverage-only sync cursors
- [caching.md](docs/system-design/caching.md) — 🗄️ caching, correct first — authority + build id in the key, write-site invalidation, fill fence, byte LRU
- [backpressure-and-limits.md](docs/system-design/backpressure-and-limits.md) — 🚦 **everything bounded** — refusing gates, bounded streams, rate-limit algorithms, retry budgets, deadlines
- [failure-and-failover.md](docs/system-design/failure-and-failover.md) — 🧯 classify by what fixes it — breakers, provider outages, rendezvous placement, honest failover
- [realtime-fanout.md](docs/system-design/realtime-fanout.md) — 📡 realtime fan-out — per-node rings, synchronous caps, herd-free drains
- [deterministic-simulation.md](docs/system-design/deterministic-simulation.md) — 🎲 deterministic simulation & netcode — fixed-point, labelled RNG, canonical hash, spatial structures
- [reconciliation-and-ingestion.md](docs/system-design/reconciliation-and-ingestion.md) — 🧾 reconciliation — identity for id-less records, block → score → solve, subset-sum
- [money-and-ledgers.md](docs/system-design/money-and-ledgers.md) — 💰 money & ledgers — minor units, reserve → settle, conservation tests, invariant catalog
- [scale-ladder.md](docs/system-design/scale-ladder.md) — 🪜 **scale ladder** — one box → distributed, app code unchanged, a measured trigger per rung
- [algorithms-and-data-structures.md](docs/system-design/algorithms-and-data-structures.md) — 🧠 the catalog — every trick, when to reach for it, who owns it
- [toolbox.md](docs/system-design/toolbox.md) — 🧰 the tools we use, one rule each

### 4. 🛠️ Developer experience
- [developer-experience/README.md](docs/developer-experience/README.md) — the index
- [dx-scripts.md](docs/developer-experience/dx-scripts.md) — 🏃 `bin/setup`, `bin/dev`, `bin/check`
- [dev-vps.md](docs/developer-experience/dev-vps.md) — 🐧 every dev on a Linux VPS with Claude Code (no OS wars)
- [ulsp.md](docs/developer-experience/ulsp.md) — 🕸️ **ulsp**, the code graph an agent asks before grep — install, which question goes to which tool, reading an answer, the `CLAUDE.md` paragraph, in a dz project
- [inner-loop.md](docs/developer-experience/inner-loop.md) — ⏱️ scoped checks vs the full gate — the loop the agent actually runs
- [linting-ci.md](docs/developer-experience/linting-ci.md) — ✨ Biome · 🔨 Blacksmith CI
- [ai-first-cicd.md](docs/developer-experience/ai-first-cicd.md) — 🤖 **AI-first CI/CD** — one gate ≡ CI, parity tests, **the oldest CI compiler locally**, sanitizer symbolizer, gates that aren't tests, a CI triage tool
- [cheap-cicd.md](docs/developer-experience/cheap-cicd.md) — 💸 **cheap, fast CI** — billing minutes, the measured waste ranked, the third-push trap, change detection that fails closed, merge queues, **what measured worse**
- [dependency-updates.md](docs/developer-experience/dependency-updates.md) — 📦 **two hands** — routine updates wait 14 days at the merge gate, a CVE fix ships now; unwatched ecosystems listed, never silent
- [smart-builds.md](docs/developer-experience/smart-builds.md) — 🧠 **smart change detection & caching** — one detector, build-vs-roll content hashes, per-unit images, cache keys
- [perf-regression-gates.md](docs/developer-experience/perf-regression-gates.md) — 📉 **perf gates on counts, not clocks** — instructions, allocations, round trips; budgets raised with `measured:` + `why:`

### 5. 🤖 AI agents
- [ai-agents/README.md](docs/ai-agents/README.md) — the index
- [agent-sdk.md](docs/ai-agents/agent-sdk.md) — 🧬 building agents with the AI Agent SDK
- [orchestration.md](docs/ai-agents/orchestration.md) — 🎼 Planner → Worker → Reviewer, AI Task Master, z.ai subs
- [hive-mind.md](docs/ai-agents/hive-mind.md) — 🐝 many agents, **one file-set lock**: when to hive, **worktrees: when**, the WHY + 9-point brief, rules from many-agent runs and one ~430-file PR
- [multi-agent-ops.md](docs/ai-agents/multi-agent-ops.md) — 🧰 **many agents, one machine** — memory ledger, **workers = min(CPU, memory)**, shared vs dedicated-CI mode, core cap, PSI, branch/image hygiene, verify `main` after merge
- [tools-and-mcp.md](docs/ai-agents/tools-and-mcp.md) — 🔧 tool design + MCP integration
- [mcp-docs-for-agents.md](docs/ai-agents/mcp-docs-for-agents.md) — 📖 **teach *their* agent to use *your* MCP server** — recipes as advice not scripts, the `docs` tool, editable markdown
- [a2a.md](docs/ai-agents/a2a.md) — 🤝 **A2A: another company's agent hands yours work** — how sign-in works, the public card, tasks, one permission system shared with MCP
- [mcp-write-safety.md](docs/ai-agents/mcp-write-safety.md) — 🛡️ **MCP writes hosts trust** — read/write/delete split + annotations, `live:false` previews, required `confirmed_by_user` on destructive commits
- [agent-work-limits.md](docs/ai-agents/agent-work-limits.md) — 🔓 **freedom + access** — never cap the work, stall-fence instead, diagnose the terminator
- [maintainer-token-spend.md](docs/ai-agents/maintainer-token-spend.md) — 🪙 **AI-maintainer token spend** — measure by lane, no-op schedules, same-input reruns, cadence, why a cap is the wrong tool
- [context-budget.md](docs/ai-agents/context-budget.md) — 🧮 standing context, prompt-cache prefix order, hot-reloaded config without a cold cache, lazy surfaces, chunked external results
- [harness-techniques.md](docs/ai-agents/harness-techniques.md) — 🧰 **harness techniques** — tokens saved on a strong model, a weak model still finishing; meter first, every clip leaves a door
- [evals.md](docs/ai-agents/evals.md) — 📏 evals — capability vs regression, **pass@k vs pass^k**, graders, run before merge
- [untrusted-input.md](docs/ai-agents/untrusted-input.md) — 🧪 **everything an agent reads is data** — lethal trifecta, reader/actor split, repo config as executable surface
- [done-judge.md](docs/ai-agents/done-judge.md) — ⚖️ **the done judge** — a run ends on tool results, not on a claim; gaps become the next turn; test the judge with false claims
- [long-runs.md](docs/ai-agents/long-runs.md) — 🌙 **survive the night** — an outage is a pause, resume from the last complete step, keep the cache warm
- [shell-tool.md](docs/ai-agents/shell-tool.md) — 🐚 **commands that cannot hang an agent** — no stdin, no pager, kill for silence and never for time
- [media-generation.md](docs/ai-agents/media-generation.md) — 🎬 images, video, audio & speech via OpenRouter

### 6. ☸️ Infrastructure
- [infrastructure/README.md](docs/infrastructure/README.md) — the index
- [kubernetes-gitops.md](docs/infrastructure/kubernetes-gitops.md) — ☸️ k3s HA + ArgoCD GitOps (for big projects)
- [single-vps.md](docs/infrastructure/single-vps.md) — 📦 **One VPS + Compose, empty server to live app** — compose file, migrate before the swap, a probe that returns to the last good image, a nightly backup that restores itself, when to move to k3s
- [servers-and-dns.md](docs/infrastructure/servers-and-dns.md) — 🖥️ OVH VPS/dedicated · 🌐 ClouDNS · ✉️ self-hosted mail
- [sso-zitadel.md](docs/infrastructure/sso-zitadel.md) — 🔑 one SSO for many apps (Zitadel + GitHub)
- [secrets.md](docs/infrastructure/secrets.md) — 🔐 sealed-secrets, Vaultwarden, `.env.example`
- [observability.md](docs/infrastructure/observability.md) — 🚨 Sentry error monitoring as an agent work-queue
- [alerting.md](docs/infrastructure/alerting.md) — 🔔 **alerts that fire, tested like code** — promtool tests, `absent()` companions, backtests, alerts about alerting
- [deploy-contract.md](docs/infrastructure/deploy-contract.md) — 🚦 **deploy contract** — migrate first under every applier, schema handshake, skew window, rollback runs the older migrate
- [ops-scripts.md](docs/infrastructure/ops-scripts.md) — 🛠️ **ops scripts** — `--apply` to act, re-runnable, dead-man switch before a lockout risk

### 7. 🎨 Frontend craft
- [frontend-craft/README.md](docs/frontend-craft/README.md) — the index
- [i18n.md](docs/frontend-craft/i18n.md) — 🌍 internationalization
- [theming-dark-mode.md](docs/frontend-craft/theming-dark-mode.md) — 🌗 auto theme & dark mode
- [dates-money-timezones.md](docs/frontend-craft/dates-money-timezones.md) — 🕰️ per-user timezones · 💰 money formatting
- [captcha.md](docs/frontend-craft/captcha.md) — 🛡️ **public forms** — captcha on every one, rate limit, honeypot, CSP, the live check (and keeping the app AI-testable)
- [css-scss-craft.md](docs/frontend-craft/css-scss-craft.md) — 💅 CSS3 + SCSS showcase: animations, gradients, tokens
- [pwa-offline.md](docs/frontend-craft/pwa-offline.md) — 📲 PWA, responsive, web workers & offline-first
- [assets-optimization.md](docs/frontend-craft/assets-optimization.md) — 🗜️ optimized images/video/WebP & fonts, optimize before commit
- [seo.md](docs/frontend-craft/seo.md) — 🔍 SEO: meta, Open Graph, JSON-LD, sitemap, media, Core Web Vitals
- [design-taste.md](docs/frontend-craft/design-taste.md) — 🧑‍🎨 **anti-AI-slop taste** — a distinct direction per app, banned defaults, type/color/layout/motion rules
- [design-md.md](docs/frontend-craft/design-md.md) — 🎨 **`DESIGN.md`** — each app's design identity as a markdown file agents read before building UI
- [design-review-loop.md](docs/frontend-craft/design-review-loop.md) — 🔍 critique → audit → polish → harden, screenshot-driven, fresh-context reviewer
- [design-directions.md](docs/frontend-craft/design-directions.md) — 🎭 **a catalog of distinct directions** — palette, type pairing, depth, motion per recipe; siblings pick different ones
- [motion-and-delight.md](docs/frontend-craft/motion-and-delight.md) — ✨ motion & delight — what to animate, easing/duration tables, micro-interactions, bolder/quieter dials
- [ux-copy.md](docs/frontend-craft/ux-copy.md) — ✍️ UX copy, onboarding & clarity — voice per app, microcopy rules, empty states, cutting words
- [adaptive-ui.md](docs/frontend-craft/adaptive-ui.md) — 📐 adaptive UI — responsive, touch, iOS/Material deltas, UI performance
- [reference-image-design.md](docs/frontend-craft/reference-image-design.md) — 🖼️ reference-image-first design — generate divergent mockups, then build to match
- [brand-identity.md](docs/frontend-craft/brand-identity.md) — 🏷️ brand identity per app — strategy, logo/icon/favicon, OG images, brand kit checklist
- [accessibility.md](docs/frontend-craft/accessibility.md) — ♿ **WCAG 2.2 AA floor** — focus, live regions, forms, keyboard, native mapping, axe + manual

### 8. 🔄 Workflow
- [workflow/README.md](docs/workflow/README.md) — the index
- [steps-for-a-new-repo.md](docs/workflow/steps-for-a-new-repo.md) — 🪜 **steps for a new repo** — zero → production → MVP → stable: each step with its proof and its doc, the fast loop, cheap CI, the commands with Ultimate
- [project-kickoff.md](docs/workflow/project-kickoff.md) — 🌱 zero → running project, fast
- [project-from-zero.md](docs/workflow/project-from-zero.md) — 🧭 **the greenfield order** — docs first, then tooling, then code; the stack proposal
- [bug-sweep.md](docs/workflow/bug-sweep.md) — 🧹 **bug sweeps on a cadence** — find the defects yourself, ship them big, prove each in prod
- [dz-contract.md](docs/workflow/dz-contract.md) — 🤖 **the `.dz/` contract** — the maintainer bot's policy file, briefs and their caps, pinned in CI
- [github-issues-milestones.md](docs/workflow/github-issues-milestones.md) — 🎫 issues & milestones at agent speed
- [public-repo.md](docs/workflow/public-repo.md) — 🚪 **a public repo's front door** — README order, badges that answer a question, GitHub settings, `llms.txt`, the paste block
- [promote.md](docs/workflow/promote.md) — 📣 **promote your product and your open source**: who pays, what to post, where, the rules that get accounts banned, agent and person split the work
- [output-first.md](docs/workflow/output-first.md) — 🏁 **output, then quality, then speed** — the test each process step must pass, security by design instead of ceremony, how doers work
- [shipping-doctrine.md](docs/workflow/shipping-doctrine.md) — 🚢 no legacy, no shims, **no feature flags**, no prod A/B — one path, replaced completely
- [opportunistic-improvement.md](docs/workflow/opportunistic-improvement.md) — 🎯 **take the opportunity** — fold in what rides a cost already paid; never schema, id schemes, renames or money code; never add risk to a cutover
- [data-risk-ladder.md](docs/workflow/data-risk-ladder.md) — 🪜 **the data-risk ladder** — stop writers, prove zero writes, back up, verify by restore, switch; restore service first, then fix forward
- [decision-records.md](docs/workflow/decision-records.md) — 🧭 one record per one-way door — rejected options written down so agents stop re-proposing them
- [changelog.md](docs/workflow/changelog.md) — 📜 **a changelog is an index once it grows** — one file per release, per-PR fragments, `bin/bump` validates before it writes
- [release-stability.md](docs/workflow/release-stability.md) — 📦 **semver as a promise a script keeps** — for code others install: one major per 90 days, deprecate first, OIDC publishing
- [project-health.md](docs/workflow/project-health.md) — 🩺 **project health** — a table of commands, three verdicts, "cannot tell" is never green

## 🧰 We build with our own tools

Everything here comes from work on real products and on the open source we ship. The full list, by need → [our-open-source.md](docs/stack/our-open-source.md).

| Tool | Does |
|---|---|
| [lol](https://github.com/developerz-ai/lol) | one line in, a merged PR out: an unattended coding agent, one static binary |
| [ultimate](https://github.com/developerz-ai/ultimate) | the full-stack Bun framework an agent can finish an app in |
| [multi-ai-router](https://github.com/developerz-ai/multi-ai-router) | your AI subscriptions and keys behind one endpoint |
| [wurk](https://github.com/developerz-ai/wurk) | Sidekiq, Pro and Enterprise features included, free |
| [db-mcp-gateway](https://github.com/developerz-ai/db-mcp-gateway) | audited, read-only database access for agents |
| [ui-debugger-mcp](https://github.com/developerz-ai/ui-debugger-mcp) · [universal-lsp](https://github.com/developerz-ai/universal-lsp) | eyes on the UI · eyes on the code |
| [ts23d](https://github.com/developerz-ai/ts23d) · [Kubeez](https://kubeez.com) | 3D models from TypeScript · images, video, music and voice from one API ([how](docs/ai-agents/media-generation.md#-kubeez--one-wallet-for-every-modality)) |

## 🤝 How to use this repo

1. **As an agent:** read [00-philosophy.md](docs/00-philosophy.md), then the section relevant to your task. Treat the patterns as defaults — deviate only with a reason.
2. **As a human:** clone it next to your projects and point your own `CLAUDE.md` at it (e.g. `Conventions: see ../gold-standards-in-ai/docs/`).
3. **Keep it alive:** when a pattern proves itself in a real project, fold it back here. Delete what goes stale — a wrong doc costs more than a missing one.

## 🔧 AI-maintained

The [developerz.ai](https://developerz.ai) agent triages issues, reviews every pull request, and re-checks dated claims and links once a month. It merges its own changes and dependency updates on green gates; an outside pull request is merged by whoever has the rights, agent or person, on the same gates. Its policy is public: [`.dz/maintainer/maintainer.yml`](.dz/maintainer/maintainer.yml).

- **Found a wrong claim?** [Open an issue](https://github.com/developerz-ai/gold-standards-in-ai/issues) with the source. That is the most useful thing you can send.
- **Sending a pull request?** `bin/check` is the whole gate; it takes seconds → [CONTRIBUTING.md](CONTRIBUTING.md).
- **Declined:** code to build, vendor pitches, a doc that covers two topics.

[MIT](LICENSE)
