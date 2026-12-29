# 🪙 AI-Maintainer Token Spend

An AI maintainer's bill is cut by **removing work that should never start**, never by capping work that should finish. Measure by lane first: the lane everyone suspects is rarely the big one. Measure your own runs over 30 days before acting on this page.

Why a cap is the wrong tool → [agent-work-limits.md](agent-work-limits.md). Harness-level savings inside a run → [harness-techniques.md](harness-techniques.md). The CI half of the bill → [../developer-experience/cheap-cicd.md](../developer-experience/cheap-cicd.md).

## 📊 Measure by lane first

Lanes worth separating: issue-driven coding, PR shepherding (fix rounds on open PRs), survey scouts, platform care, code review, scheduled checkups, setup, triage.

The usual suspect is the schedule. The big pools tend to be PR shepherding and failed coding runs. Cut by your own table, not by the hunch.

| Per lane, record | Decides |
|---|---|
| Tokens, split input / cache-read / output | where the bill is |
| Outcome per run: merged, filed, no-op, failed, cancelled | which tokens bought nothing |
| The input each run started from (PR head, check states, thread ids) | whether a run was a repeat |

## ✅ Keep review

Code review is cheap per run, wastes little, and is the lane people value. It is the last thing to cut and the first thing to protect when a key runs short.

## 🗑️ Kill the schedule that finds nothing

Score every schedule by **product merges per firing**, over a window long enough to hold a bad week.

| Schedule | Typical result | Verdict |
|---|---|---|
| daily security / release check | mostly PRs that rewrite a report file to say "no release" | delete |
| daily health check | a few asks, no merges | delete |
| improvement pass | product merges | keep, slower cadence |
| hygiene pass | several product merges per firing | keep |
| a lane that fails most of its runs | noise | turn off |

| Rule | Fails when |
|---|---|
| **A no-op verdict ships nothing** — no PR, no commit, no report rewrite | a "nothing to release" run merges a dated report into the repo every day |
| A schedule with no merge on record gets slower or goes | it stays because it is cheap per firing |
| A lane that fails most of its runs is turned off before it is tuned | a stream of "fix stale citation" PRs trains reviewers to skim |
| Daily only with a record of merges | "daily" was the template default |

## 🔁 Kill the same-input rerun

Often the largest removable pool: a fix round that repeats the same action on an **unchanged PR head**, after a round that pushed nothing.

| Rule | Mechanism |
|---|---|
| **No new round until an input changes** | fingerprint what the round reads — head SHA, check conclusions, and each unresolved thread's id **with a digest of its comments' bodies**; same fingerprint as the last round that changed nothing → no run. Thread ids alone suppress the round a new reply should start; comment ids alone miss an edited comment |
| A round that pushed nothing records why | the next wake-up reads the reason instead of re-deriving it |
| A blocked item waits on an event, not a poll | the wake-up is the push, the check result, the reply |

This is the [lack-of-progress bound](agent-work-limits.md#the-one-bound-that-stays-lack-of-progress) applied across runs: identical input, no new state. It names a failure, not a bill.

## 🔂 Retries are not the main waste

Failed and cancelled coding runs look like the waste, and the reflex is "stop retrying". Look at the attempt first:

| Attempt | What to expect |
|---|---|
| First and second | a retry often succeeds |
| The third, on the same input | it almost never does |

Keep early retries. By the third attempt on the same input the run is a same-input rerun: change what it starts from — the failure, what was tried, a narrower task — or hand it up with that record.

## 🗓️ Cadence — weekly, twice a month, monthly

Schedule keys → [the `.dz/` contract](../workflow/dz-contract.md#the-policy-file).

| Schedule | Cadence | Config |
|---|---|---|
| Release-due check | weekly, Monday — **only in a repo that publishes** | `days: [mon]` |
| Improvement pass, active repo | twice a month — the 1st and 3rd Monday | `days: [mon]` + `weeks_of_month: [1, 3]` |
| Improvement pass, idle repo | monthly — the 1st Monday | `days: [mon]` + `weeks_of_month: [1]` |
| Survey of an idea-stage repo | off | nothing is broken in a repo with nothing running |
| Any daily checkup | only with a record of merges | — |

```yaml
schedules:
  - name: improve
    days: [mon]
    weeks_of_month: [1, 3]     # week n = days 7n-6..7n, UTC: the 1st and 3rd Monday
    hours_utc: [8]
    brief_file: .dz/schedules/improve.md
```

| Rule | Fails when |
|---|---|
| `weeks_of_month` narrows `days`, it does not replace it — pair it with **one** weekday | `[1]` over seven `days` fires seven times in the first week |
| `[1, 3]` is twice a month, not every 14 days | the 3rd Monday to the next 1st Monday is three weeks in a month with five Mondays |
| The cadence lives in the schedule, not in the brief | a brief that opens "act only on the first Monday" still fires — and bills — the other three |

## 🧯 Why a cap is the wrong tool

[Never cap the work](agent-work-limits.md#-freedom-never-cap-the-work) stands; this page is how to spend less without breaking it.

| A token cap | Removing the work |
|---|---|
| bills twice: the tokens before the cut, then the rerun | bills zero: the run never starts |
| stops real work mid-task and escalates it to a human | touches only runs that had nothing to do |
| cannot tell yet another identical round from a hard migration | separates them by input and outcome |

Every cut on this page is one of three: a **same-input rerun**, a **no-op schedule**, a **noisy lane**. None limits how much a run that should exist may do.

## 🎲 Flaky schedulers feed agents

A red scheduled job is an instruction to whoever watches it. A nightly job that fails now and then turns each red into a fix task, up to new code written to "fix" a single HTTP 504.

| Rule | Because |
|---|---|
| Re-run before any model reads the failure | deterministic before AI → [harness-techniques](harness-techniques.md#the-techniques-ranked) row 16 |
| A transient — 5xx, timeout, rate limit — is never a code task | the "fix" is new code guarding against a failure that already went away |
| Fix the flake at its source, or take the job off the schedule | every red is billed twice: the run, then the agent |
| The fix task carries the failure history | "1 of the last 10" reads differently from "red" |

The CI side of the same job → [cheap-cicd](../developer-experience/cheap-cicd.md#-crons).

## 🌊 Bursts and shared keys

A fleet-wide sweep, with many agents and many PRs open at once, is its own load test.

| What broke | Rule |
|---|---|
| The shared inference keys saturated; unrelated runs stalled behind the sweep | stagger a fleet-wide sweep; a key shared with production is production capacity |
| One rate-limited post to the code host froze review delivery for everyone: the client slept through its retries inside a serial drain | a throttled call re-queues itself; it never sleeps in a shared queue |
| Agents polled "still blocked?" every few minutes | hand the wait to a token-free shell loop that wakes the agent on the event → [harness-techniques](harness-techniques.md#the-techniques-ranked) row 13 |
| A scripted merge loop merged PRs that still carried open review findings, some of them real bugs | "mergeable" is not "reviewed" — see below |

`mergeStateStatus: CLEAN` ignores unresolved review threads on a repo without required conversation resolution — and zero open threads is also what a PR **nobody reviewed yet** looks like.

| Gate | Enforced by |
|---|---|
| A review verdict for the current head | the forge: the reviewer's verdict is a **required status check**, so a PR whose review has not run cannot merge |
| Zero unresolved threads | the forge: **required conversation resolution** — a thread opened after any script read still blocks the merge |
| The commit that was checked is the commit that merges | `--match-head-commit` |

**Switch both forge rules on before a script merges anything.** The script is an early read of the same gates, never a substitute: without the rules, a thread opened after its read does not move the head, and the merge goes through. It refuses what it cannot see: a verdict that is not green on this head, or more threads than one page.

```bash
# REVIEW_CHECK + REVIEW_APP_ID: the reviewer's check-run name AND the app that owns it - any app can post a
# check under any name. A check, not a submitted review: a reviewer may post only one of the two.
verdict=$(gh api -X GET "repos/$OWNER/$REPO/commits/$HEAD_SHA/check-runs" \
  -f check_name="$REVIEW_CHECK" -F app_id="$REVIEW_APP_ID" --jq '.check_runs[0].conclusion // "missing"')
[ "$verdict" = success ] || { echo "PR $PR: $REVIEW_CHECK is $verdict on $HEAD_SHA - not merging"; exit 1; }
threads=$(gh api graphql -F owner="$OWNER" -F repo="$REPO" -F pr="$PR" -f query='
  query($owner: String!, $repo: String!, $pr: Int!) {
    repository(owner: $owner, name: $repo) {
      pullRequest(number: $pr) { reviewThreads(first: 100) { pageInfo { hasNextPage } nodes { isResolved } } }
    }
  }' --jq '.data.repository.pullRequest.reviewThreads')
jq -e '.pageInfo.hasNextPage | not' <<< "$threads" > /dev/null \
  || { echo "PR $PR: more than 100 review threads - page them before deciding"; exit 1; }
unresolved=$(jq '[.nodes[] | select(.isResolved | not)] | length' <<< "$threads")
[ "$unresolved" = 0 ] || { echo "PR $PR: $unresolved unresolved review threads - not merging"; exit 1; }
gh pr merge "$PR" --squash --match-head-commit "$HEAD_SHA"
```

---

**Related:** [agent-work-limits.md](agent-work-limits.md) — never cap the work · [harness-techniques.md](harness-techniques.md) — savings inside a run · [multi-agent-ops.md](multi-agent-ops.md) — many agents, one machine · [../workflow/dz-contract.md](../workflow/dz-contract.md) — the schedule keys · [../developer-experience/cheap-cicd.md](../developer-experience/cheap-cicd.md)
