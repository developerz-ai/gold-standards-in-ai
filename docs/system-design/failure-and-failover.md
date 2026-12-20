# 🧯 Failure and Failover — classify by what fixes it

> Every failure gets one verdict: a clock fixes it, only a human fixes it, or nobody is to blame. The verdict decides the breaker, the retry, the status code and the words — never the error text.

## 📏 The rules

| Rule | Instead of |
|---|---|
| Classify every failure by **what fixes it** — clock, human, or nobody | one `failed` state retried on a timer |
| Classify from the **structured signal** (status + error code + body field) | regex over the error message |
| The **first terminal verdict wins**; a later, softer one never demotes it | last write wins under concurrency |
| A **verdict outranks a header** — headers are a reading, not a verdict | `ratelimit-remaining: 0` turning a dead balance into a countdown |
| Breaker state is **durable** — it survives restart and deploy | in-memory breaker the next deploy forgets |
| **Blameless** failures (provider overloaded, our own gate full) never strike | cooling a healthy resource because the provider was busy |
| Record **who cancelled** from the abort reason | every abort filed as "client cancelled" |
| An outage is **theirs only with independent evidence**; until then it is ours | "the provider is flaky" with no probe |
| Never retry once the **first byte** is on the wire | a retried stream that duplicates half an answer |
| The all-unavailable error **accounts for every rejected member** | "2 of 3 are rate limited" with the third unmentioned |

## 🧭 Three kinds of failure

| Kind | Examples | Breaker state | Recovery | Client hears |
|---|---|---|---|---|
| **A clock fixes it** | rate limit, quota window spent, transient 5xx, timeout | `cooling_down` | reset instant passes → **half-open probe** → `active` or next backoff step | `429` + `Retry-After` (earliest reset) |
| **Only a human fixes it** | balance zero, billing failed, credentials rejected, plan expired, account blocked | `exhausted` / `needs_reauth` / `disabled` | **never on a timer** — operator acts, then a manual re-check | `402` / `401`-class, names who acts and where |
| **Blameless** | provider overloaded (`529`, an `overloaded` tag inside a `429`), our own concurrency gate full | unchanged — **no strike, no cooldown** | retry another member now; re-ask the overloaded one after a short doubling wait | `503` + `Retry-After` if still overloaded |

- Two kinds of "running out" are never conflated: a **quota window** refills on a clock; a **prepaid balance** at zero does not. Same symptom ("stopped working"), opposite fix.
- Remove a human-fix member from **every** candidate set at once, and surface it loudly (a red banner, not a detail-page status) — it silently shrinks the pool while everything appears to work.
- Warn **before** it dies: where a balance is readable, flag at a low-balance threshold.

Incident, as of 2026-12: a provider's shared backend answered `429 … [overloaded] … retry shortly`. The router read every `429` as a rate limit, cooled both healthy accounts, spent their recovery probes and answered **199 requests with `429`** over ~90 minutes while no account was out of anything. Fix: `overloaded` is its own kind, matched on the provider's explicit backend tag, blameless, and the header reading on that response is carried `limited: false`.

## 🔌 The circuit breaker

| State | Meaning | Exit |
|---|---|---|
| `active` | eligible | — |
| `cooling_down` | excluded; a clock will fix it | reset passes → half-open |
| half-open | one request allowed through as the probe | success → `active`; failure → `cooling_down`, next backoff step |
| `exhausted` / `needs_reauth` / `disabled` | excluded; **terminal until a human acts** | operator fix + manual re-check; nothing on a timer lifts it |

| Backoff source | Use when | Rule |
|---|---|---|
| Provider-reported reset | the response states an instant | the truth — never jitter it; cap absurd values (e.g. 8 days) and relabel the cap `estimated` |
| Exponential backoff | nothing reported | grows per consecutive failure, **jittered**, capped; resets to the floor on first success |
| Configured floor | cooling with no known reset (hand-set row) | e.g. 30 s `Retry-After` — a 1 s floor is a retry-per-second storm |

- The breaker is a **pure function over an injected clock and an injected jitter fraction** — testable with no waiting, no randomness ([testing](../architecture/testing.md)).
- Without jitter, every member tripped in the same second returns in the same millisecond and re-stampedes what knocked it over.
- **A half-open home keeps its sessions**: when a sticky session's home is eligible again, the session's request *is* the probe; a failed probe fails over before any byte reaches the client.
- Persist state + reason + reset provenance per member; coalesce writes off the request path; hydrate on boot. A block only one replica remembers is a block the next deploy erases — and the operator's banner with it.

### Precedence

| Arrives | Then | Result |
|---|---|---|
| `402` balance dead + `ratelimit-remaining: 0` in the same response | classified verdict lands first, headers second | `exhausted`; header recorded, refused |
| concurrent `429` classifies after a `402` already marked `exhausted` | terminal state stands | still `exhausted` |
| header says reset in 6 min on a `cooling_down` member | reading may **extend** a cooldown | never shortens a verdict, never overwrites terminal |

### Reading reset values

| Shape | Read as | Trap |
|---|---|---|
| `Retry-After: 30` | seconds (digits, fraction tolerated) | `Number("0x10")` → 16 s; `Number("1e9")` → 31 years |
| `Retry-After: <HTTP-date>` | instant | anything else states **no** reset |
| `x-ratelimit-reset: 6m0s` | duration | — |
| bare number 1e9..1e11 | epoch **seconds** instant, labelled `estimated`, checked against the response `Date` | read as a duration, it parked an account until 2083 |
| bare number ≥ 1e11 | epoch milliseconds | — |

## 🏷️ Errors carry operational fields

Each stable error code ([api-contracts](../architecture/api-contracts.md)) carries what a caller **does** — not just a status.

| Field | Values | Answers |
|---|---|---|
| `advice` | `retry_later` · `retry_once` · `fix_credentials` · `customer_action` · `wait_for_fix` · `none` | what the caller should do next |
| `countsAsFailure` | bool | does it count toward auto-disable? only customer-caused failures do |
| `scarceResourceSpent` | `never` · `always` · `run` (read the run) | did it burn something limited — a login attempt, a payment send, a paid call |
| `scope` | `account` · `connection` · `run` | how wide the damage is — what to pause |
| `retryAfterSeconds` | number \| null | when to come back |
| `customer` | message key \| null | the words the end user sees; `null` = nothing to tell them |

```ts
type Advice = "retry_later" | "retry_once" | "fix_credentials" | "customer_action" | "wait_for_fix" | "none";

interface FailureHint {
  readonly advice: Advice;
  readonly countsAsFailure: boolean;
  readonly scarceResourceSpent: "never" | "always" | "run";
  readonly scope: "account" | "connection" | "run";
  readonly retryAfterSeconds: number | null;
  readonly customer: CustomerMessageKey | null;
}

const ourBug = hint("wait_for_fix", "ours", { scope: "run" });
const badCredentials = hint("fix_credentials", "credentials", { countsAsFailure: true, scarceResourceSpent: "always" });
```

- An unlisted code defaults to **our infrastructure**: `retry_later`, not counted — never blame the customer by default.
- **Generate the caller-facing table from the code** (`scripts/docs/<name>.ts` → `docs/<name>.md`, header `Generated … Do not edit.`). A hand-kept table drifts.
- A refusal is a **discriminated union** (`{ kind: "repo_disabled" }`), never a `null` that collapses three reasons.

## 🔍 Classify from the signal, never the text

| Wrong | Right |
|---|---|
| `if (/not mergeable/i.test(stderr)) → MergeConflict` | read the structured mergeability field; unknown → surface the tool's own words |
| `catch → ClientCancelledError` for every abort | classify `signal.reason` in **one** helper with a closed allowlist |
| match "limit" or "capacity" anywhere in the body | match the provider's explicit error tag, in the provider's driver |

Incident: a CLI's branch-protection refusal read `… is not mergeable: the base branch policy prohibits the merge`. The regex `/merge conflict|not mergeable/i` matched; the tool reported a merge conflict that did not exist and hid the real fix (an approval, a required check).

### Cancellation attribution

| Abort reason | Recorded as | Blames |
|---|---|---|
| `AbortError` / no reason / unknown | client cancelled | the caller — never the upstream |
| our shutdown error | router shutdown | us |
| our `TimeoutError` (deadline) | upstream timeout | the upstream |
| our routing error | router error | us |

- One helper maps reason → verdict; every cancel callback settles through it. A second copy of the allowlist is the regression.
- The fallback is **client cancelled** — a runtime-reaped vanished peer must not strike a healthy upstream's breaker.
- The defect it fixed: a one-branch test (`reason instanceof ShutdownError`) filed every other router-caused abort as the client's.

## 📡 Provider outage — theirs or ours

Rule: **nothing is excused without proof.** Numbers as of 2026-12. Until independent probes agree it is down, every failure counts against us — our SLO, our breaker, our bug queue.

| Stage | Enter when | What follows |
|---|---|---|
| **suspected** | within 30 min, ≥ 2 runs on ≥ 2 connections fail *before the provider answered*, over ≥ 2 distinct egress IPs; no success since | nothing excused; probes are asked |
| **probe** | every 2–5 min while suspected | plain credential-less GET of the page a real user loads, from ≥ 2 vantage points (2 own exits + 1 third-party exit in the provider's region); no body read, no redirect followed |
| **down** | ≥ 2 vantage points get 5xx / reset / timeout, none answers | failures before the provider answered are theirs: no breaker strike, no bug note, out of the success rate; callers refused fast with `503` + `reason` + retry slot |
| **cleared** | first run that reaches the provider, a probe that gets the page, or 30 min with no failure | back to normal accounting |

| Probe answer | Means |
|---|---|
| any status `< 500` — **`403` and `429` included** | the site answers users → the failure is **ours** |
| 5xx / reset / HTTP/2 error / timeout from ≥ 2 vantage points | down |
| proxy's own refusal, broken certificate | inconclusive — never down |

- A down window holds only ~10 min past its last `down` round — a probe that stopped proves nothing more.
- Inside a proven window, only a failure **before the provider answered** is theirs. A failure past it, or on credentials, stays ours.
- A scheduled caller still gets a trickle (a small share of slots) during the window — that is how recovery is noticed.

## 🔁 Auto-disable and re-enable

Rule: after **N customer-caused failures** (`countsAsFailure`), switch the scheduled work off; switch it back on with a backoff driven by a **lifetime** counter.

```text
wait_days = 2 ** clamp(auto_disable_count, 1, 6) + (row_id_hash % 3)
          → 2, 4, 8, 16, 32, then 64 days forever, + 0..2 day per-row spread
```

| Choice | Why |
|---|---|
| Lifetime `auto_disable_count`, not `consecutive_failures` | re-enable resets the consecutive counter — a backoff on it re-enables a broken row every run |
| Exponent floor 1 | another path disables without bumping the count; `0` must not buy a 1-day loop |
| Jitter **derived from row id**, not random per evaluation | a random roll lets a row through early on a lucky draw; a per-row constant spreads a cohort disabled the same day across 3 mornings |
| Per-run cap (e.g. 200 re-enables, ~+5% load) | a backlog of hundreds clears in nights, not one spike |
| Credential failures stay off | no clock fixes a wrong password — that is a human fix |
| Lower threshold for reputation-burning errors (e.g. 3 for anti-bot blocks) | each futile attempt spends IP reputation shared by every customer |

## 📌 Sticky placement — rendezvous hashing

Rule: place a session with **rendezvous (highest-random-weight) hashing**: score each candidate `hash(session_key ‖ member_id)`, take the highest.

```ts
function place(sessionKey: string, members: readonly string[]): string | undefined {
  let best: string | undefined;
  let bestScore = -1n;
  for (const m of members) {
    const score = hash64(`${sessionKey}\u0000${m}`); // stable, seeded hash — never Math.random
    if (score > bestScore) { bestScore = score; best = m; }
  }
  return best;
}
```

| Property | Consequence |
|---|---|
| Pure — no I/O, no locks | fine on the hot path; unit-tested with literals |
| Deterministic, restart-safe | nothing stored for placement; a restart re-derives the same member |
| Minimal disruption | adding a member moves only sessions that now score highest on it; removing one moves only its sessions |
| Self-healing | a filtered-out member's sessions land on the next scorer and return when it recovers |

- **Pin it with golden vectors**: assert `(session, members) → member` against hard-coded literals. A hash change reshuffles every unbound session onto a cold cache — a breaking change with a migration note, not a test to update casually.
- Filter first (cooling, exhausted, out of scope), hash the survivors.
- Session key: a client-supplied session header wins; else a fingerprint of the opening bytes; else a fresh per-request key.

## 🔀 Failover — stateless vs stateful

| | Stateless upstream (each request carries full history) | Stateful upstream (conversation lives behind a session id on one member) |
|---|---|---|
| Retry elsewhere | re-send the same request — **only if it is safe to apply twice** (below) | the other member cannot resume the id |
| Cost | a cold cache, one extra hop | prior turns, unless carried over or re-sent |
| Binding | recomputed; stickiness is a preference | **stored** — authoritative state, wins over any policy |
| On failover | transparent | **invalidate the binding** and **say so**: a response header such as `x-session-restart: <reason>` |

- Stateful placement: rendezvous decides where a **new** session lands; once bound, the stored binding is the truth.
- **Invalidate, never migrate** a session id to a member that did not create it.
- A stale session on the **same** member (`session not found`) is recovery in place — evict and replay once — not a failover.
- **No first byte ≠ not applied.** The connection can drop after the upstream committed. Re-send to another member only when the request is side-effect-free (a read, a completion that only bills), carries an idempotency key every member dedupes against one shared store, or the first attempt is proven not applied (an unstarted verdict: refused before the upstream was reached). Otherwise fail it, or reconcile first → [outbox-and-delivery](outbox-and-delivery.md), [api-contracts](../architecture/api-contracts.md).
- A re-sent call that only bills still bills twice — record both attempts against the usage ledger.
- **Never retry after the first byte** on either path. Failover happens only before anything reaches the client.
- Bound the walk: a max-attempt cap and a deadline ([backpressure-and-limits](backpressure-and-limits.md)).

## 🌐 Provider adapter extras

| Pattern | Rule |
|---|---|
| **Egress pinning** | a provider that allowlists source IPs is called only from labelled egress nodes; only those workers consume its queues; a spec pins which queues belong where |
| Deploy the pinned workers with `Recreate` | `replicas × threads` stays the ceiling on concurrent sends through a rollout (a rolling update briefly doubles it) |
| One egress region is a single point of failure | ask the provider to allowlist a second region's IPs before you need it |
| **Runtime AI fallback is a bug to promote away** | cost ladder: provider API < parse the page < AI pilot. A heal at runtime writes a note; a PR moves the fix into static code |

## ❌ What an agent gets wrong

| Wrong | Right |
|---|---|
| every `429` is a rate limit → cooldown | read the body tag; `overloaded` is blameless |
| balance-zero account retried on a timer | `exhausted`, out until a human acts |
| breaker state in a process-local `Map` | persisted, hydrated on boot |
| a later `429` demotes `exhausted` to `cooling_down` | first terminal verdict wins |
| `Retry-After` parsed with `Number()` | digits or HTTP-date, else no reset |
| fixed backoff, no jitter | exponential, capped, jittered from an injected fraction |
| `Math.random()` jitter for re-enable dates | jitter derived from the row id |
| "the provider is down" from our own failures alone | ≥ 2 independent credential-less probes agree |
| probe `403` read as down | any `< 500` means the site answers users |
| `hash(session) % members.length` | rendezvous hashing — modulo moves almost every session on resize |
| hash function swapped in a refactor | golden-vector test pins placement |
| silent failover of a stateful session | invalidate + response header |
| retry a stream that already sent bytes | fail it; retries only before the first byte |
| failover re-sends a payment because no byte came back | side effects re-sent only with a shared idempotency key or proof the first attempt was not applied |
| "all accounts unavailable" | count, label and name the fix for every rejected member; status follows the soonest-recoverable cause |

## 🔗 Related

| Doc | For |
|---|---|
| [backpressure-and-limits.md](backpressure-and-limits.md) | retry budgets, backoff, deadlines, bounded gates |
| [replicas-and-singletons.md](replicas-and-singletons.md) | breaker and quota state across replicas |
| [outbox-and-delivery.md](outbox-and-delivery.md) | poison pills, crash-proof jobs |
| [../architecture/api-contracts.md](../architecture/api-contracts.md#-client-retries) | the error registry and client retry rules |
| [../architecture/testing.md](../architecture/testing.md) | injected clocks for breaker tests |
| [../infrastructure/observability.md](../infrastructure/observability.md) | surfacing terminal states loudly |
