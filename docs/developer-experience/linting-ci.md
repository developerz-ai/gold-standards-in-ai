# ✨ Linting & CI

Fast, automated, non-negotiable. The agent should never make a formatting decision, and CI should never be the bottleneck.

## Biome — one Rust binary
Biome replaces ESLint + Prettier for all TS/JS. It's ~10–100× faster, so the lint gate never slows the [inner loop](../00-philosophy.md).

```json
{
  "$schema": "https://biomejs.dev/schemas/2.6.6/schema.json",
  "vcs": { "enabled": true, "clientKind": "git", "useIgnoreFile": true },
  "formatter": { "enabled": true, "indentStyle": "space", "indentWidth": 2, "lineWidth": 100 },
  "linter": {
    "enabled": true,
    "rules": {
      "recommended": true,
      "suspicious": { "noExplicitAny": "error", "noEmptyBlockStatements": "error" },
      "nursery": { "noFloatingPromises": "error" },
      "style": { "useImportType": "error", "noNonNullAssertion": "warn" },
      "correctness": { "noUnusedVariables": "error", "noUnusedImports": "error" }
    }
  },
  "javascript": { "formatter": { "quoteStyle": "single", "semicolons": "always", "trailingCommas": "all" } },
  "assist": { "actions": { "source": { "organizeImports": "on" } } },
  "files": { "includes": ["**", "!**/node_modules", "!**/dist", "!**/migrations"] }
}
```
Commands: `biome check .` (lint) · `biome check --write .` (fix). Wire into `bun run lint` / `lint:fix`.

`noEmptyBlockStatements` + `noFloatingPromises` are the silent-failure pair (the latter is type-aware, nursery as of 2026-10) → [guards-and-gotchas](../writing-for-agents/guards-and-gotchas.md#-silent-failure-guards--errors-must-surface).

Other languages: **Rubocop** (Ruby), **`cargo fmt` + `clippy -D warnings`** (Rust), `gofmt` (Go). One `bin/lint` runs them all.

## Dead code — knip as a guard, sweeps in tiers
Unused exports, files and deps are context an agent reads, trusts and imitates. **knip** finds them; run it in `bun run lint` so new dead code fails CI:

```bash
bunx knip                                  # files, deps, exports, types, duplicates
bunx knip --production                     # only what ships — ignores test/dev entry points
bunx knip --fix --fix-type dependencies    # auto-remove unused deps (SAFE tier only)
```

Pre-existing hits go in knip's `ignore*` config as an allowlist that shrinks — same rule as [custom guards](../writing-for-agents/guards-and-gotchas.md#custom-lint-guards--institutional-memory-that-executes).

A feature agent flags pre-existing dead code, never deletes it ([behavioral-rules](../writing-for-agents/behavioral-rules.md)). Removal is its own PR:

| Tier | What | Before removing |
|---|---|---|
| **SAFE** | unused deps, unused internal exports/types | knip + `bin/check` |
| **CAREFUL** | files reachable only by string — dynamic `import()`, route/plugin registries, config-named handlers | grep the name as a string, not just as an import |
| **RISKY** | public API — published package exports, HTTP routes, MCP tools, CLI flags | find external callers (logs, other repos). Internal-only → remove + update callers in one PR. Called by others → it's a public contract: version it, don't sweep it ([shipping-doctrine](../workflow/shipping-doctrine.md)) |

One category per batch (deps → exports → files → duplicates), full gate green after each, one commit per batch — a red gate points at one batch, not ten.

## Blacksmith CI runners
Run GitHub Actions on **Blacksmith** runners (`blacksmith-2vcpu-ubuntu-2404`) — faster, consistent, no queue waits.

```yaml
name: CI
on:
  push: { branches: [main] }
  pull_request:
concurrency:   # a PR cancels its superseded run; a run on main is never cancelled or dropped
  group: ci-${{ github.event.pull_request.number || github.run_id }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}
jobs:
  check:
    runs-on: blacksmith-2vcpu-ubuntu-2404
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@v7
      - uses: oven-sh/setup-bun@v2
        with: { bun-version-file: .bun-version }
      - run: bun install --frozen-lockfile
      - run: bin/check      # the local gate, unchanged: lint, types, unit, integration; it starts the test stack itself
```

## Build & deploy pipeline
On merge to `main`: build a Docker image, push to a registry — **GHCR** (`ghcr.io`, public) or **DOCR** (DigitalOcean Container Registry, private) — tagged `latest` + `<sha>`. Deployment is pulled in-cluster by ArgoCD Image Updater — **CI holds zero cluster credentials**, the handoff is image-only. Registries + hosting: [../infrastructure/servers-and-dns.md](../infrastructure/servers-and-dns.md) · pipeline: [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md).

```yaml
# deploy.yml (matrix per app)
strategy:
  matrix:
    include:
      - { image: product-api, dockerfile: docker/api.Dockerfile }
      - { image: product-web, dockerfile: docker/web.Dockerfile }
steps:
  - uses: docker/build-push-action@v7
    with:
      push: ${{ github.ref == 'refs/heads/main' }}
      tags: |
        ${{ env.REGISTRY }}/${{ env.PREFIX }}/${{ matrix.image }}:latest
        ${{ env.REGISTRY }}/${{ env.PREFIX }}/${{ matrix.image }}:sha-${{ github.sha }}
```

## CI/CD is the bottleneck — cache everything
The agent waits on CI before it can merge or deploy, so CI latency taxes every loop. Attack it:

- **Cache dependencies.** Restore Bun's install cache keyed on the lockfile; `bun install --frozen-lockfile` then becomes near-instant.
- **Cache the build.** Docker **layer caching** (BuildKit / `cache-from` + `cache-to` to a registry or Blacksmith's sticky disk) — never rebuild a layer that didn't change.
- **Cache test/compile artifacts** — Rust `target/`, TS build info, incremental builders (esbuild/swc over webpack).
- **Pre-built base images** — bake system deps into a base image; don't `apt-get install` on every run.
- **Blacksmith** runners give fast SSDs + sticky caches out of the box → fewer cold starts.

Fast is half of it. What each run costs, and which runs should not start → [cheap-cicd.md](cheap-cicd.md).

```yaml
- uses: oven-sh/setup-bun@v2
  with: { bun-version-file: .bun-version }  # one pin: laptop and CI
- run: bun install --frozen-lockfile        # restored from cache
- uses: docker/build-push-action@v7
  with:
    cache-from: type=registry,ref=${{ env.REGISTRY }}/${{ matrix.image }}:buildcache
    cache-to:   type=registry,ref=${{ env.REGISTRY }}/${{ matrix.image }}:buildcache,mode=max
```

### ⚡ Four measured techniques
Each is a number before and after on one of our repos (As of 2026-09). Measure yours the same way before you copy the change.

| Technique | Mechanism | Measured |
|---|---|---|
| **Size the runner per job, by measurement** | bench the gate on 2, 4 and 8 vCPU; keep the size where the wall stops falling. A parallel test runner on 2 vCPU waits on the CPU, not on the tests | gate job 215 s → 84 s on 8 vCPU |
| **Boot each test database from a migrated template** | migrate once, dump the migrated data dir, key the dump by the DB engine version + every migration file's hash; each test file loads the dump instead of `initdb` + migrations. A new migration changes the key, so a stale schema cannot be served | unit suite 107.9 s → 56.7 s wall; 816 s → 402 s summed file time (8 workers) |
| **Split cache restore from cache save; save on the default branch only** | `actions/cache/restore` on every run, `actions/cache/save` only `if: github.ref == 'refs/heads/main'`. A run reads caches from its own branch and the default branch; a PR-saved cache serves that PR alone and its entries count against the repository's cache quota, evicting the entries every PR reads | — (structural: one shared warm cache, no per-PR churn) |
| **Verify the deploy by the served build id** | the app serves its build sha (`/version`, a meta tag, the pod's image digest); the deploy job polls until the live answer equals the sha it built, and fails otherwise. A non-HTTP worker reports its build id in its heartbeat, so its roll is verified too → [ai-first-cicd](ai-first-cicd.md#6-merge--deploy-without-a-human-bottleneck) | — (catches a roll that never happened, which a green deploy job hides) |

```yaml
- uses: actions/cache/restore@<sha>   # every run
  with:
    path: ~/.bun/install/cache
    key: bun-${{ hashFiles('bun.lock') }}
- run: bun install --frozen-lockfile
- uses: actions/cache/save@<sha>      # the default branch only
  if: github.ref == 'refs/heads/main'
  with:
    path: ~/.bun/install/cache
    key: bun-${{ hashFiles('bun.lock') }}
```

## Detect changes — only do the work that's needed
Don't test or build the whole monorepo on every PR. Detect which packages/apps changed (path filters, `turbo --filter`, or `git diff` against the merge base) and run only the affected pipelines. The full treatment — one shared detector, build-vs-roll content hashing, per-unit image repos, cache-key design — is [smart-builds.md](smart-builds.md).

```yaml
# build only images whose context changed
- id: changes
  uses: dorny/paths-filter@v4
  with:
    filters: |
      api: ['apps/api/**', 'packages/**']
      web: ['apps/web/**', 'packages/ui/**']
# downstream jobs gate on steps.changes.outputs.<name> == 'true'
```
A gate on a job's output fails open when the detector errors — a skipped required job counts as passing. The fail-closed form → [cheap-cicd.md](cheap-cicd.md#-change-detection-that-fails-closed).
Combine with the deploy matrix so an unchanged app is never rebuilt — the single biggest CI win on a large monorepo.

## Parallel tests — super fast
- **Bun** runs test files one after another unless told otherwise: `bun test --parallel` uses one worker per core, `--shard=1/4` splits a big suite across CI jobs.
- **Isolate stateful stores per worker** (own DB index, `FLUSHDB`/truncate in teardown) so parallelism is safe → [../architecture/testing.md](../architecture/testing.md).
- Keep the unit suite under ~10s and the full gate under ~5 min — a slow suite slows every agent loop.

## The image builder
On merge to `main`, a matrix job builds one image per app (with the caching above), tags `latest` + `<sha>`, and pushes to the registry. Multi-arch (amd64 + arm64) via Buildx when targets differ. The cluster pulls the new digest itself — CI never holds cluster credentials → [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md).

## Speed targets
| Stage | Target |
|---|---|
| Lint | < 5s |
| Typecheck | < 15s |
| Unit suite | < 10s |
| Full CI (push → green) | < 5 min |
| Docker build | < 3 min (layer caching) |

## Automated AI code review
Put an **AI reviewer on every PR** — CodeRabbit works well. It catches bugs, suggests improvements, writes the high-level summary, and enforces repo-specific rules. With an [autonomous agent](../ai-agents/orchestration.md) opening PRs, an automated reviewer is the second pair of eyes that keeps the loop honest at machine speed.

Configure it with path-scoped instructions so it knows your conventions:
```yaml
reviews:
  profile: chill
  path_instructions:
    - path: "packages/domain/**"
      instructions: "Pure types only. Flag any I/O (fs, network, db, env)."
```
A second, repo-owned reviewer agent with a narrow brief (silent failures, convention drift, security) catches what a generic reviewer doesn't → [reviewer-agents](../writing-for-agents/reviewer-agents.md).

The agent merges once every machine gate is green → [merge → deploy](ai-first-cicd.md#6-merge--deploy-without-a-human-bottleneck). Pin third-party actions to a commit SHA, and run a secret-scan job on PRs.
