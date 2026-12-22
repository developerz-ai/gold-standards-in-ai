# ⌨️ CLI Design — one tool for a person, a script and an agent

**The exit code and `--json` are the API; the pretty output is a view of it.** An agent runs your CLI more often than a person does: it reads the last line, the code and the next command to try.

From five shipped CLIs, `As of 2026-12`. Error shape and the runnable `fix` → [errors-as-instructions.md](errors-as-instructions.md). Plan-then-`--apply` for tools that touch servers → [../infrastructure/ops-scripts.md](../infrastructure/ops-scripts.md).

## 🔢 Exit codes — a published contract

Pick one table per tool, print it in `--help`, assert it on the **built** binary.

| Code | Means | Caller does |
|---|---|---|
| `0` | done, and verified | goes on |
| `1` | ran, and found a problem | reads the finding, fixes it |
| `2` | usage: unknown flag, missing argument | runs the corrected line you printed |
| `75` | could not run: missing tool, no database | fixes the environment, never the code |
| `127` | the program you wrap was not found | installs it |
| `128 + n` | killed by signal `n` | nothing, or a retry |

- sysexits (`64` usage, `69` service down, `77` key refused, `78` bad config) is a good choice for a wrapper whose child already uses `1` and `2`. Mixing the two tables in one tool is not.
- `75` is never "your change is red". A gate that returns `1` for a missing dependency gets correct work thrown away.

## 📤 Output — stdout is data, stderr is talk

| Rule | Breaks when |
|---|---|
| under `--json`, stdout is **exactly one document**, usage errors included | a parser meets a log line |
| look for `--json` in raw argv **before** parsing | the parse error itself comes out as prose |
| redirect every print route, not only `console.log` | Bun's `console` writes past `process.stdout.write`; a library calls `console.table` |
| never `process.stdout.write()` then `process.exit()` | on a pipe the write is asynchronous: everything past 64 KB is lost |
| progress, prompts and notices go to stderr | `tool \| jq` fails |
| no TTY → no colour, no spinner, no prompt | an agent reads escape codes, or waits forever |

Flush by letting the process end:

```ts
process.stdout.write(`${JSON.stringify(result)}\n`);
process.exitCode = result.ok ? 0 : 1;   // no process.exit(): the event loop drains the pipe
```

Must exit now → loop on `writeSync`: it may write fewer bytes than asked. Retry `EAGAIN` with backoff and a cap (50 stalls in one tool; an uncapped retry spun a core forever). On `EPIPE` (`| head`) stop writing and keep the command's own code.

## 🏎️ Startup — help answers before the library loads

**`--help`, `--version` and a typo load no command body.** Static specs up front, `await import()` for the body.

| Tool | Before | After |
|---|---|---|
| framework CLI, `--help` | 1.2 s | 0.24 s |
| asset compiler, `--help` | ~0.5 s | ~50 ms |

Guard it by **what loaded**, not by time: the heavy module's first line writes `loaded:<name>` to stderr when `CLI_TRACE_LOAD=1`. Run the **built** `--help` with it and assert the line is absent; run a real command and assert it is there. A timing assertion flakes, and `require.cache` misses ESM under Node and anything bundled or compiled.

## 🚩 Flags — refuse what nothing reads

| Rule | What happened without it |
|---|---|
| every flag declares which subcommands read it; elsewhere it is an error | `db gen --dry-run` parsed the flag, ignored it, and wrote the migration |
| a bare group command prints help, or declares its default | bare `db` ran the generator, because it sorted first |
| arguments after `--` need a declared reader | they vanish silently |
| a usage error prints the user's own line, corrected and shell-quoted | the agent guesses three more spellings |
| map the words agents try to the real command (`test` → `build`) | same |
| **the last stderr line of a failed run is the one command to run next** | the agent reads 200 lines to find it |

## ⏳ Long runs — silence reads as hung

- One stderr line per finished step, plus a heartbeat every 60 s naming what still runs. Harnesses that kill on silence had killed healthy gates.
- A red step prints its narrowest rerun command, not the whole gate's.
- First Ctrl-C cancels and cleans up. The second quits, with a short flush limit.

## 🎁 Wrapping another program

| Rule | Because |
|---|---|
| on a TTY, hold `SIGINT` and forward the other signals | the terminal already sent `SIGINT` to the whole process group; forwarding delivers it twice |
| without a TTY, forward `SIGINT` too | nothing else will |
| return the child's code, or `128 + n` | the caller cannot tell a crash from a refusal |
| human mode: stdio inherited, untouched | the child loses its terminal |
| `--json`: capture the child's stdout into a field, or send it to stderr | one plain line from the child and stdout is no longer one JSON document |

## 🏠 Which copy runs, and how it updates

- **The project's own copy beats the global one.** A global CLI loaded a second, empty registry and proposed dropping every table, exit `0`. Hand off to the local copy and say so on stderr. Exempt `upgrade`, or an old copy blocks its own upgrade.
- **Self-update through whoever installed it** (npm, bun, brew, a static file), then run the new copy's `--version`. Owner unclear → refuse and print the command.
- A static binary checks a signature, replaces itself with a rename, keeps the previous file for `--rollback`.
- Update notices: terminal only, once a day, never in CI.

## 🔑 Secrets

- Never on argv: it shows in `ps` and in shell history. Env, stdin or a prompt.
- Refuse a key-shaped argument, even after `--`, and never echo it back.
- Write the file `0600`: temp file → fsync → rename.

## 🧪 Test the built thing

Run the packed binary in a child process and assert: exit code per class · stdout parses under `--json` with a fixture that prints by every route · output past 64 KB arrives whole through a pipe · `--help` loads nothing heavy · `--version` equals the manifest.

---

**Related:** [errors-as-instructions.md](errors-as-instructions.md) · [../developer-experience/dx-scripts.md](../developer-experience/dx-scripts.md) — the repo's own `bin/` · [../stack/cpp23.md](../stack/cpp23.md) — one static binary · [../workflow/release-stability.md](../workflow/release-stability.md) — flags and codes are semver surface
