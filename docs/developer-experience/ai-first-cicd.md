# 🤖 AI-First CI/CD

When agents open most of the PRs, CI stops being a safety net for humans and becomes the **agent's feedback channel**. Design it for that reader: one command it can run locally, identical in CI, failures that name the fix, and a deploy it can verify without asking anyone.

## 1. One gate, two places — and a test that proves it

The agent must be able to earn certainty *before* pushing. That only works if the local gate and CI run the **same commands**.

```
bin/check  ≡  the CI job
   ├── stores preflight        (integration deps up)
   ├── typecheck  (all workspaces)
   ├── lint       (formatter + every custom guard)
   ├── test       (unit, then integration)
   └── compiled languages (cargo fmt --check, clippy -D warnings, test --all-features)
```

**Green locally ⇒ green CI.** Anything else teaches the agent that pushing is how you find out — which is the slowest possible loop.

### The parity test
Drift is invisible until it costs a day, so **assert it**: a test that parses the CI workflow and the local gate script and fails when they diverge.

```ts
// scripts/lint/ci-lint-parity.test.ts
it("CI runs every check bin/check runs", () => {
  expect(ciSteps()).toEqual(expect.arrayContaining(localGateSteps()));
});
```

Same shape for any generated artifact: commit it, and add a `--check` mode that regenerates and diffs.

```bash
bun scripts/docs/gen-tool-inventory.ts --check   # fails lint if the committed doc is stale
```

Real failure this prevents: a check that exists only in CI (`lint` was repo-wide there, scoped locally) makes agents push red repeatedly and blame the flake.

### Same commands, same toolchain: build with the oldest compiler CI uses
**Rule: before pushing, build with the oldest compiler and standard library in the CI matrix.** A newer local toolchain accepts code the old one rejects, so "green locally" means nothing for that leg. Give every leg a local twin that uses the same image, compiler and stages (`bin/ci <leg>`, `bin/ci --list`).

As of 2026-12, C++23 code built locally with a newer GCC broke on CI's GCC 14 / libstdc++ 14 leg (a C++23 coding-agent CLI, one ~430-file PR):

| Broke on GCC 14 | Why | Fix |
|---|---|---|
| `std::format("{:?}", s)` | libstdc++ 14 has no debug (`?`) format spec | escape and quote by hand, one helper |
| formatting a library string type (`boost::json::string`) | no `std::formatter` for it | convert at the call: `std::string_view{s}` |
| `for (auto& x : f().value())` | `-Wdangling-reference`, and a real dangle: the C++23 range-for lifetime extension (P2718) is GCC 15+, so on 14 `f()`'s temporary dies before the loop body | bind first: `auto r = f(); for (auto& x : r.value())` |
| a local shadowing another | `-Wshadow` under `-Werror` | rename |
| braced arguments inside a parenthesised `co_await (g({a, b}))` | GCC 14 rejects the parse | name the argument in a local first |
| `-Wmaybe-uninitialized` on a `std::expected` moved through a coroutine's completion | GCC 14 warns at `-O2`, a newer one does not | construct the result in a named local before completing; never a global `-Wno-` |

**Make the dangle impossible at the API.** A function that returns views into its argument gets a deleted rvalue overload, so a temporary argument is a compile error, not a `-W` that one compiler emits. Adding it surfaced two more dangling call sites at once:

```cpp
std::vector<std::string_view> split_lines(const std::string& text);
std::vector<std::string_view> split_lines(std::string&&) = delete;        // views into a temporary dangle
std::vector<std::string_view> split_lines(const std::string&&) = delete;  // a const temporary binds here, not to const&
```

### Sanitizer legs: install the symbolizer, or suppressions stop matching
**Rule: a sanitizer leg installs `llvm-symbolizer` and refuses to run without it.** Without it, frames print as `<null>` or bare addresses, and every name-based suppression (`race:`, `leak:`, `called_from_lib:` patterns) silently stops matching. A known third-party false positive, suppressed locally, then fails only CI, as a red build that names no function.

```yaml
sanitizers:
  runs-on: ubuntu-24.04
  env:  # job level: the preflight, the build and every test step read the same paths
    ASAN_SYMBOLIZER_PATH: /usr/lib/llvm-19/bin/llvm-symbolizer
    ASAN_OPTIONS: symbolize=1
    TSAN_OPTIONS: external_symbolizer_path=/usr/lib/llvm-19/bin/llvm-symbolizer:suppressions=sanitizers/tsan.supp
  steps:
    - uses: actions/checkout@<sha>
    - run: sudo apt-get install -y llvm-19   # ships /usr/lib/llvm-19/bin/llvm-symbolizer
    - name: symbolizer preflight
      run: |
        test -x "$ASAN_SYMBOLIZER_PATH" || { echo "missing: llvm-symbolizer"; exit 75; }
    - run: bin/ci sanitizers                 # build + tests, same env
```

**Also fix the trigger when it is cheap.** The report came from a library's by-name lookup cache (OpenSSL 3 fetching a digest implementation on every hash call); fetching the digest once (`EVP_MD_fetch` at startup, reused) removed the report and the per-call lookup, so the suppression could go.

## 2. Only do the work that changed

Path-filter the pipeline and reuse the **same** affected-detection logic as the local `:changed` commands ([inner-loop](inner-loop.md)). A TS-only PR must never compile Rust; an unchanged app must never rebuild an image.

```yaml
jobs:
  detect:
    runs-on: ubuntu-latest
    timeout-minutes: 5
    outputs:
      api: ${{ steps.f.outputs.api }}
      router: ${{ steps.f.outputs.router }}
    steps:
      - uses: actions/checkout@v7
      - id: f
        uses: dorny/paths-filter@v4
        with:
          token: ''        # diff with git: the REST file list stops at 3,000 files and reports success
          filters: |
            api:    ['apps/api/**', 'packages/**']
            router: ['apps/router/**']
  # A skipped required job counts as passing, so a bare `outputs.api == 'true'` FAILS OPEN when
  # `detect` errors or its file list is truncated. A detector that did not succeed runs everything.
  api:    { needs: detect, if: "!cancelled() && (needs.detect.result != 'success' || needs.detect.outputs.api == 'true')",    uses: ./.github/workflows/ts.yml }
  router: { needs: detect, if: "!cancelled() && (needs.detect.result != 'success' || needs.detect.outputs.router == 'true')", uses: ./.github/workflows/rust.yml }
```

The fail-closed gate, the truncation limits, triggers, concurrency and what each of these costs → [cheap-cicd.md](cheap-cicd.md).

Cache everything else ([linting-ci](linting-ci.md#cicd-is-the-bottleneck--cache-everything)). Target: **push → green in < 5 min**, because that number multiplies by every PR an agent opens.

Deciding what to **build and restart** is a separate, sharper problem than deciding what to **verify** — two content hashes per unit, not path filters → [smart-builds.md](smart-builds.md).

### Split the gate, merge the verdict — and prove the partition
**Rule: CI may split the gate across jobs only if one aggregate job proves every part ran exactly once.** Green across jobs must mean what local green means: every step, over the whole tree, passed.

```bash
bin/check --only typecheck --json                > parts/typecheck.json
bin/check --only unit --shard 2/4 --json         > parts/unit-2.json
bin/check merge parts/*.json --json              # the one required check
```

| Piece | Rule | Fails when broken |
|---|---|---|
| Each step runnable alone | `--only <step>[,<step>…] --json` pays nothing for the others; a red part reproduces locally with the same flags | a job can't be rerun on a laptop |
| Shards | a **pure function of the sorted file list** and `n`: round-robin, or longest-first from a **committed** timings file (each file, heaviest first, to the lightest shard) | a per-run timings cache restored in one job and not another splits two ways |
| Every step present | merge names a step no part ran | a deleted job leaves the gate green |
| One commit | every part carries the tested commit SHA; merge refuses a part whose SHA is not the one being gated | a rerun on a newer commit, same file names, is merged as if it were one run |
| Shards `1..n` exactly once, one `corpusHash` | merge names a missing shard, a duplicate, or two corpora | a shard is skipped and nothing notices |
| Shard files **partition** the corpus | the union hashes to `corpusHash`; a file in two shards or none is named | two shards split by different rules |
| Floors judged once, on the merge | test counts are **summed**, then the zero-tests floor; coverage is merged **by source location** (a line is covered if any shard covered it), then the floor; a shard with an empty slice is not red; shards that carry nothing merge to 0%, never to a skip | summing per-shard percentages or totals undercounts; an all-skipped step passes |
| A skip is written down | config holds `skip: { <step>: "<reason>" }` and a `skipCeiling` per step (e.g. `live: 3` skipped tests) | a step silently drops out; services go missing and tests skip green |

Split only when it pays: if the longest job is a coverage shard, a second runner for another step costs minutes and saves no wall clock → [cheap-cicd](cheap-cicd.md).

## 3. Gates that aren't tests

An AI-first repo enforces things a unit test can't see. Each is a CI job, each fails loudly:

| Gate | Guards against | Shape |
|---|---|---|
| **Custom lint guards** | repo-specific defect shapes recurring | `scripts/lint/*.ts`, one rule per file → [guards-and-gotchas](../writing-for-agents/guards-and-gotchas.md) |
| **Budget tests** | prompts/tool surfaces/skill catalogs silently bloating | assert byte or token ceilings on what ships in the standing context → [context-budget](../ai-agents/context-budget.md) |
| **Generated-doc `--check`** | a committed inventory going stale | regenerate + diff |
| **Dialect-compat guard** | a migration your dev engine accepts and prod's doesn't | static check on migration SQL → [data-and-scale](../architecture/data-and-scale.md) |
| **Secret scan** | a key in a diff | a PR job; pin third-party actions to a SHA |
| **Gate ratchet** | an agent loosening a rule, a `tsconfig` flag, or an allowlist to go green | diff vs merge base → [guards-and-gotchas](../writing-for-agents/guards-and-gotchas.md#-dont-weaken-the-gate--a-ratchet-not-a-rule) |
| **Agent-surface scan** | hidden instructions in `CLAUDE.md` / `.claude/**` / skills / `.mcp.json` | → [guards-and-gotchas](../writing-for-agents/guards-and-gotchas.md#-repo-poisoning-guard--the-agent-read-surface-is-code) |
| **Workflow security** | a PR turning CI into a credential leak | static check on `.github/workflows/*.yml` — below |
| **Perf counts** | a hot path quietly doing more work | instructions, allocations, commands per op — counts gate, wall-clock trends → [perf-regression-gates](perf-regression-gates.md) |
| **Agent evals** | a "cheap" prompt change breaking tool routing | **not** in the default gate — see below |

### Checks that judge the outside world run on a schedule
**Rule: a check whose verdict changes without a diff — new advisories (`npm audit`), a new linter release with new rules — is never a PR gate.** On a PR it reds a change that touched nothing, and the agent "fixes" the wrong diff.

| Rule | Why |
|---|---|
| Weekly cron + `workflow_dispatch`, `permissions: {}` at the top, `issues: write` on the job | read-only except the report |
| **Pin the tool version** in the workflow env (`ZIZMOR_VERSION: '1.31.1'`) | a new release's new rules become a deliberate bump |
| Run every tool to completion, then report | one finding never hides another |
| Report to **one** tracking issue, found by exact title: open or comment when red, **close** when clean | no issue per run; the issue state is the status |
| Still runnable locally (`npm run lint:all`) | an author can check before the cron does |

A known-bad advisory on a dependency you ship is a fix now, not a wait for the cron → [dependency-updates](dependency-updates.md#-the-fast-lane--the-second-hand-measured).

### Evals are a pre-merge gate, never a blocking CI job
Agent-behavior tests (does the model still pick the right tool? still load the right skill?) call **live models**: they cost money and they're stochastic. Keep them out of `bun test` globs and out of CI; run them deliberately before merging a change to prompts, tools, or skills, and paste the pass rates into the PR. A flaky paid job in the default gate gets muted within a week — and a muted gate is worse than none. One exception: a scheduled trend-line run on `main` that can never block a merge is fine; its recurring spend is an operator's call → [evals](../ai-agents/evals.md).

Report the right number. A step that passes 70% of single runs passes **at least once in 3** 97% of the time (pass@3) — but **all 3** only 34% of the time (pass^3 = 0.7³). Tool routing and release-critical paths run every turn, so they're judged on pass^k (k ≥ 3); new capability on pass@k. How we build them → [evals](../ai-agents/evals.md).

### Workflow security — CI is a credential store
`scripts/lint/workflow-security.ts` parses every workflow and fails on:

| Rule | Why |
|---|---|
| `pull_request_target` / `workflow_run` never checks out the PR head (`ref: ${{ github.event.pull_request.head.sha }}`) | that trigger runs with secrets and a write token — PR code would get both |
| Jobs with `id-token: write` (publish, release) never restore or save a shared dependency/build cache | a PR job can write a poisoned cache the trusted job then restores |
| `actions/checkout` sets `persist-credentials: false` unless the job pushes | the token otherwise sits in `.git/config` for every later step and dependency |
| Top-level `permissions:` declared, default `contents: read` | the default token is broader than any job needs |
| Third-party actions pinned to a full commit SHA | a moved tag runs someone else's code with your secrets |
| `trustedDependencies` in `package.json` set explicitly and minimal (`[]` if none) | Bun skips dependency lifecycle scripts except this list — and a default list of popular packages when unset; setting it replaces that default. Growth trips the [ratchet](../writing-for-agents/guards-and-gotchas.md#-dont-weaken-the-gate--a-ratchet-not-a-rule) |

## 4. Never push red — and never merge blind

- **Never push red.** The gate exists so the agent doesn't discover breakage in front of a reviewer.
- **A PR with 0 checks registered is not a passing PR.** Auto-merge right after a rebase can land red because checks haven't attached yet — wait for them to register.
- **A mergeable PR is not a reviewed PR.** `mergeStateStatus: CLEAN` ignores unresolved review threads unless the repo requires conversation resolution; a scripted merge counts them itself → [the check](../ai-agents/maintainer-token-spend.md#-bursts-and-shared-keys).
- **Cap PR size by repo kind** — the one table, with the in-flight rule → [workflow-commands](../writing-for-agents/workflow-commands.md#-pr-cap-by-repo-kind).
- **AI review on every PR** (CodeRabbit or equivalent) with path-scoped instructions; the merge is the agent's once every machine gate is green → [linting-ci](linting-ci.md#automated-ai-code-review).

## 5. Failures must be readable by the agent that caused them

CI output *is* a prompt. Optimize it:

- **Fail fast, one cause per job** — don't bury the real error under 400 lines of a second failure.
- **Name the fix in the message**: `apps/api/src/routes/x.ts:42 threw a bare Error — use an AppError subclass (src/errors/). scripts/lint/no-bare-error.ts`.
- **Expose logs to the agent**: `gh run view --log-failed` in the allow list, and a `/fix-ci` command that pulls the failing job, reproduces locally with the *scoped* command, fixes, pushes.
- **Flaky ≠ acceptable.** A flaky job trains the agent to re-run instead of read. Quarantine it with an issue, not a `continue-on-error`. A flaky **scheduled** job is worse: every red becomes a fix task for whichever agent watches it → [maintainer-token-spend](../ai-agents/maintainer-token-spend.md#-flaky-schedulers-feed-agents).

### Triage is a tool, not a grep
**Rule: one command fetches the failed jobs' logs once and prints only the causes, each job classed as code, infra or setup.** With 4 compiler/sanitizer legs, a raw `--log-failed` is thousands of lines per leg; an agent grepping it reads the wrong leg, misses the sanitizer summary, and reruns a real failure as a flake.

| Class | Fingerprint | Action |
|---|---|---|
| **code** | compiler `file:line:col: error:`, a test `FAILED:` block with its expansion, the failed-test list, `SUMMARY: *Sanitizer`, the red gate stage | read the causes, fix, reproduce with the scoped command |
| **infra** | by **step metadata**: the failed step is a runner or package-manager step (checkout, toolchain setup, dependency install, cache restore), or the job was cancelled / lost its runner with no cause line | rerun that job, by id, after the run **finished** |
| **setup** | the gate's precondition exit (`75`) and its `missing:` lines | fix the runner image or the setup step; a rerun changes nothing |
| **log unavailable** | the log expired or would not fetch | open the job page; no rerun advice |

The contract the tool keeps; each rule is a review finding a shell sketch of it drew:

| Rule | Fails when broken |
|---|---|
| **Infra comes only from step metadata, never from log text.** The app's own build and tests print "fetch failed" and "could not resolve host" too | an app's network test fails, is classed infra, and is rerun as a flake |
| **Causes beat infra.** A job with a cause line is code, even if it was cancelled later | a real compiler error is rerun |
| **Read the jobs once; one job's failed lookup never ends the loop** | the first expired log hides every other leg's cause |
| **Strip ANSI and timestamps, print causes only, capped per job** | the agent reads thousands of lines and the wrong leg |
| **Rerun by job id, only after the run finished.** `gh run rerun --failed` reruns the code failures beside the infra one | code failures rerun, legs billed twice, the agent learns to [re-run instead of read](#5-failures-must-be-readable-by-the-agent-that-caused-them) |

The step metadata, in one call:

```bash
gh run view "$RUN" --json jobs --jq '.jobs[] | select(.conclusion == "failure" or .conclusion == "cancelled")
  | {id: .databaseId, name, conclusion, failed_step: ([.steps[] | select(.conclusion == "failure") | .name][0])}'
```

A full implementation: one C++ CLI's `bin/ci-failures`.

- **Never poll CI in a loop.** One blocking wait (`gh run watch "$run" --exit-status`, or a repo `bin/pr-wait <pr>` on the event stream), then one `bin/ci-failures` → [the hook that refuses wait loops](../writing-for-agents/permissions.md).

## 6. Merge → deploy without a human bottleneck

GitOps handoff: CI builds and pushes images, the cluster pulls them. **CI holds zero cluster credentials** → [kubernetes-gitops](../infrastructure/kubernetes-gitops.md).

- **Migrations self-deploy** (a pre-sync job). Treat that as a design constraint, not a convenience: a migration merges ⇒ it runs, everywhere, once, forever → [data-and-scale](../architecture/data-and-scale.md#-migrations-vs-backfills) · lock-safe DDL + drop-after-rollout → [ordering](../architecture/data-and-scale.md#-lock-safe-ddl--deploy-ordering).
- **Data rewrites run themselves too** if you wire a post-sync backfill job — so write one as if it executes the moment it merges, because it does.
- **Release reads the whole CI run, never re-runs a piece of it.** Gate the publish on the tagged commit's CI run concluding `success` — every gate part, app, coverage bar and image build. Real failures: a release workflow that re-ran the gate itself, without the test services, executed 10 of 342 live tests and passed; one that read only the `verify` job published a tag whose app gate was red.
- **Content-hash the build**: rebuild only units whose inputs changed; roll the rest.
- **Verify the roll, don't assume it.** Confirm the deployed build id from a live probe (`/version`, a build-sha meta tag, pod image digest) — *never* by grepping the bundle for a string; code-splitting will lie to you.
- **Env vars are a contract**: a new runtime variable ships with its `.env.example` entry and an explicit line in the PR description for whoever mirrors it into the cluster. A ConfigMap change usually needs a rollout restart to take effect — say that in the runbook.

## 7. Production errors are the pipeline's last stage

Wire the error monitor into the loop: a new issue → an agent reads the trace, writes a reproducing test, opens the PR. The deploy isn't "done" when the roll finishes; it's done when the symptom is gone → [observability](../infrastructure/observability.md).

---

**Related:** [cheap-cicd.md](cheap-cicd.md) — where the CI minutes go · [dependency-updates.md](dependency-updates.md) — the 14-day wait and the CVE fast lane · [inner-loop.md](inner-loop.md) · [linting-ci.md](linting-ci.md) · [../ai-agents/evals.md](../ai-agents/evals.md) · [guards-and-gotchas.md](../writing-for-agents/guards-and-gotchas.md) · [../workflow/shipping-doctrine.md](../workflow/shipping-doctrine.md)
