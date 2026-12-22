# 🦊 Backend — Bun + Hono + Drizzle

The default server stack. Same language as the frontend, sub-100ms cold start, type-safe to the database.

## The pieces
- **Bun** runtime (1.3+) — fast, native test runner, `--hot` reload.
- **Hono** — lightweight HTTP framework.
- **Drizzle ORM** + **postgres.js** — type-safe SQL.
- **BullMQ** + **Dragonfly/Redis** — background jobs.
- **Zod** — runtime validation at every boundary.

## App structure
```
apps/api/src/
├── main.ts            # boot server
├── app.ts             # Hono app factory
├── routes/            # health.ts (/livez, /readyz), users.ts, …
├── middleware/        # auth, logging, error
├── services/          # business logic (SRP)
├── db/                # Drizzle queries
└── test/{unit,integration}/
```

```json
{
  "name": "@product/api",
  "scripts": {
    "dev": "bun --watch src/main.ts",
    "start": "bun src/main.ts",
    "test": "bun test test/unit",
    "test:integration": "bun test test/integration"
  },
  "dependencies": {
    "@product/db": "workspace:*",
    "hono": "^4.6", "drizzle-orm": "^0.45", "bullmq": "^6", "ioredis": "^5", "zod": "^4"
  }
}
```

## Hono app + validated route
```ts
// app.ts
import { Hono } from "hono";
import { z } from "zod";
import { validate } from "./middleware/validate"; // zValidator wrapper → our error body

export function createApp() {
  const app = new Hono();

  const createUser = z.object({ email: z.string().email() });
  app.post("/users", validate("json", createUser), async (c) => {
    const body = c.req.valid("json");      // typed + validated
    const user = await userCreator.run(body); // delegate to a service
    c.header("Location", `/users/${user.id}`);
    return c.json(user, 201);
  });
  return app;
}
```
Routes stay thin: parse → validate → call a service → render. All logic lives in `services/` ([SRP](../architecture/solid-srp.md)). Errors, status codes, pages, idempotency → [api-contracts.md](../architecture/api-contracts.md). Authz in the data layer, sessions/CSRF/CSP, uploads, rate limits → [app-security.md](../architecture/app-security.md).

## 🩺 Health: `/livez` ≠ `/readyz`
| Endpoint | Checks | Fails → | Probe |
|---|---|---|---|
| `/livez` | nothing — the event loop answered | process restarted | liveness |
| `/readyz` | `select 1` + Redis `PING`, each with a short timeout; `503` while draining | pod pulled from the load balancer | readiness |

Never put a dependency in `/livez`: a DB blip would restart every pod at once and turn an outage into a crash loop.

```ts
// routes/health.ts
let draining = false;
export const startDraining = () => { draining = true; };

app.get("/livez", (c) => c.text("ok"));
app.get("/readyz", async (c) => {
  if (draining) return c.text("draining", 503);
  const ok = await Promise.all([
    sql`select 1`.then(() => true, () => false),
    redis.ping().then(() => true, () => false),
  ]).then((r) => r.every(Boolean));
  return c.text(ok ? "ok" : "deps down", ok ? 200 : 503);
});
```

Fine for one service. Many replicas behind a busy probe → make `/readyz` a **synchronous getter** over state a background loop keeps fresh, and report how many checks are registered — an awaited probe that times out on one slow dependency pulls every replica from the load balancer at once → [readiness reads state](../system-design/scale-ladder.md#-readiness-reads-state-never-awaits-it).

## 🛑 Graceful shutdown on SIGTERM
Rolling deploys send `SIGTERM`. Exit clean or drop requests and jobs — and **bound the drain**: an unbounded `await worker.close()` waits for the active job, the orchestrator `SIGKILL`s the pod at its grace period mid-close, and the job is silently re-run by the next pod with no log line saying what died.

```ts
// main.ts — one bounded drain; never a second hand-rolled copy per process
const server = Bun.serve({ port: Number(process.env.PORT), fetch: app.fetch });

const DRAIN_DEADLINE_MS = 25_000; // under the pod's 30 s terminationGracePeriodSeconds
const FORCE_AFTER_MS = 15_000;    // stop waiting on in-flight jobs; still close every handle
let draining = false;

process.on("SIGTERM", async () => {
  if (draining) { log.warn("drain: second SIGTERM ignored"); return; } // re-entrancy guard
  draining = true;

  const deadline = setTimeout(() => {                 // last resort: OUR logged exit, not an opaque kill
    log.error("drain: deadline hit, forcing exit");
    process.exit(1);
  }, DRAIN_DEADLINE_MS);
  deadline.unref();

  startDraining();                                    // 1. /readyz → 503
  await Bun.sleep(5_000);                             // 2. let the ingress stop routing here
  const quiesced = Promise.allSettled([               // 3. quiesce: refuse new, finish in-flight —
    server.stop(),                                    //    pause() stops fetching and waits for the
    ...workers.map((w) => w.pause()),                 //    active job; it does NOT close the worker
  ]);
  await Promise.race([quiesced, Bun.sleep(FORCE_AFTER_MS)]); // force phase: stop waiting here
  await Promise.allSettled(                           // 4. the ONLY close, always forced: BullMQ's
    workers.map((w) => w.close(true)),                //    close() returns an in-flight close as-is,
  );                                                  //    so a close(true) after a close() never forces
  await Promise.allSettled([                          // 5. close pooled handles even if quiesce threw
    sql.end({ timeout: 5 }),
    redis.quit(),
  ]);
  clearTimeout(deadline);
  process.exit(0);                                    // a socket that would not close politely is not a crash
});
```
As of 2026-11 (BullMQ 6.6): `Worker.close(force)` memoizes its first call, so the force is the one close, after `pause()` has waited as long as the drain allows.

Why each of the four parts exists, and why the drain never writes the abandoned job's terminal state → [../architecture/resource-lifetimes.md](../architecture/resource-lifetimes.md#-bounded-drain-on-shutdown).

Total drain time must fit inside the pod's `terminationGracePeriodSeconds` → [../infrastructure/kubernetes-gitops.md](../infrastructure/kubernetes-gitops.md#-workload-runtime-contract). A job longer than that must be resumable, not "allowed to finish" → [data-and-scale.md](../architecture/data-and-scale.md#-long-jobs-a-lease-is-not-a-timeout).

## Background jobs (BullMQ)
```ts
import { Queue, Worker } from "bullmq";
const connection = { url: process.env.REDIS_URL };
export const emails = new Queue("emails", { connection });

new Worker("emails", async (job) => {
  await emailSender.run(job.data);   // a service, again
}, { connection });
```
Point BullMQ at **Dragonfly** in prod → [databases.md](databases.md).

## Drizzle schema
```ts
import { pgTable, uuid, text, timestamp } from "drizzle-orm/pg-core";

export const wallets = pgTable("wallets", {
  id: uuid("id").primaryKey().defaultRandom(),
  accountId: uuid("account_id").notNull(),
  name: text("name").notNull(),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
});
```
Split schema by domain, re-export from `packages/db/src/schema/index.ts`. Migrations: `drizzle-kit generate` → `bun run src/migrate.ts`. Full detail in [databases.md](databases.md).

## Conventions
- **postgres.js**, not node-postgres.
- **Zod at every external boundary** — requests, env, webhooks.
- **Connect through a pooler** (pgcat) in prod, never direct to the primary.
- **Custom error classes** mapped to stable HTTP codes through one registry + `app.onError` → [api-contracts.md](../architecture/api-contracts.md).
- **Tests** with TestContainers for anything touching the DB → [../architecture/testing.md](../architecture/testing.md).

When this isn't fast enough for a specific endpoint, that endpoint becomes a [Rust service](rust-apis.md) — in the same monorepo.
