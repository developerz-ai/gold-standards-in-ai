# 🚪 The Front Door of a Public Repo

**A stranger decides in ten seconds, an agent in one fetch.** Say what it is, prove it, give one command. Everything else is a link.

From a survey of 13 public repos, `As of 2026-12`. Keeping numbers true → [../writing-for-agents/facts-as-commands.md](../writing-for-agents/facts-as-commands.md).

## 📖 README — the order

| # | Section | Answers |
|---|---|---|
| 1 | name + one sentence | what it is, for whom, what you get |
| 2 | badges, five at most | alive? which version? may I use it? |
| 3 | link row: demo · docs · changelog · `llms.txt` | where do I go |
| 4 | **proof**: a real screenshot, GIF or transcript, with a line on how it was made | does it do what it says |
| 5 | status, dated | how mature, what is missing |
| 6 | try it: one copy-paste, how long it takes, what you see after | does it work for me |
| 7 | for your agent: a block to paste | can my agent use it alone |
| 8 | one real example | what does using it look like |
| 9 | claims, each with the command that checks it | why believe you |
| 10 | when **not** to use it | is it for me |
| 11 | who maintains it, how to report, licence | will anyone answer |

- Proof before install: people install what they have seen work.
- Past ~300 lines it is a manual. Move the rest to `docs/`; three of the 13 ran 500–1,000 lines.
- Print the unflattering number too. "Not faster than X at Y" buys belief in the rest.

### 🤖 The paste block

Names the install command, the file to read, the loop, a stop condition, and **one line to change**:

```text
Use <package> to <outcome>. Install it with `bun add <package>` (Bun 1.5 or newer).
Read node_modules/<package>/<SKILL or llms.txt> and follow its loop.
Run `<check command>` after each change and fix every finding.
Stop when it is green twice in a row.
The task: <one concrete example the reader replaces>.
```

## 🏷️ Badges — each one answers a question

| Badge | Markdown |
|---|---|
| CI on `main` | `[![CI](https://github.com/OWNER/REPO/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/OWNER/REPO/actions/workflows/ci.yml)` |
| npm | `[![npm](https://img.shields.io/npm/v/@SCOPE/PKG)](https://www.npmjs.com/package/@SCOPE/PKG)` |
| gem | `[![gem](https://img.shields.io/gem/v/GEM)](https://rubygems.org/gems/GEM)` |
| binaries, images | `[![release](https://img.shields.io/github/v/release/OWNER/REPO?sort=semver)](https://github.com/OWNER/REPO/releases/latest)` |
| licence | `[![license](https://img.shields.io/github/license/OWNER/REPO)](LICENSE)` |
| maintainer | `[![maintained by developerz.ai](https://img.shields.io/badge/maintained%20by-developerz.ai-6f42c1)](#ai-maintained)` |

| Skip | Because |
|---|---|
| stack logos | they answer nothing; a floor such as `node ≥ 22` does |
| stars under a few hundred, star-history charts | they argue against you |
| bundle size from a third party | it returned HTTP 200 with the text "rate limited": check the SVG's `<title>`, not the status |
| a hard-coded count or coverage | true on the day you typed it; keep it only when a test pins it |
| a static provenance badge nothing audits | it stays green after provenance stops |

## 🔎 GitHub settings — half of being found

| Field | Rule |
|---|---|
| description | category or outcome first, then the difference, then the limit. No emoji, no stack list |
| topics | 20 at most, 50 characters each. Mix category, ecosystem, audience, what it replaces (`sidekiq-alternative`) |
| homepage | the demo or docs site; never blank, never the README again |
| social preview | 1280×640 PNG under 1 MB, set by hand in Settings: committing the file does nothing. The web OG image is [a different size](../frontend-craft/seo.md#open-graph--twitter-social-cards) |
| releases | the body says what changed for a user, from the [changelog](changelog.md); not a list of image digests |

```bash
gh repo edit OWNER/REPO --description "…" --homepage "https://…" --add-topic mcp,ai-agents
```

## 🤖 `llms.txt`

One link map for an agent with no clone: `# Name`, a one-paragraph summary, then `## Section` lists of `- [title](absolute URL): hook`.

- **Generate it and let the gate refuse drift.** One hand-written copy listed 10 of 22 tools.
- Serve it from the docs site root as well; two of the surveyed sites returned `404`.
- Ship it inside the package, so it matches the installed version.

## 🧑‍🔧 AI-maintained — say so

State who answers issues, what gets declined ([`non_goals`](dz-contract.md#the-policy-file)), how fast, and how to reach a person. Hidden automation costs trust once found.

| File | Holds |
|---|---|
| `CONTRIBUTING.md` | the one gate command, how to get a PR merged |
| `SECURITY.md` | a private channel, supported versions |
| `.github/ISSUE_TEMPLATE/*.yml` | version, steps, expected, actual; parse it in a test, because GitHub drops a broken form silently |

## 🧯 What was wrong in the wild

| Found | Guard |
|---|---|
| "currently 0.7.0" while the registry served 0.6.0 | no version in prose; the badge says it |
| "build from source until the badge shows a version", months after it did | grep the README when a release lands |
| the description said "never asks", the README said it asks once | description and first paragraph reviewed together |
| a tool that grants root by default said so 80 lines below `curl \| sudo bash` | the risk sits above the install line |
| a preview image committed and announced, never set | `gh repo view --json usesCustomOpenGraphImage` |

---

**Related:** [project-from-zero.md](project-from-zero.md) · [release-stability.md](release-stability.md) · [../frontend-craft/ux-copy.md](../frontend-craft/ux-copy.md) — headline wording
