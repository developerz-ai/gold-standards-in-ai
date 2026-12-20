# 🔔 Alerting — rules that fire, tested like code

> A wrong alert rule raises no error — it just never fires. Every rule waits, carries a tier, links a runbook anchor, has a `promtool` fixture that fails without it, and has a companion that fires when its own input vanishes.

Errors as an agent work-queue live in [observability.md](observability.md); this page owns the Prometheus/Alertmanager path. Numbers below are from production rule sets, `As of 2026-12`.

## 📏 The rules

| Rule | Fails when |
|---|---|
| Name the thing you actually measure | "node down" built on `up{job="node-exporter"} == 0` — that only proves a scrape failed |
| Smooth a flickering series, then double the `for` | a crash-loop that ran 45 minutes on ten replicas never fired |
| Guard the trivially-true case | a deployment scaled to zero pages forever; a never-issued cert reads expiry `0` |
| Aggregate churning labels out of the alert's identity | a label flipping mid-incident resets the `for` clock on every flip |
| Every input a rule reads has an `absent()` arm in a companion rule | the exporter stops being scraped, or drops one collector, and the rule goes quiet with it |
| Alert on the alerting path itself | the notification relay crash-loops and nobody is paged about anything |
| Every rule has a `promtool` fixture that fails without the change | a rule nobody fed synthetic series to has never fired |
| Backtest a threshold change over ~14 days of real data first | a 6h window fired 24× in 14 days on noise |
| A threshold is a fraction of the live limit series, never a copied number | the limit moves; the copied line now fires at a healthy level |
| A scheduled job is watched by time-since-last-success, plus an `absent()` arm | a nightly dump failed 5 of 6 nights and nothing fired |

## 🌊 Alerts that silently never fire

| Trap | Mechanism | Shape |
|---|---|---|
| Flapping series | Restart backoff gives a crash-looping pod a brief `Running` window; a 30s scrape sees `CrashLoopBackOff` ~1 time in 10. Each gap drops the series and **resets the `for` clock to zero** | `max_over_time(<series>[5m])` holds it true across the gaps |
| The smoothing eats the grace | `[5m]` holds the series true 5 minutes *past* the last bad sample. At `for: 5m` it pages on a pod healthy for four minutes | `for: 10m` = five minutes of real sustained fault. Smoothing window × 2 |
| Trivially true | Zero available replicas on a deployment deliberately scaled to zero. A never-issued cert exports expiry `0`; `0 - time()` is hugely negative | `and spec_replicas > 0` · `cert_expiry_seconds > 0 and …` |
| Label churn | An output label cycling (`Degraded → Progressing → Degraded`) changes the series fingerprint; the pending alert resolves, the clock restarts. `max_over_time` does not help — it is per series | `max by (name, namespace) (…)` — one stable series |
| Vanished input | The source exporter stops being scraped; the series is absent; the rule cannot fire *at all* | A companion with one `absent()` arm per input the rules read, plus the exporter's own `up == 1` — rated **critical** so a broad warning inhibition cannot mute it. A series that exists only while unhealthy (`waiting_reason`) gets no arm; the `up` arm covers it |
| Wrong metric name | Not an error — an expression over nothing. `_total` suffixes differ by exporter version and compat flags | Check every name against a live scrape before merge |

```yaml
# alerts.yml
groups:
  - name: workloads
    rules:
      - alert: PodCrashLooping
        expr: |
          max by (namespace, pod) (
            max_over_time(kube_pod_container_status_waiting_reason{reason="CrashLoopBackOff"}[5m])
          ) == 1
        for: 10m                         # 2 × the [5m] smoothing window
        labels: { severity: warning, tier: ticket }
        annotations:
          summary: "{{ $labels.namespace }}/{{ $labels.pod }} is crash-looping"
          runbook_url: https://runbooks.example.com/alerts#podcrashlooping

      - alert: DeploymentNoReplicas
        expr: (kube_deployment_status_replicas_available == 0) and (kube_deployment_spec_replicas > 0)
        for: 10m
        labels: { severity: critical, tier: page }

      # The companion: one arm per input the rules on this page read.
      # Not waiting_reason — it exists only while a container waits, so absent is healthy.
      - alert: AlertInputsMissing
        expr: |
          absent(up{job="kube-state-metrics"} == 1)
            or absent(kube_deployment_spec_replicas)
            or absent(kube_deployment_status_replicas_available)
            or absent(kube_cronjob_created)
            or absent(kube_node_status_condition{condition="Ready"})
            # absent() only sees total loss; one deployment losing its series while another still exports:
            or (kube_deployment_created unless on (namespace, deployment) kube_deployment_spec_replicas)
        for: 15m
        labels: { severity: critical, tier: page }
```

## 🧪 Alerts are tested code

| Gate | What it proves |
|---|---|
| `promtool check rules <file>` | the file parses, the expressions are valid PromQL |
| `promtool test rules <file>.test.yml` | the rule fires on the series it claims, at the time it claims, and not before |
| The fixture fails without the change | run it against the old rule once — a fixture green both ways tests nothing |
| A log-rule harness in CI | Loki ruler rules get the same treatment: feed lines, expect the alert |
| A structural test over every rule | each rule has a `for` matching `^\d+[smh]$`, a severity/tier label, and a `runbook_url` anchor that **exists as a heading** in the runbook file |
| A coverage test over every scheduled job | every backup-shaped job is named by some rule's matcher — a new job is unwatched until someone adds it |
| Dashboard line = rule threshold | the dashboard draws the rule's threshold from the same value; a test holds them equal so they cannot ship apart |

The fixtures — `PodCrashLooping` green with `max_over_time` and red without it, red again at `for: 11m`; `AlertInputsMissing` firing with one input gone (verified on `promtool` 3.17, `As of 2026-12`):

```yaml
# alerts.test.yml — promtool test rules alerts.test.yml
rule_files:
  - alerts.yml
evaluation_interval: 1m
tests:
  # Scraped in CrashLoopBackOff one minute in three. `stale`, not `_`:
  # `_` is a missing sample the 5m lookback papers over, so the gap never shows.
  - interval: 1m
    input_series:
      - series: 'kube_pod_container_status_waiting_reason{namespace="app",pod="api-0",container="api",reason="CrashLoopBackOff"}'
        values: "1 stale stale 1 stale stale 1 stale stale 1 stale stale"
    alert_rule_test:
      - eval_time: 9m
        alertname: PodCrashLooping
        exp_alerts: []                 # still pending
      - eval_time: 10m                 # the exact `for` — 11m would fail here
        alertname: PodCrashLooping
        exp_alerts:
          - exp_labels: { severity: warning, tier: ticket, namespace: app, pod: api-0 }
            exp_annotations:
              summary: "app/api-0 is crash-looping"
              runbook_url: https://runbooks.example.com/alerts#podcrashlooping

  # The exporter is up but one input is gone: the companion still fires.
  - interval: 1m
    input_series:
      - series: 'up{job="kube-state-metrics"}'
        values: "1x20"
      - series: 'kube_deployment_status_replicas_available{namespace="app",deployment="api"}'
        values: "0x20"
      - series: 'kube_cronjob_created{namespace="app",cronjob="db-backup"}'
        values: "0x20"
      - series: 'kube_node_status_condition{node="n1",condition="Ready",status="true"}'
        values: "1x20"
    alert_rule_test:
      - eval_time: 15m
        alertname: AlertInputsMissing
        exp_alerts:
          - exp_labels: { severity: critical, tier: page }
      - eval_time: 15m
        alertname: DeploymentNoReplicas
        exp_alerts: []                 # blind, which is why the companion exists
```

Pin the `promtool` version in CI and locally to one number — [toolbox](../system-design/toolbox.md#-observability).

## 🏷️ Tiers

| Tier | Means | Delivery |
|---|---|---|
| **page** | fix it now | pushes to a phone; bypasses the chat relay |
| **ticket** | this business day | channel post + a task for an agent or human |
| **finding** | seen when someone looks | dashboard / report, no post |
| **signal** | context only | recorded, never notifies |

- A rule states the **worst** tier its failure can reach for a core target; support and dev targets are capped at runtime to ticket/finding.
- Group by `alertname` + `namespace` + `severity` — one post per incident, not one per pod.
- Repeat interval 24h for tickets. Standing groups re-posting every 12h were most of ~80 posts/day.
- A flood trains every reader — human or agent — to ignore the channel.

## 📉 Thresholds — backtest, then ratio

**Backtest a threshold change over ~14 days of real data before merging.** Run the candidate expression as a range query, count the episodes, check each against what actually happened.

| Candidate | 14-day backtest |
|---|---|
| 6h median over 1h line (shipped) | fired 24× for 122h — a 6h window held 10–20 events, a few slow ones flipped it |
| 24h median over 1h line | firing 256h — a day's median sits over the line most of the time |
| 24h median over 2h (measured baseline) | 4 firings, 37h — on three real slowdowns |

```bash
# episodes of the candidate over 14 days (5m steps); count runs at least `for` long
promtool query range --start="$(date -d '-14 days' +%s)" --end="$(date +%s)" --step=5m \
  http://localhost:9090 'quantile_over_time(0.5, job_latency_seconds[24h]) > 7200'
```

**Divide by the live limit series; never copy the limit into the rule.**

```promql
# 75% of each stream's configured bound — the bound is read live; -1 means unbounded
max by (stream) (stream_bytes / (stream_limit_bytes > 0)) > 0.75

# connections against the server's own setting, not a number from the runbook
sum by (instance) (pg_stat_activity_count) / max by (instance) (pg_settings_max_connections) > 0.8
```

- A limit raised 4 → 6 GiB left a "50%" line firing at a healthy 3 GiB; the fix was the fraction, not a new number.
- Runbook prose that quotes a denominator drifts too (450 written, 250 configured) — a test rejects the stale number.
- A rule judged against a **measured baseline** instead of the stated target says so in its description, with the condition to move the line back.

## 🔕 Alerts about alerting

| Failure | Looks like | Countermeasure |
|---|---|---|
| Notification relay crash-loops | every webhook fails; nobody is paged about anything | alert on `rate(alertmanager_notifications_failed_total[5m]) > 0`; route **that** alert through an independent native integration |
| One secret in a routing object cannot resolve | the operator validates the object as a unit and **drops it whole** — every receiver in it; only the null receiver remains | a channel you cannot lose gets its **own** config object; accept the duplicate post from the shared catch-all |
| Inhibition that cannot clear | a "while X fires, mute warnings" rule with X stuck = a permanent mute; one muted a critical zero-replicas alert for **7 days** | `max(alertmanager_alerts{state="suppressed"}) > 0` for 2h; exempt security alerts from broad inhibition |
| A silence nobody remembers | a long silence outlives its reason | alert on silences > 2h; the comment field says why |
| Whole cluster down | nothing in-cluster can page | off-cluster dead-man: write a freshness object every minute **only while** the alerting stack answers healthy; an outside watcher pages when it goes stale |
| A job whose designed state is "failing" | reusing a generic freshness rule paged "backup has never succeeded" for 12 days while real backups ran fine | its own rule, its own wording, a severity matching the real risk |

## 🗄️ Scheduled jobs and backups

**Freshness bounds backup age; it is not a failure record.** A job that stopped being scheduled never fails, so time-since-last-success is the alert that pages. A run that fails and is followed by a good one never crosses the age line, so a run-failure rule tickets every failed run.

`kube_cronjob_status_last_successful_time` **does not exist until the first success** — a staleness rule on it is blind to a job that has never succeeded. Two rules:

```yaml
- alert: BackupStale
  expr: time() - max by (namespace, cronjob) (kube_cronjob_status_last_successful_time{cronjob=~".+-backup"}) > 26 * 3600
  labels: { severity: warning, tier: ticket }

- alert: BackupNeverSucceeded      # keys off absence; ~a day late, but it fires
  expr: |
    (kube_cronjob_created{cronjob=~".+-backup"} < time() - 26 * 3600)
      unless on (namespace, cronjob) kube_cronjob_status_last_successful_time
  for: 1h
  labels: { severity: critical, tier: page }

- alert: BackupRunFailed           # a Job that ended Failed, even if the next run succeeds
  # the Job's terminal Failed condition — not kube_job_status_failed, which counts a pod a retry then fixed
  expr: max by (namespace, job_name) (kube_job_failed{condition="true", job_name=~".+-backup-[0-9]+"}) > 0
  labels: { severity: warning, tier: ticket }
```

All three read kube-state-metrics: the `up` and `kube_cronjob_created` arms of `AlertInputsMissing` above page when those series vanish.

| Prove a backup in its own job | Check |
|---|---|
| The whole dump is readable | `pg_restore -f /dev/null <dump>` — reads every data block. `--list` reads only the table of contents and passes a dump cut at 60% |
| It is not empty-but-valid | size floor — fail under N bytes for this database |
| The upload is what was written | `sha256sum` before upload, read back from object storage, compare |
| The set is complete | compare the snapshot inventory to the required volume set — [toolbox](../system-design/toolbox.md#-backups--networking) |
| A new job is watched | the coverage test above fails a backup job no rule names |

The job exits nonzero on any check; `BackupRunFailed` tickets the exit. Only a restore into a scratch database plus a row-count check proves the data loads — these checks are the cheap nightly floor under it.

## ❌ What an agent gets wrong

| Mistake | Instead |
|---|---|
| Writes a rule, eyeballs it, merges | `promtool test rules` with a fixture that fails on the old rule |
| `for: 5m` on a `[5m]`-smoothed expression | `for` = 2 × the smoothing window |
| Hard-codes `> 3.5e9` from today's limit | divide by the live limit series |
| Changes a threshold on intuition | backtest 14 days, list the episodes in the PR |
| One staleness rule per backup | staleness + never-succeeded + run-failed, and an `absent()` arm for their inputs |
| Proves a dump with `pg_restore --list` | `pg_restore -f /dev/null` — `--list` passes a truncated dump |
| Uses `_` for a missing scrape in a fixture | `stale` — `_` is hidden by the lookback window |
| Treats a quiet channel as healthy | alert on failed notifications, long suppressions, and a dead-man outside the cluster |
| A `runbook_url` pointing at no heading | a test resolves every anchor |

## 🔗 Related

| Doc | For |
|---|---|
| [observability.md](observability.md) | errors as an agent work-queue, logs, metrics |
| [kubernetes-gitops.md](kubernetes-gitops.md) | where rule files live and how they ship |
| [../system-design/toolbox.md](../system-design/toolbox.md#-observability) | `promtool`, Loki ruler, Prometheus scrape port |
| [../system-design/postgres-job-queue.md](../system-design/postgres-job-queue.md) | queue lag and dead letters worth alerting on |
| [../system-design/failure-and-failover.md](../system-design/failure-and-failover.md) | provider outage vs our outage |
| [../system-design/scale-ladder.md](../system-design/scale-ladder.md) | a rung you cannot observe is a rung you cannot operate |
