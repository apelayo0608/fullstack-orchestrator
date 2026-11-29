# Client: Next.js (App Router)

Use for SSR/SEO needs. Spec: `references/architecture.md` §6 (Next variant: `rewrites()` for `/api`, keep the Express API separate, Server Components fetch through the same API client rules). Session cookie checks run on the API; middleware is a UX redirect, never the security boundary. `NEXT_PUBLIC_*` ships to the browser: no secrets.
