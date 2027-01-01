# 🎨 Frontend Craft

Cross-cutting concerns that make a UI feel professional and work for real users everywhere. Stack-agnostic patterns (examples in SolidJS) you'll want in nearly every app.

| File | Topic |
|---|---|
| [i18n.md](i18n.md) | 🌍 Internationalization |
| [theming-dark-mode.md](theming-dark-mode.md) | 🌗 Auto theme & dark mode with CSS variables |
| [dates-money-timezones.md](dates-money-timezones.md) | 🕰️ Per-user timezones · 💰 currency formatting |
| [captcha.md](captcha.md) | 🛡️ **Public forms** — captcha on every one, rate limit, honeypot, CSP, the live check; keeping the app AI-testable |
| [css-scss-craft.md](css-scss-craft.md) | 💅 CSS3 + SCSS showcase: animations, gradients, tokens, modern CSS |
| [pwa-offline.md](pwa-offline.md) | 📲 PWA, responsive, web workers & offline-first |
| [assets-optimization.md](assets-optimization.md) | 🗜️ Optimized images/video/WebP & fonts, optimize-before-commit |
| [seo.md](seo.md) | 🔍 SEO: meta, Open Graph, JSON-LD, sitemap, media, Core Web Vitals |
| [design-taste.md](design-taste.md) | 🧑‍🎨 Anti-AI-slop taste — a distinct direction per app, banned defaults |
| [design-md.md](design-md.md) | 🎨 `DESIGN.md` — each app's design identity, read by agents before UI work |
| [design-review-loop.md](design-review-loop.md) | 🔍 Critique → audit → polish → harden, screenshot-driven |
| [design-directions.md](design-directions.md) | 🎭 **a catalog of distinct directions** — palette, type pairing, depth, motion per recipe; siblings pick different ones |
| [motion-and-delight.md](motion-and-delight.md) | ✨ Motion & delight — what to animate, easing/duration tables, micro-interactions, bolder/quieter dials |
| [ux-copy.md](ux-copy.md) | ✍️ UX copy, onboarding & clarity — voice per app, microcopy rules, empty states, cutting words |
| [adaptive-ui.md](adaptive-ui.md) | 📐 Adaptive UI — responsive, touch, iOS/Material deltas, UI performance |
| [reference-image-design.md](reference-image-design.md) | 🖼️ Reference-image-first design — generate divergent mockups, then build to match |
| [brand-identity.md](brand-identity.md) | 🏷️ Brand identity per app — strategy, logo/icon/favicon, OG images, brand kit checklist |
| [accessibility.md](accessibility.md) | ♿ WCAG 2.2 AA floor — native elements, focus, live regions, forms, keyboard, web↔SwiftUI↔Compose, axe + manual |

## 👀 Let the agent SEE the UI — Playwright MCP (headless)
A coding agent can't make a web app *look nice* if it's working blind. Give it eyes: wire up [microsoft/playwright-mcp](https://github.com/microsoft/playwright-mcp) (headless) so the agent can open the running app, navigate, screenshot, read the accessibility tree, and iterate on the visual result.
```bash
claude mcp add playwright -- npx -y @playwright/mcp@0.0.86 --headless   # pin exact → ../writing-for-agents/mcp-json.md
```
- The loop becomes **change → screenshot → compare → refine**, not change → hope.
- Headless runs fine on a [Linux dev VPS](../developer-experience/dev-vps.md) with no display.
- On test and staging use the [captcha's test keys](captcha.md#-ai-testability-escape-hatch), so the agent can reach authed pages.
- More on driving browsers as a tool: [../ai-agents/tools-and-mcp.md](../ai-agents/tools-and-mcp.md).

## The baseline every app ships with
- **i18n from day one** — even if it's one locale, structure for many.
- **Auto dark mode** — respect `prefers-color-scheme`, allow an override, persist it.
- **Locale- and timezone-correct dates & money** — never hardcode a format or assume a timezone.
- **CAPTCHA where bots hit you** — with test keys on staging so [agents can still test the app](../writing-for-agents/memory-and-mcp.md#make-your-app-ai-debuggable).
- **Design tokens** — semantic CSS variables, not hardcoded colors.
- **Responsive + installable** — mobile-first fluid layouts; PWA, web workers, and offline-first where the use case warrants → [pwa-offline.md](pwa-offline.md).
- **Optimized assets** — WebP/AVIF images, compressed video, subset fonts, optimized *before* commit → [assets-optimization.md](assets-optimization.md).
- **Its own look** — every app gets a distinct, deliberate direction in its own `DESIGN.md`; never the generic AI default → [design-taste.md](design-taste.md) · [design-md.md](design-md.md).
- **SEO baked in** — unique meta, Open Graph, JSON-LD, auto sitemap, fast Core Web Vitals → [seo.md](seo.md).
