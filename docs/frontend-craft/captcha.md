# 🛡️ CAPTCHA (hCaptcha) + Public Forms

**Every form a stranger can send to your server gets a captcha, checked on the server before anything is stored or mailed.** Marketing sites included: contact, newsletter, waitlist, application, comment, sign-up, sign-in, password reset. One open form is enough for a bot to fill a database, burn a mail quota and get the domain marked as spam.

No captcha needed: a form that sends nothing to your server (a `mailto:` link, a filter in the page), and a form behind a sign-in, which a rate limit per user covers.

## 🌐 Public site checklist
A captcha alone is not enough. Each layer stops what the one before it lets through.

| Layer | Rule | Fails when |
|---|---|---|
| Captcha | invisible mode: most people never see a puzzle | the contact form is skipped because "nobody attacks that" |
| Server check | `siteverify` before the row and before the mail; no answer = refused | the browser's own check is the only one |
| Right site | send `sitekey`; compare the answer's `hostname` with yours, and let `not-provided` through | a solve made on another site is accepted |
| Rate limit | per IP and form, start at 5 in 10 minutes → `429` → [app-security.md](../architecture/app-security.md#-rate-limits-dragonfly) | paid solvers get unlimited tries |
| Honeypot | a hidden field people never see; filled in → answer "thanks", store nothing | the answer tells the bot which field gave it away |
| Size | a length limit on every field, parsed on the server | one post stores 10 MB |
| Row before mail | save first, then mail; a failed mail loses nothing | the only copy of a lead was a mail that bounced |
| Headers | CSP allows `https://hcaptcha.com` and `https://*.hcaptcha.com` in `script-src`, `frame-src`, `style-src`, `connect-src` | the widget is blocked on the live site only |
| Load on first touch | fetch the script when someone enters a field, never with the page | every visitor pays for it, and is tracked by it |
| Notice | above the first field: what loads and when, with links to the provider's privacy policy and terms | a privacy complaint |
| Way out | a support address beside the form, outside the script | the provider is down and so is your contact page |
| Draft kept | a refusal leaves what was typed in the form | a person types it all again, or leaves |

### Keys
| Rule | Fails when |
|---|---|
| One key pair for the whole site, not one per form | one form's key was never set in production, and that form was down for hours while the others worked |
| Both keys or neither: one alone stops the boot | the widget shows and every submit fails |
| No keys in production → the form is replaced by the support address, and someone is alerted | a dead form looks like a quiet week |
| A wrong secret is **our** fault, not a bot: alert on `invalid-input-secret` and `sitekey-secret-mismatch` | every visitor is refused and it reads as an attack |

### ✅ Prove it on the live site
Tests run against a fake widget, so they cannot show that production works. After each deploy that touches a form, a key or the CSP:

| Check | Expect |
|---|---|
| Open the page, touch nothing | no request to `hcaptcha.com` |
| Click into the first field | `js.hcaptcha.com` loads, no CSP error in the console |
| Post a **complete** form with no token | `403` |
| Post a **complete** form with a made-up token | `403` |
| A person sends one real form | the row exists and the mail arrives |

- Complete, because an incomplete form is refused for its empty fields first and proves nothing about the captcha.
- An agent does the first four. It never solves a captcha, nor pays for a solve: the last row is a person's.

## Frontend: load on touch, solve on submit
Plain DOM, so it works in any framework: call `protectForm` when the form mounts. `render=explicit` turns automatic rendering **off**, so the widget is rendered by hand: a bare `<div class="h-captcha">` would stay empty.

```ts
// load-hcaptcha.ts — resolves once the API is ready, safe to call N times
type Hcaptcha = {
  render(into: HTMLElement, params: { sitekey: string; size: "invisible" }): string;
  execute(widgetId: string, options: { async: true }): Promise<{ response: string }>;
  reset(widgetId: string): void;
};
declare global {
  interface Window { hcaptcha?: Hcaptcha; hcaptchaReady?: () => void }
}

let pending: Promise<Hcaptcha> | null = null;

export function loadHcaptcha(): Promise<Hcaptcha> {
  if (window.hcaptcha) return Promise.resolve(window.hcaptcha);
  pending ??= new Promise<Hcaptcha>((resolve, reject) => {
    window.hcaptchaReady = () => resolve(window.hcaptcha!);
    const s = document.createElement("script");
    s.src = "https://js.hcaptcha.com/1/api.js?onload=hcaptchaReady&render=explicit";
    s.async = true;
    s.onerror = () => {
      pending = null; // the next call tries again
      s.remove();
      reject(new Error("Failed to load hCaptcha"));
    };
    document.head.appendChild(s);
  });
  return pending;
}
```

```ts
// protect-form.ts — `box` is an empty <div> beside the form, not inside it
import { loadHcaptcha } from "./load-hcaptcha";

type Say = (outcome: "sent" | "refused" | "unavailable") => void;

export function protectForm(form: HTMLFormElement, box: HTMLElement, sitekey: string, say: Say) {
  const start = async () => {
    const api = await loadHcaptcha();
    return { api, id: api.render(box, { sitekey, size: "invisible" }) };
  };
  let widget: ReturnType<typeof start> | null = null;
  const ready = () => {
    widget ??= start().catch((err) => {
      widget = null; // the next try starts again
      throw err;
    });
    return widget;
  };
  // Nothing loads with the page: the first touch of a field does it.
  form.addEventListener("focusin", () => void ready().catch(() => {}), { once: true });

  let sending = false;
  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (sending) return;
    sending = true;
    try {
      const { api, id } = await ready();
      try {
        const { response } = await api.execute(id, { async: true }); // a puzzle only when in doubt
        const answer = await fetch(form.action, {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ ...Object.fromEntries(new FormData(form)), captchaToken: response }),
        });
        if (answer.ok) form.reset(); // refused: what was typed stays
        say(answer.ok ? "sent" : "refused");
      } finally {
        api.reset(id); // a token works once, so a second try needs a new one
      }
    } catch {
      say("unavailable"); // closed the puzzle, provider or network down: show the support address
    } finally {
      sending = false;
    }
  });
}
```

## Backend verification (Bun / Node)
**Always verify server-side**, before the row and before the mail. `AbortSignal.timeout` keeps a hung hCaptcha from holding your request. **Fail closed**: any error means "not verified".

```ts
// verify-hcaptcha.ts
const SECRET = process.env.HCAPTCHA_SECRET!;
const SITE_KEY = process.env.HCAPTCHA_SITE_KEY!;
const HOSTNAME = process.env.PUBLIC_HOSTNAME!; // "www.example.com"
const OUR_FAULT = ["missing-input-secret", "invalid-input-secret", "sitekey-secret-mismatch"];

export async function verifyHcaptcha(token: string, remoteIp?: string): Promise<boolean> {
  if (!token) return false;
  const body = new URLSearchParams({ secret: SECRET, response: token, sitekey: SITE_KEY });
  if (remoteIp) body.set("remoteip", remoteIp);

  try {
    const res = await fetch("https://api.hcaptcha.com/siteverify", {
      method: "POST",
      body, // URL-encoded: siteverify does not read JSON
      signal: AbortSignal.timeout(5000), // never hang on a flaky upstream
    });
    if (!res.ok) return false;
    const data = (await res.json()) as {
      success?: boolean;
      hostname?: string;
      "error-codes"?: string[];
    };
    const ours = data["error-codes"]?.find((code) => OUR_FAULT.includes(code));
    if (ours) console.error(`hCaptcha refuses every visitor: ${ours}`); // alert on this one
    // "not-provided" is what hCaptcha answers while a site sees unusually many challenges.
    return data.success === true && [HOSTNAME, "not-provided"].includes(data.hostname ?? "");
  } catch {
    return false; // network error, timeout, bad JSON → not verified
  }
}
```

| Field | Sent | Notes |
|---|---|---|
| `secret` | required | server-only key, never shipped to client |
| `response` | required | the token; works **once**, and only for a short time |
| `sitekey` | recommended | the key you expect, so a solve for another site is refused |
| `remoteip` | recommended | the caller's IP, from the header your ingress sets |

As of 2027-01: [verify the response](https://docs.hcaptcha.com/#verify-the-user-response-server-side).

## 🤖 AI-testability escape hatch
CAPTCHA is **anti-bot, not auth.** It exists to slow down automated abuse — it does *not* establish who you are. That makes it safe to bypass *verification only* for trusted test automation, while every real security control still runs.

The problem: Playwright / [MCP](../ai-agents/tools-and-mcp.md) agents can't solve hCaptcha, so they can't test login. The fix: a `?debug-ai=true` query param that skips **captcha verification only**, gated behind an env flag so it is **OFF in production**.

What the bypass does *not* touch:
- The widget **still renders** → no DOM drift, tests see the real page.
- Credentials are **still checked** → wrong password still fails.
- Rate limits and account lockouts **still apply**.
- Auth, sessions, CSRF — all unchanged.

```ts
// inside the login handler
const ALLOW_AI_DEBUG_LOGIN = process.env.ALLOW_AI_DEBUG_LOGIN === "true";

async function checkCaptcha(req: Request, token: string): Promise<boolean> {
  const url = new URL(req.url);
  const debugBypass = ALLOW_AI_DEBUG_LOGIN && url.searchParams.get("debug-ai") === "true";

  // escape hatch: skip CAPTCHA verification only — auth still runs below
  if (debugBypass) return true;

  return verifyHcaptcha(token, clientIp(req)); // the ingress' header, never a raw X-Forwarded-For
}

// usage
async function login(req: Request, creds: Credentials, token: string) {
  if (!(await checkCaptcha(req, token))) {
    return json({ error: "captcha_failed" }, 403);
  }
  // credentials, rate limit, lockout, session — all still enforced
  return authenticate(creds);
}
```

Why this is the right shape: the widget keeps rendering so your test exercises the exact production UI; only the unsolvable-by-machine step is short-circuited. See [make your app AI-debuggable](../writing-for-agents/memory-and-mcp.md) for the broader pattern, and [Playwright / tool access](../ai-agents/tools-and-mcp.md) for how agents drive the browser.

For tests that should run the whole path, hCaptcha publishes [test keys](https://docs.hcaptcha.com/#integration-testing-test-keys) that always pass. `siteverify` then answers the hostname `dummy-key-pass`, so set `PUBLIC_HOSTNAME` to that there. Test environment only.

## Rules
- **No public form without it.** A new form ships with its captcha in the same PR → [checklist](#-public-site-checklist).
- **WCAG 3.3.8 (accessible auth):** image-pick passes AA; text/math puzzles fail; never block paste → [accessibility.md](accessibility.md).
- **Verify server-side, always.** The client token is a claim, not proof.
- **Fail closed.** Timeout, network error, malformed response → treat as not verified.
- **Never trust the client.** A present `h-captcha-response` means nothing until siteverify confirms it.
- **Keep the secret server-only.** Site key is public; secret is not.
- **Env-gate the bypass and keep it OFF in prod** (`ALLOW_AI_DEBUG_LOGIN` unset/false). Bypass skips *verification only*, never auth.
- **Always `AbortSignal.timeout`** the verify call so a flaky upstream can't hang requests.
