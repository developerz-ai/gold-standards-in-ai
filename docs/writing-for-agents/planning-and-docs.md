# 📐 Planning & Docs

Plan before coding, and write docs the way an agent reads them. This is what separates "AI helps me write code" from "AI builds my product."

## Plan before you code
`/plan` exists for a reason — planning before implementation is dramatically more effective with an agent.

```
/plan add Stripe payment processing

→ explores the codebase (grep, glob, read)
→ identifies existing patterns to follow
→ maps dependencies + affected files
→ writes docs/plans/<date>/stripe-payments/plan.md   (one file; several only when several agents build it)
```

A good plan is ~30 lines, all signal:
```markdown
# Stripe Payment Processing

## Files to create
- src/services/payment/stripe_processor.ts
- src/services/payment/webhook_handler.ts
- src/services/payment/errors.ts
- test/services/payment/stripe_processor.test.ts

## Files to modify
- src/routes/api.ts — add /payments endpoint
- src/config.ts — add STRIPE_API_KEY

## Pattern: follows src/services/invoice/generator.ts

## Steps
1. Error classes        → verify: typecheck
2. StripeProcessor      → verify: unit test passes
3. Webhook handler      → verify: signature test passes
4. Routes               → verify: integration test
5. Full suite green
```
Attach a `verify:` to each step. Verifiable criteria let the agent loop to completion without you adjudicating "done" — see [behavioral-rules.md](behavioral-rules.md).

### ✅ Acceptance criteria that an agent can close
**First item, always: what the work needs up to landing** — each key, service, account and tool, with the command whose output showed it is there. A name in `.env.example` proves nothing → [long runs](../ai-agents/long-runs.md#-before-you-walk-away).

| Rule | Shape |
|---|---|
| **No adjective without a check** | "correctly", "fast", "secure", "robust", "intuitive" → replace with an observable: `p95 < 200ms on /rates`, `401 on expired token`. No check possible → label it `human review`. |
| **Name the side effect that must NOT happen** | `refund issued → ledger row written; no second charge, no email to other tenants`. The prohibited effect is where regressions hide. |
| **Business rules are assumptions, not discoveries** | Pricing, retention, compliance, SLAs, who the users are — code shows what the system does today, not what the business requires. Not stated in a PRD/contract/policy → record as `ASSUMPTION:` in the plan and proceed. |
| **Impossible criterion → `[revised]`, never dropped** | Constraint found mid-build → mark the criterion `[revised]`, state the constraint + the new check, log it in `status.yml` `deviations`. Silent drops are how "done" stops meaning done. |

### Multi-file plans (the `planx` pattern)
For anything non-trivial, write the plan as **multiple files**, not one `plan.md`: an `overview.md` index plus one `<NN>-<aspect>.md` slice per separable area (data-model, backend, api, frontend, tests), in a dated dir `docs/plans/<YYYY>/<MM>/<DD>/<NN>-<slug>/`, with a machine-readable `status.yml` tracker. This decouples **author from executor** (one agent plans, another implements) and lets slices parallelize across workers. A plan that starts with a search keeps the problems apart from the strategy: `findings/<area>.md`, each written by the agent that found them → [workflow-commands.md](workflow-commands.md#findings-strategy-execution--three-things-three-places). Full spec, `status.yml` schema (incl. `tried_failed`, `next_step`): [workflow-commands.md](workflow-commands.md); kickoff templates: [../workflow/project-kickoff.md](../workflow/project-kickoff.md).

**A slice declares its file set, never that it is "parallel-safe".** Concurrency is derived from provable disjointness of the declared sets, checked again when the work is claimed. An author-asserted parallel flag waives that check — including against work the plan never saw — so the flag throws away the very proof the plan just minted. The whole list, or none of it.

## The initial idea → spec
For a brand-new project, capture the idea as a tight spec the agent can execute against. An `/initial-idea` command turns a paragraph into: problem, users, core flows, data model sketch, tech choices (default to the [stack](../architecture/tech-stack.md)), and a milestone list. Then `/plan` each milestone. See [../workflow/project-kickoff.md](../workflow/project-kickoff.md).

## Docs vs CLAUDE.md
| `CLAUDE.md` (execution) | `docs/` (context) |
|---|---|
| Commands the agent runs | Architecture decisions + WHY |
| Patterns to follow | API documentation |
| Tech stack — versions by the command that reads the pin file, never in prose ([facts as commands](facts-as-commands.md)) | Onboarding guides |
| Testing strategy | Design docs, decision records |

`CLAUDE.md` is read every conversation; `docs/` only when relevant. That split keeps `CLAUDE.md` lean.

```
docs/
├── architecture.md
├── api.md
├── onboarding.md
└── decisions/            # decision records
    ├── 001-use-postgres.md
    └── 002-service-pattern.md
```
Format + when to write one: [../workflow/decision-records.md](../workflow/decision-records.md).

- **One owning doc per fact.** "Where is auth" lives in the map, "why legacy auth was removed" in a decision record. Every other doc links; a copied fact drifts into two answers.
- **Keep a "deleted on purpose" list** — paths/modules removed intentionally, one line each with the reason or decision link (`src/legacy/session.ts — replaced by JWT, decisions/007`). Without it an agent "restores" the missing piece. Prune entries once recreation is no longer plausible.

## Concise documentation — the golden rule
Every markdown file the agent reads costs tokens. Write like you pay per word.

**Bad** (prose): a paragraph explaining the auth service exists and follows SRP.
**Good** (signal):
```markdown
# User Auth
Login, register, password reset, sessions.
Pattern: `services/auth/authenticator.ts`, `services/auth/registrar.ts`
Tests: `test/services/auth/`
Deps: injected via constructor.
```
Same info, 80% fewer tokens. Rules: lead with the answer · file paths over descriptions · tables over paragraphs · no filler · `SKILL.md` < 80 lines · `CLAUDE.md` under both its ceilings, the root file measured in chars → [claude-md](claude-md.md#two-ceilings--know-which-one-binds).

## <a name="docs-decay"></a>Docs decay — write for the next session
- **Write for the next action, not posterity.** "Stripe webhook → `src/payments/stripe_webhook.ts`" earns its tokens; "comprehensive payments overview" is a liability.
- **Date load-bearing claims.** `As of 2026-06` beats `currently`. Better still, name the command that answers it → [facts as commands](facts-as-commands.md).
- **Gap statements rot fastest.** "We haven't done X" is wrong the day someone does. Prefer "When you do X, follow `path/to/pattern.ts`".
- **Delete > update** when in doubt. A wrong doc costs more than a missing one.

## Prompts follow the same rules
| Weak | Strong |
|---|---|
| "Can you help with the auth flow?" | "Login returns 500 when email has `+`. Fix in `src/auth/login.ts`." |
| "Refactor the user model." | "User model is 1200 LOC. Split into `User`, `Profile`, `Preferences`. Tests in `test/models/user/`." |

Lead with the constraint, the file, or the goal. Drop throat-clearing. How you like work done goes in [standing orders](standing-orders.md), once, not in every prompt; what a short prompt leaves out is the agent's to fill in → [one-line asks](one-line-asks.md).
