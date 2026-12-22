# 💳 Payments — hosted checkout, webhooks, one entitlement

> Send the buyer to the provider's page. Believe the provider's API, never the browser. Every webhook means "read this customer again"; one function turns what you read into one local entitlement.

As of 2026-12. Stripe is the worked example. Distilled from the billing code of four products; provider limits and fees come from the providers' own pages.

## 📏 The rules

| Rule | Instead of |
|---|---|
| **Hosted checkout first** — the provider's page takes the card | your own card form, which puts card data in your scope |
| Only state read from the provider's API grants access | granting on the success redirect, or from the event body |
| Webhook: verify the raw body → store the event id → answer `200` → work in a job | parsing first, or working inside the request |
| **One** function writes the entitlement; features read only the entitlement | `if (status === "active")` in every feature |
| Every `POST` out carries an idempotency key built from a saved row | a random key per HTTP attempt |
| Compare with the provider every day | trusting that every webhook arrived |

```text
buy → save an attempt row → create the checkout session (key = attempt id) → redirect
webhook → verify raw body → [ store event id + enqueue ] one transaction → 200
job, one at a time per customer → read the customer's subscriptions → map → write the entitlement
return page → shows OUR entitlement: "confirming…" until it changes
every 15 min → receive events the webhook missed        daily → compare every customer
```

## 🏪 Direct, or a merchant of record

A merchant of record (MoR) is the seller on the receipt. You sell to them; they sell to the buyer. **Decide before the first sale** — moving live subscriptions later is a project.

| | Direct (Stripe) | Merchant of record |
|---|---|---|
| Sales tax, VAT, GST | you register, collect and file | they collect and file |
| Refunds, disputes, fraud | yours | mostly theirs; they may refund without asking you |
| Cost | processing fee + tax tool + accountant | a higher fee per sale |
| Choose when | physical goods, services, marketplaces, contracts in your name, sales mostly in one country | a digital product, buyers in many countries, nobody on the team to file tax |

| MoR | As of 2026-12 |
|---|---|
| Paddle, Polar | 5% + 50¢ per sale; Polar charges less per sale on its paid plans |
| Stripe Managed Payments | 3.5% on top of normal processing. Digital products only, sold through Checkout, Payment Links or Billing; no Connect platforms |
| Lemon Squeezy | closed to new sign-ups, shuts down 2027-03-31 — do not start there |

An MoR replaces the tax work, not the code: webhook, entitlement and reconciliation below still apply. Tax choice → ask an accountant, not an agent.

## 🛒 Checkout

| Rule | Why |
|---|---|
| Save the attempt before calling the provider; send its id as `client_reference_id`, the account id in the subscription's `metadata` | a crash leaves a row to retry with; every object names its owner |
| The browser sends a plan name, never a price id or an amount | both can be edited |
| One open attempt per account: a new one expires the older session. A live subscription → plan change, not checkout | two open tabs buy two subscriptions |
| The return page never grants. It may enqueue the same apply job with a fresh `rev`, once the session's `client_reference_id` is this account's attempt | the buyer may never land there, and a URL is not proof |
| `checkout.session.completed` is not "paid": check `payment_status`, handle `checkout.session.async_payment_succeeded` and `_failed` | bank debits settle days later |
| Card change, invoices, cancel → the provider's customer portal | less code, no card data |

## 🪝 The webhook

```ts
app.post("/webhooks/stripe", async (c) => {
  const raw = await c.req.text();                              // the exact body, before any JSON parse
  const event = await stripe.webhooks
    .constructEventAsync(raw, c.req.header("stripe-signature") ?? "", env.STRIPE_WEBHOOK_SECRET)
    .catch(() => { throw new AppError("validation_failed", "stripe-signature does not verify"); });   // 400
  await db.transaction(async (tx) => {
    const outcome = event.livemode !== env.STRIPE_LIVE ? "refused"
      : HANDLED_TYPES.has(event.type) ? "received" : "ignored";
    const [fresh] = await tx.insert(billingEvent)                // rev: default nextval('billing_rev')
      .values({ id: event.id, type: event.type, objectId: objectId(event), outcome })
      .onConflictDoNothing({ target: billingEvent.id }).returning({ rev: billingEvent.rev });
    if (fresh && outcome === "received")
      await outbox.enqueue(tx, "route-billing-event", { eventId: event.id, rev: fresh.rev });
  });
  return c.body(null, 200);                                    // committed first, answered second
});
```

| Case | Do |
|---|---|
| Signature | use the library: it signs `<t>.<raw body>`, compares in constant time, refuses a stamp older than 5 min. `JSON.stringify(JSON.parse(raw))` fails |
| Secret roll | the old secret can stay valid up to 7 days; accept a list of secrets while you deploy |
| Route | outside session and CSRF middleware; cap the body (1 MiB) before hashing. Answer fast: Stripe holds the buyer's redirect up to 10 s for `checkout.session.completed` |
| `livemode` is not this environment's | the row says `refused`, no job, alert on it, `200` — a retry cannot fix it |
| Duplicate id, or a type you do not handle | `200`, nothing enqueued. One list of types creates the endpoint **and** routes the events |
| Your database is down | `5xx`. Stripe retries up to 3 days live, 3 times in a sandbox |
| What to keep | ids, type, outcome (`received` → `applied`, `ignored`, `refused` + code). Not the body: it holds billing details |

**A `200` ends the provider's retries.** One product answered `200` after only pushing to a queue; a worker outage of about 75 s lost the event for good while the dashboard said "delivered". The row and the job commit together → [transactional outbox](../system-design/outbox-and-delivery.md#-transactional-outbox--the-commit-is-the-enqueue).

## 🔀 Out of order: fetch, do not apply

Stripe does not promise order, and `created` counts whole seconds. Never sort or dedupe by it: one product did, and two events in the same second applied in arrival order.

```ts
// job "apply-billing", key `apply:${customerId}:${eventId}`; rev = the event row's nextval('billing_rev')
concurrency: { key: ({ customerId }) => customerId, limit: 1 },     // take the slot, then read
async run({ input: { customerId, rev, disputeId } }) {
  if (disputeId) await disputes.refresh(customerId, disputeId);     // read this one again, save it on our row
  else if (await entitlements.readRev(customerId) > rev) return;    // a later read already saw this event
  const readRev = await nextBillingRev();                           // the database counts, no worker clock
  const subs = await listSubscriptions(customerId);                 // status "all", every page
  const next = entitlementFrom(subs, await disputes.saved(customerId));   // our rows, no call
  await entitlements.replace(customerId, next, readRev);            // … WHERE read_rev < $readRev
},
```

| Rule | Why |
|---|---|
| Read **after** taking the customer's slot; an older read never overwrites a newer one | two workers, one stale read |
| Order reads by a database sequence, never by `new Date()` | a worker with a slow clock has its fresh read thrown away |
| An event that arrived before the last read began ends without a call | 40 events that land during one read cost one more read, not 40 |
| A dispute event is never skipped, and it is the only one that reads a dispute | no other read sees a dispute we have not saved yet; a plan change does not pay for old disputes |
| A failed page fails the run | half a list reads as "no subscription" and downgrades a payer |
| An event with no customer (a dispute names a charge) → fetch the charge, then enqueue the same job with its `disputeId` | one path that grants, and it sees a lost dispute on a live subscription |

## 🔑 One entitlement

One row per account: `plan, seats, access, grace_until, cancel_at, disputed_at, source_ref, read_rev`.

```ts
export const ACCESS = {
  trialing: "active", active: "active",
  past_due: "grace",                                           // full access until grace_until
  unpaid: "ended", canceled: "ended", paused: "ended",
  incomplete: "none", incomplete_expired: "none",              // never paid
} as const satisfies Record<Stripe.Subscription.Status, Access>;   // a new status fails the build
```

| Case | Do |
|---|---|
| Unknown price on a live subscription | refuse and alert; never read it as free |
| First invoice not paid yet (a bank debit in flight) | no access, whatever the status says |
| Two live subscriptions | keep the one that owns the plan, alert, refund by hand; never add them up |
| Cancel at period end | still `active` until the date; after it, limit features and keep the data |
| Period end | on the subscription **item** since API version `2025-03-31`; pin one version in the client and the endpoint |

## 🔁 Calls out

Key = effect + saved row id + attempt number: `checkout.create:<attemptId>:1`. Inbound keys and retry rules → [api-contracts.md](api-contracts.md#-idempotency-key-on-writes).

| Rule | Why |
|---|---|
| Retry = same key, same body, built from the row, `expires_at` included. A new decision = a new row = a new key | same key + other body is an error |
| After a `500`, read the provider before trying a new key | Stripe v1 replays the first answer, `500` included, for at least 24 h |
| A refund that timed out is unknown, not failed: same key again, **for 23 h at most**. After that, list the payment's refunds and look for your row id in `metadata`: there → record it; not there → a person decides | Stripe drops keys after 24 h, and a dropped key refunds a second time → [record, then act](../system-design/outbox-and-delivery.md#-steps-you-cannot-repeat--record-then-act) |
| Restricted keys; the key that can refund lives in the worker only | a leaked web key moves no money out |

## 🔄 Failed payments, refunds, disputes

| Event | Do |
|---|---|
| Renewal fails (`past_due`) | keep access for a fixed grace, mail on set days (one product: days 0, 3, 7, 13), then end access yourself, whatever the provider still says. Re-read the invoice before each mail: never chase someone who just paid |
| `invoice.payment_action_required` | mail the hosted invoice link; the bank wants the buyer |
| `invoice.finalization_failed` | alert: the subscription stays active and nobody is charged |
| Your own bad request (`4xx`) | alert staff; it is not the customer's failed payment |
| Downgrade | at period end, in its own column. Overwriting the paid plan today breaks the next proration |
| Refund | its own row and status; done only when the provider says so — it can fail up to 30 days later (`refund.failed`). Does not end the subscription: cancel in the same flow. Fees are not returned |
| Dispute | amount and fee leave your balance at once. Page a human with the deadline (usually 7–21 days), stop new purchases, do not also refund. Lost → end the plan; won → clear the mark |

## 🏷️ Prices and environments

```ts
export const PLANS = { pro: { minor: 2900n, currency: "EUR" }, team: { minor: 9900n, currency: "EUR" } } as const;
// provider id → plan, per environment. Retired ids stay: old subscribers hold them.
export const PRICES = {
  sandbox: { price_sandbox_pro: "pro", price_sandbox_team: "team" },
  live: { price_live_pro_2025: "pro", price_live_pro: "pro", price_live_team: "team" },
} as const satisfies Record<string, Record<string, keyof typeof PLANS>>;
```

- **Boot refuses** a key whose mode is not the declared one, a blank id, or an amount that differs from the provider's. A blank price variable once reached the buyer as a `500`.
- Amounts are integer minor units with a currency; credits and balances are ledger entries → [money-and-ledgers.md](../system-design/money-and-ledgers.md#-representation).
- A price's amount cannot change: create a new price, move the `lookup_key` with `transfer_lookup_key`, keep the old id in the map.
- A script with `plan`, `apply` and `verify` creates products, prices and the endpoint in every environment.

## 🧪 Test it

```bash
# prints the local signing secret; since CLI 1.51 --forward-to needs --events <types>, --all-snapshot or --all-thin (2026-12)
stripe listen --all-snapshot --forward-to localhost:3000/webhooks/stripe
stripe trigger customer.subscription.updated
```

| Layer | What |
|---|---|
| Merge gate | a fake provider at the seam, signed fixtures, no network → [testing.md](testing.md#-fake-the-outside-run-the-inside-for-real) |
| Nightly, sandbox | **test clocks**: renewals in minutes. 3 customers per clock, 3 subscriptions each, 2 billing intervals per step, deleted after 30 days, left out of list calls. CI holds a sandbox key, readable from `main` only |

Must pass: tampered body → `400` · the same event three times at once → one job · **events replayed in reverse → same entitlement** · 40 subscription events for one customer, all in before the first read ends → at most 2 reads · a dispute event after a newer read → still applied · wrong `livemode` → `refused`, no job · endpoint off for a whole renewal → reconciliation restores it · card fails, then recovers · card never recovers · refund fails late · dispute lost.

## 🌙 Reconcile

| Pass | Reads | Does |
|---|---|---|
| Every 15 min | the provider's event list from the last finished window, minus 1 h | receives missing ids through the same code; retries rows stuck in `received`. Stripe keeps events 30 days |
| Daily, state | every customer you made, every subscription **and** every open dispute; the endpoint's status, API version and event list | a difference → log each field, enqueue `apply-billing` with `drift:<date>` as the event id and a fresh `rev`. Per dispute that differs, open here **or** there: its own job, `drift:<date>:<disputeId>`, with the `disputeId` |
| Daily, money | charges, fees, refunds, payouts against the ledger | reports only → [matching](../system-design/reconciliation-and-ingestion.md#-matching-block--score--solve) |

The entitlement is a copy, so reading it again is safe. The ledger is a record: [detect, never repair](../system-design/money-and-ledgers.md#-nightly-invariant-catalog--detect-never-repair).

**Alert on:** a difference that survives a day · a refused event · an unknown price · two live subscriptions · endpoint disabled or changed · an event `received` for over 15 min · a dispute · no events at all while checkouts are created.

---

**Related:** [sending-email.md](sending-email.md) — receipts and failed-payment mail · [api-contracts.md](api-contracts.md) · [app-security.md](app-security.md) · [testing.md](testing.md) · [../system-design/money-and-ledgers.md](../system-design/money-and-ledgers.md) · [../system-design/outbox-and-delivery.md](../system-design/outbox-and-delivery.md) · [../system-design/reconciliation-and-ingestion.md](../system-design/reconciliation-and-ingestion.md) · [../infrastructure/secrets.md](../infrastructure/secrets.md)
