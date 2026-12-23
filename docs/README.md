# developerz-ai/gold-standards-in-ai — docs

> Index — every section directory under `docs/` has a row here; `bin/check-docs` fails on one that is missing.

| Where | What lives there |
|---|---|
| [🧠 Philosophy](00-philosophy.md) | AI-first development and the principles behind this knowledge base. |
| [✍️ Writing for agents](writing-for-agents/README.md) | Context, tooling, behavioral rules, and verification for coding agents — incl. [prompts for weak models](writing-for-agents/prompts-for-weak-models.md) and [system prompts you ship](writing-for-agents/system-prompts.md), [facts as commands](writing-for-agents/facts-as-commands.md). |
| [🏗️ Architecture](architecture/README.md) | Monorepo, SRP, testing, data shape, API contracts, security, [resource lifetimes](architecture/resource-lifetimes.md), [memory & leaks](architecture/memory-and-leaks.md), [query shape](architecture/query-shape.md), [CLI design](architecture/cli-design.md), [accounts](architecture/customer-accounts.md), [payments](architecture/payments.md), [email](architecture/sending-email.md). |
| [🧮 System design](system-design/README.md) | Distributed systems — [outbox & delivery](system-design/outbox-and-delivery.md), Postgres queues, replicas, change feeds, caching, backpressure, failover, realtime, simulation, reconciliation, money, the [scale ladder](system-design/scale-ladder.md), the [algorithms catalog](system-design/algorithms-and-data-structures.md), the [toolbox](system-design/toolbox.md). |
| [🧰 Stack](stack/README.md) | One doc per layer — SolidJS, Bun + Hono, Rust, [C++23](stack/cpp23.md), [Ruby gems](stack/ruby-gems.md), databases, mobile; [the tools we ship](stack/our-open-source.md). |
| [🛠️ Developer experience](developer-experience/README.md) | `bin/` scripts, dev VPS, the inner loop, CI/CD for agents, [cheap CI](developer-experience/cheap-cicd.md), smart builds, [dependency updates](developer-experience/dependency-updates.md). |
| [🤖 AI agents](ai-agents/README.md) | Building agents — the loop, orchestration, hive mind, tools, context budget, evals, [harness techniques](ai-agents/harness-techniques.md), [the done judge](ai-agents/done-judge.md), [long runs](ai-agents/long-runs.md), [the shell tool](ai-agents/shell-tool.md). |
| [☸️ Infrastructure](infrastructure/README.md) | [One VPS](infrastructure/single-vps.md), k3s + GitOps, servers and DNS, SSO, secrets, observability, [alerting](infrastructure/alerting.md), the [deploy contract](infrastructure/deploy-contract.md), [ops scripts](infrastructure/ops-scripts.md). |
| [🎨 Frontend craft](frontend-craft/README.md) | i18n, theming, accessibility, design taste, motion, SEO, assets. |
| [🔄 Workflow](workflow/README.md) | Idea → plan → issues → PRs → deploy; [output first](workflow/output-first.md), shipping doctrine, [steps for a new repo](workflow/steps-for-a-new-repo.md), [project from zero](workflow/project-from-zero.md), [bug sweeps](workflow/bug-sweep.md), [the `.dz/` contract](workflow/dz-contract.md), [opportunistic improvement](workflow/opportunistic-improvement.md), [the data-risk ladder](workflow/data-risk-ladder.md), [release stability](workflow/release-stability.md), [project health](workflow/project-health.md), [a public repo's front door](workflow/public-repo.md). |

The brain itself is the repo root's [`CLAUDE.md`](../CLAUDE.md); the
commands are `bin/{setup,dev,check,stop}`.
