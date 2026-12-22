# ✉️ Sending Email — deliverable, once, never to a dead address

> Product mail leaves through a provider, from its own subdomain, out of the outbox, with a key. An address that bounced is not mailed again. A test reads the mail.

As of 2026-12. Transactional email from a product: sign-in links, receipts, alerts, invites. Distilled from the mail code of five products; receiver and provider limits come from their own pages.

## 📏 The rules

| Rule | Instead of |
|---|---|
| Product mail through a provider; staff mailboxes on your own server | sign-in links from an IP nobody knows |
| Its own sending subdomain, with SPF, DKIM and DMARC | sending from the domain your staff writes from |
| The mail is a job row in the business transaction, with an idempotency key | `await mailer.send()` inside the request |
| Check your suppression list in the worker, right before the send | relying on the provider's list alone |
| Every template declares a class; the class decides on unsubscribe | one footer for all mail |
| HTML **and** text, from one source | HTML only, or text scraped out of HTML |
| Accepted is not delivered: read the provider's events | reading `202` or `250` as "arrived" |

## 🏤 Provider or your own server

| | Provider (Postmark, Resend, SES, …) | Your own server |
|---|---|---|
| Use for | anything a user waits for | staff mailboxes, mail inside your own domain → [mail server](../infrastructure/servers-and-dns.md#mail--self-hosted) |
| Reputation | IPs receivers already know | starts at zero; one blocklist stops your sign-ups |
| You get | bounce and complaint events, a suppression list, logs | raw bounce messages to parse |
| Cost | per message; content passes through a third party | a host, a PTR record, key rotation, blocklist checks |

- **One port, driver picked from the environment.** Ask for production access weeks before launch: SES refused one product, which had to add a second provider; behind one port, switching is now one env variable.
- **No driver outside dev → refuse the send with a coded error.** An in-memory driver in production answers "accepted" for password resets that never leave.

## 🌐 DNS: a sending subdomain

```text
mail.example.com                  the From domain: no-reply@mail.example.com
<selector>._domainkey.mail        DKIM key, TXT or CNAME, value from the provider
bounce.mail.example.com           Return-Path, CNAME to the provider (this is where SPF is checked)
_dmarc.mail.example.com    TXT    v=DMARC1; p=none; rua=mailto:dmarc@example.com
```

Put them in the DNS script, not the console → [DNS as code](../infrastructure/servers-and-dns.md#dns--cloudns).

| Record | Rule |
|---|---|
| SPF | at most 10 DNS lookups, or it fails for every message. Counts for DMARC only when the Return-Path is under your domain |
| DKIM | 2048-bit. Rotate with a **second selector**: publish, switch, then remove the old. Replacing a key in place breaks signing until DNS catches up |
| DMARC | passes when SPF or DKIM passes **and** matches the From domain. `p=none` for a month with someone reading the reports → `quarantine` → `reject`. RFC 9989 (2026-05) removed `pct`: no percentage ramp |
| Subdomain | reputation is kept per domain: a bad campaign on `news.` does not stop resets on `mail.`. It can reach `p=reject` while the staff domain, whose people post to mailing lists, stays lower |

What receivers ask, as of 2026-12. It is DNS plus two headers: meet the bulk column from day one.

| Receiver | Everyone | Over 5,000 a day |
|---|---|---|
| Gmail | SPF or DKIM, TLS, reverse DNS, spam rate under 0.3% | SPF and DKIM and DMARC; one-click unsubscribe on marketing and subscribed mail |
| Yahoo | SPF or DKIM, spam rate under 0.3% | the same as Gmail; honour an unsubscribe within 2 days |
| Outlook.com | — | SPF, DKIM and DMARC, or junk and rejection |

## 📤 Send once

```ts
// request: the mail commits with the change it reports
await db.transaction(async (tx) => {
  const order = await orders.markPaid(tx, orderId);
  await outbox.enqueue(tx, "send-mail", { mail: "receipt", orderId: order.id });   // a pointer, not HTML
});

// worker: one key = one address and one body, saved before the first try.
// concurrency: { key: about, limit: 1 }, so no second run sits between the check and the send
const about = `receipt:${orderId}`;                                    // a resend asked for by a person has its own
if (await mailSends.wasSent(about)) return { outcome: "sent" };        // a replay, whatever the address is now
const order = await orders.get(orderId);
const to = await recipientOf(order);                                   // now, on every try: it may have changed
if (await suppressions.blocks(to, receipt.class)) return { outcome: "suppressed" };
const key = `${about}:${sha256(to).slice(0, 16)}`;                     // not sent yet, new address: a new mail
const mail = await mailSends.getOrCreate(key, () => ({ to, ...render(receipt, order) }));   // unique (key)
if (mail.sentAt) return { outcome: "sent" };                           // a lapsed lease: another run got here first
await mailer.send(mail, { idempotencyKey: key });
await mailSends.markSent(key);                                         // one update: set sent_at, drop the body
```

Why the row and the relay → [transactional outbox](../system-design/outbox-and-delivery.md#-transactional-outbox--the-commit-is-the-enqueue).

| Rule | Why |
|---|---|
| Key = template name + the thing it is about + a hash of the address. No time, no random | with `signup:42` alone, the welcome mail and the verify mail are one mail |
| Same key → same address and same bytes, from the saved row. Mail that carries a live token is the exception: never saved, [a new key per try](customer-accounts.md#-mailed-tokens) | Resend answers `409` to a reused key with another body. It also forgets keys after 24 h: stop retrying before that, and delete bodies that were never sent |
| Postmark, SES and SMTP document no idempotency key | a retry after a timeout can send twice, and so can two runs when a lease lapses: the one-at-a-time limit holds only as long as the lease. Fine for a digest; for a legal notice, [record, then act](../system-design/outbox-and-delivery.md#-steps-you-cannot-repeat--record-then-act) |
| Retry `429`, `5xx` and timeouts. Bad address, inactive recipient, bad credential → stop | the fifth try fails the same way |
| Reminders re-read the state before sending | "your payment failed", mailed to someone who just paid |
| Log template, job id and outcome, never the address; refuse CR and LF in every header field | logs are not a customer list; a newline adds headers |

## 🚯 Bounces, complaints, suppression

| Event | Block | Lifted by |
|---|---|---|
| Hard bounce | every mail to that address | the user, in the app: "I fixed it" or a new address |
| Soft bounce | nothing; the provider retries | — |
| Complaint | all but `security` and `legal` | the user asking |
| Unsubscribe | that list only | subscribing again |

- **Your table is the record**, one row per lower-cased address **and scope**: `all` (hard bounce), `complaint`, `list:<name>`. `ON CONFLICT (address, scope) DO NOTHING`; a mail is blocked when any row covers its class. With one row per address, an old unsubscribe swallows the later bounce. The table survives a change of provider. The provider keeps its own list and may block `security` mail too after a complaint.
- "Inactive recipient" from the provider → write the suppression and end the job. One product let the exception surface instead: customer addresses in the error log, 53 times a day.
- **Tell the user in the app**: "we cannot reach you at this address". Otherwise they wait for a reset that never comes.
- Webhook handling is the payments one: verify, store the event id, answer, work in a job → [payments.md](payments.md#-the-webhook). Dedupe on `(event id, recipient)`: one bounce can name three addresses.
- A provider that does not sign (Postmark) → basic auth, then confirm the event through its API before recording it.
- An event can arrive before your send is recorded: retry it, do not drop it.
- Gmail sends no complaint events. Read the spam rate in Postmaster Tools.

## 🔕 One-click unsubscribe

| Class | Examples | Unsubscribe |
|---|---|---|
| `security` | password reset, sign-in link, new device | never |
| `legal` | receipt, failed payment, change of terms | never |
| `product` | digest, usage limit, scheduled report, tips | yes, both headers and a footer link |
| `marketing` | newsletter, offer | yes; own subdomain and stream; consent first |

`class` is a required field of the template type: a template without one does not compile. In doubt → `product`.

```text
List-Unsubscribe: <https://app.example.com/unsubscribe/SIGNED_TOKEN>
List-Unsubscribe-Post: List-Unsubscribe=One-Click
```

| Rule | Why |
|---|---|
| `POST` unsubscribes, at once, twice is harmless. `GET` only shows a button | mail scanners open every link |
| No session, no CSRF token, no redirect: the signed token names the person and the list. Mount the route before the session, `csrf()` and JSON-only middleware: the body is form-encoded and carries no `Origin` | the mail provider makes the call, not the user |
| The token does not expire | an old mail's link must still work |
| HTTPS, and DKIM covers both headers | RFC 8058 requires it, or receivers hide the button; check that your provider signs them |

## 🖋️ Templates

| Rule | Why |
|---|---|
| One block list renders both parts; an empty text part refuses the send | the two cannot drift; text is what a screen reader, a test and an agent read |
| Links start from the configured origin, never the request's `Host` header | a forged host turns your reset mail into the attacker's link |
| Locale and time zone are required arguments; a missing key or variable refuses the send | a worker has no request to read them from; nobody should receive `Hello {name}` |
| Open and click tracking off on `security` mail | tracking rewrites the link |
| Sample data per template; the gate renders every template in every locale | broken mail turns red before it is sent |

## 🧪 Capture locally, read it in a test

```yaml
name: app-test          # SMTP in, HTTP API and web page out; nothing leaves the machine
services:
  mailpit:
    image: axllent/mailpit:v1.35.1
    ports: ["127.0.0.1:11025:1025", "127.0.0.1:18025:8025"]
```

```ts
async function mailTo(address: string, since = new Date(0)): Promise<{ Subject: string; Text: string; HTML: string }[]> {
  const query = encodeURIComponent(`to:"${address}"`);
  const { messages } = await (await fetch(`${MAILPIT_URL}/api/v1/search?query=${query}`)).json();
  const fresh = messages.filter((m: { Created: string }) => new Date(m.Created) >= since);   // before any body is read
  return Promise.all(fresh.map(async (m: { ID: string }) =>
    (await fetch(`${MAILPIT_URL}/api/v1/message/${m.ID}`)).json()));
}

test("a reset request mails one link", async () => {
  const to = `reset-${crypto.randomUUID()}@example.test`;              // own address: safe in parallel
  await createUser({ email: to });                                     // an unknown address gets another mail
  await requestPasswordReset(to);
  await drainJobs();                                                   // run the outbox now, no sleep
  const mails = await mailTo(to);
  expect(mails).toHaveLength(1);
  const link = mails[0]!.Text.match(/https?:\/\/\S+/)?.[0];            // from the text part
  expect(new URL(link!).pathname).toBe("/reset");
});
```

- Unit tests use an in-memory driver with the same interface. Mailpit proves the SMTP path and serves the browser journey: sign up, open the mail, click the link → [testing.md](testing.md#-e2e--committed-journeys-not-ad-hoc-clicking).
- Also test: rolled-back transaction → no mail · job run twice → one mail · suppressed address → no mail · unsubscribe, then hard bounce → `security` mail blocked too · address changed between two tries → nothing more to the old one, one mail to the new · job replayed after success, address changed or not → no second mail · `GET` unsubscribe changes nothing · `security` mail carries no unsubscribe header.
- Capture proves content, not delivery. Before launch, send to a real Gmail and Outlook inbox and read `Authentication-Results`: `spf=pass dkim=pass dmarc=pass`.

## 🚨 Alert on

| Signal | Line |
|---|---|
| Oldest unsent `security` mail | over 5 min: people cannot sign in |
| Refused credential or sender | the first one |
| Hard bounces over 7 days | 2% (SES asks senders to stay below it) |
| Complaints | every new one is a message; 0.1% is a page |
| Gmail spam rate | 0.1%; Gmail's hard line is 0.3% |
| Sends continue, delivery events stop | the webhook is dead |
| Daily probe to a real inbox | not there after 10 min |

Make the bounce watcher post "all quiet" once a week: then silence means it is broken → [alerting.md](../infrastructure/alerting.md#-alerts-about-alerting).

---

**Related:** [payments.md](payments.md) — receipts and failed-payment mail · [testing.md](testing.md) · [app-security.md](app-security.md) · [api-contracts.md](api-contracts.md) · [../infrastructure/servers-and-dns.md](../infrastructure/servers-and-dns.md) · [../infrastructure/alerting.md](../infrastructure/alerting.md) · [../system-design/outbox-and-delivery.md](../system-design/outbox-and-delivery.md) · [../frontend-craft/ux-copy.md](../frontend-craft/ux-copy.md)
