# 🪪 Customer Accounts — how a stranger becomes a user

> No user row before the inbox is proven. One function opens an account: user, org and owner membership in one transaction. Constraints and types hold the rules, so no caller can skip one. As of 2026-12.
>
> Not here: staff and internal apps → [sso-zitadel.md](../infrastructure/sso-zitadel.md) · cookie, CSRF, tenant filter → [app-security.md](app-security.md).

## 🧩 Build or adopt

Own what joins your transaction: accounts, orgs, tokens. Wrap the protocols ([why](build-vs-wrap.md#-the-rule)). One user table, never two. Not Lucia or Arctic: npm marks both deprecated.

| Take | When | Cost |
|---|---|---|
| **Own it**: the code below + `openid-client` 6.9 for Google (it lists Bun as supported) | mailed link + Google; sign-up also commits consent, a trial or an invitation | you owe [the tests](#-tests-that-prove-it) |
| **Better Auth** 1.7 in your own Postgres | password, passkeys, 2FA or several providers in the first release; SAML and SCIM are plugins | the defaults in the next table |
| **Hosted** (WorkOS, Clerk) | a signed customer needs SAML or SCIM and nobody can run it | users live there; [webhook sync](https://clerk.com/docs/guides/development/webhooks/syncing) lags, repeats and can fail, so sign-up is not one transaction |

Better Auth mounts with `app.on(["GET", "POST"], "/api/auth/*", (c) => auth.handler(c.req.raw))`. Change these defaults (checked by running 1.7.31 or reading its source):

| Default | Set |
|---|---|
| On the Drizzle adapter a failed sign-up leaves a user row | `drizzleAdapter(db, { provider: "pg", schema, transaction: true })` |
| `user.create.after` runs after the commit, so an org made there can go missing | open the org in `databaseHooks.session.create.before`, safe to repeat: no session without an org |
| Reset, magic-link and session tokens are stored raw; only the cookie is signed | `verification: { storeIdentifier: "hashed" }`, `magicLink({ storeToken: "hashed" })`; no `bearer` plugin, or `bearer({ requireSignature: true })` |
| Password sign-up stores the password **before** the inbox is proven: a stranger's password survives your verification click. A taken address answers `422` | `emailAndPassword: { enabled: true, disableSignUp: true }`. People arrive by mailed link or Google and set a password from inside; a [test](#-tests-that-prove-it) keeps the route shut |
| A reset keeps every session | `revokeSessionsOnPasswordReset: true` |
| `member` and `account` have no two-column unique rule | `unique (organization_id, user_id)` and `unique (provider_id, account_id)` in your schema |
| Rate limits sit in process memory, keyed by IP and path | `rateLimit: { storage: "database" }`, plus your own limit per address |

## 🗄️ Tables — the rules live here

```sql
create table users (
  id uuid primary key,                                                       -- UUIDv7 from the app
  email text not null unique check (email = lower(btrim(email))),            -- one spelling
  email_verified_at timestamptz not null,                                    -- no row before proof
  password_hash text, suspended_at timestamptz, delete_at timestamptz);      -- all null for most
create table identities (
  provider text, subject text, primary key (provider, subject),              -- never keyed on email
  user_id uuid not null references users on delete cascade);
create table orgs (id uuid primary key, name text not null check (btrim(name) <> ''));
create table memberships (
  org_id uuid references orgs on delete cascade,
  user_id uuid references users on delete cascade,
  role text not null check (role in ('owner', 'admin', 'member')),           -- one role per org
  primary key (org_id, user_id));
create table sessions (                                                      -- not in the cache: one commit ends them
  token_hash bytea primary key, expires_at timestamptz not null,
  org_id uuid not null, user_id uuid not null,
  foreign key (org_id, user_id) references memberships on delete cascade);   -- no membership, no session
create table invitations (
  token_hash bytea primary key, expires_at timestamptz not null,
  org_id uuid not null references orgs on delete cascade,
  email text not null check (email = lower(btrim(email))),
  role text not null check (role in ('admin', 'member')),                    -- nobody is invited as owner
  unique (org_id, email));                                                   -- a resend replaces the link
create table mail_tokens (
  token_hash bytea primary key, expires_at timestamptz not null,
  purpose text not null check (purpose in ('sign_in', 'reset', 'change_email', 'cancel_email_change',
                                              'delete_account', 'cancel_deletion')),
  email text not null check (email = lower(btrim(email))),
  user_id uuid references users on delete cascade, invite_hash bytea);       -- user_id null: maybe a stranger
create index on memberships (user_id); create index on sessions (user_id);     -- every cascade from users has one
create index on identities (user_id); create index on mail_tokens (user_id);
```

## 🚪 Sign-up and sign-in are one function

```ts
// packages/db/src/repos/accounts.ts — the only file that may write `as ProvenEmail`
declare const proven: unique symbol;
export type ProvenEmail = string & { readonly [proven]: true };

export async function consumeMailToken(tx: Tx, purpose: Purpose, raw: string) {
  const [row] = await tx.delete(mailTokens)                       // the delete IS the single use
    .where(and(eq(mailTokens.tokenHash, sha256(raw)), eq(mailTokens.purpose, purpose),
      gt(mailTokens.expiresAt, sql`now()`))).returning();
  if (!row) throw new LinkInvalidError();                         // unknown, used, expired: one answer
  return { email: row.email as ProvenEmail, inviteHash: row.inviteHash };
}
type Open = { inviteHash?: Buffer | null; onlyNew?: boolean };
export async function openAccount(tx: Tx, email: ProvenEmail, { inviteHash = null, onlyNew = false }: Open = {}) {
  const made = await tx.insert(users).values({ id: Bun.randomUUIDv7(), email, emailVerifiedAt: sql`now()` })
    .onConflictDoNothing({ target: users.email }).returning({ id: users.id });   // a racing sign-up waits here
  if (onlyNew && made.length === 0) throw new AccountExistsError();   // the insert decides, never an earlier lookup
  const [user] = await tx.select().from(users).where(eq(users.email, email)).for("update");
  if (!user || user.suspendedAt) throw new LinkInvalidError();
  const [invite] = inviteHash ? await tx.delete(invitations)
    .where(and(eq(invitations.tokenHash, inviteHash), eq(invitations.email, email),
      gt(invitations.expiresAt, sql`now()`))).returning() : [];
  if (invite) await tx.insert(memberships)
    .values({ orgId: invite.orgId, userId: user.id, role: invite.role }).onConflictDoNothing();
  const [home] = await tx.select().from(memberships).where(eq(memberships.userId, user.id)).limit(1);
  if (home) return { userId: user.id, orgId: invite?.orgId ?? home.orgId };
  const orgId = Bun.randomUUIDv7();
  await tx.insert(orgs).values({ id: orgId, name: email.split("@")[0]! });   // first run asks the real name
  await tx.insert(memberships).values({ orgId, userId: user.id, role: "owner" });
  return { userId: user.id, orgId };
}
export const signInWithLink = (db: Db, raw: string) => db.transaction(async (tx) => {
  const { email, inviteHash } = await consumeMailToken(tx, "sign_in", raw);
  return startSession(tx, await openAccount(tx, email, { inviteHash }));   // raw token → __Host- cookie
});
```

- What must exist with an account (terms version, trial, ledger account) is one more insert in `openAccount`. What leaves the database goes through the [outbox](../system-design/outbox-and-delivery.md#-transactional-outbox--the-commit-is-the-enqueue).
- **`startSession` is the only function that issues a session. It locks the user row (`for update`), then reads `suspended_at`.** Suspending takes the same lock, so no session slips in after the others were ended. Every door passes through it, a known OAuth subject included; a check in each door is one door short.
- An invited person joins that org and gets no empty org of their own. A forwarded invitation joins nobody: the proven address must match.

## 🥇 Which door first

| Order | Door | Why | Cost |
|---|---|---|---|
| 1 | **Mailed link** | sign-up, sign-in, verification and recovery are one door; no password to stuff, leak or reset | mail is now login: [alert on it](sending-email.md#-alert-on). One app's account mail failed for a week unseen |
| 1 | **Google**, same release | one tap, and a way in when mail is down | the [linking rules](#-linking-an-oauth-identity) |
| 2 | **Passkey**, offered after a signed-in visit | resists phishing. [NIST](https://pages.nist.gov/800-63-4/sp800-63b.html) does not accept email as an authenticator: money, health and admin screens ask for a passkey or TOTP on top | a lost device falls back to the link |
| 3 | **Password**, only when users ask | shared mailboxes, slow mail | reset flow, stuffing limits, a leaked-password list; 15+ characters when it is the only factor |

## 🎟️ Mailed tokens

| Rule | Why |
|---|---|
| 32 random bytes in the mail, SHA-256 in the table | a database dump opens nothing |
| Link: 15 min. Reset, email change: 30 min. Invitation: 7 days | an invitation waits for a colleague; a sign-in does not |
| `${APP_ORIGIN}/link#<token>`, never built from `Host`; the page's button `POST`s the token | a mail scanner's `GET` spends nothing; a `#` part never reaches a log or `Referer`; a forged `Host` cannot redirect the link |
| Each sign-in request adds its own row | a second mail must not kill the first |
| Queue the address; mint the token as the mail is sent, with a new [mail key](sending-email.md#-send-once) per try | a finished job that keeps the mail body keeps a live link; a retry has a new body |
| Check a new password's strength before consuming the reset | a refused password must not burn the only link |

## 🙈 Never say whether an address has an account

| Door | Everyone sees | Who learns the truth |
|---|---|---|
| Ask for a link | `202` "We sent a link to a@example.com. Wrong address? Change it". Nothing to hide: same insert, same mail, no lookup | the first screen after the click: "New account for a@example.com" |
| Password sign-in | one `401` for unknown, wrong, no password, suspended; an unknown address checks a dummy hash | nobody |
| Password reset | `202`; the mail leaves after the answer | the inbox: "set a password", also for a user who never had one, or "no account here" |

| Mail door limit (from a running app) | Budget |
|---|---|
| address + IP | 5 per 10 min |
| address | 20 per hour, but each address + IP pair keeps 2 per 10 min: a stranger cannot lock the owner out |
| IP | 60 per min: an office shares one address |

Over the limit: the same `202`, no mail, one log line. Failed sign-ins and failed links use [app-security's login row](app-security.md#-rate-limits-dragonfly). Production refuses to boot without the limiter. On one box without Dragonfly, keep the same counters in a Postgres table.

## 🔗 Linking an OAuth identity

| Provider says | Do |
|---|---|
| Known `(provider, sub)` | sign in that user, whatever the email says today: find the identity, lock its user row, **find it again and check it still names that user**, then `startSession`. Between the two it may have been dropped or linked elsewhere; suspended stays out |
| New `sub`, no account has that address, and Google owns the mailbox: `@gmail.com`, or `email_verified: true` with `hd` set | `openAccount(…, { onlyNew: true })`, then insert the identity, in one transaction |
| New `sub`, an account **has** that address (`AccountExistsError`) | sign in to that account first, by link or passkey; link from inside. A company gives a leaver's address to the next person, with a new `sub` |
| New `sub`, any other address, verified or not | create and link nothing; offer the mailed link, then link the identity. [Google checked that inbox once](https://developers.google.com/identity/gsi/web/guides/verify-google-id-token), and it may have a new owner |
| GitHub | key on the numeric `id`, [never `login` or email](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/best-practices-for-creating-an-oauth-app): a login can be renamed and taken by someone else. **The only door** → a new `id` opens an account, and its email is a contact address that signs nobody in. **Beside a mailed link** → the row above |
| Entra ID | key on `tid` + `oid`; [a tenant admin can control `email`](https://learn.microsoft.com/en-us/entra/identity-platform/claims-validation), so treat it as not verified |

**The attack this removes:** a stranger signs up with your address and their password; you click "verify"; their password now opens your account. Better Auth 1.7.31 with password sign-up and required verification does this in our test, so the table above shuts that route.

Whoever reads the inbox today holds the account: that is what a mailed link means. Where a reassigned mailbox must not open the old account, ask for a passkey on top. One app that created the row first needed three kinds of confirmation proof and a file of attack tests to close it.

## 🔚 What ends a session, and an account

| Event | In the same transaction |
|---|---|
| Password set, changed or reset; passkey or 2FA removed; account suspended | end every other session, API key and open mail token of that user |
| Member removed, or leaves | their sessions in that org end (the foreign key does it). Lock the owner rows `for update` first; refuse the last owner. An owner with `suspended_at` or `delete_at` set does not count |
| Email changed | drop OAuth identities, which proved the old inbox; mail the old address a cancel link |
| Deletion asked, inside the product ([App Store rule](https://developer.apple.com/support/offering-account-deletion-in-your-app/): deactivation is not enough) | prove it with a `delete_account` link; the same lock and count: refuse the last owner while others remain; set `delete_at`, end every session, mail a cancel link |
| Deletion date reached | lock and count the owners **again**: if this one is the last and others remain, delete nothing and page staff for a transfer. Otherwise delete the `users` row and enqueue the outside work (subscription, files). Never call a payment provider in here: a rollback cannot un-cancel. Invoices the law keeps stay on the org row |

## 🧑‍💻 A seeded user and one command to sign in

`bin/setup` seeds `ana` (owner), `ben` (member, same org) and `eve` (another org) with fixed ids and no password. The seed refuses any database host but loopback, `?host=` in the URL included.

```ts
// scripts/dev-login.ts — bin/dev-login ana: walks the real door, then saves the cookie
const email = PERSONAS.get(process.argv[2] ?? "");                     // a Map: ana, ben, eve
const origin = new URL(process.env.APP_ORIGIN ?? "http://localhost:3000");
if (!email || !["localhost", "127.0.0.1"].includes(origin.hostname))
  throw new Error("usage: bin/dev-login <ana|ben|eve>, this machine only");
const post = async (path: string, body: object) => {
  const res = await fetch(new URL(path, origin), { method: "POST", body: JSON.stringify(body),
    headers: { "content-type": "application/json", origin: origin.origin } });
  if (!res.ok) throw new Error(`${path} answered ${res.status}`);
  return res;
};
const since = new Date();
await post("/auth/link", { email });
const mail = await nextMail(email, since);                             // polls Mailpit, 10 s at most
const res = await post("/auth/link/consume", { token: mail.Text.match(/#([\w-]+)/)![1] });
const [name, value] = res.headers.getSetCookie()[0]!.split(";")[0]!.split("=");
const cookie = { name, value, domain: origin.hostname, path: "/", expires: -1, httpOnly: true, secure: true, sameSite: "Lax" };
await mkdir("tmp/auth", { recursive: true, mode: 0o700 });             // Bun 1.5.0: Bun.write drops `mode`
await writeFile("tmp/auth/state.json", JSON.stringify({ cookies: [cookie], origins: [] }), { mode: 0o600 });
```

`nextMail` wraps [`mailTo`](sending-email.md#-capture-locally-read-it-in-a-test). The agent opens the app signed in: `npx @playwright/mcp --isolated --storage-state=tmp/auth/state.json`. No `/dev/login?as=ana` route and no "in dev everyone is admin": both skip the door under test, and one app's fallback user hid the `401` its machine clients need.

## 🧪 Tests that prove it

| Do, on real Postgres ([an embedded engine cannot race](data-and-scale.md#-your-dev-engine-is-not-your-prod-engine)) | Expect |
|---|---|
| Ask for a link, or a reset, for a known and an unknown address | 0 new users; same status, body and headers |
| Consume one link 10 times at once; 10 links for one new address at once | 1 session; 1 user, 1 org, 10 sessions |
| Fail the org insert | 0 users, and the link still works |
| Present an expired, unknown or wrong-purpose token | the same code |
| Open a forwarded or replaced invitation | no membership in that org |
| Sign in with an unverified provider address; a known `sub` with a new address | nothing created; the same user |
| A new `sub` on an address that has an account; a known `sub` of a suspended user | nothing linked, no session; no session |
| A mailed sign-up commits while the OAuth sign-up for that address is waiting; a suspension, an email change, or a move of that `sub` to another user commits while a known `sub` waits | no identity, no session; no session |
| `POST` the library's password sign-up route | refused, 0 users |
| Reset a password; remove a member; two owners leave at once; one owner schedules deletion, then the other leaves | 0 sessions; 0 sessions in that org; one is refused; the second is refused |
| Insert `Ana@Example.com`, or a session with no membership, by hand | Postgres refuses |

**Related:** [app-security.md](app-security.md) · [build-vs-wrap.md](build-vs-wrap.md) · [sending-email.md](sending-email.md) · [testing.md](testing.md) · [../infrastructure/sso-zitadel.md](../infrastructure/sso-zitadel.md) · [../system-design/outbox-and-delivery.md](../system-design/outbox-and-delivery.md) · [../frontend-craft/captcha.md](../frontend-craft/captcha.md) · [../stack/databases.md](../stack/databases.md)
