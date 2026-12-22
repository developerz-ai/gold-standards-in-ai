# 🩺 Project Health — a row table, three verdicts, never a silent green

> Health is a table — **signal · command · what healthy means** — read by one script that refuses an overall verdict when any row was not read. "Cannot tell" is never filed as red and never read as green.

The failures no issue or PR announces: a `main` that went red at the tip, a tag that never published, a weekly job that quietly stopped, a bot PR stuck for a month. Each one is a row with a command, so an agent answers "is the project healthy?" by running it, not by looking around. As of 2026-12, from one agent-maintained framework's health table (20 rows) and its maintainer runbooks.

## 📋 The table

One row per signal. The command is the only source; "healthy" is a predicate over its output, precise enough that two readers agree.

| Signal | Command | Healthy |
|---|---|---|
| `main-green` | `gh run list --workflow ci.yml --branch main --event push --limit 1 --json status,conclusion,headSha,url`, then `git ls-remote origin refs/heads/main` | `completed`, `success`, **and** `headSha` = the tip. `success` on an older commit is not green: the tip has no verdict yet |
| `tag-published` | `t=$(git describe --tags --abbrev=0 --match 'v[0-9]*' origin/main)`, `sha=$(git rev-parse "$t^{commit}")`, then `gh run list --workflow release.yml --branch "$t" --limit 1 --json conclusion,headBranch,headSha,url` | `success` read **only** off a run whose `headBranch` is exactly `$t` **and** `headSha` is `$sha`. Two tags on one commit share a SHA — the ref tells them apart. Any other run, or none = no verdict |
| `release-exists` | `gh release view "$t" --json tagName,isDraft,publishedAt` | `isDraft` false and `publishedAt` set. `release not found` on stderr is the unhealthy signal — read the message, not the exit code |
| `<job>-fresh` (one per scheduled job) | `gh run list --workflow <job>.yml --event schedule --limit 1 --json status,conclusion,createdAt,url` | `success` **under 8 days** old — scheduled runs only: a manual run today hides a schedule that stopped. Empty or unparseable `createdAt` = no verdict. Older = unhealthy: the weekly schedule stopped. A stopped schedule files nothing, so without this row it is invisible |
| `bot-prs-not-stuck` | `gh pr list --app dependabot --state open --limit 20 --json number,updatedAt,statusCheckRollup` | green checks at any age; failed checks until >7 days since `updatedAt`. Pending or mixed checks = no verdict. A full page (`--limit` rows back) = truncated: raise the limit, file nothing |
| `stale-bot-branches` | `git ls-remote --heads origin '<bot-prefix>/*'` + `gh pr list --head <branch> --state all --json state,headRepositoryOwner,headRepository` + `gh api repos/{owner}/{repo}/commits/<sha> --jq .commit.committer.date` | count only PRs whose head repository is the one that owns the branch (a fork's same-named branch says nothing); an **open** PR wins over closed or merged history (a reused name is live); otherwise no bot branch whose latest PR merged or closed; none with no PR and a tip commit whose committer date is >7 days old. A date that cannot be read = no verdict |
| `alarms-answered` | `gh issue list --state open --label <alarm-label> --json number,updatedAt,url` | empty. `updatedAt` older than today = latched; today's = still re-firing |
| `needs-a-person` (registry trust, signing keys) | the check run with a person's one-time code | no code in the env = **no verdict, never filed** — the ask names who runs it |

Per-row gotchas, each learned the hard way:

| Gotcha | Rule |
|---|---|
| A run in flight prints an empty `conclusion` | `status` not `completed` = no verdict: re-read, never file |
| Annotated tag vs commit | compare runs to `"$t^{commit}"`, never to the tag object's SHA |
| A `createdAt` stands in for a missing `updatedAt` | never — a missing field is no verdict, not an older date |
| The newest run is a manual dispatch | filter `--event schedule`; an operator's run is not the scheduled one |
| An empty timestamp | GNU `date -d ''` prints today's midnight — check the field is non-empty and parses before any age math |
| One confirmed-stuck PR beside one with unread checks | file the confirmed one; the other stays no verdict |

## 🚦 Three verdicts per row

| Verdict | Means | Do |
|---|---|---|
| `healthy` | the predicate held on output that was read | nothing |
| `unhealthy` | the predicate failed on output that was read | one ask, with evidence ([what to file](#-what-to-file)) |
| `cannot tell` | the command failed, the output did not parse, the run is in flight, a page was truncated, a credential is missing | re-read. Still unread → the ask is about the **reader** (a broken command), never about the signal |

**The overall verdict is a conjunction over read rows.** Any row `unhealthy` → not healthy (exit 1). Else any row `cannot tell` → no verdict (exit 75, as in [after-merge](../ai-agents/multi-agent-ops.md#-merged-is-not-finished)). `healthy` only with every row read and green (exit 0). A checker that skips the row it could not read and prints "all green" is the failure this design exists to stop.

```bash
#!/usr/bin/env bash
# bin/health — one line per row: id, verdict, evidence. GNU date; gh with jq.
# Exit 0 every row healthy · 1 any row unhealthy · 75 a row unread, so no overall verdict.
set -uo pipefail
red=0 unread=0
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3"; case $2 in unhealthy) red=1 ;; "cannot tell") unread=1 ;; esac; }

main_green() {
  local tip out status concl sha url
  tip=$(git ls-remote origin refs/heads/main | cut -f1)
  [ -n "$tip" ] || { row main-green "cannot tell" "git ls-remote origin failed"; return; }
  out=$(gh run list --workflow ci.yml --branch main --event push --limit 1 \
    --json status,conclusion,headSha,url --jq '.[0] // empty | [.status,.conclusion,.headSha,.url] | map(. // "") | join("|")') \
    || { row main-green "cannot tell" "gh run list failed"; return; }
  [ -n "$out" ] || { row main-green "cannot tell" "no push run on main"; return; }
  IFS='|' read -r status concl sha url <<<"$out"
  if [ "$status" != completed ]; then row main-green "cannot tell" "in flight: $url"
  elif [ "$sha" != "$tip" ]; then row main-green "cannot tell" "newest run at $sha, tip $tip: $url"
  elif [ "$concl" = success ]; then row main-green healthy "$url"
  else row main-green unhealthy "$concl at $sha: $url"; fi
}

fresh() { # fresh <row-id> <workflow-file> — a weekly job: green within 8 days
  local out status concl created url ts age
  out=$(gh run list --workflow "$2" --event schedule --limit 1 --json status,conclusion,createdAt,url \
    --jq '.[0] // empty | [.status,.conclusion,.createdAt,.url] | map(. // "") | join("|")') \
    || { row "$1" "cannot tell" "gh run list --workflow $2 failed"; return; }
  [ -n "$out" ] || { row "$1" "cannot tell" "no scheduled run of $2"; return; }
  IFS='|' read -r status concl created url <<<"$out"
  ts=$(date -d "$created" +%s 2>/dev/null)   # GNU date reads '' as today's midnight: check both
  if [ -z "$created" ] || [ -z "$ts" ]; then row "$1" "cannot tell" "createdAt '$created' unreadable: $url"; return; fi
  age=$(( ($(date +%s) - ts) / 86400 ))
  # not finished (queued, waiting for approval, running) = no verdict, before any age check
  if [ "$status" != completed ]; then row "$1" "cannot tell" "$status: $url"
  elif [ "$age" -ge 8 ]; then row "$1" unhealthy "last run ${age}d ago — the schedule stopped: $url"
  elif [ "$concl" = cancelled ]; then row "$1" "cannot tell" "cancelled: $url"
  elif [ "$concl" = success ]; then row "$1" healthy "$url"
  else row "$1" unhealthy "$concl: $url"; fi
}

main_green
fresh flake-hunt-fresh flake-hunt.yml
fresh bench-fresh bench.yml

[ "$red" = 1 ] && exit 1
[ "$unread" = 1 ] && { echo "cannot tell: a row was not read — no overall verdict" >&2; exit 75; }
exit 0
```

**Observe it red** before trusting it ([guards](../writing-for-agents/guards-and-gotchas.md)): point a row at a workflow file that does not exist (`cannot tell`, exit 75), at a job last run 9 days ago (`unhealthy`, exit 1), and pull the network (every row `cannot tell`, never `healthy`).

## 📨 What to file

| Rule | Fails when |
|---|---|
| **One ask per unhealthy row**, unless an open issue already names it | one "project is unhealthy" issue lists six things and none gets closed |
| Title by the signal: `main is red at <sha>`, `publish failed: <version>`, `bot PR #<n> failed checks, inactive since <updatedAt>` | the title says "health check failed" |
| Body = the command, its output, the failing run's URL | the ask says "CI looks red" and the next reader re-derives it |
| A red `main` first | three asks land on a tree nobody can release from |
| `cannot tell` is re-read, never filed as a defect | an in-flight run becomes an incident |
| Each ask names its repair: the runbook page, or the command that fixes it | the ask is a diagnosis with no next step |

**A no-op verdict carries its evidence too.** "Nothing ships" / "nothing found" is a finding: the command and its output (`due: false`, `reason: nothing_ships`), the commit range read, the diff stat **confirmed against the diff, not the script's count alone**. It goes in the run's summary — `nothing found: <what was read>` — and ships no PR, no commit, no rewritten report file ([no-op ships nothing](../ai-agents/maintainer-token-spend.md#-kill-the-schedule-that-finds-nothing)).

## 📕 Maintainer runbooks

One page per way the repo's **own** maintenance loop breaks — CI, release, registry, review, the bot. A running app's incidents are a separate set ([alert → runbook](../infrastructure/deploy-contract.md#-failures-alert-runbook)). Every page: **Notice** (a command), **Do** (numbered steps), **Never**.

| Page | Noticed by | The rule it opens with |
|---|---|---|
| `main-red.md` | row `main-green` | [fix forward](data-risk-ladder.md#-fix-forward-never-revert); a clean revert only when `main` blocks others and no fix is in hand; never rerun to green |
| `release-commit-red.md` | a version stamped on `main`, no tag | a red release commit is never forced out: fix it, the next patch carries it |
| `registry-lags.md` | registry audit not `ok` | wait on the audit, never publish by hand — the registry lists a version minutes before it serves it |
| `tag-squatted.md` | a `v*` tag lightweight, or off its release commit | never moved or deleted by the loop: the version is burned, the next patch is the release |
| `review-bot-disagrees.md` | an open review thread on a PR whose gate is green | a review comment is a claim, the gate is the verdict: a test decides |
| `maintainer-down.md` | no bot heartbeat for >8 days | **the bot cannot report its own absence** — a person or a check off the bot's platform notices |

The **Never** list every page keeps:

| Never | Why |
|---|---|
| re-run a red test step to green | a pass hides a flake. Red twice on one commit = an environment difference; red once, green once = a flake — both are a fix. The one rerun: a run that died of its runner, no step failed |
| move, delete or re-point a pushed tag | the tag is what provenance attests. A **partial** publish is resumed by re-running the release workflow on the **same** tag — skip-existing makes it safe. A broken tag is abandoned and a new patch tagged |
| publish by hand (`npm publish`, `npm unpublish`) | the release workflow is the one publish path |
| skip, `.todo` or delete a failing test | the step goes green and the defect ships |
| push to `main` directly | the required check is the gate |

`main-red.md`'s **Do**, as the pattern: name the failing step from the findings → reproduce it on the tip with the gate's `--only <step>` → `git bisect run` between the last green `headSha` and the tip → clean revert as a PR titled `revert: <subject> — main red at <sha>` linking the run, else fix forward with the failing test first → close with the next green push run's URL.

## ⏰ Cadence

Run the table **by hand, or from the "bot is down" runbook** — not as a daily schedule. As of 2026-11 a daily health checkup fired 270 times in 30 days for 8 asks and 0 merges, and was cut ([kill the schedule that finds nothing](../ai-agents/maintainer-token-spend.md#-kill-the-schedule-that-finds-nothing)). What stays scheduled is the **watchdog outside the bot's platform**: weekly, a token with `issues: write` plus **read** on the heartbeat's source (`actions: read` for a run record), reads a **heartbeat the bot writes every cycle, even with nothing to file** (its scheduled run's success record, a status it updates), and opens or updates one `maintainer-down` issue past 8 days, closed by its own green run. A heartbeat it cannot read is **cannot tell**, never stale. Never its last comment — a healthy bot with no work comments nothing.

## 🛣️ Roadmap: done means gated

| Rule | Fails when |
|---|---|
| **A milestone is done when the gate covers it**, not when the code exists | the feature merges, its checks never join `bin/check`, and the next refactor breaks it silently |
| Every milestone ends green; no known failure carried forward | "we'll fix the red test in the next milestone" |
| Milestones strictly ordered; one demo grows through all of them | two half-milestones, neither demoable |
| **Scope cuts come off the back, never the middle** | a later milestone ships on a foundation missing its budgets or error codes |
| A milestone that outgrows its demo is split | no demo = no definition of done |
| Ship the smallest product before the hardest subsystem | ~70% of the effort sunk into a part that cannot ship half-built |

Done in production is still [deployed and verified](shipping-doctrine.md#definition-of-done).

---

**Related:** [dz-contract.md](dz-contract.md) — `## Rows` in a checkup brief, and who decides · [bug-sweep.md](bug-sweep.md) — the sweep finds defects; health finds stalls · [../ai-agents/multi-agent-ops.md](../ai-agents/multi-agent-ops.md#-merged-is-not-finished) — exit 75 after a merge · [../ai-agents/maintainer-token-spend.md](../ai-agents/maintainer-token-spend.md) — which schedules earn their firings · [../infrastructure/deploy-contract.md](../infrastructure/deploy-contract.md) — the running app's alerts and runbooks
