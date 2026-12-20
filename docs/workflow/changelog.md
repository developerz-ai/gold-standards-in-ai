# 📜 Changelog

**Keep a Changelog + SemVer, and once the file grows, `CHANGELOG.md` becomes an index.** Each release's notes go in their own file. Each PR's note goes in its own fragment, `.changes/<issue>-<slug>.md`, never in a shared file; the release folds the fragments. Every entry is written in the same PR as the change.

## 📏 The rules
| Rule | Fails when |
|---|---|
| Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions: [SemVer](https://semver.org/spec/v2.0.0.html), tags `vX.Y.Z` | headings are free-form; a breaking change ships as a patch |
| Write the entry **in the PR that makes the change**, as a fragment `.changes/<issue>-<slug>.md` | notes get batched at release from `git log` |
| No PR edits a shared pending file — not `CHANGELOG.md`'s `[Unreleased]`, not `unreleased.md` | two open PRs each add a line, conflict, and every merge sends the rest back to rebase |
| Split into an index **past ~500 lines or ~25 releases**, whichever comes first | an agent reads the first 2,000 lines and misses the rest |
| Old release notes are frozen; only `.changes/` and `unreleased.md` move | someone edits history in `2.10.0.md` |
| One tool writes the version and the notes (`bin/bump`), and one tool proves they agree (`bin/verify-version`) | a release is cut by hand-editing five files |
| A refusal leaves the tree byte-unchanged | a half-run bump leaves the index and the files out of step |

## 🗂️ Why an index, not one file
| One big `CHANGELOG.md` | Index + one file per release |
|---|---|
| Thousands of lines. An agent pays the context cost on every read, and readers truncate it | Each read is the index plus the one release it needs |
| Every PR appends to the same hunk at the top, so parallel PRs conflict | Each PR adds its own `.changes/` file — nothing to conflict on |
| Old notes sit in the diff path of every edit | Old notes are files nobody opens for writing |
| `grep` for a version gives you a line number, not a file | `docs/changelog/X.Y.Z.md` is addressable by name |

## 📁 Layout
```
CHANGELOG.md                  # preamble + index (descending SemVer) + tag link definitions
.changes/
├── 1484-account-scoped-413.md  # one fragment per PR; removed by the release that folds it
└── 1490-fragment-notes.md
docs/changelog/
├── unreleased.md             # opens with "# Unreleased"; the fold point, read together with .changes/
├── 2.83.1.md                 # opens with "# 2.83.1 — 2026-11-28"
├── 2.83.0.md
└── …
```

`CHANGELOG.md`:
```markdown
# Changelog

All notable changes are documented under [`docs/changelog/`](docs/changelog/), one file per
release; this file is the index, highest version first. New entries go in
[`.changes/`](.changes/), one file per pull request.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

- [Unreleased](docs/changelog/unreleased.md) <a id="unreleased"></a>
- [2.83.1](docs/changelog/2.83.1.md) — 2026-11-28 · [v2.83.1][2.83.1] <a id="2831--2026-11-28"></a>
- [2.83.0](docs/changelog/2.83.0.md) — 2026-11-28 · [v2.83.0][2.83.0] <a id="2830--2026-11-28"></a>
- [2.73.0](docs/changelog/2.73.0.md) — 2026-11-20 (never tagged; first released in [v2.75.0](https://github.com/OWNER/REPO/releases/tag/v2.75.0)) <a id="2730--2026-11-20"></a>

[2.83.0]: https://github.com/OWNER/REPO/releases/tag/v2.83.0
[2.83.1]: https://github.com/OWNER/REPO/releases/tag/v2.83.1
```
- The `<a id>` on each row is the **old heading's GitHub slug**: `## [2.83.1] — 2026-11-28` became `#2831--2026-11-28`. Keep it on **every** migrated row, tagged or not, so existing `CHANGELOG.md#2831--2026-11-28` links in issues, PRs and docs still land.
- A version that was superseded before it was tagged says so on its row and omits only the `[vX.Y.Z][X.Y.Z]` link and its definition, because that link would 404. Its `<a id>` stays.
- Rows run in descending SemVer, link definitions in ascending SemVer. A maintenance release (`2.83.2` cut after `2.84.0`) sits between `2.84.0` and `2.83.1` in both lists, not at the top or the bottom.

## 🧩 Fragments — one file per change
**A PR adds `.changes/<issue>-<slug>.md`; the release folds every fragment under its heading and `git rm`s it.** Tools read `unreleased.md` + `.changes/*` as one Unreleased section, so every other rule here is unchanged.

| Rule | Fails when |
|---|---|
| A fragment is the block it would have been: one Keep a Changelog heading (`### Added` … `### Security`), a blank line, its bullets | a fragment with a free-form heading is silently dropped by the fold — refuse it, never skip it |
| Name: `<issue-or-PR>-<slug>.md`, directly under `.changes/`, no subdirectory, no leading dot, not a symlink | the fold globs one name and the check another |
| Fold order: headings in Keep a Changelog order; files in natural order (`99-a.md` before `1484-b.md`) | two releases of the same fragments read differently |
| The release folds the **blob git indexes** for each fragment, then `git rm`s exactly those, refusing one changed since | an edit made mid-release vanishes; a removed note isn't recoverable from `HEAD` |
| CI refuses a PR that changes shipped source with no fragment; a `no-changelog` label opts out a change no user sees | a user-visible fix ships with no note |
| The refusal names the fix: `git diff --name-only origin/main -- 'packages/*/src'`, then add `.changes/<issue>-<slug>.md`, or `gh pr edit --add-label no-changelog` | the agent guesses what "missing changelog" wants |
| A pre-push hook runs the changelog rules (~1 s); the missing-fragment rule only prints a notice there — a mid-work branch owes it once it is a PR, and the label isn't readable locally | about one PR run in four was red in CI on changelog rules (As of 2026-11) |

Why: two open PRs each adding a line to a shared `[Unreleased]` conflicted, and every merge forced the rest to rebase.

## ✍️ What an entry carries
Group entries under Keep a Changelog's types: `### Added` · `### Changed` · `### Deprecated` · `### Removed` · `### Fixed` · `### Security`.

| Part | Example |
|---|---|
| The behaviour change, in **operator terms** | "A vendor's `413` per-minute-token refusal is now account-scoped, so failover no longer skips that vendor's other accounts" |
| What it used to do, if it is a fix | "Through v2.83.1 every account of that vendor in the chain was skipped" |
| **Prod fingerprint / evidence**, if it is a fix | "Prod YYYY-MM-DD: 32 such `413`s on one free-tier key" |
| Issue / PR number | `(#557)` |
| Tests that pin it | "Pinned by `test/unit/routing/account-scoped.test.ts`" |
| Spec file it updated | "Spec: `docs/idea/05-routing-and-failover.md`" |

`.changes/557-account-scoped-413.md`:
```markdown
### Fixed

- <What the operator now sees, in their words> (#NNN). Before: <old behaviour>. Prod YYYY-MM-DD: <count / log line / row that proved it>. Pinned by `<test path>`. Spec: `<spec path>`.
```
- Write it for the person running the system, not the person who wrote the diff. `refactor(x): …` is a commit message, not an entry.
- Diagnostics-only and docs-only changes still get an entry, and the entry says that outcomes are unchanged.

## 🔧 Tooling contract
Two scripts: `bin/bump X.Y.Z` moves every copy of the version and the notes (it never writes prose, commits or tags), and `bin/verify-version [vX.Y.Z]` proves the tree agrees. A one-off split tool does the migration. No copy-paste code here: these scripts write tracked files and read paths from Markdown, so a half-hardened snippet is worse than none.

**Reference implementation** — [developerz-ai/multi-ai-router](https://github.com/developerz-ai/multi-ai-router) (As of 2026-11, after its PR #587): `bin/bump`, `bin/verify-version`, `bin/lib/semver.awk`. Read those before writing your own.

### ✅ Requirements checklist
Every item is a refusal or a guarantee a real implementation must meet, and a test should pin it.

| Area | Requirement | Fails when |
|---|---|---|
| Validate first | semver shape; `unreleased.md` opens with `# Unreleased`; the index has its Unreleased row; `X.Y.Z.md` and its row both absent (fresh) or both present (rerun). Any other state → refuse, nothing written | a refused bump has already touched a file |
| Fragments | every `.changes/*.md` parses (allowed heading, valid name, regular file) **before** any file moves; folded from the git-indexed blob; removed with `git rm` only after install, refusing one edited since the fold | a bad fragment is skipped and its note is lost |
| Stage → verify → install | build the whole proposed tree in a staging dir; run the offline `bin/verify-version vX.Y.Z` against it; only then install. Install atomically — temp file in the target's directory + `mv` — and on **any** failure (disk full included) restore every original already replaced | a missing older release file or a full disk leaves a half-written index |
| Rerun | the same version twice → byte-identical tree | a rerun duplicates a row or a definition |
| Symlinks | refuse a symlinked write target **and** any symlinked parent, `docs/` and `docs/changelog/` included | a write follows a link out of the repo |
| Containment | resolve every read and write path and refuse one outside the repo root; no `..` survives | `../` in an index row reaches another file |
| Filenames | derive `docs/changelog/<v>.md` only from a version that passed a strict SemVer 2.0.0 regex (no build metadata, no leading zeros); never from a row's link text; read paths literally (quoted, `--`, no globbing) | a crafted row makes the tool read or write an arbitrary file |
| Index order | rows in descending SemVer, link definitions in ascending SemVer (a pre-release sorts before its final). A maintenance release goes to its SemVer position: `2.83.2` cut after `2.84.0` lands below the `2.84.0` row, not at the top | the row or the definition is appended |
| Legacy anchors | every migrated row keeps its old heading's GitHub slug as `<a id>`, tagged or not; an untagged row omits only the tag link and its definition | an old `CHANGELOG.md#…` link stops landing |
| Rebase links | on the move into `docs/changelog/`, rebase every relative destination — inline links **and** reference definitions, including definitions carried into a note | a carried `[x]: docs/idea/x.md` 404s from its new home |
| Carry definitions | a note keeps every reference definition it uses (`[x][2.83.0]`, `[#512]`), copied into its file; the reassembly removes exactly what was carried | a moved note renders literal brackets |
| Parse definitions | full CommonMark reference definitions: case-insensitive labels, `<…>` destinations, optional titles, destination or title on the next line | a two-line definition is missed or half-copied |
| Reassembly | rebuild the pre-split file from the parts, undoing exactly the split's rewrites, and diff it byte-for-byte against the last pre-split commit | the split drops or alters a line |
| Link check | resolve every relative link and definition from the note's **new** location; check `#fragment` targets against the target's migrated headings and `<a id>` anchors, not just that the file exists | a missed rebase reassembles cleanly and still 404s |
| Offline before the tag | the bump and `bin/check` run `bin/verify-version` offline; the tag-existence check runs online in the release workflow | a fresh bump checks a tag that does not exist yet |
| Portability | POSIX `sh` + `sed`/`grep`/`awk`/`jq`; no `sed -i` (GNU and BSD flags differ); runs on a cold checkout in about a second, before install | the gate needs the toolchain it is meant to vet |

### `bin/verify-version [vX.Y.Z]`
Run it in `bin/check`, and in the release workflow before a single layer is built.

| Invocation | When | Tag check |
|---|---|---|
| `VERIFY_VERSION_OFFLINE=1 bin/verify-version vX.Y.Z` | `bin/bump`, `bin/check`, any pre-tag run | skipped with a printed warning; every other check runs |
| `bin/verify-version vX.Y.Z` | the release workflow on the `vX.Y.Z` tag push, or by hand before tagging | every link must name a tag on origin; the version being released is exempt, since its tag is what this run vets |
| `bin/verify-version` | any time | as above, minus the tag-argument check |

- A failure to list origin's tags is a refusal, never a pass. The release workflow never sets `VERIFY_VERSION_OFFLINE`; pin that with a test.

| Refuses | Why |
|---|---|
| `docs/changelog/unreleased.md` missing, or line 1 ≠ `# Unreleased` | `bin/bump` would refuse on release day |
| no Unreleased row in the index | new entries have no visible home |
| a `.changes/` file with no allowed heading, a subdirectory, or a symlink | the fold would drop or misplace it |
| the version the tree reports is not listed | a release whose notes nobody can find |
| a listed file is missing, listed twice, or opens with another version | the index lies |
| a file in `docs/changelog/` is not listed | the notes are orphaned |
| a tagged row without its `[vX.Y.Z][X.Y.Z]` link, or a link with no row showing it | the reference renders as literal brackets |
| link definitions out of ascending semver order | an insert was misplaced |
| a link naming a tag that origin doesn't serve (unless offline, with a warning) | a 404 release link |
| tag argument ≠ the source version | publishes an image whose `/healthz` says the old version |

## ✂️ Splitting an existing file
1. Cut at each `## [X.Y.Z]` heading. Each part is that section's lines **verbatim**, with only its heading rewritten to `# X.Y.Z — date`.
2. Rebase relative destinations: from `docs/changelog/`, `docs/idea/x.md` becomes `../idea/x.md` and `README.md` becomes `../../README.md`.
3. Carry the reference definitions each note uses into its file, rebased the same way.
4. Write the index rows with the old slugs as `<a id>`, tagged or not; keep the link definitions in `CHANGELOG.md`.
5. Prove it: the reassembly diff is empty and the link check passes, before the PR adds its own entry.
6. Repoint everything that says "add to `CHANGELOG.md`": `CLAUDE.md`, `CONTRIBUTING.md`, release docs, bot schedules, PR templates.

Every step is bound by the checklist above.

## 🤖 Generated changelogs
| Situation | Do |
|---|---|
| A tool owns the file (changesets, release-please, semantic-release) | **Don't hand-split it**: the next release overwrites your work. Configure the tool (output path, or let GitHub Releases hold the notes), or leave it alone |
| changesets | it already does the per-file part: each PR adds a `.changeset/*.md`, so parallel PRs don't collide — the same shape as `.changes/` |
| Hand-maintained file | the index rule applies |

## 🐝 Agents
| Rule | Shape |
|---|---|
| **The coordinator writes the fragment** | workers don't touch `.changes/`; the coordinator adds one fragment per PR when it commits by path → [../ai-agents/hive-mind.md](../ai-agents/hive-mind.md) |
| One PR, one entry per behaviour | not one per commit, not one per agent |
| Read before you write | read `.changes/` and `unreleased.md`; when the same behaviour moved twice in the cycle, edit the existing fragment instead of adding a second |
| Still on a shared pending file | keep both bullets on a conflict, never pick a side; `docs/changelog/unreleased.md merge=union` in `.gitattributes` does it locally, GitHub's conflict check ignores it. Move to fragments |
| Releases | `bin/bump` + review of the new `X.Y.Z.md` + `bin/check` + PR + tag on the merged commit. An agent never tags from an unmerged branch |

## 🔗 Related
- Reference implementation: [developerz-ai/multi-ai-router#581](https://github.com/developerz-ai/multi-ai-router/pull/581), which covers `bin/bump`, `bin/verify-version` and `docs/changelog/`. As of 2026-11, its 2,705-line file was split into 182 release files, and the reassembly was byte-identical.
- One command per ritual → [../developer-experience/dx-scripts.md](../developer-experience/dx-scripts.md)
- The release gate in CI → [../developer-experience/ai-first-cicd.md](../developer-experience/ai-first-cicd.md)
- No legacy paths, replaced completely → [shipping-doctrine.md](shipping-doctrine.md)
- What semver covers, the major window, publishing from CI → [release-stability.md](release-stability.md)
