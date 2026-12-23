# 🔓 Permissions — full power, gates in `bin/check`

**Rule: the agent runs with full permissions and zero prompts. Quality is enforced by the gate it runs (`bin/check`) and the gate CI runs — never by approval prompts, and by a harness hook only when the hook is [earned by a named failure](#-when-a-hook-is-earned).** An agent that pauses for approval is misconfigured; an agent fenced by unearned hooks is slower, dumber, and fails in ways nobody can see.

## ⚙️ The setup
Dev agents run on a [dev VPS](../developer-experience/dev-vps.md) — the VPS is the blast radius, the PR is the review.

```json
{
  "permissions": {
    "defaultMode": "bypassPermissions"
  }
}
```

- It goes in `~/.claude/settings.json`, once per box. In a project's `.claude/settings.json` or `settings.local.json` this value [does nothing](https://code.claude.com/docs/en/permission-modes) (since Claude Code 2.1.257, `As of 2026-12`): put it in the box's provisioning, not in the repo.
- Or per run: `claude --permission-mode bypassPermissions`, the same as `--dangerously-skip-permissions`.
- No `allow` lists to curate, no `allowed-tools` fences on skills or subagents. Every approval prompt is a bug in the setup.
- A `deny` entry passes the [same test as a hook](#-when-a-hook-is-earned): it names an irreversible command (`git push --force`, `git stash` in a shared checkout, `rm -rf /`) — never a preference. Denying never changes `defaultMode`.

## 🛡️ What makes full power safe
Safety lives in the **tools and the pipeline**, not in withholding capability → [agent-work-limits.md](../ai-agents/agent-work-limits.md).

| Risk | Handled by |
|---|---|
| Bad code lands | `bin/check` before every push (a `CLAUDE.md` rule) + the same gate in CI + PR review → [ai-first-cicd.md](../developer-experience/ai-first-cicd.md) |
| Prod data damage | audited DB gateway, per-grant roles, backups — the tool, not a prompt → [tools-and-mcp.md](../ai-agents/tools-and-mcp.md#audited-capability-access-the-gateway-pattern) |
| Leaked credentials | creds never reach the agent; it gets its own identity → [secrets.md](../infrastructure/secrets.md) |
| Hostile input steering the agent | data-flow design → [untrusted-input.md](../ai-agents/untrusted-input.md) |
| Box compromised | the VPS is disposable; rebuild from `bin/setup` |

## 🪝 When a hook is earned
**Default: no hook.** Each objection below is a cost every hook pays:

| Hook cost | `bin/check` + CI answer |
|---|---|
| Invisible when it lives in user config the repo doesn't carry | One command, in `CLAUDE.md`, readable, runnable by anyone |
| Harness-specific — another agent, a teammate's laptop, a script skips it | Same gate everywhere: agent, human, CI |
| Blocks mid-loop with output the agent didn't ask for | The agent runs the gate when the work is ready and reads the failure |
| Enforcement you can't trust (hookless runs happen) | CI is the enforcement; local is the fast copy |

**A hook is earned when it names a failure the end-of-work gate catches too late — and passes every row:**

| # | Condition | Fails when |
|---|---|---|
| 1 | **A named, recurring failure** the gate finds only after the cause is gone — the edit that caused it is many edits back, or its author was a seat that already reported | the justification is "to be safe" or "remind the agent" |
| 2 | **The fast copy of a check the gate and CI still run** — never the only enforcement | removing the hook would let the defect merge |
| 3 | **Scoped to the edit and fast** — seconds, measured, the number and its date beside the code | it runs the whole-repo suite per keystroke |
| 4 | **Silent when green; hands the error text back when red** to the agent that made the edit (Claude Code `PostToolUse`: exit 2, the output on stderr) | it prints on success, or blocks with no reason |
| 5 | **Committed** in the project `.claude/settings.json`, its script in the repo | it lives in one person's user settings |
| 6 | **Shares one box-wide reservation** when several agents edit on one machine — N seats are N hook runs per edit wave, so an extra run queues instead of OOMing the box | each seat's hook spawns a compiler beside every other |

**Worked example — a post-edit typecheck hook.** Failure named: without it, a type error surfaces only at the coordinator's final gate — many edits after its cause, mixed with every other seat's errors, after the seat that wrote it has reported done. The hook routes each edited file to its owning project and compiles that subgraph only; it compiles against **source**, never stale emitted declaration files (a per-package `--noEmit` against old `.d.ts` reports "has no exported member" for members that exist — a hook that cries wolf is worse than none). Exit 2 with the compiler tail on error, nothing on green. The whole-graph typecheck still runs in the gate and in CI.

```json
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Edit|Write|MultiEdit",
        "hooks": [
          { "type": "command", "command": "cd \"$CLAUDE_PROJECT_DIR\" && bin/typecheck-scoped --hook" }
        ]
      }
    ]
  }
}
```

**Worked example — a pre-tool hook that refuses hand-written wait loops.** Failure named: an agent writes `until gh pr checks 42 | grep -q pass; do sleep 30; done` and the condition can never hold: the run errored before printing the line, the process it waits on is gone, the PR already merged. The loop runs for hours, the agent never reports, and no end-of-work gate exists to catch it, because the work never ends. The hook refuses the command before it runs and names the sanctioned path:

| Refused | Use instead |
|---|---|
| `while` / `until` loops containing `sleep` | run the command **once, in the background**, and wait for the harness's completion notification |
| `watch -n …`, `gh pr checks --watch` | **one** sanctioned PR-wait command (e.g. `bin/pr-wait <pr>`): a deadline, and exit codes that separate green, red, merged/closed, and timed out |

```bash
#!/usr/bin/env bash
# bin/hook-no-wait-loops   Claude Code PreToolUse on Bash. Exit 2 refuses, stderr is the reason.
# Newlines become ';' so a loop split over lines still matches. `bun --watch` (a dev server) does not.
cmd=$(jq -r '.tool_input.command // empty' | tr '\n' ';')
if grep -qE '(^|[^[:alnum:]_-])(while|until)([^[:alnum:]_=-]|$).*sleep|(^|[;&|[:space:]])watch[[:space:]]+-n|gh[[:space:]]+pr[[:space:]]+checks.*--watch' <<< "$cmd"; then
  echo "refused: a hand-written wait loop can outlive its condition. Run the command once with run_in_background and wait for its notification, or use bin/pr-wait <pr> (exit 0 green, 1 red, 3 merged/closed, 4 deadline)." >&2
  exit 2
fi
```

```json
{ "hooks": { "PreToolUse": [ { "matcher": "Bash", "hooks": [
  { "type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/bin/hook-no-wait-loops" } ] } ] } }
```

It matches keywords at any non-word boundary, not parsed shell, so it errs toward refusing: any `while`/`until` with a `sleep` after it is caught, in the condition or the body (`while sleep 30; do …`, `while(true)`, `do(`, `do<`), and a quoted mention (`echo 'gh pr checks --watch'`) is refused too, and the agent rewords it. A refusal costs one rewrite; a missed loop costs hours. It passes the table: the failure recurs; it is milliseconds; it is silent on every other command; it lives in the repo. Row 2 holds differently here: the gate cannot catch a run that never ends, so the backstop is the reaper in [repo and box hygiene](../ai-agents/multi-agent-ops.md#-repo-and-box-hygiene), plus the rule that every agent stops the background work it started before its final report.

**Worked set — hooks for a hive in one checkout.** Many agents, work uncommitted for hours, one tree ([one checkout, many hands](../ai-agents/hive-mind.md#-worktrees-when)). Each hook below names its incident; each ships with its own `<hook>.test.ts`. `As of 2026-12`.

| Hook | Event | Failure named | Does |
|---|---|---|---|
| `guard-destructive-git` | `PreToolUse` Bash | one `git checkout -- .` lost ~200 uncommitted files across agents | refuses `checkout -- <path>`, `checkout-index`, `switch -f`, `restore` of the worktree (`--staged` alone passes), `reset --hard/--merge/--keep`, `clean`, `stash` except `list`/`show`, `rm -r` of a source dir (build output passes). Reason text: inspect with `git status`/`git diff`, undo a file by editing it back, snapshots in `git for-each-ref refs/snapshots` |
| `snapshot-tree` | `PostToolUse` | the refusal above misses something, or a file is clobbered by a plain write | every 5 min, when the candidate tree differs from HEAD's (an untracked-only change counts): the source paths, untracked too, `.gitignore` respected → a commit at `refs/snapshots/<epoch>-<pid>`, created never overwritten. Local refs, never pushed. Never touches HEAD, the index or files; skips read-only subagents; prunes > 7 days and past the newest 200 |
| `guard-test-path` | `PreToolUse` Bash | `bun test packages/mcp` — a bare argument is a substring **filter**, so it also ran a nested `examples/*/packages/mcp` under the wrong config: 86 files, 13 false failures vs 75 and 0 | refuses `bun test <path>` without the leading `./`; the reason is the corrected command |
| `stop-drift` | `Stop` | the turn ends with a derived file (manifest, schema dump) stale; the next agent inherits a red gate | checks only what the uncommitted change can reach; blocks **once**, naming the regenerate command. A second consecutive stop (`stop_hook_active`) always passes — a stale file the turn can't fix is never a hang |

Rules the set taught:

| Rule | Why |
|---|---|
| Parse the command with a **shell tokenizer**, not a regex over the flat string | quotes, comments, redirects, heredocs, `cd`, `git -C` and git's global options all change what a command touches; the regex version both blocked and missed |
| **Fail closed**: a guard that can't run refuses any command naming `git` | a crashed guard that allows is no guard; a false refusal costs one rewrite |
| Snapshot through a **throwaway index** | the real index is another agent's staging area |
| A `Stop` hook blocks at most once | an unconditional block loops forever on a file the agent can't fix |
| A post-edit hook never runs a build that **writes shared state** (`tsc -b` writes `.tsbuildinfo`) | per-edit runs from several agents interleave into errors nobody owns; compile `--noEmit` against source, or leave the typecheck to the gate |

Row 2 holds as for the wait loop: no gate recovers discarded work, so the backstop is the snapshot ref, not CI. Recover one path: `git show --stat <ref>`, then `git checkout <ref> -- <path>` by hand.

```bash
# core of snapshot-tree — the real index, HEAD and the files are never touched
paths=()   # source roots only — an untracked .env outside them is never captured
for d in src docs scripts; do   # a root that exists, or one HEAD tracks (a deleted src/ is a change to record)
  { [ -d "$d" ] || [ -n "$(git ls-tree -d --name-only HEAD -- "$d")" ]; } && paths+=("$d")
done
[ ${#paths[@]} -gt 0 ] || { echo "snapshot-tree: no source dirs to snapshot" >&2; exit 0; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export GIT_INDEX_FILE="$tmp/index"          # throwaway index
git read-tree HEAD && git add -A -- "${paths[@]}" && tree=$(git write-tree) \
  || { echo "snapshot-tree: staging failed — no snapshot this round" >&2; exit 0; }
[ "$tree" = "$(git rev-parse HEAD^{tree})" ] && exit 0   # also the trigger: untracked-only changes count
commit=$(git commit-tree "$tree" -p HEAD -m "snapshot $(date -u +%FT%TZ)") || exit 0
git update-ref "refs/snapshots/$(date +%s)-$$" "$commit" ""   # "" = create only, never overwrite
```

Not earned, ever: format-on-save (the gate's autofix does it), policy or approval logic, anything whose only output is advice. Automated behaviour ("always lint before commit") → a `CLAUDE.md` rule + the gate in CI that fails if it didn't happen. Mechanical checks → a [lint guard](guards-and-gotchas.md) inside `bin/check`.

## 🔁 The iteration rule
- Explain something twice → a [skill](skills-commands-agents.md).
- Agent asks the same question → `CLAUDE.md`.
- Agent repeats a mistake → a [lint guard](guards-and-gotchas.md) in `bin/check`; prose only if it can't be checked.
- An approval prompt appears → fix the setup, don't click through it.
