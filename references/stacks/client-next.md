# Client: Next.js (App Router)

Use for SSR/SEO needs. Spec: `references/architecture.md` §6 (Next variant: `rewrites()` for `/api`, keep the Express API separate, Server Components fetch through the same API client rules). Session cookie checks run on the API; middleware is a UX redirect, never the security boundary. `NEXT_PUBLIC_*` ships to the browser: no secrets.

- Mobile: mobile-first, same rules as `references/architecture.md` §4.7. Export `viewport` from the root layout with `viewportFit: "cover"` and never `userScalable: false`; use `dvh`, not `vh`.
- UI quality: match `.orchestrator/design.md` and the approved screen; theme tokens in the platform's theme system, never literal colours or sizes in views; designed loading, empty and error states. Spec: `references/ui-quality.md`.
