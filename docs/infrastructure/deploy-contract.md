# 🚦 Deploy Contract — migrate first, refuse when behind, two releases may serve

> **Migrate is its own role, run to completion before any serving role of the new build; a serving role never runs DDL; a role over a schema behind its build waits unready, then exits with a code; two adjacent releases may serve together; a rollback is a redeploy of the older image.** Each guarantee is held by code or a manifest line, and a CI drill proves the order.

Schema-change PR order and lock-safe DDL → [../architecture/data-and-scale.md](../architecture/data-and-scale.md#-lock-safe-ddl--deploy-ordering). Probes, grace, rollout strategy → [kubernetes-gitops.md](kubernetes-gitops.md#-workload-runtime-contract). Drain → [../architecture/resource-lifetimes.md](../architecture/resource-lifetimes.md#-bounded-drain-on-shutdown).

## 📜 The guarantees

| Guarantee | Held by |
|---|---|
| migrate finishes before any role of the new build serves | one migrate Job / `ROLE=migrate` run, ordered per applier ([below](#-order-under-every-applier)) |
| the same order under every applier — Helm, Argo CD, a hook-blind `kubectl apply`, a rollback | the same Job, wired for each |
| a serving role never runs DDL | serving boot opens the schema in verify mode only; DDL lives in the migrate role |
| a role over a schema behind its build does not serve | one boot read of the schema stamp + the migration ledger ([below](#-a-role-over-a-schema-that-is-behind)) |
| it waits with bounded backoff, then exits with a coded error | a wait loop with a deadline knob (default 300 s; `0` refuses at once) |
| an old pod restarting mid-rollout still serves | the stamp keeps the last N schema hashes (16 in one framework), not just the newest |
| release N-1 runs on release N's schema | the migration generator refuses a rolling-unsafe change (a drop, a rename) in one release |
| a rollback over a destroyed column refuses before anything serves | the older image's migrate reads a "destructive" bit the newer migration recorded |
| in-flight work drains on `SIGTERM`; abandoned work exits non-zero | one drain implementation, a distinct exit code for "abandoned at deadline" (`70`) |
| every failure the running fleet can show raises an alert that links its runbook | `runbook_url` per rule; a test refuses a rule whose anchor is not a runbook heading |

As of 2026-12.

## 🔀 Order under every applier

| Applier | What runs migrate | What holds the serving roles back | A failed migrate |
|---|---|---|---|
| Helm | `helm.sh/hook: pre-install,pre-upgrade,pre-rollback` Job | no Deployment changes until the Job succeeds; `--wait --timeout 15m` | release fails; old pods keep serving |
| Argo CD | the same Job as `argocd.argoproj.io/hook: PreSync` (or `Sync` + `sync-wave: "-1"`) | the wave order | sync fails before any role rolls |
| hook-blind applier (`kubectl apply`, some GitOps tools) | an ordinary Job named `<release>-migrate-<hash of image + migrate config + chart version>` — a new image is a new Job | the roles waiting unready, `maxUnavailable: 0` keeping old pods serving | old pods keep serving; roles exit coded at the deadline |
| Compose | first boot: the `migrate` service under `docker compose up`. **Every later deploy: `docker compose run --rm migrate`, then `up --no-deps`** — a plain `up` removes the old container before it runs migrate → [single-vps](single-vps.md#-deploy) | every service: `depends_on: { migrate: { condition: service_completed_successfully } }` | `up` starts no dependent service |
| PaaS | the release phase, `ROLE=migrate` | the platform | the previous release keeps serving |

- **The Job is not optional for hook-blind appliers.** A chart that only declares hooks runs *no* migrate under an applier that ignores them — the roles' wait-then-refuse is the only thing left standing.
- **`helm rollback` runs the *target* revision's hooks.** A revision rendered before migrate became a `pre-rollback` hook skips the older migrate's checks — roll back by redeploying the older image instead.

What migrate does, in order:

| Step | Refuses with |
|---|---|
| framework/platform tables, one transaction, under a migration advisory lock | `SCHEMA_FAILED` |
| the app's migrations through its ledger, same lock, bounded lock wait (60 s) | `MIGRATE_CONCURRENT`, `LOCK_TIMEOUT`, `MIGRATION_CONFLICT`, `ROLLBACK_DESTRUCTIVE` |
| the live schema against the ledger just written | `SCHEMA_DRIFT` — non-zero exit, the deploy does not roll on |
| **last**: the build's schema hash onto the stamp | — |

**The stamp is the completion marker — written only after the drift check passes.** Written earlier, a role under a hook-blind applier reads a current stamp and ledger, turns ready, and serves a build the drift check is about to reject.

**A retained hash serves only inside the skew window** — the newest stamp entry and its declared predecessor. An older build found in the history is a rollback: it waits unready until **its own** migrate run re-stamps it as newest, so a destructive-rollback refusal lands before it serves.

## ⏳ A role over a schema that is behind

**Live, not ready; bounded wait; then a coded exit.** One boot read, two facts: is this build's schema hash in the stamp (migrate finished, drift check included), and is every migration this build ships in the ledger.

| The role finds | It |
|---|---|
| both current | serves |
| either behind | waits, re-reading on backoff (1 s, capped 15 s); logs one `schema waiting` line and one `schema applied` line; `/livez` 200, `/readyz` 503 — the orchestrator sees a live pod that is not ready, never a restart loop |
| still behind at the deadline | exits with `SCHEMA_UNAPPLIED` / `APP_MIGRATIONS_UNAPPLIED` and `waitedMs`; `SIGTERM` mid-wait ends it as a drain |
| a database that never answers | ends at the remaining deadline with the last verdict, or `DB_UNAVAILABLE` if no read answered |
| its hash in the stamp, newest stamped build another major | serves, one skew warning per boot — the supported major pair in the [skew window](#-the-skew-window) |
| its hash not in the stamp, newest stamped build a newer major | exits at once — no migrate of this build is coming |
| the ledger holding migrations it does not ship | serves, logs `migrations ahead` once — a rollback, or an old pod after the new migrate ran |

Live/ready split, why it matters → [kubernetes-gitops.md](kubernetes-gitops.md#-workload-runtime-contract) · coded errors an agent can act on → [../system-design/failure-and-failover.md](../system-design/failure-and-failover.md#-errors-carry-operational-fields).

## 🪟 The skew window

**Write down which version pairs may serve together.** A rolling deploy always runs two.

| Pair | Together? | Held by |
|---|---|---|
| app code N-1 and N, over N's schema | yes — one release apart | rolling-unsafe migrations refused; a drop takes two releases ([PR order](../architecture/data-and-scale.md#-lock-safe-ddl--deploy-ordering)) |
| app code N over N-1's schema | never | migrate-first; a role that meets it waits, then refuses |
| platform builds whose schema hashes are both in the stamp | yes — last N hashes | the stamp verdict |
| platform builds a major apart | yes, one warning per boot + a skew alert after 30 m | at most one major per upgrade step |
| browser tab of build A, web pod of build B | hashed assets: inside the retained-builds window; an action whose input changed incompatibly: `BUILD_SKEW` with a fix line | asset retention across builds; contract check per request |
| realtime client and sync node | only at the same wire `PROTOCOL_VERSION`; otherwise refused in both directions | each bump is an upgrade-guide entry |
| shared-cache payloads across builds | never | build id in the cache namespace → [../system-design/caching.md](../system-design/caching.md) |
| job enqueued by A, claimed by a B worker | yes | build-independent step memo; a removed step name fails loudly, never skips |

### Build id on every hop

The build id is a **content hash of the build** — never a timestamp, never `latest`.

| Hop | Carrier |
|---|---|
| server → browser | HTML meta + a build response header; also on `/livez`, `/readyz` |
| browser → server | the same header on every request |
| browser → realtime | build id in the socket handshake; a mismatch sends an `update-available` frame, never kills the socket |
| server → worker | build id column on the enqueued job row |
| asset paths, service-worker cache, cache namespace | stamped with the id |

Deploy verified by the served build id → [../developer-experience/linting-ci.md](../developer-experience/linting-ci.md#-four-measured-techniques).

## ⏪ Rollback

**A rollback runs the older build's migrate before any role rolls back.** Redeploy the older image; it migrates, then rolls.

| Schema ahead of the older build | Its migrate | Its serving roles |
|---|---|---|
| additive app migrations | passes, logs `ledger ahead of build` | serve, one `migrations ahead` line each |
| a migration recorded destructive (a dropped column the old code reads) | refuses `ROLLBACK_DESTRUCTIVE`; nothing serves | — |
| a platform schema change | re-applies its own DDL, moves its hash to the stamp's front | serve |

Then prove it: sample `/readyz` until every answer names the target build. Under GitOps with an image watcher, pause the watcher first or it rolls forward again. House default is still fix-forward → [../workflow/data-risk-ladder.md](../workflow/data-risk-ladder.md#-fix-forward-never-revert).

## 🧪 Drill: roles start before migrate

**Rehearse the order in CI, not in an incident.** Start every serving role on a scratch database *before* migrate, run migrate paused just before its final stamp write, then let it finish.

| Property | Holds when |
|---|---|
| `roles-wait` | each role is live, not ready, and logged exactly one wait line — still unready at the pause, with every table and ledger row already written |
| `serves-after-migrate` | each role turns ready after migrate, with no restart |
| `one-wait-line` | no log spam while waiting |
| `roles-not-played` empty | every role ran — a role skipped for a missing dependency (broker URL, logical replication) fails the CI job, never passes silently |

## 🚨 Failures, alert, runbook

| Failure | What you see | Alert |
|---|---|---|
| migrate Job fails | the deploy fails; old version serves; GitOps app `OutOfSync` | none from the app — the deploy command is the signal |
| migrate waits on a lock | `LOCK_TIMEOUT`, `MIGRATE_CONCURRENT` | none — the deploy fails |
| roles start before migrate | pods not ready, one wait line each; past the deadline, a coded exit and a restart | `SchemaUnapplied`, critical, after 10 m |
| new build crashes after boot | restarts; rollout stalls on `minReadySeconds: 10` | target-down |
| new build answers 5xx / slow | — | error-rate, error-budget burn, p95 latency |
| new build holds transactions / opens more connections | migrate waits on a lock; `53300` (too many connections) on pod start | long-transaction, connections-near-max |
| work abandoned on drain | `SHUTDOWN_TIMEOUT`, exit `70` | none — tune drain vs grace |

- **`minReadySeconds: 10` on every Deployment** — a pod that crashes seconds after its first ready probe stops the rollout instead of replacing a working one.
- **Pinned-egress workers deploy with `Recreate`** — a rolling update briefly doubles concurrent sends → [../system-design/failure-and-failover.md](../system-design/failure-and-failover.md#-failover--stateless-vs-stateful).

## ❌ What an agent gets wrong

| Mistake | Consequence |
|---|---|
| migrate on serving-pod boot ("auto-migrate") | N pods race the DDL lock; a failed migration crash-loops the whole fleet |
| hooks only, no Job for a hook-blind applier | that applier runs no migrate; new pods serve over the old schema |
| a role that crashes when the schema is behind | restart loop, backoff grows, the rollout stalls long after migrate lands |
| a role that waits forever | a never-run migrate looks like a slow boot; no coded exit, no alert |
| stamp keeps only the newest hash | an old pod restarting mid-rollout refuses a schema it can serve |
| build id = timestamp or `latest` | two builds of the same source disagree; skew undetectable |
| a live check that reads a unit the change does not ship in | PASS on the service, while the agent binary with the fix still waits on its own channel. Read the version of the thing that changed, where it runs |
| rollback by `git revert` of the image tag alone | the older migrate never runs; a dropped column surfaces as runtime 500s |

## 🔗 Related

- [kubernetes-gitops.md](kubernetes-gitops.md) — the cluster this contract runs on
- [../architecture/data-and-scale.md](../architecture/data-and-scale.md) — migrations vs backfills, lock-safe DDL
- [../system-design/change-feeds.md](../system-design/change-feeds.md#-mixed-version-fleets-closed-sets-take-two-releases) — closed sets across a mixed-version fleet
- [../architecture/resource-lifetimes.md](../architecture/resource-lifetimes.md#-bounded-drain-on-shutdown) — drain deadline under the grace period
