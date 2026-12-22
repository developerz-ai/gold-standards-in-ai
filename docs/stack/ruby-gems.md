# 💎 Ruby Gems — pure Ruby and C extensions

**Test the packed gem, not the checkout.** The checkout has every file; the user gets only what `spec.files` lists.

From four published gems, two with C code, `As of 2026-12`. What semver covers and when to break it → [../workflow/release-stability.md](../workflow/release-stability.md).

## 🚀 Release — the version file is the trigger, the tag is an output

```
bump version.rb on main → CI green → build → gem push (OIDC) → tag + GitHub Release → smoke
```

| Rule | Because |
|---|---|
| the workflow cuts the tag, never a person or a bot | tags pushed without a version bump turned one release lane red six times |
| only the publish job has `id-token: write`, and it runs no third-party code | everything in that job can publish as you |
| no dependency cache in a publishing workflow | a PR job can poison what the trusted job restores |
| "is the gem live" and "is the tag and Release there" are two answers | a run that died halfway resumes; RubyGems refuses the same version twice |
| a registry probe that is neither `200` nor `404` stops the run | a `503` read as "absent" publishes blind |

npm packages here tag first → [release-stability](../workflow/release-stability.md#-publishing--ci-only-no-token). Either order is safe when the registry's own record, not the tag, answers "did it ship".

## 📦 Prove the package

```bash
d="$(cd "$(mktemp -d)" && pwd -P)"
gem build mygem.gemspec -o "$d/mygem.gem"
cd "$d"                                           # outside the checkout; both variables, or your own gems are found
env -u BUNDLE_GEMFILE -u RUBYOPT -u RUBYLIB GEM_HOME="$d" GEM_PATH="$d" sh -c '
  gem install --no-document ./mygem.gem &&
  ruby -e "require %q(mygem)
    from = \$LOADED_FEATURES.grep(%r{/mygem\.rb\z}).first
    abort %q(loaded from ) + from unless from.start_with?(ENV.fetch(%q(GEM_HOME)))
    puts Mygem::VERSION"'
```

| Check | Catches |
|---|---|
| install with `GEM_HOME` **and** `GEM_PATH` set to one empty directory, `BUNDLE_*`, `RUBYOPT` and `RUBYLIB` cleared | a dependency you have and the user does not |
| fail when code loads from outside that `GEM_HOME` | the test passing on the checkout |
| list non-Ruby runtime files in `spec.files` (`.lua`, `.erb`, compiled assets) | a gem that installs, then raises on first use |
| refuse forbidden files (specs, `.env`, dumps) | a leak, a 40 MB gem |
| after publishing: install into a fresh Rails app and do one real thing | the registry copy differing from what CI tested |

## 🧾 Dependencies and versions

- Declare gems that left Ruby's default set (`base64`, `logger`, `fiddle`). Rails pulls some of them in; a plain script gets `LoadError`.
- Cap at the next **untested** major: `">= 7.1", "< 9"`.
- RuboCop's `TargetRubyVersion` checks syntax only. CI runs the suite on the oldest Ruby you claim.
- Ruby head and Rails edge: a monthly canary that never blocks a PR.

## 🚂 Railties

| Rule | Because |
|---|---|
| a Railtie that starts threads or processes has a written boot policy | consoles, rake tasks, the test env and asset builds must not start it |
| refuse to start under a preforking server unless the user opts in | N workers start N copies |
| close sockets before fork, reopen in the child | two processes read one connection's bytes |
| boot lines log at `DEBUG` | the default logger is stdout: `rails runner` output that someone parses gets your banner |

## ⚙️ C extensions

| Rule | Breaks when skipped |
|---|---|
| baseline CPU by default; `-march=native` only behind an env var | a gem compiled in a Docker build dies with `SIGILL` on another host |
| vendor the C source, pinned by SHA-256; prove it with an install under `unshare -rn` | installs fail behind a firewall |
| precompiled gems, each smoked on a real runner per platform and Ruby version | the `aarch64` build nobody ran |
| no Ruby exception unwinds through a C library: `rb_protect`, then re-raise after the library returns | leaked state, or a crash far away |
| mark and compact every stored `VALUE`; never call Ruby from a free function | use-after-free, once per million calls |
| ASan with preloaded runtimes, `ASAN_OPTIONS=detect_leaks=0:use_sigaltstack=0` | Ruby's own allocations drown the report |

**Keep a pure-Ruby twin of every C fast path.** Same bytes out, one env var turns the extension off, the specs run in both modes. It is the fallback, the reference and the fuzz oracle.

**Compile before every spec run.** Specs after a C edit without `rake compile` load the old `.so` and pass. Make `compile` a prerequisite of the test task.

---

**Related:** [cpp23.md](cpp23.md) — sanitizers that are proven to fire · [../workflow/public-repo.md](../workflow/public-repo.md) — README, badges, release notes · [../architecture/build-vs-wrap.md](../architecture/build-vs-wrap.md)
