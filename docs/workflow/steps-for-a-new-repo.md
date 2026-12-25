# 🪜 Steps for a New Repo — zero → production → MVP → stable

**Live on day one, MVP when a stranger gets value without you, stable when it runs without you.** Go top to bottom. Never start a step on a red one. Each row links the doc that holds the detail; open it when you reach the row, not before.

Why this order → [project-from-zero.md](project-from-zero.md). What the spec and the plan contain → [project-kickoff.md](project-kickoff.md).

## 🗺️ Three stages, each with an exit

| Stage | You have | Exit: all true, each shown by a command or a URL |
|---|---|---|
| 🚀 [1. Zero → production](#-stage-1--zero--production) | one thin real flow on a real URL | someone who did not build it, or a fresh agent in a browser, finishes the flow · the backup restored itself · an error thrown on purpose reached you |
| 🌱 [2. Production → MVP](#-stage-2--production--mvp) | strangers sign up, do the one job, pay | the spec's success metric is read from real users, not from you |
| 🧱 [3. MVP → stable](#-stage-3--mvp--stable) | nobody has to watch it | [`bin/health`](project-health.md) exits 0 four weeks in a row · a restore and a rollback were rehearsed · nothing waits on one person |

Stage 1 is one session. An agent that spends a week in it is polishing something nobody has used.

## 🔀 Pick the start

| You are building | Start from |
|---|---|
| A web app, SaaS, API, blog or docs site on TypeScript and Postgres | [Ultimate](https://github.com/developerz-ai/ultimate): most of stage 1 comes in the box. Read its "When not to use it" first |
| The same, with a stack the owner already chose | [the default stack](../architecture/tech-stack.md) as the checklist, [monorepo](../architecture/monorepo.md) as the shape |
| A CLI, a gem, a native binary | [CLI design](../architecture/cli-design.md) · [Ruby gems](../stack/ruby-gems.md) · [C++23](../stack/cpp23.md). Production means published: [release stability](release-stability.md) |
| An API where latency is the product | [Rust APIs](../stack/rust-apis.md) |
| A phone app | [mobile](../stack/mobile.md), with its backend from the first row |

Before writing any tool yourself → [what we already ship](../stack/our-open-source.md).

## 🚀 Stage 1 — zero → production

| # | Do | Done when | Detail |
|---|---|---|---|
| 1 | **One page**: the problem, for whom, the one flow, the number that says it works, what is out | an agent answers "what are we building?" from `docs/spec.md` alone | [kickoff](project-kickoff.md#idea--spec) |
| 2 | **One-way doors**: ids, tenancy, stored shapes, stack | each is a decision record, or marked `ASSUMPTION:` | [decision records](decision-records.md) |
| 3 | **Scaffold** | setup and the gate pass before you write a line | [below](#-with-ultimate) · [`bin/` scripts](../developer-experience/dx-scripts.md) |
| 4 | **The brain**: `CLAUDE.md`, `AGENTS.md` pointing at it, `.claude/`, `.mcp.json`, full permissions | a fresh agent runs the gate with no question and no prompt | [CLAUDE.md](../writing-for-agents/claude-md.md) · [commands](../writing-for-agents/workflow-commands.md) · [permissions](../writing-for-agents/permissions.md) · [MCP](../writing-for-agents/mcp-json.md) |
| 5 | **The fast loop** | one test file under 1 s, scoped checks under 30 s | [below](#-the-fast-loop) |
| 6 | **GitHub**: the repo, squash merges only. Stage 1 pushes straight to `main` | the scaffold is on `main` | [below](#-github-once) |
| 7 | **CI**: the same gate, one verdict | the run on `main` is green, before any feature | [below](#-cheap-fast-ci) |
| 8 | **Deploy the empty shell** | the public URL answers with the new build id | [one VPS](../infrastructure/single-vps.md) · [deploy contract](../infrastructure/deploy-contract.md) |
| 9 | **Backup, errors, one alert** | `backup=ok` printed; a test error arrived; the dead-man ping fired | [backup](../infrastructure/single-vps.md#-backup-with-a-restore-check) · [errors](../infrastructure/observability.md) · [secrets](../infrastructure/secrets.md) |
| 10 | **The one flow, live**: sign up → the job → the result, thin in every layer | someone who did not build it finishes it on the real URL; a test signed in as tenant A cannot read tenant B | [output first](output-first.md) · [accounts](../architecture/customer-accounts.md) · [access rules](../architecture/app-security.md#-authorization-lives-in-the-data-layer) |

Riskiest unknown first: when the flow leans on an outside API nobody has tried, call it for real between steps 2 and 3. Mail is one: a sign-up by mailed link needs the [sending domain](../architecture/sending-email.md#-dns-a-sending-subdomain) verified before step 10, and Google sign-in does not.

### 📦 With Ultimate

Steps 3 to 5 and the CI file, in a few commands. It writes the gate, the agent kit, dependency updates, the image and the deploy.

```bash
bunx create-ultimate myapp --shape saas && cd myapp
mv ../docs .        # the spec and the decisions from steps 1 and 2: it only writes a new folder
bun run setup       # deps, database, seed: no Docker, no .env to fill
bun run verify      # the gate; Docker for its real-server tests. Green before your first edit
git branch -M main  # it takes git's default name, and CI runs on `main`
git add . && git commit -m "first setup"   # the first migration and the manifest: CI needs them
```

Shapes: `api`, `blog`, `content`, `dashboard`, `saas`, `agent`, `realtime`, `offline`; no flag gives the default app. `saas` brings billing, sign-in and invites. It has no public sign-up: add Google or a mailed link → [Auth](https://github.com/developerz-ai/ultimate/wiki/Auth).

First production run, on a box with Docker, Bun and Caddy:

```bash
# a private repo first needs a read-only key: `ssh-keygen -t ed25519` here, then
# `gh repo deploy-key add id_ed25519.pub -R OWNER/REPO` where `gh` is signed in
sudo install -d -o "$USER" /opt/app
git clone git@github.com:OWNER/REPO.git /opt/app && cd /opt/app
bun install                      # first: outside an app, `bunx x` fetches somebody else's package
bunx x env init --production     # writes .env.production: fresh secrets, mode 600, gitignored
sed -i 's|^APP_URL=.*|APP_URL=https://app.example.com|
        s|^SYNC_URL=.*|SYNC_URL=wss://app.example.com/_x/sync|' .env.production
echo 'TRUSTED_PROXY_HOPS=1' >> .env.production   # one proxy in front: see the table
bunx x build --target docker
bunx x deploy                    # migrate first, then one container per role
bunx x deploy verify --url https://app.example.com
```

```caddyfile
app.example.com {
	reverse_proxy 127.0.0.1:3000
}
```

Every later deploy is one command, `deploy-app <commit-sha>`, for the image CI built from a green `main`. The image path is lowercase; a private one needs `docker login ghcr.io` on the box, once.

```bash
#!/usr/bin/env bash
# /usr/local/bin/deploy-app <commit-sha>   outside the repo: the checkout below must not rewrite a running script
set -euo pipefail
sha="${1:-}"; [[ $sha =~ ^[0-9a-f]{40}$ ]] || { echo "refused: want a full commit sha" >&2; exit 1; }
cd /opt/app
exec 9>.git/deploy.lock; flock 9   # two merges close together: one at a time
git fetch -q origin main
git merge-base --is-ancestor "$sha" origin/main || { echo "refused: $sha is not on main" >&2; exit 1; }
live="$(cat .git/deployed 2>/dev/null || true)"   # to go back on purpose: delete this file first
if [[ -n $live && $live != "$sha" ]] && git merge-base --is-ancestor "$sha" "$live"; then
  echo "skipped: $live is live and newer"; exit 0
fi
git checkout -q --detach "$sha"
bun install --frozen-lockfile
bunx x deploy --image "ghcr.io/owner/repo:sha-${sha::7}"
bunx x deploy verify --url https://app.example.com --build "$sha"   # without --build it waits for the wrong id
echo "$sha" >.git/deployed
```

What to change in the scaffold. The first two go in before the first push:

| Change | Because |
|---|---|
| `.github/workflows/ci.yml`, three edits: `push:` gets `branches: [main]` · the `if:` under `plan:` goes · the `if:` under `verify:` becomes `if: always()` | GitHub [counts a skipped job as passed](../developer-experience/cheap-cicd.md#-change-detection-that-fails-closed). As shipped, `verify` is skipped on a PR from your own branch, and again when `plan` fails, so a required `verify` can open on a red change |
| `docker/docker-compose.prod.yml`, before the box is public: publish `127.0.0.1:3000:3000` and `127.0.0.1:3001:3001` | it publishes on every interface, and `ufw` [does not filter](../infrastructure/single-vps.md#-server-firewall-secrets) ports Docker publishes |
| `TRUSTED_PROXY_HOPS=1` | without it every visitor has the proxy's address: one scanner uses up the rate limit for all, and HSTS is not sent |
| Full permissions: `"defaultMode": "bypassPermissions"` in **your** `~/.claude/settings.json` | the scaffold lists allowed commands and the rest prompts. In a project's file [that value does nothing](../writing-for-agents/permissions.md#-the-setup) |
| Add the [backup script](../infrastructure/single-vps.md#-backup-with-a-restore-check): `export COMPOSE_FILE=docker/docker-compose.prod.yml COMPOSE_ENV_FILES=.env.production`, the app's folder for `/opt/app`, its database name for `app`, `CHECK_SQL` counts `x_migrations` | the scaffold ships no backup |
| Need live updates on one box? Turn on `sync`, as its comment in the Compose file says, and add `reverse_proxy /_x/sync 127.0.0.1:3001` to the Caddyfile | it is off there: it needs NATS, a replicator and its own port |

### 🧰 On your own stack

`apps/` + `packages/`, then `bin/setup`, `bin/dev`, `bin/check` from [dx-scripts](../developer-experience/dx-scripts.md), Biome from [linting-ci](../developer-experience/linting-ci.md), test services in RAM from [testing](../architecture/testing.md#-long-lived-test-services--in-ram-beside-dev). Same done-conditions, same order.

## ⚡ The fast loop

The agent runs checks dozens of times per task, so this is the first thing to make fast and the last thing to let slip. Rules → [inner loop](../developer-experience/inner-loop.md).

| After | Run | Ultimate | Measured |
|---|---|---|---|
| each edit | the one test file | `bun test ./<file>` | 0.4 s |
| each edit | types and lint | `bun run typecheck` · `bun run lint` | 1.7 s · 0.1 s |
| before an edit | what does it reach? | `bunx x impact <file>` | 0.7 s |
| each slice | scoped checks | `bunx x verify --only typecheck,lint,boundaries,unit` | 8 s |
| once, before push | the full gate | `bun run verify` | 24–34 s; 61 s beside an image build |

Measured `As of 2026-12` on fresh Ultimate 33.1.3 apps, Bun 1.5.0, a 16-thread laptop, packages already cached. Creating one took 4 s, `setup` 10–12 s, the first image 37 s, the first Compose deploy 31 s. Your numbers grow with the app: write them down now, so you see them move.

| Keep it fast | Because |
|---|---|
| A budget per tier, in `CLAUDE.md`: 3 s, 30 s, 5 min | a gate slows by a second a week and nobody notices |
| Slow the second time it hurts → fix it now | a 40 s gate run 50 times a day is half an hour |
| Independent checks run side by side, [bounded by memory](../ai-agents/multi-agent-ops.md#-worker-count-the-smaller-of-cpu-and-memory) | the slowest step sets the time, not the sum |
| Failures only, one line per passed step | the agent pays to read every line |
| Every error names its fix | one turn instead of five → [errors as instructions](../architecture/errors-as-instructions.md) |
| Workers run their own files; the coordinator runs the gate, once | five full gates at once is slower than one → [hive](../ai-agents/hive-mind.md#-who-runs-which-checks) |

## 💸 Cheap, fast CI

One workflow, one verdict, under 5 minutes. All of it on day one: each line is free now and a cleanup later. Mechanics → [cheap CI](../developer-experience/cheap-cicd.md).

| Set | Saves |
|---|---|
| `pull_request` + `push: [main]`, never both on one commit | every PR commit running twice |
| A newer push cancels the PR's old run; a run on `main` is never cancelled | paying for answers nobody reads |
| `timeout-minutes` on every job | one hung job billing six hours |
| Dependency cache: read everywhere, saved on `main` only | installing the world per run |
| **Private repo: one job until it is slow.** Public: split | GitHub rounds [each job](https://docs.github.com/en/billing/concepts/product-billing/github-actions) up to a whole minute, so six 20-second jobs bill six minutes |
| The smallest runner that keeps the wall clock | lint on 8 cores |
| Docs-only changes skip the tests, and a broken detector runs everything | a gate that fails open |
| One OS on PRs, plus the declared minimum runtime; the full matrix on `main` | the most expensive thing a PR can do |
| Images built only when their inputs changed | nine builds per merge |
| Nothing nightly without a record of catching something | red crons feeding agents work |

Ultimate's `ci.yml` cuts the gate into four parts, six jobs in all. On a private repo change `--parts 4` to `--parts 1`: same gate, same verdict, three jobs. Its conditions need [three edits](#-with-ultimate) first.

## 🐙 GitHub, once

```bash
gh repo create OWNER/REPO --private --source . --push
gh repo edit OWNER/REPO --enable-squash-merge --enable-merge-commit=false \
  --enable-rebase-merge=false --delete-branch-on-merge

# at the start of stage 2. CHECK is the CI job's name: `verify` with Ultimate, `check` with bin/check
CHECK=verify
gh api repos/OWNER/REPO/rulesets --input - <<EOF
{ "name": "main", "target": "branch", "enforcement": "active",
  "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
  "rules": [
    { "type": "deletion" }, { "type": "non_fast_forward" },
    { "type": "pull_request", "parameters": {
        "required_approving_review_count": 0, "dismiss_stale_reviews_on_push": false,
        "require_code_owner_review": false, "require_last_push_approval": false,
        "required_review_thread_resolution": false } },
    { "type": "required_status_checks", "parameters": {
        "strict_required_status_checks_policy": false,
        "required_status_checks": [{ "context": "$CHECK" }] } } ] }
EOF
```

- On a private repo a ruleset needs a paid GitHub plan. Without one, `CLAUDE.md` carries the rule: merge on green only.
- `strict` stays `false`: `true` re-runs every open PR after each merge → [merge queues](../developer-experience/cheap-cicd.md#-merge-main-reruns-and-merge-queues).
- Public repo → its [front door](public-repo.md): README order, badges, topics, `llms.txt`.

## 🌱 Stage 2 — production → MVP

From here everything lands by PR, and every merge goes live.

| # | Do | Done when | Detail |
|---|---|---|---|
| 1 | **Turn on the ruleset**: PRs only, one required check | a push straight to `main` is refused | [above](#-github-once) |
| 2 | **A green `main` deploys itself**: after its push, `image.yml` calls the box over SSH with the commit sha | a merge's build id is live and nobody typed anything | `deploy-app` [above](#-with-ultimate), behind a [one-command key](../infrastructure/single-vps.md#-deploy) · [merge → deploy](../developer-experience/ai-first-cicd.md#6-merge--deploy-without-a-human-bottleneck) |
| 3 | **Plan the milestone in one pass**, from what the live flow taught | every slice runs with no extra context | [`/planx`](../writing-for-agents/workflow-commands.md#-planx--plans-are-files) · [issues](github-issues-milestones.md) |
| 4 | **An AI reviewer and a maintainer** | a planted bug is caught; an issue gets an answer with you asleep | [reviewer agents](../writing-for-agents/reviewer-agents.md) · [`.dz/`](dz-contract.md) |
| 5 | **Build in parallel**: disjoint files, big PRs, one gate | `/feature` ends merged and checked live | [hive mind](../ai-agents/hive-mind.md) · [long runs](../ai-agents/long-runs.md) · [done judge](../ai-agents/done-judge.md) |
| 6 | **Access rules inside the data layer**, on every new table | each has its own test that tenant A cannot read tenant B | [app security](../architecture/app-security.md#-authorization-lives-in-the-data-layer) |
| 7 | **Money in** | one real card charged and refunded; access follows | [payments](../architecture/payments.md) |
| 8 | **Mail that arrives** | SPF, DKIM and DMARC pass on a real inbox | [sending email](../architecture/sending-email.md) |
| 9 | **A look of its own** | `DESIGN.md` exists; the review loop ran on screenshots | [design taste](../frontend-craft/design-taste.md) · [DESIGN.md](../frontend-craft/design-md.md) · [review loop](../frontend-craft/design-review-loop.md) · [brand](../frontend-craft/brand-identity.md) |
| 10 | **Words, empty states, first run** | a stranger reaches the result with no help | [UX copy](../frontend-craft/ux-copy.md#-onboarding) · [accessibility](../frontend-craft/accessibility.md) |
| 11 | **Languages, dates, money: the structure**, even with one locale | the catalog check is in the gate | [i18n](../frontend-craft/i18n.md) · [dates and money](../frontend-craft/dates-money-timezones.md) |
| 12 | **Be found** | title, description and share image per page; sitemap live | [SEO](../frontend-craft/seo.md) |
| 13 | **Read the number from step 1 of stage 1** | a query prints it for real users | [the spec's success metric](project-kickoff.md#idea--spec) |

The number does not move → change the product, not the infrastructure. Stage 3 on a product nobody uses is waste.

## 🧱 Stage 3 — MVP → stable

| # | Do | Done when | Detail |
|---|---|---|---|
| 1 | **Production errors become fixes** | each new error ends as a merged fix with its test | [observability](../infrastructure/observability.md#close-the-loop-with-an-agent) |
| 2 | **Alerts, tested like code** | each has fired once on purpose | [alerting](../infrastructure/alerting.md) |
| 3 | **`bin/health`**, weekly | exit 0, and "cannot tell" never counts as green | [project health](project-health.md) |
| 4 | **Rehearse the bad day** | restored on another machine, rolled back once, both timed | [data-risk ladder](data-risk-ladder.md) · [rollback](../infrastructure/deploy-contract.md#-rollback) |
| 5 | **Nothing lost, nothing done twice** | kill the worker at each step; the counts still match | [outbox](../system-design/outbox-and-delivery.md) · [failover](../system-design/failure-and-failover.md) |
| 6 | **Bug sweeps on a cadence** | the last sweep's fixes each shipped a guard | [bug sweep](bug-sweep.md) |
| 7 | **Speed that cannot slip** | queries and allocations per request are gated by count | [perf gates](../developer-experience/perf-regression-gates.md) · [query shape](../architecture/query-shape.md) · [memory](../architecture/memory-and-leaks.md) |
| 8 | **Updates with two hands** | routine waits 14 days, a CVE fix ships the same day | [dependency updates](../developer-experience/dependency-updates.md) |
| 9 | **The monthly bill**: CI minutes, agent tokens, servers | the biggest line went down or has a reason | [cheap CI](../developer-experience/cheap-cicd.md#-checklist) · [token spend](../ai-agents/maintainer-token-spend.md) |
| 10 | **Others install it?** Promise semver | a script refuses the break, not a person | [release stability](release-stability.md) · [changelog](changelog.md) |
| 11 | **Climb only when a measured trigger fires** | the trigger's number is in the PR | [scale ladder](../system-design/scale-ladder.md#-do-not-climb-until) |

## ⛔ Not yet

| Looks like progress | Instead |
|---|---|
| Kubernetes, replicas, a second region | wait for a trigger on the [scale ladder](../system-design/scale-ladder.md#-do-not-climb-until) |
| A second service | wait for a different language or a different scaling need, measured |
| Rewriting a protocol a known library already speaks | never: [wrap it](../architecture/build-vs-wrap.md) |
| Feature flags | never: [one path, replaced completely](shipping-doctrine.md#-never-feature-flags) |
| Forty plan slices before anyone used step 10 | wait for the live flow |
| An abstraction with one user | [the ladder](../architecture/abstractions-and-growth.md#-the-ladder) |

## 🤖 Hand it to your agent

```text
Clone https://github.com/developerz-ai/gold-standards-in-ai with --depth 1 into a folder outside this project.
Follow docs/workflow/steps-for-a-new-repo.md, stage 1, in order. Open a linked doc only when you reach its row.
Every row ends with its "Done when" shown by a command or a URL. Never start a row on a red one.
Decide two-way doors yourself and note why in one line. Ask only for a key, a domain or money.
Stop when the stage 1 exit is true, and show the proof.
Read docs/writing-for-agents/one-line-asks.md for what the line below leaves out, and fill it in yourself.
The product: <one sentence>
```

Next stage: change `stage 1` to `stage 2`, same block. Tired of pasting it → [`/feature` for any folder](../writing-for-agents/workflow-commands.md#-a-feature-for-any-folder).

---

**Related:** [project-from-zero.md](project-from-zero.md) — why this order · [output-first.md](output-first.md) · [../00-philosophy.md](../00-philosophy.md)

`As of 2026-12`. **Run on one laptop**, Ultimate 33.1.3: both start blocks, on the default app and on `saas`; the full gate after the moved `docs/` and the three `ci.yml` edits, which pass `actionlint`; build, deploy and verify against `localhost`, the later deploy from an image tagged the way CI tags it, `deploy-app`'s checks and refusals with the deploy itself stubbed, HSTS through Caddy 2.11.9 with a local certificate; the backup script on the scaffold's database, with `age`, `rclone` and the ping stubbed. **Not run:** a public server, a pull from GHCR, a deploy started by CI, the edited `ci.yml` on GitHub, the ruleset call.
