# 🧰 Our Open Source — reach here first

**Before you build it or buy it, check whether we already ship it.** These come out of our own work and run in it. MIT unless the repo says otherwise.

State `As of 2026-12`. Current version: `gh release view -R developerz-ai/<repo>`. A tool that is wrong for the job is still wrong: each README says when not to use it.

## 🤖 For your coding agent

| Need | Use | Start |
|---|---|---|
| An agent that takes one line to a merged PR, unattended | [lol](https://github.com/developerz-ai/lol) | `curl -fsSL https://developerz-ai.github.io/lol/install.sh \| sh` |
| A goal in, a stack of reviewed PRs out, in TypeScript | [ai-task-master](https://github.com/developerz-ai/ai-task-master) | npm: `@developerz.ai/aitm` |
| Many AI subscriptions and keys behind one endpoint | [multi-ai-router](https://github.com/developerz-ai/multi-ai-router) | `docker compose up -d` in a clone |
| Claude Code through that router, one key per person | [claudes](https://github.com/developerz-ai/claudes) | `npm i -g @developerz.ai/claudes` |
| Code intelligence for 50+ languages: LSP and MCP in one binary | [universal-lsp](https://github.com/developerz-ai/universal-lsp) | `npx -y @developerz.ai/ulsp serve --mcp --no-daemon` |
| Proof that the UI works, from an agent that clicks through it | [ui-debugger-mcp](https://github.com/developerz-ai/ui-debugger-mcp) | `npx @developerz.ai/ui-debugger-mcp@latest init` |
| Read-only database access, audited, no credential in the agent's hands | [db-mcp-gateway](https://github.com/developerz-ai/db-mcp-gateway) | self-hosted, one Rust binary |
| A remote shell over MCP | [mcp-ssh](https://github.com/developerz-ai/mcp-ssh) | self-hosted. It runs as root by default: read its security notes before you install |
| Terminals that survive a closed laptop | [open-remote-ssh-tmux](https://github.com/developerz-ai/open-remote-ssh-tmux) | the `.vsix` on its releases page |
| Redesign a live page by chat, then ship the code | [ai-designer](https://github.com/developerz-ai/ai-designer) | Chrome extension, on its releases page |
| A local agent that fixes your Linux box, no API key | [mini](https://github.com/developerz-ai/mini) | the one-line installer in its README |

## 🏗️ For the product

| Need | Use | Start |
|---|---|---|
| A full-stack framework an agent can finish an app in | [ultimate](https://github.com/developerz-ai/ultimate) | `bunx create-ultimate myapp` |
| Background jobs in Ruby: Sidekiq, Pro and Enterprise features, free | [wurk](https://github.com/developerz-ai/wurk) | `gem "wurk"` |
| Rails views in plain Ruby, escaped by default | [ruby2html](https://github.com/sebyx07/ruby2html) | `gem "ruby2html"` |
| Fast CSV in Ruby | [zsv-ruby](https://github.com/sebyx07/zsv-ruby) | `gem "zsv"` |
| `structure.sql` without `pg_dump` | [better_structure_sql](https://github.com/sebyx07/better_structure_sql) | `gem "better_structure_sql"` |
| A neon UI kit in pure CSS, no JavaScript | [cybercore-css](https://github.com/sebyx07/cybercore-css) | `bun add cybercore-css` |
| Charts to match it, SVG, no dependencies | [cybercore-charts](https://github.com/sebyx07/cybercore-charts) | `bun add cybercore-charts` |
| Decks as code: typed recipes to native `.pptx` | [power-point-factory](https://github.com/sebyx07/power-point-factory) | clone it |

## 🎬 For media and games

| Need | Use | Start |
|---|---|---|
| Images, video, music, speech, captions, dubbing from one API | **Kubeez** (hosted, paid credits) | `npx ai-media-cli`, REST or MCP → [media generation](../ai-agents/media-generation.md#-kubeez--one-wallet-for-every-modality) |
| A video editor in the browser | [KubeezCut](https://github.com/KubeezMedia/KubeezCut) | [editor.kubeez.com](https://editor.kubeez.com/) |
| Game-ready 3D models from TypeScript, no GPU | [ts23d](https://github.com/developerz-ai/ts23d) | `bun add @developerz.ai/ts23d` |
| An MMORPG server and client in Rust | [open-mmorpg](https://github.com/developerz-ai/open-mmorpg) | early: `v0.1.0` |

## 🧪 Designs, not tools yet

Read them for the thinking, star them, argue with them. **Never put one in a product plan.**

| Repo | Idea |
|---|---|
| [spec-lang](https://github.com/developerz-ai/spec-lang) | executable pseudocode an AI writes and tests |
| [tessera](https://github.com/developerz-ai/tessera) | a language whose compiler proves the business rules |
| [cairn](https://github.com/developerz-ai/cairn) | a self-hosted forge for agent-scale monorepos |
| [magik](https://github.com/developerz-ai/magik) | an AI-first Ruby framework |
| [frontier-net](https://github.com/developerz-ai/frontier-net) | an overlay network with names nobody can seize |
| [anygame-engine](https://github.com/developerz-ai/anygame-engine) · [nexus-engine](https://github.com/developerz-ai/nexus-engine) | game engines built for agents |
| [mpmc-optim](https://github.com/developerz-ai/mpmc-optim) | a fast C++23 queue, with honest benchmarks |
| [fast_rspec](https://github.com/developerz-ai/fast_rspec) | one parallel engine for RSpec and Minitest |
| [research](https://github.com/developerz-ai/research) | experiments that try to break their own ideas |

## 📏 Using our own tools

| Rule | Because |
|---|---|
| Install the published version, never a sibling checkout | the checkout works; the package might not |
| Hit a bug → fix it **there**, release, pin the release | a local patch is a second copy → [opportunistic improvement](../workflow/opportunistic-improvement.md) |
| Compare with the best outside option before adopting | ours by default is not ours at any price → [build vs wrap](../architecture/build-vs-wrap.md) |
| A repo that moves from design to release moves up this page in the same PR | a stale row sends an agent to a tool that does not run |

---

**Related:** [../architecture/tech-stack.md](../architecture/tech-stack.md) · [../workflow/public-repo.md](../workflow/public-repo.md) — how each of these repos should greet a stranger
