# 🐚 The Shell Tool — commands that cannot hang an agent

**A command an agent runs must finish, or say that it is still running.** One prompt nobody answers, one pager, one dev server in the foreground, and the turn is dead. Build the tool so the model cannot make that mistake.

For harness builders. The same environment is worth setting in any script an agent calls. From lol, a coding-agent CLI, `As of 2026-12`.

## 🚀 Spawn it so it cannot ask

| Setting | Prevents |
|---|---|
| `stdin` from `/dev/null` | `npm init` and git's credential prompt wait forever |
| its own session (`setsid`) | with no terminal, a `sudo` prompt fails at once. Without this, a password typed at one went into the model's context |
| kill the process **group**: `SIGTERM`, 2 s, `SIGKILL` | `npm test` leaves 40 grandchildren |
| the parent's death kills the direct child (`PR_SET_PDEATHSIG` on Linux). Record each process group with its start time, and kill what is left of it at the next start | a dev server from last week still holds the port. The signal alone leaves grandchildren running: `bash` dies, its `sleep` does not |
| close inherited file descriptors | children hold your database and sockets open |
| lower priority (`nice 5`) | the editor and the agent stay responsive |

```bash
export CI=1 GIT_TERMINAL_PROMPT=0 GIT_PAGER=cat PAGER=cat DEBIAN_FRONTEND=noninteractive \
NO_COLOR=1 TERM=dumb npm_config_yes=true PYTHONUNBUFFERED=1
```

`PYTHONUNBUFFERED` is the one people miss: without it a Python server's "ready" line arrives 8 KB later.

## ⏱️ Kill for silence, not for time

| Where | Rule |
|---|---|
| foreground | killed after 2 min **without new output**; moved to the background at 10 min. The call can raise the limit (`silence_ms`) |
| known to be quiet for longer: a cold build, a big link | raise it from a healthy run, or start in the background |
| background | never killed for silence; the agent is told when it exits, and when it has been quiet for long |
| waiting for a server | `until: "<regex>"` returns on the first matching line and leaves it running. The **wait** has a deadline: then it returns "not ready", the log path and the last lines |

Two traps, both found in a shipped harness:

- **Bytes are output, newlines are not required.** A test runner printing dots was killed as silent.
- **A line that repeats is still output.** A dev server logging the same line per request was killed after 13 requests.

A total timeout is the wrong tool: it kills an honest 12-minute build and lets a hung one use up its whole allowance.

## 📤 What comes back

| Rule | Because |
|---|---|
| exit code first, on its own line | the model reads "0 failed" in the output and misses exit 1 |
| long output goes to a file: path, size, the last lines | the failure prints last; the rest is one read away |
| never pipe the command through `tail` for it | the pipe's exit code replaces the command's |
| say what was cut, and how to get it | [every clip leaves a door](harness-techniques.md#every-clip-leaves-a-door) |

## 🧷 Accept the calls models already make

A refused call costs a full round trip. Repair the shape first, then validate:

| Model sends | Take it as |
|---|---|
| `Bash`, `run_command`, `cmd` | your tool, your argument name |
| `"20"` for a number, a JSON string for an object, `null` for "not given" | `20`, the object, absent |
| something you cannot repair | an error that ends with **one valid call**, never the schema |

Run that example call in a test. One harness's own "try this" lines often showed a call that failed.

## 🛡️ Guards for honest accidents

Refuse these, and print the allowed form: `git push --force` · deleting uncommitted work · a commit holding a key · a hand-written `while … sleep` loop in the foreground → [the hook](../writing-for-agents/permissions.md#-when-a-hook-is-earned).

A guard stops a mistake, not an attacker. What limits an attacker is the box, the credentials on it, and who can reach it → [untrusted-input.md](untrusted-input.md).

---

**Related:** [tools-and-mcp.md](tools-and-mcp.md) — tool design · [long-runs.md](long-runs.md) · [../architecture/cli-design.md](../architecture/cli-design.md) — the other side: writing the command
