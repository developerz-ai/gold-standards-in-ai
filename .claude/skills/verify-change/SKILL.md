---
description: Prove a change in developerz-ai/gold-standards-in-ai before committing or opening a pull request — the repo's own install, run and check commands. Use before every commit.
---

# Verify a change in developerz-ai/gold-standards-in-ai

> House skill — owned by this repository's maintainers from this repo’s own
> detected commands. Correct it in place; setup never overwrites a skill that exists.

## The one gate

`bin/check` is the gate. CI runs it and the pre-commit hook runs it, so a change that
passes it locally passes everywhere.

| Step | Command | What it is |
|------|---------|------------|
| install | `bin/setup` | echo "gold-standards-in-ai: markdown only, no dependencies to install" |
| run | `bin/dev` | echo "gold-standards-in-ai: no app to run - read README.md for the map" — on developerz.ai runs, start it with code_bash_background when you need a running stack |
| prove | `bin/check` | runs four steps side by side: `bin/check-docs` (index + relative-link + `#fragment` validation), `bin/check-public-tree` (secrets, private names, private hosts), `bin/llms-txt --check` (`llms.txt` matches the README map) and `bin/test` (regression fixtures). A green run prints only what the public-tree guard read. Exits 0 when the change passes, 75 when a gate precondition is unmet, any other nonzero for a validation or regression failure. Run it, never copy its slug rules |
| stop | `bin/stop` | true — on developerz.ai runs, the platform runs this when your session ends — do not stop the stack yourself |

## Rules

- Run every command from the repo root — the scripts `cd` there themselves.
- `bin/check` red is not a pull request. Fix the cause, never silence the gate.
- The gate's rules live in `bin/check-docs`; read them there instead of copying them:
  - a doc under `docs/` needs the root `README.md` **and** its section `README.md` to carry it;
  - a README map row added, renamed or removed → run `bin/llms-txt` and commit `llms.txt` with it;
  - a `#fragment` is the slug of the target's heading — lowercase, every character that is not a letter, a digit, `-` or `_` deleted, spaces turned into `-`. `## ⌨️ Keyboard paths` is `-keyboard-paths`; `## 6. Merge → deploy without a human bottleneck` is `6-merge--deploy-without-a-human-bottleneck`.

## Exit codes `bin/check` uses

A coding box runs this gate before it commits, and it has to tell a FAILING change
from a gate it could not run — otherwise correct work is thrown away as if it were
red. Exit 1 cannot carry that difference, so one code is reserved:

| Exit | Means | What the platform does |
|------|-------|------------------------|
| 0 | the change passes | commit it |
| 75 | a gate precondition is unmet — the gate could not grade | refuse the commit, and blame the environment, never the change |
| any other non-zero | validation or regression failed — the gate ran and the change is red | refuse the commit, and blame the change |

- Guard preconditions FIRST and `exit 75` when one is unmet. `exit 1` there tells the
  platform your change is broken when it is your environment that is.
- Changed a dependency? Re-run `bin/setup` before `bin/check`, or you are proving a stale tree.
- Add the test that fails first, then the fix — a green run that never went red proves nothing.
