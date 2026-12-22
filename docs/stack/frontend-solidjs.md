# ⚡ Frontend — SolidJS + Bun

SolidJS is the default web UI: React-like ergonomics, fine-grained reactivity, tiny bundles, fast HMR. Build with Bun.

## Pick the right Solid flavor
| App type | Tooling |
|---|---|
| **Closed platform behind login** (dashboard, wallet, admin) | **SPA** — Solid + **Vite** + `@solidjs/router` |
| **Public site** for SEO (marketing, content, blog, docs) | **SSR/SSG** — **SolidStart** 2 on **Vite** |
| Browser extension | **WXT** (`@wxt-dev/module-solid`) |

### The rule: SSR is only for SEO
- **SSR exists to get content crawled and to render fast for first-time visitors.** Use it for **public** pages → [../frontend-craft/seo.md](../frontend-craft/seo.md).
- **Anything behind a login is a SPA — no SSR.** There's no SEO value behind auth (crawlers never see it), so SSR only adds server complexity, session/auth-on-the-server headaches, and a render path you don't need. Ship a static SPA shell, fetch data client-side with [TanStack Query](#conventions).
- A product often has **both**: an SSR marketing site *and* a SPA app — separate `apps/` in the [monorepo](../architecture/monorepo.md) (e.g. `apps/marketing` SSR, `apps/dashboard` SPA).

Deps: `solid-js`, `@solidjs/router`, `@tanstack/solid-query` (server state), `tailwindcss`.

## App structure (SPA)
```
apps/dashboard/src/
├── main.tsx            # mount
├── App.tsx            # root + router
├── lib/
│   ├── routes.ts      # lazy route table
│   └── query.ts       # TanStack Query client
├── routes/            # one file per route
├── components/        # shared UI
├── i18n.ts            # → ../frontend-craft/i18n.md
└── styles.css
```

## Lazy route table — keep initial JS small
```tsx
// lib/routes.ts
export const ROUTE_TABLE = [
  { path: "/",      component: lazy(() => import("../routes/Onboarding")) },
  { path: "/repos", component: lazy(() => import("../routes/Repos")) },
];

// App.tsx
export function App() {
  return (
    <Router>
      {ROUTE_TABLE.map((r) => <Route path={r.path} component={r.component} />)}
    </Router>
  );
}
```

## SSR with SolidStart
```json
{ "scripts": { "dev": "vite dev", "build": "vite build", "start": "node .output/server/index.mjs" },
  "dependencies": { "@solidjs/start": "^2", "@solidjs/router": "^1", "vite": "^8", "nitro": "^3.0.260610-beta", "solid-js": "^1.9" } }
```
`vite.config.ts` loads the `solidStart()` and `nitro()` plugins. As of 2026-12 stay on `solid-js` 1.9 and router 1: SolidStart 2.2 does not accept their 2.x.

## Extension with WXT

| Trap | Do |
|---|---|
| tabs already open keep a dead content script after a reload or a re-enable | at worker start, message each matching tab and `executeScript` only where nobody answers. Run on Chromium 159: one injection after a reload and a re-enable, none after a worker restart. `onInstalled` alone misses the re-enable. Needs `scripting` and access to that host (`host_permissions`, or an optional one the user granted): query only those tabs, elsewhere the call fails |
| the service worker dies after ~30 s idle | persist state as it changes, never in a module variable |
| `<all_urls>` as a **required** permission makes Chrome hold back even the static hosts | keep it optional, ask when needed |
| the OAuth redirect changes with the extension id | pin the manifest `key` in development; leave it out of the store upload |

```ts
// wxt.config.ts
export default defineConfig({
  srcDir: "src",
  modules: ["@wxt-dev/module-solid"],
  manifest: {
    side_panel: { default_path: "sidepanel/index.html" },
    permissions: ["sidePanel", "storage", "scripting", "activeTab", "tabs"],
  },
  vite: () => ({ build: { target: "esnext", minify: "esbuild" } }),
});
```

## Conventions
- **Server state** via TanStack Query — never hand-roll fetch caches.
- **Styling** via Tailwind + semantic CSS variables → [../frontend-craft/theming-dark-mode.md](../frontend-craft/theming-dark-mode.md).
- **Components are SRP** — one component, one job; lift shared ones to `packages/ui`.
- **Test** with `@solidjs/testing-library` + `bun test` → [../architecture/testing.md](../architecture/testing.md).
- **i18n / dates / money** are cross-cutting → [../frontend-craft/](../frontend-craft/README.md).
