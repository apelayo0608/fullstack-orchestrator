# Client: React + Vite SPA (default)

Templates available: `templates/client/` → `apps/web/`. Spec: `references/architecture.md` §5-§7 (TanStack Query for server state, Zustand for UI state, Tailwind v4, Motion with reduced-motion support, Vite proxy `/api → :4000`).

- CSP on by default: `csp.ts` + `vite.config.ts` (dev and `vite preview`), `deploy/nginx.conf` + `deploy/security-headers.conf` (production). Spec: `references/security.md` §4 (SPA headers).
- Mobile: mobile-first, spec in `references/architecture.md` §4.7 (360 px, 44 px targets, `dvh`, safe areas, 16 px inputs). Test at phone viewport.
- UI quality: match `.orchestrator/design.md` and the approved screen; theme tokens in the platform's theme system, never literal colours or sizes in views; designed loading, empty and error states. Spec: `references/ui-quality.md`.
