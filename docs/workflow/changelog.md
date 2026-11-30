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
CHANGELOG.md                  # preamble + index (descending SemVer) + tag link definitions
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
release; this file is the index, highest version first. New entries go in
[`docs/changelog/unreleased.md`](docs/changelog/unreleased.md).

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
Moves every copy of the version, then proves the result. It does not write prose, commit or tag; those stay deliberate.

| Step | Behaviour |
|---|---|
| 1. Validate everything first | semver shape; `unreleased.md` opens with `# Unreleased`; the index has its Unreleased row; `X.Y.Z.md` and its index row are both absent (a fresh release) or both present (a rerun). Any other state → refuse, **nothing written** |
| 2. Stage | copy the tracked tree to `stage=$(mktemp -d)`; every write below goes to `$stage`, never to the checkout |
| 3. Version copies | source constant, every manifest, lockfile workspace entries, image label |
| 4. Notes | `unreleased.md` body → `docs/changelog/X.Y.Z.md` under `# X.Y.Z — YYYY-MM-DD` (UTC); `unreleased.md` reset to `# Unreleased` |
| 5. Index | inserts the row at its **SemVer position** in the descending row list, and `[X.Y.Z]: …/releases/tag/vX.Y.Z` at its position in the ascending definitions. A new highest version lands directly below Unreleased; `2.83.2` cut after `2.84.0` lands below the `2.84.0` row |
| 6. Prove the staged tree | `VERIFY_VERSION_OFFLINE=1 "$stage"/bin/verify-version vX.Y.Z`; a refusal deletes `$stage` and exits, the checkout untouched |
| 7. Install | only now `cat` each changed staged file over its original, then delete `$stage` |
| Rerun | same version twice → no change |

- Proving before installing is what makes "a refusal leaves the tree byte-unchanged" true. A missing older release file, a duplicate row or a misordered definition fails step 6 and the checkout never sees a half-written index.
- Copy with `git ls-files -z | tar --null -T - -cf - | tar -xf - -C "$stage"`: tracked files only, symlinks kept as symlinks.
- Write files without `sed -i`: its flag differs between GNU and BSD sed. Write to a temp file, then `cat` it over the target.
- A file that exists but isn't listed (or a row with no file) is a half-made release that the script didn't make, so refuse and hand it to a human.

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
3. **Carry reference definitions.** A note that uses `[v2.83.0][2.83.0]` or `[#512]` renders literal brackets once its definitions live only in `CHANGELOG.md`. Append every definition the note uses to the end of its file, below the marker line `<!-- carried link definitions -->`, verbatim. Keep the originals in `CHANGELOG.md` as well.
4. Write the index rows with the old slugs as `<a id>`, tagged or not, and keep the link definitions verbatim.
5. **Prove it with a reassembly diff**, before the PR adds its own entry.
6. **Prove every relative link resolves** from the note's new location. The diff undoes the rebase, so a missed rebase reassembles cleanly and still 404s.
7. Repoint everything that says "add to `CHANGELOG.md`": `CLAUDE.md`, `CONTRIBUTING.md`, release docs, bot schedules, PR templates.

Carry the definitions (step 3), after the cut, before the PR:

```sh
#!/bin/sh
# Append to each release note the CHANGELOG.md link definitions it references.
set -eu
defs=$(grep -E '^\[[^]]+\]: ' CHANGELOG.md) || exit 0
for f in docs/changelog/*.md; do
  [ -f "$f" ] && [ ! -L "$f" ] || { echo "not a regular file: $f" >&2; exit 1; }
  used=$(printf '%s\n' "$defs" | while IFS= read -r d; do
    label=${d%%]:*}]
    grep -qiF -- "$label" "$f" && printf '%s\n' "$d"
  done) || true
  [ -n "$used" ] || continue
  { printf '<!-- carried link definitions -->\n'; printf '%s\n' "$used"; } >>"$f"
done
```

Reassemble (step 5). Filenames come from validated versions, never from the row's link text:

```sh
#!/bin/sh
# Rebuild the pre-split CHANGELOG.md from the parts; an empty diff means the split lost nothing.
# Undo exactly what the split did: adjust the heading and link rewrites to match yours.
set -euf
base=${1:?usage: reassemble <last-pre-split-commit>}
semver='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)(\.(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*))*)?$'
die() { echo "reassemble: $*" >&2; exit 1; }
[ -d docs/changelog ] && [ ! -L docs/changelog ] || die "docs/changelog is not a real directory"
part() { # print one note with the split undone; $1 is a path this script built
  [ -f "$1" ] && [ ! -L "$1" ] || die "not a regular file: $1"
  sed '/^<!-- carried link definitions -->$/,$d' -- "$1" |
    sed -E '1s/^# Unreleased$/## [Unreleased]/; 1s/^# ([^ ]+)(.*)$/## [\1]\2/' |
    sed -e 's|](\.\./\.\./|](|g' -e 's|](\.\./|](docs/|g'
}
out=$(mktemp)
git show "$base:CHANGELOG.md" | sed '/^## \[/,$d' >"$out"
part docs/changelog/unreleased.md >>"$out"
grep -E '^- \[' CHANGELOG.md | grep -vF -- '- [Unreleased](' | while IFS= read -r row; do
  v=$(printf '%s\n' "$row" | sed -nE 's/^- \[([^]]+)\].*/\1/p')
  printf '%s\n' "$v" | grep -Eq "$semver" || die "row is not a SemVer version: $row"
  case "$row" in "- [$v](docs/changelog/$v.md)"*) ;; *) die "row does not link docs/changelog/$v.md: $row" ;; esac
  part "docs/changelog/$v.md"
done >>"$out"
grep -E '^\[[^]]+\]: ' CHANGELOG.md >>"$out"
git show "$base:CHANGELOG.md" | diff - "$out" && echo "split is lossless"
```

- The strict SemVer regex admits no `/`, `..` or glob character, so every path is `docs/changelog/<version>.md` and nothing else; `set -f`, `--` and quoting keep it literal; a symlinked note or directory is refused rather than followed.

Check links (step 6) from each note's new location:

```sh
#!/bin/sh
# Every relative link target in docs/changelog/*.md must exist, resolved from docs/changelog/.
set -eu
cd docs/changelog
bad=$(mktemp)
for f in *.md; do
  sed -e '/^ *```/,/^ *```/d' -e 's/`[^`]*`//g' -- "$f" |
    { grep -oE '\]\([^) ]+|^\[[^]]+\]: [^ ]+' || true; } |
    sed -E 's/^\]\(//; s/^\[[^]]+\]: //' |
    while IFS= read -r t; do
      case "$t" in http://*|https://*|mailto:*|\#*) continue ;; esac
      [ -e "${t%%#*}" ] || { echo "$f: missing link target $t" >&2; echo x >>"$bad"; }
    done
done
[ ! -s "$bad" ]
```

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
