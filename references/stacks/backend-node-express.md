# Backend: Node/TypeScript + Express 5 (default)

Templates available: `templates/server/` → `apps/api/`; scaffold with `scripts/scaffold-resource.sh`. Full spec: `references/architecture.md` §2-§4 and `references/security.md`. Static rules in `check.sh` apply.
Test command: `npm run typecheck && npm run lint && npm test` (vitest + supertest).

Hardening and rate limits (`security.md` §4, §4.1) are in the templates; copy them as they are:
- `interface/http/middleware/rate-limit.ts`: `express-rate-limit@8` limiters for every row of the §4.1 table (`RATE_LIMIT_POLICY`), IP keys via `ipKeyGenerator`, account keys as a blind index of the email, session-keyed limiters after `requireAuth`, forgot-password over the limit answering 202. Several API instances: pass `store: (prefix) => new RedisStore({ sendCommand, prefix })` from `rate-limit-redis`.
- `security-headers.ts` (helmet with the API CSP, HSTS, `no-store`), `request-id.ts`, `require-json.ts` (415), `same-origin-writes.ts` (passes cookie-less native clients), `require-auth.ts` (cookie or Bearer), `server.ts` (`hardenServer` timeouts, called in `main.ts`).
- `app.ts` wires them in order and takes `trustProxy` (`TRUST_PROXY`: hop count or proxy addresses, never `true`) and `hsts`.
- `tests/rate-limit.test.ts` covers the limits and headers.
- `check.sh` flags `trust proxy` set to `true` and `/api` routers mounted without `limits.user`.
