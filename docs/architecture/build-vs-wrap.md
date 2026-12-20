# 🧩 Build vs wrap — own the integration, wrap the protocol

> Own the layer that joins your transactions, context and error contract. Wrap the wire protocol with the library everyone already uses. A dependency lives behind one port, in one file, with one ledger row. As of 2026-12.

## 📏 The rule

| Layer | What it is | Verdict |
|---|---|---|
| **Integration** | code that joins a capability to your machinery — the transaction, the request context, the error contract, the observer/metrics seam, the outbox | **own it, always** — this is where "one way to do each thing" lives |
| **Protocol** | a wire format or delivery mechanic — framing, retry backoff, reconnect/heartbeat state machines, cluster topology, TLS upgrade | **wrap the dominant, maintained library** — re-deriving it is where your own bugs come from |
| **Runtime** | Postgres, Redis, S3, HTTP server, bundler, test runner — when the runtime ships it natively | **use the native** — no package at all (`Bun.SQL`, `Bun.redis`, `Bun.s3`, `Bun.serve`) |

One sentence: **protocol with no integration → wrap; integration with almost no protocol → build.**

## 🧠 The agent criterion

| Own it when | Wrap it when |
|---|---|
| the code must join the transaction / context / error machinery | a dominant library embodies years of production hardening on the wire |
| the runtime's native already **is** the implementation | no native exists and the library is the ecosystem default |
| the surface is your vocabulary — the API a caller writes against | the dependency sits at the driver/transport seam only, never in caller vocabulary |
| agents would have to learn your version from this repo alone **and** nothing better exists | **agents know the dominant library from training data — and can never know your reimplementation** |

The last row decides ties. A reimplementation is a private dialect: every session re-learns it from source, and every session's guess defaults to the library it already knows.

## 🔍 Verdicts that teach

From one agent-built framework (2026-08 → 2026-11). The criterion is real because it produced opposite answers:

| Capability | Verdict | Deciding fact |
|---|---|---|
| NATS client | **WRAP** | 1,019 LOC of hand-rolled framing, PING/PONG, TLS upgrade, reconnect — **zero integration benefit**, the transport seam already isolated it. Deleted with its tests and a 431-line wire-level fake |
| Postgres job queue | **BUILD** | must enqueue inside the caller's Postgres transaction (outbox); a Redis-backed queue cannot join it → [postgres-job-queue.md](../system-design/postgres-job-queue.md), [outbox-and-delivery.md](../system-design/outbox-and-delivery.md) |
| LLM agent/tool loop | **BUILD, permanently** | it *is* caller vocabulary. Wrapping puts two tool APIs, two schema libraries and two authz stories side by side in one file |
| LLM provider HTTP layer | **BUILD for now, named revisit** | a real seam — but the port carries a pre-flight cost estimate and a refusal category the library lacks; revisit only via an adapter behind the existing port with parity tests green |
| SAML signature verification | **BUILD** | candidate libraries carry a long CVE history on exactly this surface (signature wrapping, comment injection); the needed subset is small and everything outside it is refused, not parsed |
| Animation engine | **BUILD** | the library is 26.95 kB gzip, past a 20,480 B per-island budget — a byte budget is a valid verdict |
| SMTP | **BUILD** | candidates are runtime-mismatched and the client is small; revisit if a native client appears |

**Wrap takes the wire, not the semantics.** After the NATS wrap the library's own KV abstraction was still declined — it could not express per-message TTL or a batch direct get, which presence is built on. Those stayed ours, retyped onto the port.

## ⚖️ BUILD is an obligation

Choosing BUILD declines years of someone else's bug fixes. Pay for it:

| Obligation | Proof |
|---|---|
| hardened as far as the declined library | **tests that would catch the library's known bug list** — leaked shutdown hook per `start()`, `stop()` racing a live tick, a timed-out job left running after its lease is released, a swallowed heartbeat failure, a tick with no re-entrancy guard |
| correct against the outside world, not itself | **known-answer tests against a real third-party implementation** — a bug symmetric between your encoder and your decoder must not be able to pass |
| survives the failure the library survives | a kill/restart soak in the live gate: no double execution, no orphan |
| a written revisit condition | "revisit if a runtime-native X appears" on the verdict, so the argument is never had twice |

A BUILD with none of these is not a decision — it is an unreviewed fork of a library you never read.

## 🔌 One port, one file, one row

```text
transport.ts        the seam callers already use — UNCHANGED by the wrap
bus-client.ts       the port: only the methods you use (publish, subscribe, request, close)
bus-lib-client.ts   the adapter — the ONLY file in the repo that imports the library
bus-fake.ts         in-memory fake of the port: server semantics, not wire bytes
```

| Rule | Fails when |
|---|---|
| exactly one file imports the library; a test scans the package and fails on a second | a convenience import lands in a handler |
| the port is narrower than the library — only what you call | the port re-exports the library's types |
| the test seam moves up one level: inject the client, not a byte stream | the fake re-implements the wire format |
| policy you own is handed **to** the library, not dropped — e.g. your reconnect jitter becomes its `reconnectDelayHandler` | the wrap quietly loses a thundering-herd fix → [realtime-fanout.md](../system-design/realtime-fanout.md#-deploys-without-a-thundering-herd) |
| things the library cannot parse stay yours (URL userinfo the client ignores) | credentials silently vanish |

## 📒 The dependency ledger

One table, in one doc, for every dependency admitted at a seam:

| Library | Version | Seam | Why | Pinned since |
|---|---|---|---|---|
| `nats` | `2.29.3`, exact — no caret | the bus port; imported by `bus-lib-client.ts` only | wire protocol, framing, PING/PONG, TLS upgrade, reconnect — 1,019 LOC deleted for it | 2026-08-14 |

| Rule | Why |
|---|---|
| exact pin, no `^` / `~` | a seam dependency changes only by a reviewed PR → [dependency-updates.md](../developer-experience/dependency-updates.md) |
| record transitive packages and native addons at admission | "two transitive packages, no native addon" is a property you can lose silently |
| package `CLAUDE.md` states its import boundary and **links** the ledger | the argument lives once; the changelog names the version, nothing more |
| **a verdict is not a dependency** — the row lands in the PR that lands the code | a won argument with no code reads as an adopted library |
| approved-not-landed verdicts sit in a separate table with their gate | the ledger stays a list of what ships |

## 🚫 What an agent gets wrong

| Wrong | Right |
|---|---|
| hand-rolls a reconnect loop "to avoid a dependency" | wrap the dominant client behind a port |
| adds a library whose types appear in caller code | library at the transport seam only; callers write your vocabulary |
| adds a package for Postgres / Redis / S3 on a runtime that ships them | the native |
| "BUILD — it's small" with no tests against a real counterpart | known-answer tests against an external implementation |
| `^2.29.3` | `2.29.3` + a ledger row |
| writes the ledger row when the argument is won | writes it in the PR that lands the import |
| second file imports the library for a helper | add the method to the port |

---

Related: [abstractions & growth](abstractions-and-growth.md) · [monorepo](monorepo.md) · [tech stack](tech-stack.md) · [toolbox](../system-design/toolbox.md) · [dependency updates](../developer-experience/dependency-updates.md) · [shipping doctrine](../workflow/shipping-doctrine.md)
