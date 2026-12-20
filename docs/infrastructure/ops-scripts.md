# 🛠️ Ops Scripts — plan by default, safe to re-run, never lock yourself out

> A script that touches a server, a firewall or a cloud account plans on a bare run, converges on a second run, arms its own revert before it can cut the way back in, and refuses the machines the owner fenced off.

## 📏 The rules

| Rule | Fails when |
|---|---|
| A mutating verb **plans** on a bare run; it acts only on `--apply` | an agent "just looks" and changes prod |
| `--apply` together with `--dry-run` throws before any request | one flag silently wins |
| Every script re-runnable; a second run is a no-op | a retry after a half-failed run doubles a change |
| A change that can cut the way back in (firewall, SSH, network) **arms a timed revert first** | a typo in a rule strands the box until someone reaches its console |
| Only a **fresh session** disarms that revert | a still-open connection "proves" a path that no longer exists |
| Fleet verbs refuse fenced hosts, checked by every identity the host has | a sweep reboots the machine the operator works from |
| An exception to the dry-run default is named in one list, by class | an agent assumes a bare run plans and it acts |

As of 2026-12. Same rule at the MCP layer → [mcp-write-safety](../ai-agents/mcp-write-safety.md#-preview-first-live-false-is-the-default); at the repo-hygiene layer → [multi-agent-ops](../ai-agents/multi-agent-ops.md#-repo-and-box-hygiene). Script layout (`scripts/<resource>/<verb>.ts`, `lib/`) → [dx-scripts](../developer-experience/dx-scripts.md#rules-for-scripts).

## 🧪 Plan by default, act on `--apply`

```ts
// scripts/lib/cli/apply.ts — the one gate every mutating verb calls
export function wantsApply(args: ParsedArgs): boolean {
  const apply = args.flags.apply === true;
  if (apply && args.flags["dry-run"] === true) {
    throw new Error("--apply and --dry-run are mutually exclusive");
  }
  return apply;
}
```

| Do | Why |
|---|---|
| The plan runs the real code path up to the write, then prints what it would change | plan and apply cannot drift |
| Output is `key=value` lines; `--json` to pipe | an agent parses it without a regex |
| Read verbs never take `--apply` | "is this safe to run?" is answered by the verb's name |
| Converting a verb to dry-run default → add `--apply` to every caller in the same PR | a cron job silently stops doing its work |

Exceptions are real — keep them few, named, and grouped by class in one reference file the agent reads before assuming:

| Class | Why it takes no `--apply` |
|---|---|
| Confirm-gated destructive | asks for the target's name typed back instead |
| Idempotent installer / converge | a re-run is the plan: it changes only drift |
| Exec console | interactive by nature |
| Inverted default | acts by default, `--dry-run` to plan — legacy, migrating |

## 🔁 Re-runnable, and stated as intent

| Rule | Detail |
|---|---|
| Every script re-runnable | a bootstrap re-applies the whole state, never "first run only" |
| Prove it: run twice | the second run reports zero changes |
| A module states its **intent**; the code is today's way of reaching it | "the vendor's desktop app from its `.deb`" outlives the URL |
| When the way rots, keep the intent, change the code | vendor URL moved, repo has no build for the new OS release, CLI config schema changed |
| Fix the module, never the machine by hand | a hand fix is lost on the next box |
| Branch on hardware facts, never on hostnames | the next machine has a new name |
| A weekly self-test re-runs every module and writes `last-run.json` (failed modules + error tail) | rot is found on the day it starts, not on the day a new machine needs it |
| A non-obvious trap or measured number goes in the module's header comment | the next agent starts from it |

Dev-box provisioning, same idempotency → [dev-vps](../developer-experience/dev-vps.md#one-command-onboarding).

## ⏲️ Dead-man switch before a lockout risk

A payload that can cut the way back to a box (firewall lock, SSH hardening, a new network table) **arms its own revert before its first write**. The verb disarms it only from a **new** session after a clean run. No new session → no disarm → the box reverts itself.

| Step | Where | Rule |
|---|---|---|
| 1. **Claim** the change under the host lock: write a fresh change id to `pending` | payload | refuse if one exists — claimed **before** any snapshot or revert script is written, so two runs never share one |
| 2. Snapshot what the revert restores, under `<dir>/<id>/` | payload | refuse when there is nothing to snapshot — never overwrite the last good copy |
| 3. Write a self-contained revert script | payload | no dependency on the repo, the network or the session |
| 4. Arm a timer (10 min) that runs it | payload | `systemd-run --on-active=10min` — survives the session dying |
| 5. Apply the change to **live** state only, via `deadman_apply` | payload | what boots (persisted rules, boot units) is untouched — a reboot loads the last proven config |
| 6. Open a **new, non-multiplexed** SSH session, run `--disarm` | verb | the new session is the proof; a reused control socket proves nothing |
| 7. Disarm, under the lock and still owning the id, **publishes for boot, then releases** the claim | payload | the claim and timer stay live until publication succeeds; not ours = the revert already won → red, publish nothing |
| 8. Disarm fails 3× (10 s apart) | verb | report "reverts, or already has" — the box heals itself |

Revert and disarm race for one `pending` marker under one lock, and each removes it **only if it still holds their change id** — whoever removes it wins, the loser does nothing. A late disarm or an old timer can never consume a newer change's marker.

```bash
# payload side — the essential shape; every step names the change id it owns
deadman_claim() {    # <name> → prints a fresh change id (step 1, before any snapshot)
  local dir="/var/lib/deadman/$1" id; id="$(date +%s%N)-$$"
  mkdir -p "$dir"
  flock "$dir/lock" sh -c "[ ! -e '$dir/pending' ] && echo '$id' > '$dir/pending'" \
    || die "deadman-$1: a change is pending or reverting"
  echo "$id"
}
holds() { echo "[ \"\$(cat '$1/pending' 2>/dev/null)\" = '$2' ]"; }   # ownership test, run under the lock
deadman_release() {  # <name> <id> — any failure before the timer is armed: drop our own claim
  local dir="/var/lib/deadman/$1"; flock "$dir/lock" sh -c "$(holds "$dir" "$2") && rm '$dir/pending'"
}
deadman_arm() {      # <name> <id> <minutes> <revert-script>
  local dir="/var/lib/deadman/$1" unit="deadman-$1-$2"
  systemd-run --quiet --unit="$unit" --on-active="${3}min" \
    flock "$dir/lock" sh -c "$(holds "$dir" "$2") && sh '$4' && rm '$dir/pending'" \
    || { deadman_release "$1" "$2"; die "could not arm $unit"; }
}
deadman_apply() {    # <name> <id> <live-change-script> — re-check ownership, hold the lock through a bounded apply
  local dir="/var/lib/deadman/$1"
  flock "$dir/lock" timeout 60 sh -c "$(holds "$dir" "$2") && sh '$3'" \
    || die "deadman-$1: lost the claim (the revert won) or the apply failed — never write live state unowned"
}
deadman_disarm() {   # <name> <id> <publish-boot-script> — from a NEW session only
  local dir="/var/lib/deadman/$1" unit="deadman-$1-$2"
  flock "$dir/lock" sh -c "$(holds "$dir" "$2") && sh '$3' && rm '$dir/pending'" \
    || die "$unit: not ours or publish failed — the revert runs; publish nothing"
  systemctl stop "$unit.timer" 2>/dev/null || true
  echo "deadman_disarmed=$unit"
}
```

| Edge | Rule |
|---|---|
| Timer fires while disarm waits | the revert holds the lock and removes `pending`; disarm then fails red |
| Disarm wins | the timer may still fire; the revert finds no `pending` (or another change's id) and does nothing |
| A revert is running when the next change starts | step 1 waits on the same lock — never snapshot while a revert restores |
| Same-name retry after a revert | new change id, new unit name — the old timer and a late disarm both fail the id check |
| Any step before the timer is armed fails (nothing to snapshot, `systemd-run` refuses) | `deadman_release` drops our own claim, or every later change is refused |
| Payload crashed holding a claim | a claim whose `deadman-<name>-<id>` timer is not active is stale: the next run clears it under the lock before claiming |
| Payload stalls past the timer, then resumes | `deadman_apply` re-checks ownership under the lock right before the live write — the revert already won, so it refuses |
| Boot config | published only after `deadman_disarmed=` |

```ts
// verb side — run the payload, then disarm from a NEW session (no ControlMaster reuse)
const res = await run(server, payload, env);
if (res.exitCode !== 0) return fail("left armed: any dead-man it armed reverts this run");
for (let attempt = 1; attempt <= 3; attempt++) {
  const d = await run(server, payload, env, { args: ["--disarm", res.changeId] }); // the id the payload printed
  if (d.exitCode === 0 && d.stdout.includes("deadman_disarmed=")) return ok();
  await sleep(10_000);
}
return fail(`could not disarm ${server.id} from a new session: it reverts, or already has`);
```

- A first-boot bootstrap may run the hardening step with `--no-deadman` — nothing comes back to disarm it. Say so in the payload's header.
- Hosts whose SSH must stay public (dev boxes, the bastion) are exempt from the lock **in the payload too**, not only in the verb — a hand run straight onto the box must not lock it out.

## 🚧 Fenced hosts

The owner can fence a machine — their own workstation VPS, a box someone else owns. Fleet verbs **skip** it; destructive verbs **refuse** it.

| Check | Refuse when |
|---|---|
| Declared IP | matches a fenced entry |
| Declared hostname(s) | any matches, compared case-insensitive, trailing dot stripped |
| Live hostname (read from the box) | matches — or **could not be read** |
| Provider service ID | matches |
| Live hostname = the machine running the verb | always — a verb never acts on its own host |
| Declared names vs the live name | disagree |

- "Could not check" is a refusal, never a pass.
- The fence lives in the shared SSH/inventory layer, so a new verb inherits it.
- A one-run override flag (`--include-fenced`) exists only where the owner ruled it, and never for a box someone else owns.
- Each fenced entry carries its `why` and the date of the owner's ruling; the refusal prints it.

## ✅ Checklist

- [ ] Bare run prints a plan; `--apply` acts; both flags throw
- [ ] Second run reports no changes
- [ ] Lockout-risk payload: snapshot → arm → live change → disarm from a new session → publish for boot
- [ ] Fence checked by IP, hostnames, live hostname, provider ID; unreadable = refused
- [ ] Exceptions to the dry-run default listed by class in one file

---

**Related:** [servers-and-dns](servers-and-dns.md) — inventory, SSH users, bootstrap · [secrets](secrets.md) · [kubernetes-gitops](kubernetes-gitops.md) · [agent-work-limits](../ai-agents/agent-work-limits.md#-reading-production) — reads stay out of `--apply` · [failure-and-failover](../system-design/failure-and-failover.md) · [permissions](../writing-for-agents/permissions.md)
