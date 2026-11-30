# 📜 Changelog

**Keep a Changelog + SemVer, and once the file grows, `CHANGELOG.md` becomes an index.** Each release's notes go in their own file, and pending notes go in `docs/changelog/unreleased.md`. Every entry is written in the same PR as the change.

## 📏 The rules
| Rule | Fails when |
|---|---|
| Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions: [SemVer](https://semver.org/spec/v2.0.0.html), tags `vX.Y.Z` | headings are free-form; a breaking change ships as a patch |
| Write the entry **in the PR that makes the change** | notes get batched at release from `git log` |
| Split into an index **past ~500 lines or ~25 releases**, whichever comes first | an agent reads the first 2,000 lines and misses the rest |
| Old release notes are frozen; only `unreleased.md` moves | someone edits history in `2.10.0.md` |
| One tool writes the version and the notes (`bin/bump`), and one tool proves they agree (`bin/verify-version`) | a release is cut by hand-editing five files |
| A refusal leaves the tree byte-unchanged | a half-run bump leaves the index and the files out of step |

## 🗂️ Why an index, not one file
| One big `CHANGELOG.md` | Index + one file per release |
|---|---|
| Thousands of lines. An agent pays the context cost on every read, and readers truncate it | Each read is the index plus the one release it needs |
| Every PR appends to the same hunk at the top, so parallel PRs conflict | Conflicts are confined to one small `unreleased.md` |
| Old notes sit in the diff path of every edit | Old notes are files nobody opens for writing |
| `grep` for a version gives you a line number, not a file | `docs/changelog/X.Y.Z.md` is addressable by name |

## 📁 Layout
```
CHANGELOG.md                  # preamble + newest-first index + tag link definitions
docs/changelog/
├── unreleased.md             # opens with "# Unreleased"; every PR writes here
├── 2.83.1.md                 # opens with "# 2.83.1 — 2026-11-28"
├── 2.83.0.md
└── …
```

`CHANGELOG.md`:
```markdown
# Changelog

All notable changes are documented under [`docs/changelog/`](docs/changelog/), one file per
release; this file is the index, newest first. New entries go in
[`docs/changelog/unreleased.md`](docs/changelog/unreleased.md).

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

- [Unreleased](docs/changelog/unreleased.md) <a id="unreleased"></a>
- [2.83.1](docs/changelog/2.83.1.md) — 2026-11-28 · [v2.83.1][2.83.1] <a id="2831--2026-11-28"></a>
- [2.83.0](docs/changelog/2.83.0.md) — 2026-11-28 · [v2.83.0][2.83.0] <a id="2830--2026-11-28"></a>
- [2.73.0](docs/changelog/2.73.0.md) (never tagged; first released in [v2.75.0](https://github.com/OWNER/REPO/releases/tag/v2.75.0))

[2.83.0]: https://github.com/OWNER/REPO/releases/tag/v2.83.0
[2.83.1]: https://github.com/OWNER/REPO/releases/tag/v2.83.1
```
- The `<a id>` on each row is the **old heading's GitHub slug**: `## [2.83.1] — 2026-11-28` became `#2831--2026-11-28`. Keep it so existing `CHANGELOG.md#2831--2026-11-28` links in issues, PRs and docs still land.
- A version that was superseded before it was tagged says so on its row and has no link definition, because its link would 404.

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

```markdown
# Unreleased

### Fixed

- <What the operator now sees, in their words> (#NNN). Before: <old behaviour>. Prod YYYY-MM-DD: <count / log line / row that proved it>. Pinned by `<test path>`. Spec: `<spec path>`.
```
- Write it for the person running the system, not the person who wrote the diff. `refactor(x): …` is a commit message, not an entry.
- Diagnostics-only and docs-only changes still get an entry, and the entry says that outcomes are unchanged.

## 🔧 Tooling contract
### `bin/bump X.Y.Z`
Moves every copy of the version, then runs `bin/verify-version`. It does not write prose, commit or tag; those stay deliberate.

| Step | Behaviour |
|---|---|
| 1. Validate everything first | semver shape; `unreleased.md` opens with `# Unreleased`; the index has its Unreleased row; `X.Y.Z.md` and its index row are both absent (a fresh release) or both present (a rerun). Any other state → refuse, **nothing written** |
| 2. Version copies | source constant, every manifest, lockfile workspace entries, image label |
| 3. Notes | `unreleased.md` body → `docs/changelog/X.Y.Z.md` under `# X.Y.Z — YYYY-MM-DD` (UTC); `unreleased.md` reset to `# Unreleased` |
| 4. Index | adds the row directly below Unreleased, appends `[X.Y.Z]: …/releases/tag/vX.Y.Z` after the last link definition |
| 5. Prove | `bin/verify-version vX.Y.Z` (offline: the tag doesn't exist yet) |
| Rerun | same version twice → no change |

- Write files in place without `sed -i`: its flag differs between GNU and BSD sed. Write to a temp file, then `cat` it over the original.
- A file that exists but isn't listed (or a row with no file) is a half-made release that the script didn't make, so refuse and hand it to a human.

### `bin/verify-version [vX.Y.Z]`
Run it in `bin/check`, and in the release workflow before a single layer is built.

| Refuses | Why |
|---|---|
| `docs/changelog/unreleased.md` missing, or line 1 ≠ `# Unreleased` | `bin/bump` would refuse on release day |
| no Unreleased row in the index | new entries have no visible home |
| the version the tree reports is not listed | a release whose notes nobody can find |
| a listed file is missing, listed twice, or opens with another version | the index lies |
| a file in `docs/changelog/` is not listed | the notes are orphaned |
| a tagged row without its `[vX.Y.Z][X.Y.Z]` link, or a link with no row showing it | the reference renders as literal brackets |
| link definitions out of ascending semver order (a pre-release sorts before its final) | an insert was misplaced |
| a link naming a tag that origin doesn't serve (skip only with an explicit offline flag, which prints a warning) | a 404 release link |
| tag argument ≠ the source version | publishes an image whose `/healthz` says the old version |

Pure shell (`sed`, `grep`, `awk`, `jq`) runs on a cold checkout in about a second, before install.

## ✂️ Splitting an existing file
1. Cut at each `## [X.Y.Z]` heading. Each part is that section's lines **verbatim**, with only its heading rewritten to `# X.Y.Z — date`.
2. **Rebase relative links.** From `docs/changelog/`, `docs/idea/x.md` becomes `../idea/x.md` and `README.md` becomes `../../README.md`.
3. Write the index rows with the old slugs as `<a id>`, and keep the link definitions verbatim.
4. **Prove it with a reassembly diff**, before the PR adds its own entry:

```sh
#!/bin/sh
# Rebuild the pre-split CHANGELOG.md from the parts; an empty diff means the split lost nothing.
# Undo exactly what the split did: adjust the heading and link rewrites to match yours.
set -eu
base=${1:?usage: reassemble <last-pre-split-commit>}
out=$(mktemp)
git show "$base:CHANGELOG.md" | sed '/^## \[/,$d' >"$out"
for f in docs/changelog/unreleased.md \
         $(sed -nE 's|^- \[[0-9][^]]*\]\((docs/changelog/[^)]+)\).*|\1|p' CHANGELOG.md); do
  sed -E '1s/^# Unreleased$/## [Unreleased]/; 1s/^# ([^ ]+)(.*)$/## [\1]\2/' "$f" |
    sed -e 's|](\.\./\.\./|](|g' -e 's|](\.\./|](docs/|g' >>"$out"
done
grep -E '^\[[^]]+\]: ' CHANGELOG.md >>"$out"
git show "$base:CHANGELOG.md" | diff - "$out" && echo "split is lossless"
```
5. Repoint everything that says "add to `CHANGELOG.md`": `CLAUDE.md`, `CONTRIBUTING.md`, release docs, bot schedules, PR templates.

## 🤖 Generated changelogs
| Situation | Do |
|---|---|
| A tool owns the file (changesets, release-please, semantic-release) | **Don't hand-split it**: the next release overwrites your work. Configure the tool (output path, or let GitHub Releases hold the notes), or leave it alone |
| changesets | it already does the per-file part: each PR adds a `.changeset/*.md`, so parallel PRs don't collide |
| Hand-maintained file | the index rule applies |

## 🐝 Agents
| Rule | Shape |
|---|---|
| **The coordinator writes the entry** | workers don't touch `unreleased.md`; the coordinator adds one entry per slice when it commits by path → [../ai-agents/hive-mind.md](../ai-agents/hive-mind.md) |
| One PR, one entry per behaviour | not one per commit, not one per agent |
| Read before you write | read `unreleased.md` and fold into an existing entry when the same behaviour moved twice in the cycle |
| Resolving conflicts in `unreleased.md` | keep both bullets, never pick a side. Locally, `docs/changelog/unreleased.md merge=union` in `.gitattributes` does this automatically; GitHub's conflict check ignores it |
| Releases | `bin/bump` + review of the new `X.Y.Z.md` + `bin/check` + PR + tag on the merged commit. An agent never tags from an unmerged branch |

## 🔗 Related
- Reference implementation: [developerz-ai/multi-ai-router#581](https://github.com/developerz-ai/multi-ai-router/pull/581), which covers `bin/bump`, `bin/verify-version` and `docs/changelog/`. As of 2026-11, its 2,705-line file was split into 182 release files, and the reassembly was byte-identical.
- One command per ritual → [../developer-experience/dx-scripts.md](../developer-experience/dx-scripts.md)
- The release gate in CI → [../developer-experience/ai-first-cicd.md](../developer-experience/ai-first-cicd.md)
- No legacy paths, replaced completely → [shipping-doctrine.md](shipping-doctrine.md)
