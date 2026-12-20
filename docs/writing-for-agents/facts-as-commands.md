# 🧮 Facts as Commands — resolve before you quote

> A doc states no version, count or verdict it cannot re-derive. Every fact row names the command that answers it; a number that must appear lives in a generated block the gate rewrites.

A number in prose has no expiry and nothing re-reads it. A command does not go stale — its answer moves with the tree. Complements the house dating rule: **command what you can, date what you can't** (`As of 2026-12`).

## 📏 The rules

| Rule | Fails when |
|---|---|
| A doc states no version number, count or ordinal in prose | "now on v4.2", "the 12 packages", "the fourth instance" |
| Every fact row names the command that resolves it | a fact row has no right-hand column |
| A number that must appear lives in a **generated block** the gate re-derives | a hand-typed count sits in a README |
| A count that grows every PR is **floored** — `3,800+`, not `3,847` | an unrelated PR reds the gate because one test file landed |
| "Who uses it" comes from one generated source | two pages list the adopters and disagree |
| Every command a doc hands the reader must exist in this build | a doc's command answers `unknown command` |
| Lists, never ordinals | prose numbers an item in a set that grows |
| "Finished" / "healthy" / "done" is a command too | a status page says "complete" in a sentence |
| A row whose source could not be read is `unverdicted` and fails like red | a missing token reads as green |

## 📋 The fact table

Root brain file and `llms.txt` carry commands, never answers. Shape:

```markdown
**This page states no version number, on purpose.** Every fact below is a command.

| Fact | Read it yourself |
|---|---|
| the stamped version, per workspace | `bun run scripts/list-workspaces.ts --json` — `.data[].version` |
| the whole repo is at one version | `bun run scripts/release.ts --check <version>` |
| every package is on the registry, attested | `bun run scripts/registry-audit.ts --json` |
| what the registry serves | `npm view <pkg> version` |
| the tag is annotated and on the remote | `git ls-remote --tags origin 'refs/tags/v<version>^{}'` |
| the release exists | `gh release view v<version> --json tagName,isDraft,publishedAt` |
| the gate's steps, in order | `bun run verify --json` |
```

| Rule | Why |
|---|---|
| One page means the answers (`PUBLISHING.md`-style); the brain file carries the commands alone | the meaning is read once, the commands every session |
| Prefer one roll-up command that answers the whole table, with a runnable `fix:` per gap | an agent runs one thing, not nine |
| A fact only a human with an admin token can read says so in its row | the one boundary nothing automates is named, not hidden |
| A paragraph that must quote a snapshot says it is one: "the counts go stale on the next release; read `<command>`" | the rule outlives the number |

## 🔁 Generated blocks — the number the gate rewrites

When a reader needs the number on the page (a README facts table, a package list, an adopter list), generate it. The open marker names the block **and the command that rewrites it**:

```markdown
<!-- generated: readme-facts — bun run scripts/readme-facts.ts --write -->
| Fact | Value | Re-derive |
|---|---|---|
| packages | 34 | `bun run scripts/list-workspaces.ts --json` |
| test files | 3,800+ | `bun run scripts/readme-facts.ts --json` |
<!-- end generated -->
```

| Piece | Does |
|---|---|
| `scripts/readme-facts.ts` | reads the tree (workspaces, gate steps, coverage pins, test files, error codes), renders the block |
| `--write` | rewrites the block in place |
| default / `--check` in the gate | fails with a drift code + the `--write` fix when the committed block disagrees |
| one marker-pair helper shared by every block | one parser, not one per page |

**Floor what grows every PR.** `floor(n / 100) * 100` rendered `N+`. An exact count reds every unrelated PR, and a guard that fires on every diff is one its readers learn to `--write` without reading. `3,800+` stays true until the next hundred.

Same mechanism for byte counts and tool inventories: [context-budget.md](../ai-agents/context-budget.md#the-three-standing-costs).

## 🧷 Every command a doc hands out must exist

A doc that tells an agent to run a command is an instruction. One framework shipped five that did not exist (`<cli> live explain`, `<cli> db drift`, `<cli> jobs run`, a bad `--fix` flag …) in `wiki/` and `docs/` — each a guaranteed `unknown command` the first time an agent obeyed it. Source citations were checked; prose was not.

| Rule | Shape |
|---|---|
| Resolve doc commands against the real CLI | a gate step scans `**/*.md` **and** `llms.txt` for `<cli> <command>` and resolves each against the CLI's registry |
| Same resolver as the source check | a second resolver is a second answer — it drifts |
| `fix:` lines in error messages count too | an error whose fix names an unshipped command → [errors-as-instructions.md](../architecture/errors-as-instructions.md) |
| `llms.txt` is in the file set | it is the first file an agent reads, and it hands out commands |

## 🔢 Lists, not ordinals

Three file headers each called themselves "the fourth instance" — at most one could be right. Keep the set as data, sorted (package, then name), so **no ordinal is derivable**:

```ts
// the executable set — a test fails on an unlisted exporter and on a row nothing exports
export const FACTORIES = [
  { pkg: 'ai', name: 'llm', returns: 'action' },
  { pkg: 'jobs', name: 'backfill', returns: 'job' },
] as const;
```

Adding one is adding a row, not editing a sentence. Prose says "a factory, listed in `FACTORIES`" — never "the third".

## ✅ "Finished" is a command

```bash
bun run finished --check --json    # exit 0 only when every row is green
```

| Row reads | Red is |
|---|---|
| no shipped stub (`NotImplemented` outside tests and listed known gaps) | a stub ships |
| no planned-but-unregistered command | the CLI advertises a future |
| every exemption pin carries a reason | a silent exemption |
| scheduled flake-hunt: last 7 runs green, newest inside 48 h | flaky tests |
| at most one plan `in_progress`; every known gap decided | an open ledger |

- **`unverdicted` fails exactly like `red`.** No `gh`, a logged-out one, a registry with no answer → the row could not be read. A green read over nothing is the claim this table exists to refuse.
- **Finished ≠ every idea built.** An idea nobody intends to build is a decision, written down with the extension point that replaces it.
- **Re-read on a schedule, never declared once.** A weekly health brief runs it; a row gone red is filed as work with its own `fix:`. Not a merge-gate step when rows read GitHub — the gate runs sealed.

Same split for done-per-PR: [shipping-doctrine.md](../workflow/shipping-doctrine.md#definition-of-done).

## 🏷️ Claim states — say which kind of true

A capability claim carries its state. "Scales", "fast", "safe" with no state is marketing.

| State | Means | Carries |
|---|---|---|
| **true** | the mechanism exists | the file that implements it |
| **measured** | a run produced a number | box, N, date, the committed result file |
| **true, unmeasured** | built and conformance-tested, never benchmarked | what run would measure it |
| **reasoned, never measured** | an argument, no run | the experiment that would settle it |
| **false** / **stale** | known not to hold, or measured before a behaviour change | the issue, or the date it went stale |
| **not claimed** | out of scope | — |

- **A benchmark says what it did not measure.** A 50,000-socket run with no database, no auth, no live query proves the accept path — say so beside the number, or the number gets quoted as "50k users".
- **Prose figures are held to committed result JSON by a script** — `bun run scripts/bench-claims.ts` fails when a page's number no longer matches its result file.
- **No percentage without a run.** A number a reader cannot check is worth less than a mechanism they can.

Worked example, per rung: [scale-ladder.md](../system-design/scale-ladder.md#-each-rung-measured-or-marked).

## 📐 Measurements that only prod can answer

**First: if source can derive it, derive it in a test.** A census of call sites is a test that walks the tree and fails on a new one — not a tally in a docblock. Five floor comments in one budget test had drifted (`1,084 / 123 / 72 / 30` written, `1,149 / 130 / 74 / 31` true) — every one derivable.

Fallback, for numbers only production holds — a block the next reader can run:

```
Measured on prod 2026-11-08, created in [2026-10-25, 2026-11-01) UTC — re-run it rather than trust it:

    SELECT count(*) FILTER (WHERE status = 'failed'), count(*)
      FROM tasks
     WHERE created_at >= timestamptz '2026-10-25 00:00:00+00'
       AND created_at <  timestamptz '2026-11-01 00:00:00+00'
       AND status IN ('merged', 'completed', 'failed')     -- settled only
       AND origin NOT IN ('synthetic_anchor');             -- never runs

12 failed of 611 settled (2.0%)
```

| Part | Without it |
|---|---|
| **the query** | re-checking means reconstructing a predicate from a sentence — nobody does |
| **a fixed window** (literal UTC bounds — `timestamptz '2026-11-01 00:00:00+00'`; a bare date is read in the session's timezone) | `now() - interval '30 days'` re-asks a different question: one recorded `934 \| 76` re-ran as `3,790 \| 76` — the ratio moved 4× with nobody told |
| **the date** | can't tell it predates the last behaviour change |
| **the denominator** | "0 refusals" is not a fact; "0 of 610 since 2026-09-15" is |

- **Every rate names its denominator** — and what it excludes: synthetic rows that never run, `cancelled` (not settled), anything else that would flatter the rate. Write the exclusion with its reason; a re-admitted origin is a decision, not a drift.
- **A rate needs a volume floor** (e.g. ≥ 50 settled/day over the window) or a quiet week passes on 3 samples.
- **Cumulative stats views have a window too** — `pg_stat_statements` counts since `stats_reset`; record that date beside the number.

Bug-sweep counts follow the same `N of M` rule → [bug-sweep.md](../workflow/bug-sweep.md).

## ❌ What an agent gets wrong

| Mistake | Instead |
|---|---|
| Copies `npm view` output into the README | the command, in the fact table |
| Bumps a hand-typed count in the same PR as the feature | generate it; floor it if it grows every PR |
| Writes "the fifth adapter" in a file header | "an adapter, listed in `ADAPTERS`" |
| Documents a command from memory | run it; the doc-command check resolves it |
| Reports "all green" when the check couldn't authenticate | `unverdicted`, non-zero exit |
| "Handles 100k users" from a run that skipped the database | measured-at-N, plus what the run left out |
| `WHERE ts > now() - interval '7 days'` in a recorded measurement | literal UTC bounds: `>= timestamptz '<date> 00:00:00+00'` |

## 🔗 Related
[claude-md.md](claude-md.md) — versions live in pin files, the brain file carries commands · [planning-and-docs.md](planning-and-docs.md#docs-decay) — date what you can't command · [guards-and-gotchas.md](guards-and-gotchas.md) — every rule that can be mechanized names its guard · [../ai-agents/context-budget.md](../ai-agents/context-budget.md) — generated byte counts · [../system-design/scale-ladder.md](../system-design/scale-ladder.md) — measured or marked
