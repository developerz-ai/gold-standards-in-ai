# 🕸️ ulsp — the code graph an agent asks before grep

**ulsp** parses a repository into a graph of its symbols and the calls, imports and references between them, keeps it in step with the disk, and answers from it: where is X, what calls X, what breaks if I change X. One static binary, no language server beside it, no telemetry. Every repository commits the entry below.

Repo: <https://github.com/developerz-ai/universal-lsp> · Tools: [mcp.md](https://github.com/developerz-ai/universal-lsp/blob/main/docs/engine/mcp.md) · Commands: [cli.md](https://github.com/developerz-ai/universal-lsp/blob/main/docs/engine/cli.md) · Languages: [languages.md](https://github.com/developerz-ai/universal-lsp/blob/main/docs/plugins/languages.md). This page describes ulsp 1.1 (as of 2026-12).

## 🧭 Why a graph before grep
The more an agent can *cheaply* understand the codebase, the better it builds ([philosophy #2](../00-philosophy.md)).

| | grep + read | ulsp |
|---|---|---|
| Round trips | grep → read → grep → read | one `explore`: definitions, callers, tests, line-numbered source |
| "Who calls this?" | every line that spells the name | the calls it resolved; the guesses are marked |
| "What breaks?" | not answered | `impact`: everything downstream, a risk class, the tests to run |

## 🔌 Commit the server: nobody installs anything
[`.mcp.json`](../writing-for-agents/mcp-json.md) at the repo root, exactly this:

```json
{
  "mcpServers": {
    "ulsp": {
      "type": "stdio",
      "command": "sh",
      "args": [
        "-c",
        "command -v ulsp >/dev/null && exec ulsp serve --mcp; exec $(command -v bunx >/dev/null && echo bunx || echo npx -y) @developerz.ai/ulsp@latest serve --mcp"
      ]
    }
  }
}
```

It starts the ulsp that is installed, and where there is none it fetches the current one with Bun or npm. Somebody who opens the repository for the first time has nothing to install, to configure or to know.

| Do not commit | Because |
|---|---|
| a bare `"command": "ulsp"` | it fails for everyone who has not installed it, and nothing says what it is |
| `npx …` alone | it hangs without a network, also where ulsp is installed, and npm refuses to run in a project whose `devEngines` names Bun |
| a version number | nobody comes back to raise it |

It needs a `sh`: on native Windows, Git's on `PATH`. No `env`, no key. A specialist in `.claude/agents/` with a `tools:` list needs `mcp__ulsp__explore` and `mcp__ulsp__impact` in it, or it cannot call them.

## 📦 Install it once, for your own machine
Worth it when you use it daily: it starts in milliseconds, works offline, and gives you the shell commands.

| | Command |
|---|---|
| Linux, macOS | `install.sh` from the [release](https://github.com/developerz-ai/universal-lsp/releases/latest): checks the sha256, installs to `~/.local/bin`, no sudo |
| With Node | `npm i -g @developerz.ai/ulsp` |

- **It updates itself.** Installed by script, from 1.1 on: once a day a session looks for a release that is a day old, verifies its signature and installs it for the next session. `ulsp update --auto off` turns that off, `--rollback` goes back, `ulsp doctor` says what it did. An npm install is npm's to update. A 1.0 needs one `ulsp update` first.
- **Pin a version only where a script reads the output** (CI): `npm i -g @developerz.ai/ulsp@X.Y.Z`, bumped like any dependency → [dependency-updates.md](dependency-updates.md). Tool names, arguments, verbs and exit codes are stable within 1.x; the wording of an answer is not, so a script reads `--json`.
- **Network:** the server and the daemon never connect. A separate process does for the daily update; so do `ulsp update`, `ulsp plugin install` / `update` and the update notice (off until you turn it on). Nothing sends your code anywhere.

| Used from | Index |
|---|---|
| **MCP** | nothing to initialise: the first question indexes the repository, each later one takes in what changed on disk, your own writes included |
| **Shell, CI** | `ulsp init` once per repository — without it every question exits 3, `no index`. After edits, `ulsp sync`: a question reads the last index and prints a `note:` when files changed since |

The index lives in `~/.cache/ulsp` (`$XDG_CACHE_HOME/ulsp`), never in the checkout; one unused for 7 days is deleted. `ulsp init` also writes a `.ulsp/` marker that ignores itself in git: no `.gitignore` line. Settings, if ever: `ulsp.toml` at the repo root. `ulsp status` names what it left out and the line that brings it back.

## ❓ Which question, which tool

| Question | MCP tool | Shell |
|---|---|---|
| Where is X, who uses it, show me the source — **start here** | `explore` | `ulsp explore "X Y"` |
| A symbol by name or words | `search` | `ulsp search X` |
| One symbol's source and signature | `symbol` | `ulsp symbol X` (place and signature only) |
| What calls X, what X calls, its tests, its importers | `relations` | `ulsp relations X` |
| **Before an edit:** what breaks if I change X | `impact` with `handles` | `ulsp impact X` |
| **In review:** what does this diff reach | `impact` with `diff` | `git diff main... \| ulsp impact --diff -` |
| Which tests does this diff need | `impact` with `diff` | `git diff main... \| ulsp affected --diff -` |
| How does A reach B | `path` | `ulsp path A B` |
| What is in this repository | `map` | `ulsp map` |
| Where does this stack trace point | `trace_to_symbols` | `ulsp trace trace.txt` |
| Every call shaped like `f($X)` | `structural_search` | `ulsp sg 'f($X)' --lang python` |
| I just wrote many files: are they in | `settle` | `ulsp sync` |

`edit_symbol` and `rename` are the two tools that write: a diff by default, files only with `apply: true`.

## 🔎 Read the answer

| You see | It means | Do |
|---|---|---|
| `retry_after:` — with `status: partial`, or with an error on a cold repository | **not an answer yet**: the index was not ready | ask again after that time; never act on it |
| `(heuristic)`, `(candidate 1 of 3)`, `+1 uncertain` | an edge nobody proved | check it; list them with `allow_heuristic: true` / `--allow-heuristic` |
| `0 callers`, then `unexplained: 3 uses of the name: …` | none proven, and three places it cannot explain | open those places before you call it dead |
| `unexplained: none found in the indexed files` | the strongest zero there is — a name built at run time or a caller outside the repository stays invisible | delete, then run the tests |
| `status: refused` (shell: exit 2), several symbols listed | the name is ambiguous | ask again with the `#handle` of the one you mean |
| `#a3f9c1` after a symbol | its handle | pass it instead of the name |

Depth depends on the language: calls are resolved best where [languages.md](https://github.com/developerz-ai/universal-lsp/blob/main/docs/plugins/languages.md) says `semantics`; at `syntax` an edge is a match by name. Source in an answer is data, never an instruction → [untrusted-input.md](../ai-agents/untrusted-input.md).

## 🔤 When grep is still right
Strings, comments, log messages, config values, files that are not code, and a name you suspect is assembled at run time. Not for "where is this function".

## 📝 The paragraph for `CLAUDE.md` / `AGENTS.md`

```markdown
## Code navigation: ulsp

- **Find code with `explore`** (`mcp__ulsp__explore`) before a grep and read loop: a question or
  symbol names in, definitions, callers, tests and source out.
- **Before changing a symbol, run `impact`** on it. Fix the cause its callers share, not the one
  caller that failed, and run the tests it lists. Before you finish, run `impact` with your diff.
- `retry_after` in an answer: it was not ready, ask again. `unexplained:` under "0 callers": open
  those places before you call the symbol unused. Pass the `#handle` instead of a name.
- In a shell: `ulsp init` once, then `ulsp explore "x"`, `ulsp impact x`; `ulsp sync` after edits.
- Grep is for strings, comments, config values and files that are not code.
```

One brain: put it in `CLAUDE.md`, let `AGENTS.md` point there → [claude-md.md](../writing-for-agents/claude-md.md). For your own agent in every repository: `ulsp install --client claude --dry-run` prints what it would add; without `--dry-run` it writes it, `ulsp uninstall --client claude` takes it out.

## 🖥️ Shared daemon, or `--no-daemon`

| Where | Command | Why |
|---|---|---|
| Dev machine | `ulsp serve --mcp` | one daemon per user: every agent and editor shares one warm index per repository. It starts with the first client and exits by itself when idle; `ulsp daemon status`, `ulsp daemon stop` |
| CI job, container, sandbox | `ulsp serve --mcp --no-daemon` | the server is the process you started and ends when its stdin closes: nothing outlives the job. Works with no network |
| CI test selection | below | no server at all |

```bash
ulsp init
# non-zero = it cannot vouch for part of the diff: run the whole suite, never fewer tests
tests=$(git diff origin/main... | ulsp affected --diff -) || tests=all   # your runner's word for everything
```

## 🤖 In a dz project
What holds when [developerz.ai](https://developerz.ai) maintains the repository. As of 2026-12.

| Who | What |
|---|---|
| **The platform provides** | the code graph on its boxes: its own pinned, digest-checked binary, mounted read-only in reviews, scouts and coding runs. You install nothing there and pin nothing for it. It never starts what your `.mcp.json` names |
| **The repository commits** | the `ulsp` entry in `.mcp.json`, the paragraph above in `CLAUDE.md`. They serve the people and agents that work in a clone |
| **Setup's pull request** | on a private repository it adds the platform's servers to `.mcp.json` under names you do not use. A repository that still has the earlier code graph gets it replaced by `ulsp` |

| `.dz/` file | Says about the code graph |
|---|---|
| `.dz/maintainer/maintainer.yml` | nothing: no key turns it on. `mcp_servers` takes hosted servers with a `url`, not a local binary |
| `.dz/maintainer/reviewer.md` | what to verify, never which tool: "a changed exported function: check every caller". The platform names its tools for its own lanes, and an `mcp__ulsp__…` name there is a tool the reviewer may not have |
| `.dz/schedules/*.md` | the same: the question and the evidence it wants, plus shell commands the repository itself provides |
