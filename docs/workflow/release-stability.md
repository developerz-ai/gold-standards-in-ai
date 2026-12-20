# 📦 Release Stability — semver as a promise a script keeps

> For code other people install — libraries, CLIs, SDKs: publish what semver covers, cap majors to one per window, deprecate before removing, publish only from CI. Every rule is refused by a script, never remembered by a person.

Code you deploy follows [shipping-doctrine.md](shipping-doctrine.md) — one path, no shims. Code others install can't move its callers in the same PR, so it follows this doc.

## 🗺️ Which doc applies

| Code | Callers | Follows |
|---|---|---|
| an app, a service, an internal API | yours, moved in the same PR | [shipping-doctrine.md](shipping-doctrine.md) — no shims, no `v2` beside `v1` |
| a published library, CLI, SDK, framework | strangers' lockfiles | this doc — deprecate first, break only in a scheduled major |
| a public HTTP API | strangers' clients | versioned contract → [../architecture/api-contracts.md](../architecture/api-contracts.md) |

## 📜 Publish what semver covers

Write the list down, in the repo. Unlisted = not promised.

| Covered — a break needs a major | Not covered — may change in a minor |
|---|---|
| every export the package entry names **and** its README documents | an undocumented export; any deep import (`pkg/src/...`) |
| every CLI command, flag, and the `--json` envelope it prints | generated caches, manifests, snapshots the tool rewrites |
| every error **code**: name and meaning; never renamed, never reused | the wording of an error's cause/fix text — the code is the contract → [../architecture/errors-as-instructions.md](../architecture/errors-as-instructions.md) |
| config field names — a rename or removal | performance figures — dated measurements, never promises |
| the runtime floor (`engines`) | — |

| Trap | Rule |
|---|---|
| a gate/lint verdict gets stricter | **a break** — a new rule that reds a consumer's build waits like any break |
| a widened interface (new required member) | a break — implementers stop compiling |
| a new union member | a break — an exhaustive `switch` with no `default` stops compiling |

| Bump | Means |
|---|---|
| major | a covered surface changed incompatibly |
| minor | additive — old code still compiles and still passes the consumer's gate; a new `@deprecated` alias |
| patch | no surface change — a fix, a perf change, a corrected message |

## ⏱️ At most one major per window

| Release | When | Branch | Dist-tag |
|---|---|---|---|
| major | ≤ 1 per **90 days**, counted from the previous major's **publication time on the registry** | `next`, merged into `main` when the window opens | `latest` |
| minor | weekly, when something shipped | `main` | `latest` |
| patch, current major | as needed | `main` | `latest` |
| patch, previous major | security only, until 6 months after its successor | `release/<major>.x` | `maint-<major>` |

- The clock reads the registry, never a heading or memory: `npm view <pkg> time --json`, the `X.0.0` key — the moment strangers could install it. A major stamped on day 1 and published on day 30 counts from day 30. The release check reads it; the "next window opens on" line in the stability doc is rewritten from it.
- An owner ruling that opens a window early is written into the stability doc, dated, with its reason. It resets the clock from that major.
- A maintenance publish never moves `latest` — the dist-tag comes from a script that reads the registry's `latest`, and `npm publish` never runs without `--tag`.
- Why: one agent-built framework shipped 31 majors and 661 `BREAKING —` entries before adopting the window (As of 2026-12). Agents make breaks cheap to write; the window makes them expensive to ship.

## 🌿 Where a break waits

| Branch | Holds |
|---|---|
| `main` | minors and patches while the window is closed; a `BREAKING —` changelog entry here is refused |
| `next` | every break waiting for the window. A weekly job merges `main` into it; a conflict opens one issue with the exact command. CI gates every push to it |
| `release/<major>.x` | the previous major's security patches; the name matches `release/[0-9]+.x` exactly |

- A PR with both kinds of edit **splits**: the non-breaking half to `main`, the break to `next`.
- When the window opens, a script proposes `next` as one merge-and-bump PR. A person merges.

## 🪦 Deprecate before removing

| Rule | Check |
|---|---|
| a removal or rename ships its alias, marked `@deprecated`, for **≥ one minor** first | detect removals against the **last published release** (a name added in `v1.2.0` and gone in `v2.0.0` is caught); each removed name must have carried `@deprecated` in a **published minor** of the current major (`vN.M.0`, `M ≥ 1`). A deprecation added only in a patch doesn't count |
| the upgrade guide names every edit across one major | an upgrade across one major names nothing a minor didn't already warn about |
| the marker lives in the type/doc comment | the editor shows it; no runtime deprecation logging |

## 🚨 The security exception

A security fix that can't be made non-breaking may ship a major inside the window — recorded, never silent.

```sh
bin/release --bump major --security GHSA-xxxx-xxxx-xxxx --dry-run --json
```

| Where | Records |
|---|---|
| the release's changelog file, under its heading | `> **Security exception:** \`GHSA-xxxx-xxxx-xxxx\`` (a `GHSA-…` or `CVE-…` id) |
| the bump commit body | `Security-Exception: GHSA-xxxx-xxxx-xxxx` |
| the deprecation check | the same recorded line lets a removal skip its deprecation minor |

## 🧪 Supported runtimes

**A runtime is supported when something runs the gate on it.**

| Version | Run by | Status |
|---|---|---|
| the pin (`.bun-version`, `.nvmrc`, the test DB image) | the gate, every push and PR | supported |
| newest stable; each other supported major line | a weekly compat matrix running the gate's unit + live steps | supported |
| canary / nightly | the same weekly matrix | watched — tested, never promised |

- A red matrix cell files or updates **one** `compat` issue, closed by that cell's next green run.
- The support table is generated from the workflow matrix and the pins; a hand edit fails the gate.
- The floor moves only in a scheduled major, or by the security exception.

## 📌 Consumers pin exact, upgrade one major at a time

| Rule | Because |
|---|---|
| lockstep packages, pinned exact (`20.1.0`, no caret) | a caret let `^19.0.0` sit beside `^19.4.0`, and a range is a silent upgrade that skips the hop's codemods |
| the tool's `doctor` flags a ranged pin and names the exact version to write | — |
| the upgrade command moves one major per run | each hop's codemods and guide section apply in order |
| one guide section per major, newest first; read those between your pin and target, oldest first | — |
| breaking-entry counts in the guide are **derived**, never curated; a check refuses a summary row with no section | guide sections went missing for six releases before that check existed |

```sh
cat docs/changelog/*.md | grep -cE '^(- \*\*|### )BREAKING —'
```

## 🔒 Every rule refused by a script

Publish this table in the stability doc. A rule with no "refused by" cell is a wish.

| Rule | Refused by | Code |
|---|---|---|
| one major per window | `bin/release --bump` and `bin/release --check` — both read the registry, so neither runs in the offline gate | `X_RELEASE_MAJOR_WINDOW` |
| no break on `main` while the window is closed | the changelog check, on the PR's base branch | `X_BREAKING_ON_MAIN` |
| a removal was deprecated first | the deprecation check, against the previous tag | `X_RELEASE_UNDEPRECATED_REMOVAL` |
| a bump branch is `chore/release-X.Y.Z`; `release/*` is only `release/<major>.x` | `bin/release --bump`; workflow filters pinned by a shape test | `X_RELEASE_BRANCH_NAME` |
| supported runtimes = what the gate and the matrix run | a test comparing the table to the matrix | `X_COMPAT_TABLE_DRIFT` |
| a maintenance publish never moves `latest` | the dist-tag script in the release workflow; the registry audit | `X_REGISTRY_LATEST_DRIFT` |

The bump refuses before any file moves; `--check` refuses again before a tag is cut and before any publish. A maintainer bot can judge *whether* a release is due — it can't cut a major the window refuses.

## 🚀 Publishing — CI only, no token

**Merge the release PR; CI tags, releases and publishes.** Nothing else publishes.

| Rule | Fails when |
|---|---|
| publish over **OIDC as a trusted publisher** — no long-lived registry token; provenance is attested automatically | a local `npm publish` ships tarballs with no provenance — the one such release stays visible in the registry forever |
| a registry token only for the **first** publish of a new package | a trusted publisher can't attach to a package that doesn't exist yet; any other use bypasses provenance |
| `id-token: write` on the `publish` job only, behind a `check` job with no environment | the job that runs `install` holds the publishing identity |
| the `check` job builds and packs; `publish` checks each tarball's sha256 and runs `npm publish <tarball> --ignore-scripts` — no checkout, no install, no build | a `prepublishOnly` script runs next to the publishing identity |
| first step: refuse any ref but `refs/tags/v*` | a dispatch off a branch publishes |
| the tag is annotated, cut by CI after the **whole** CI run on the release commit is green | reading one job's result: a tag with a red app gate published |
| the tag and every manifest agree **before** any publish (`bin/release --check X.Y.Z`) | 30 manifests all read `1.2.0` while the tag said `v1.10.1`; each publish died `EPUBLISHCONFLICT`, halfway through |
| the publish list is derived from the workspaces; an empty list refuses | a hand list misses the package added last month |
| a version already on the registry is skipped and logged | a partial publish can't resume |
| a partial publish is **resumed** by re-running the release workflow on the **same** tag: `gh workflow run release.yml --ref vX.Y.Z`; the dist-tag is resolved **per package** — `latest` never moves backward | the operator publishes the rest by hand, or moves the tag; a resumed `2.1.1` steals `latest` from `2.1.2` |
| an already-published version is skipped only when the registry's `dist.integrity` equals the tarball's | the registry holds different bytes and the run reports success |
| a pushed tag is never moved or deleted; a broken tag is **abandoned** and the next patch tagged | provenance attests one tag, two commits |
| one `release` concurrency group, `cancel-in-progress: false` — runs never overlap | a cancelled run leaves half the packages published; two overlapping runs race `latest` |
| a `v*` tag whose version the registry lacks is found by the daily audit and resumed as above | GitHub keeps one **pending** run per group: a third dispatch replaces the waiting one, silently |
| npm pinned exact (As of 2026-12: `11.5.2`; `11.6.x` broke provenance with `Cannot find module 'sigstore'`) | a floating npm breaks provenance on release day |
| every action pinned by commit SHA → [workflow security](../developer-experience/ai-first-cicd.md#workflow-security--ci-is-a-credential-store) | a moved tag runs someone else's code next to an irreversible publish |

```yaml
name: release
on:
  workflow_dispatch: {}   # dispatched by the tag job, with the v* tag as ref
permissions:
  contents: read
concurrency:
  group: release
  cancel-in-progress: false
jobs:
  check:
    runs-on: ubuntu-latest
    outputs:
      dist-tag: ${{ steps.tag.outputs.dist-tag }}
    steps:
      - name: refuse anything but a release tag
        run: |
          case "$GITHUB_REF" in
            refs/tags/v*) ;;
            *) echo "::error::publish runs from a vX.Y.Z tag only, not $GITHUB_REF"; exit 1 ;;
          esac
      - uses: actions/checkout@<sha>
        with: { persist-credentials: false }
      - run: bin/release --check "${GITHUB_REF_NAME#v}"
      - id: tag
        name: decide the dist-tag
        run: |
          set -euo pipefail
          tag="$(bin/dist-tag "${GITHUB_REF_NAME#v}")"
          [ -n "$tag" ] || { echo "::error::bin/dist-tag answered nothing"; exit 1; }
          echo "dist-tag=$tag" >> "$GITHUB_OUTPUT"
      - name: build and pack, in publish order
        run: |
          set -euo pipefail
          bin/build
          dirs="$(bin/list-workspaces --publishable)"
          [ -n "$dirs" ] || { echo "::error::no publishable workspaces"; exit 1; }
          mkdir dist-pack; i=0
          for dir in $dirs; do                 # one subdir per package: `@a/b` and `a-b` both pack to a-b-<v>.tgz
            i=$((i + 1)); mkdir "dist-pack/$i"
            file="$(cd "$dir" && npm pack --ignore-scripts --pack-destination "$GITHUB_WORKSPACE/dist-pack/$i" --json | jq -r '.[0].filename')"
            name="$(jq -r .name "$dir/package.json")"
            printf '%s\t%s\n' "$name" "$i/$file" >> dist-pack/order.tsv
          done
          (cd dist-pack && sha256sum -- */*.tgz > SHA256SUMS)
      - uses: actions/upload-artifact@<sha>
        with: { name: dist-pack, path: dist-pack/ }
  publish:
    needs: check
    runs-on: ubuntu-latest
    environment: npm-publish
    permissions:
      contents: read
      id-token: write
    env:
      DIST_TAG: ${{ needs.check.outputs.dist-tag }}
    steps:
      - uses: actions/download-artifact@<sha>
        with: { name: dist-pack, path: dist-pack }
      - uses: actions/setup-node@<sha>
        with: { node-version: 22, registry-url: https://registry.npmjs.org }
      - run: npm install -g npm@11.5.2 --ignore-scripts
      - name: publish verified tarballs, skipping what the registry already holds
        working-directory: dist-pack
        run: |
          set -euo pipefail
          sha256sum --check --strict SHA256SUMS
          VERSION="${GITHUB_REF_NAME#v}"
          while IFS=$'\t' read -r name file; do
            local_sri="sha512-$(openssl dgst -sha512 -binary "$file" | base64 -w0)"
            if remote_sri="$(npm view "$name@$VERSION" dist.integrity 2>/dev/null)" && [ -n "$remote_sri" ]; then
              [ "$remote_sri" = "$local_sri" ] || { echo "::error::$name@$VERSION on the registry differs from this tag's tarball"; exit 1; }
              echo "::notice::skipping $name@$VERSION - already published, integrity matches"
              continue
            fi
            tag="$DIST_TAG"           # resuming an older version never moves latest backward
            # only a verified 404 means "no latest yet"; any other lookup error aborts
            if ! cur="$(npm view "$name" dist-tags.latest 2>err.txt)"; then
              grep -q E404 err.txt || { echo "::error::cannot read $name dist-tags"; cat err.txt; exit 1; }
              cur=""
            fi
            if [ "$tag" = latest ] && [ -n "$cur" ] && [ "$(printf '%s\n' "$cur" "$VERSION" | sort -V | tail -1)" != "$VERSION" ]; then
              tag=backport
            fi
            npm publish "./$file" --ignore-scripts --access public --tag "$tag"
          done < order.tsv
```

## 🩺 After publishing — audit and due-check

| Job | Cadence | Does |
|---|---|---|
| registry audit | daily, read-only | per package: present? at the tree's version? attested? `latest` / `maint-*` where expected? Mismatch → **one** open issue, retitled and commented while it stays open, closed by the run that proves the registry agrees |
| trusted-publisher check | operator, by hand | verifies each package still has its trusted publisher attached — a detached one falls back to token auth on release day |
| release-due | weekly | classifies commits since the last `v*` tag as **shipping** (changes a file a published package packs) or **inert** (image pins, tests, CI). Emits a count; an agent judges, and never a major on its own |

- **Checks that need credentials or the network never gate.** The gate is the shippability contract and runs offline on free runners; a registry lookup makes green depend on a network the runner doesn't control, and a 2FA/OTP check would bring back the standing credential OIDC removed. They run on a schedule or by an operator.
- A due-check that says "no": four commits since the last tag, three image-digest bumps and one test deadline, zero packed files changed → no release, no PR, tree untouched.

## 🔗 Related
- Changelog entries, fragments, `bin/bump` → [changelog.md](changelog.md)
- One path for code you deploy → [shipping-doctrine.md](shipping-doctrine.md)
- One-way doors, recorded → [decision-records.md](decision-records.md)
- CVE fast lane for dependencies → [../developer-experience/dependency-updates.md](../developer-experience/dependency-updates.md)
- CI as a credential store → [../developer-experience/ai-first-cicd.md](../developer-experience/ai-first-cicd.md#workflow-security--ci-is-a-credential-store)
