# Contributing

The most useful thing you can send is a correction with its source.

| You have | Do |
|---|---|
| a claim that is wrong or out of date | open an issue with the file, the line and a link to the source |
| a pattern that worked in production | open an issue first: what broke before, what you measured after |
| a small fix | send the pull request |

1. `bin/check` is the whole gate, and CI runs the same script. It needs git and bash 4.4 or newer (macOS: `brew install bash`).
2. A new doc needs a row in `README.md` and in its section's `README.md`; then run `bin/llms-txt`.
3. Writing rules: [`CLAUDE.md`](CLAUDE.md#writing-rules). One topic per file, the rule first, tables over paragraphs, a date on anything that can go stale.

An AI maintainer reviews every pull request. Whoever has merge rights, an agent or a person, merges it once `bin/check` and the review are green. The maintainer merges by itself only its own changes and dependency updates.

Not accepted: code to build, vendor pitches, client names, private hostnames, secrets.
