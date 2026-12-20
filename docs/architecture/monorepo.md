# 📦 Monorepo — Best Language Per Part

One repo per product. A monorepo lets each component use the **best language/runtime for its job** while sharing one `CLAUDE.md`, one CI, one set of conventions. The agent sees the whole system at once.

## Layout: `apps/` + `packages/`
```
product/
├── apps/                 # user-facing / deployable units
│   ├── api/              # Hono REST API (Bun)
│   ├── web/              # SolidJS SPA / SolidStart SSR
│   ├── dashboard/        # SolidJS SPA
│   ├── admin/            # SolidJS SPA
│   ├── worker/           # background jobs (BullMQ)
│   └── webhooks/         # Bun + Hono
├── packages/             # shared, single-responsibility
│   ├── db/               # Drizzle schema + migrations (no business logic)
│   ├── domain/           # pure types + constants (no I/O)
│   ├── auth/             # JWT, TOTP
│   ├── core/             # domain logic
│   ├── events/           # event types
│   ├── audit/            # audit logging
│   ├── i18n/             # translation utilities
│   ├── ui/               # shared Solid components
│   └── mcp/              # MCP server layer
├── sdks/                 # public client SDKs (js, go, python…)
├── bin/                  # setup, dev, check, fmt  (see DX scripts)
├── docker/               # compose + per-app Dockerfiles
└── package.json          # workspaces root
```

## Bun workspaces
```json
{
  "name": "@product/root",
  "workspaces": ["apps/*", "packages/*", "sdks/js"],
  "scripts": {
    "dev": "bun run --filter '*' dev",
    "lint": "biome check .",
    "lint:fix": "biome check --write .",
    "typecheck": "bun run --filter '*' typecheck",
    "test": "bun run --filter '*' test",
    "test:integration": "bun run --filter '*' test:integration"
  }
}
```
Run scoped commands without `cd`:
```bash
bun run --filter @product/api dev      # one app
bun run --filter '*' test              # everything
bun run --filter '@product/*' build    # a scope
```

## Mixing languages in one repo
The monorepo is *the* mechanism for "best tool per part":

| Component | Language | Why |
|---|---|---|
| Web UIs | **SolidJS + Bun** | reactive, tiny bundle, fast HMR → [stack/frontend](../stack/frontend-solidjs.md) |
| Standard APIs / workers | **Bun + Hono** | sub-100ms cold start, one language with the frontend → [stack/backend](../stack/backend-bun-hono.md) |
| Hot-path / high-throughput API | **Rust** | speed, safety, predictable latency → [stack/rust](../stack/rust-apis.md) |
| Native mobile | **Swift + Kotlin** | platform-native UX, share the backend → [stack/mobile](../stack/mobile.md) |
| Performance core | **C++** | compiled core called from the runtime |

They coexist behind one set of `bin/` scripts and one CI. A Rust crate, a Bun app, and a Swift package all live under the same root; the agent reads the root `CLAUDE.md` and knows where each lives.

## Workspace-of-repos (org scale)
Above the product level, a dev's machine holds a *workspace* of many repos:
```
workspace/
├── CLAUDE.md          # org context: stack, repo categories, cross-repo rules
├── repos.json         # manifest: name, category, url, clone?
├── <repo-1>/ … <repo-n>/
└── scripts/setup.sh   # bootstrap a new box: clone all clone:true repos
```
Categories (`core`, `infra`, `libraries`, `ai`, `tools`, `docs`) give the agent instant orientation. Every repo gets the same `.claude/` shape so one learned, all navigable. This is also why every dev runs the identical [Linux VPS](../developer-experience/dev-vps.md).

## Package rules
- **Explicit exports.** Each package declares its public API via `exports`.
- **`db` = schema only. `domain` = pure types, no I/O.** Keep the dependency graph acyclic.
- **One reason to change per package.** [→ SOLID/SRP](solid-srp.md)

## 🪜 Package tiers — imports only go down

A package imports from **strictly lower tiers**. Never sideways within a tier, never upward. Enforced by a boundaries script in the gate, not by review.

| Tier | Example packages (one agent-built framework, 2026-08) |
|---|---|
| 0 | `core`, `schema` |
| 1 | `i18n`, `money`, `time`, `cache`, `db`, `storage`, `flags` |
| 2 | `entity`, `policy`, `http`, `auth` |
| 3 | `action`, `query`, `jobs`, `realtime` |
| 4 | `render`, `mcp`, `ai`, `mail`, `ui`, `notify` |
| 5 | `admin`, `testing`, `cli` |

| Rule | Enforced by | Fails when |
|---|---|---|
| the tier table in `CLAUDE.md` has an **executable copy** (`scripts/lib/tiers.ts`) and they must agree | the boundaries check | the prose table and the script drift |
| every sideways edge is **declared on one line** with a linked record of why | the edge list in the executable table | an exception exists with no decision behind it |
| the **floor** is enforced too: a package above the tier its imports allow needs a reason row — what moving it **down** would legalise | `FLOOR_ABOVE` rows; a blank reason is an error | a package drifts up with no reason (`X_TIER_FLOOR_UNDECLARED`) |
| a reason row for a package that has reached its floor is an error | the same check, reversed | the record outlives its reason (`X_TIER_FLOOR_STALE`) |
| relative imports across packages (`../../other/src/x`) are resolved and checked like package specifiers | the boundaries check follows relative specifiers | a test dodges the rule with a path — one did, with a comment saying so |
| a new package picks its tier **first** | review of the PR adding it | it fits no tier → **a design to fix, never a wider table** |

### An edge is a decision with a record

```markdown
- `core → schema` — the reverse stays forbidden: `schema` is in every bundle graph.
- `realtime → query` — a live query is a query.
- `cli → testing` — already a runtime dependency of the CLI.
```

| Practice | Measured case |
|---|---|
| **measure the edge in bytes** before declaring it (`bun build --target=browser --minify`, one entry per import) | a new `core → schema` edge alone took a core-only chunk from 6,362 B to 19,018 B; with an honest `"sideEffects": false` on the imported package it cost ~1 kB, and one consumer chunk got 7.8 kB **smaller** because duplicates were deleted |
| an edge that deletes duplicated code earns its place | five declarations were copied across tiers and held equal by 394 lines of pin test in a top-tier package |
| prefer moving a package to its floor over keeping an exception | `admin → ui` was deleted by moving `ui` down a tier: "an exception line in an enforcement table is a rule with a hole in it" |
| a necessary upward read stays **one file wide**, scanned by a test | one package's only `db` importer is `tx-scope.ts`; a second importer fails the build |
| choose the edge over an injected hook when forgetting the hook is silent | an injected `configure…Transactions()` boot call was rejected: forgotten, it does nothing and the gate stays green → [abstractions & growth](abstractions-and-growth.md#-declared-but-never-wired--the-dominant-ai-written-defect) |

Third-party dependencies sit at the bottom of this picture, behind one port each → [build vs wrap](build-vs-wrap.md).
