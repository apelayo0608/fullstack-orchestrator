# Client: Next.js (App Router)

Use for SSR/SEO needs. Spec: `references/architecture.md` §6 (Next variant: `rewrites()` for `/api`, keep the Express API separate, Server Components fetch through the same API client rules). Session cookie checks run on the API; middleware is a UX redirect, never the security boundary. `NEXT_PUBLIC_*` ships to the browser: no secrets.

- CSP on by default: `middleware.ts` generates a nonce per request and sets `Content-Security-Policy` with `script-src 'self' 'nonce-<n>' 'strict-dynamic'` (plus `'unsafe-eval'` only when `NODE_ENV=development`) and the other directives from `references/security.md` §4; pass the nonce to the root layout through a request header. Set the other SPA headers in `next.config` `headers()`.
- Mobile: mobile-first, same rules as `references/architecture.md` §4.7. Export `viewport` from the root layout with `viewportFit: "cover"` and never `userScalable: false`; use `dvh`, not `vh`.
- UI quality: match `.orchestrator/design.md` and the approved screen; theme tokens in the platform's theme system, never literal colours or sizes in views; designed loading, empty and error states. Spec: `references/ui-quality.md`.
