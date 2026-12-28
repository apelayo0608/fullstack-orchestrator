# Security standards

These defaults are non-negotiable unless the user explicitly overrides one. Templates live in `templates/server/src/` (TypeScript/Express/Postgres). The requirements are stack-independent: on another stack the developer ports the design with that stack's libraries (see `references/stacks/`), and the code samples and names here (`req.actor`, `requireMfa`, `z.strictObject`, `VITE_*`, `$1` placeholders) map to the profile's equivalents.

## 1. AES-256-GCM field encryption (default for sensitive data at rest)

TLS protects data in transit. AES-256-GCM protects sensitive columns at rest, so a database dump, backup or SQL injection does not reveal plaintext.

**Encrypt by default:** PII (email, phone, address, date of birth, government ids), TOTP secrets, third-party OAuth/API tokens, free-text the user would consider private (notes, messages, health or financial data), and anything a brief marks sensitive.
**Hash, never encrypt:** passwords (argon2id), session tokens (SHA-256), OTP and recovery codes (HMAC-SHA256 with `OTP_PEPPER`). These values only ever need comparing, never reading back.
**Leave plaintext:** ids, foreign keys, timestamps, enums, and non-sensitive fields that must be sorted, ranged or full-text searched. If a sensitive field needs equality lookup, add a blind index (§1.4).

### 1.1 Construction (`infrastructure/crypto/aes-gcm.ts`)
- Node `crypto`, `aes-256-gcm`, a **fresh random 12-byte IV per encryption**, 16-byte tag. Never reuse or derive IVs.
- Envelope stored in a `text` column: `v1.<keyId>.<iv>.<tag>.<ciphertext>`, each part base64url.
- **AAD = JSON `["v1", table, column, rowId, ownerId]`.** A ciphertext copied into another row, column or user's record fails authentication. This is the crypto half of IDOR defence.
- Generate `rowId` in the application (UUIDv7) **before** INSERT so it is available for AAD.
- Decryption failures throw a generic `DecryptionError` (no detail about which part failed), surface as 500, and are logged as security events.
- Encryption and decryption happen **only in infrastructure repositories**. Domain and application code see plaintext; controllers never touch envelopes.

### 1.2 Keys (`infrastructure/crypto/key-ring.ts`)
- `DATA_KEYS` = JSON `{keyId: base64(32 random bytes)}`, `DATA_ACTIVE_KEY` = id used for new writes. Key ids match `[A-Za-z0-9_-]{1,32}`.
- Keys come from a secrets manager or KMS in production. `.env` is for local dev only, is git-ignored, and `.env.example` holds placeholders.
- **Rotation:** add a new key → switch `DATA_ACTIVE_KEY` → batch job re-encrypts rows where `needsRotation(envelope)` → remove the old key after the job verifies zero remaining rows. With random 96-bit IVs, stay far below 2^32 encryptions per key.
- Separate keys per purpose: `DATA_KEYS` (encryption), `BLIND_INDEX_KEY` (HMAC lookups), `OTP_PEPPER` (OTP and recovery code hashes), session signing if any. Never reuse one key for two purposes.

### 1.3 Logging and errors
Never log plaintext of encrypted fields, keys, envelopes, OTPs, passwords, session tokens, reset tokens or full request bodies on auth routes. Error responses carry codes, not internals. Server log and audit rules: §6 and §7.

### 1.4 Blind index (`infrastructure/crypto/blind-index.ts`)
`HMAC-SHA256(BLIND_INDEX_KEY, purpose || 0x00 || normalized value)` in a `<column>_bidx` column, with a unique index when the column is unique (e.g. `users.email_bidx`). Normalize first (`normalizeEmail`). Blind indexes allow equality matching only.

## 2. IDOR (Insecure Direct Object Reference)

Every user-owned resource is reachable only by its owner (or an explicitly authorized role), whatever id a client sends.

1. **Owner-scoped repositories.** Methods take the owner and filter in SQL: `findForOwner(id, ownerId)`, `updateForOwner`, `deleteForOwner`, `listForOwner`, each with `WHERE id = $1 AND owner_id = $2`. No unscoped `findById` is reachable from an HTTP handler. Admin access uses a separate repository and use case with its own role check.
2. **Actor from the session only.** `requireAuth` builds `req.actor` from the server-side session. `ownerId`, `userId`, `tenantId`, `role` and `isAdmin` are **never** read from body, query, params or headers.
3. **Strict input schemas.** zod `z.strictObject` rejects unknown keys (mass assignment). DTOs list allowed fields explicitly. Responses map entities to explicit DTOs; never `res.json(row)`.
4. **404 for foreign resources**, identical to "does not exist", so ids cannot be probed. 403 is reserved for role or step-up failures (`mfa_required`).
5. **Nested resources:** verify the parent belongs to the actor (`/notes/:noteId/comments/:id` checks both note ownership and that the comment belongs to that note).
6. **Bulk and batch operations** scope every id: `WHERE id = ANY($1) AND owner_id = $2`. Compare affected count to requested count.
7. **Indirect references:** file keys, signed URLs, export jobs, websocket rooms, background job payloads and webhooks carry or check the owner too. Signed URLs are short-lived and scoped to one object.
8. **Malformed ids** (non-UUID) → 404, never a 500 from Postgres.
9. **Identifiers:** UUIDv7, not sequential integers. This is defence in depth only; it does not replace the checks above.
10. **Optional RLS:** Postgres row-level security with `set_config('app.user_id', $1, true)` per transaction, as a second wall (see migration template).
11. **Tests:** every resource endpoint has a cross-user suite (`templates/server/tests/idor.test.ts`): read, list, update, delete, body-supplied owner, malformed id, no session.

## 3. Authentication and MFA (email OTP + TOTP)

### 3.0 MFA mode (`application/mfa/mfa-policy.ts`)
`MFA_MODE` decides whether login asks for a second factor. It is read once at startup by `loadMfaMode(env)`:
- `off`: the password alone gives a full session (`second_factor = 'none'`); TOTP enrolment and the MFA reset screens are hidden (`mfaEnrolmentOffered`). **Default when `NODE_ENV` is `development` or `test`**, so a fresh app can be signed into without an authenticator or a mail server.
- `optional`: each user decides. Users who enrolled TOTP must enter it; others sign in with the password. Enrolment is offered in account settings.
- `required`: every login needs a second factor (TOTP when enrolled, email OTP otherwise). **Default, and the only accepted value, in every other environment**: startup fails fast on `off` or `optional` unless `NODE_ENV` is `development` or `test`, and a missing `NODE_ENV` counts as production.

The developer turns MFA on in development with `MFA_MODE=required` (or `optional`) in `.env`. The MFA code (TOTP, email OTP, recovery codes, resets, rate limits, audit events) is always built and tested whatever the mode; tests for it set the mode explicitly. Each session stores how it passed MFA (`second_factor`), and `requireMfa(mode)` rejects a `none` session while the mode is `required`, so switching MFA on signs everyone back in through the second factor. Step-up re-authentication asks for a current factor only when the user has one; with MFA off it is the password.

### 3.1 Flow
1. `POST /api/auth/login {email, password}`: look up by `email_bidx`, verify argon2id (constant-time; run a dummy verify for unknown users). Rate-limit per IP and failed attempts per account (§4.1). Then `loginFactors(mfaMode, user)`:
   - methods left to ask: create a **`mfa_pending` session** (`mfa_verified = false`, expiry ≤ 10 min) and return `{ methods }`;
   - no methods (MFA off, or optional without TOTP): create the full session at once (`mfa_verified = true`, `second_factor = 'none'`) and return `{ methods: [] }`. Audit it as a login with `method: none`.
2. With `MFA_MODE=required`, **every login requires a second factor:** TOTP when enrolled, email OTP otherwise (email is always available).
3. `POST /api/auth/mfa/verify {method, code}`: verify, then **rotate the session token** (new token, delete the pending one) with `mfa_verified = true`, `second_factor` set to the method, and a normal expiry. Enrolling TOTP in `optional` mode also rotates the session to `second_factor = 'totp'` and revokes the user's other sessions.
4. All app routes use `requireAuth` + `requireMfa(mfaMode)`. Only `/auth/login`, `/auth/mfa/*` and `/auth/logout` accept a pending session.

### 3.2 TOTP (`application/mfa/totp.service.ts`, `infrastructure/crypto/totp.ts`)
- RFC 6238, SHA-1, 6 digits, 30 s, ±1 step window, 160-bit secret.
- Secret encrypted with AES-256-GCM (AAD `mfa_totp/secret_enc/userId/userId`). It is shown only once at enrolment as an `otpauth://` URI / QR code.
- Enrolment: requires recent re-authentication → unconfirmed secret → user submits a valid code → confirmed → issue 10 recovery codes (high-entropy, HMAC-hashed, shown once).
- **Replay guard:** atomically store the last accepted step; reject any step ≤ it.
- Disabling TOTP or regenerating recovery codes requires re-authentication plus a current factor, and sends an email notice.

### 3.3 Email OTP (`application/mfa/email-otp.service.ts`)
- 6 digits from `crypto.randomInt`, stored as HMAC-SHA256 with `OTP_PEPPER`, 10-minute TTL, single use (atomic consume), max 5 attempts (increment before compare), issuing a new code invalidates older ones.
- Send rate limit: 3 per 15 min per user and 10 per IP (§4.1). Verify attempts: 10 per 15 min per user, which is also the brute-force guard for TOTP. The address comes from the pending session's user, never from the request.
- Email body contains the code and no clickable login link.

### 3.4 Sessions and cookies
- Opaque 256-bit random token in cookie `__Host-sid`: `HttpOnly; Secure; SameSite=Lax; Path=/`, no `Domain`. The DB stores `sha256(token)` only.
- Rotate the token on login, MFA success and privilege change. Logout deletes the server row. Idle and absolute timeouts are enforced server-side.
- No JWTs in localStorage. No tokens in Zustand or any JS-readable storage. Native mobile apps use the same token as a Bearer header from secure storage (§4.2).

### 3.5 Passwords
argon2id (`argon2` package, library defaults or stronger), minimum 12 characters, check against a breached-password list if available, and no composition rules beyond length.

### 3.6 Forgot and reset password (always included when password login exists)
- `POST /api/auth/password/forgot {email}` is anonymous and **always answers 202 with the same body**, whether or not the account exists, and does comparable work either way (dummy token generation) so neither the response nor its timing reveals accounts. Look up by `email_bidx`; only `active` users get a token. Strict rate limit per IP and per account (§4.1: 3 requests / 15 min / account; extra requests get the same 202 and do nothing).
- Token: 256-bit random, only `SHA-256(token)` stored (`password_resets`: user, purpose `reset|invite`, expiry, `consumed_at`). Reset TTL 30 min, invite TTL 72 h. A new request invalidates earlier tokens. The emailed link carries the token in the **URL fragment** (`/reset-password#token=...`) so it never reaches server logs or `Referer`; the reset page sends `Referrer-Policy: no-referrer`. The link base comes from validated config, never from the request `Host`.
- `POST /api/auth/password/reset {token, newPassword}`: consume atomically (single use, unexpired), one generic error for unknown, used and expired tokens, apply the password rules (§3.5), then **delete all of the user's sessions** and email a "your password was changed" notice. Reset **never** logs the user in and never bypasses or disables MFA: the next login still needs the second factor.
- Logged-in `POST /api/me/password` requires the current password and an MFA-verified session, and revokes all sessions afterwards.
- Never put the token, the new password or the email in logs or audit metadata. Emails sent contain no password and no OTP.

### 3.7 User management
- **Self-service** (`/api/me`, owner = actor): view and edit own profile (name and email stored encrypted), change password, list and revoke own sessions (`WHERE id = $1 AND user_id = $2`, foreign id → 404).
- **Admin console** (`/api/admin/users`): `requireAuth` + `requireMfa` + `requireRole('admin')` on the router **and** `assertAdmin(actor)` inside every use case. Operations: list (keyset pagination, bounded limit, search by blind index), invite (creates an `invited` user with no password plus an invite token), disable and enable, change role, force logout, reset MFA (see "MFA reset" below).
- Admin access uses its **own repository and use cases**, never the owner-scoped ones. Responses use explicit DTOs (id, email, name, role, status, createdAt); never password hashes, MFA data or session tokens.
- Guards: an admin cannot change their own role or status; the **last active admin** cannot be demoted or disabled (check inside a transaction that locks the admin rows, so two concurrent requests cannot both succeed); disabling a user, changing their role and resetting their MFA delete their sessions; `requireAuth` rejects users who are not `active`. Roles and admin flags are only ever set through these use cases, never from a request body on any other route.
- Every admin action writes an audit row (§6) in the same transaction as the change.

#### MFA reset (part of user management, always included)
- **Self-service, logged in** (`POST /api/me/mfa/reset`): requires an MFA-verified session plus step-up re-authentication (current password **and** a current TOTP or recovery code, checked within the last 5 minutes). Deletes the TOTP secret and all recovery codes, revokes every other session, and starts a fresh enrolment (§3.2: new secret, confirm with a code, 10 new recovery codes shown once).
- **Lost device, not logged in:** the user signs in with password plus a **recovery code** (single use, HMAC-hashed, §3.2) or the email OTP; that session may only reach the enrolment endpoints until a new TOTP is confirmed. There is no "reset MFA" link by email alone, and password reset (§3.6) never removes MFA.
- **Admin reset** (`POST /api/admin/users/:id/mfa/reset`): admin role + MFA + step-up re-authentication of the admin; not allowed on their own account (use self-service); target must exist (404 otherwise). Deletes the target's TOTP secret and recovery codes and **all** their sessions in one transaction with the audit row. The target's next login falls back to email OTP and then forces TOTP re-enrolment when TOTP is required by policy. Optionally require a second admin's approval for admin accounts.
- Every reset emails the account owner a notice (no codes or links in it), is rate-limited (step-up limiter, §4.1), and is audited (`mfa.reset` self-service, `admin.user.mfa_reset` by admin) with the method used in `metadata.method`. Never log or audit the secret, the codes or the `otpauth://` URI.

## 4. Baseline API hardening
Express templates: `interface/http/app.ts` wires all of this; middleware lives in `interface/http/middleware/` and `interface/http/server.ts`. Other stacks use the equivalents named in their profile (`references/stacks/backend-*.md`).
- **Headers** (`security-headers.ts`): API CSP `default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'`, HSTS (2 years, `includeSubDomains`) in production, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `X-Frame-Options: DENY`, CORP and COOP `same-origin`, a restrictive `Permissions-Policy`, `Cache-Control: no-store` on every API response, no `X-Powered-By`.
- **SPA headers (CSP on by default)** are set where the SPA is served. Production CSP: `default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data: blob:; font-src 'self' data:; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'; upgrade-insecure-requests`, plus HSTS, `nosniff`, `X-Frame-Options: DENY`, COOP `same-origin`, the same `Permissions-Policy`, `Referrer-Policy: strict-origin-when-cross-origin` (`no-referrer` on the reset-password page).
  - Vite templates ship it: `templates/client/csp.ts` (the policy) is sent by `vite.config.ts` from the dev server and `vite preview`, and by `templates/client/deploy/nginx.conf` + `security-headers.conf` in production (Caddy: the same values in a `header` block). Dev adds only what HMR needs (`'unsafe-inline'` scripts and styles, `ws:`/`wss:`); `vite preview` runs the production policy, so run it before shipping.
  - Never add `'unsafe-inline'` or `'unsafe-eval'` to production `script-src`, a CDN host, or `*`. A new origin (an analytics or error-reporting endpoint, a payment iframe) is added to the one directive that needs it, in `csp.ts` and `security-headers.conf` together, and named in the task's report. A library that injects `<style>` tags needs a nonce or hash, not `'unsafe-inline'`.
  - Next.js: a per-request nonce CSP set in `middleware.ts` (`script-src 'self' 'nonce-…' 'strict-dynamic'`, other directives as above), read in the root layout with `headers()`.
  - CSP violations show as console errors, which `ui-gate.sh` fails on.
- **Bodies:** JSON only on writes (`require-json.ts`, otherwise 415), `express.json({ limit: '100kb', strict: true })`, larger limits only on the specific routes that need them.
- **Timeouts** (`server.ts`, `hardenServer`): `headersTimeout` 20 s, `requestTimeout` 30 s, bounded header count and requests per socket, against slowloris-style connection hogging.
- **Request id** (`request-id.ts`): every request gets one, returned as `X-Request-Id` and written to logs (§7) and audit rows (§6). An upstream id is reused only from a trusted proxy and only if it matches `[A-Za-z0-9._-]{8,64}`.
- **Rate limits:** §4.1.
- CSRF: SameSite cookies **plus** `sameOriginWrites` (Origin / Sec-Fetch-Site check on unsafe methods). A request with no session cookie and neither header comes from a native client and passes (§4.2).
- CORS: none in dev (the Vite proxy makes requests same-origin). In production prefer same-origin hosting; otherwise use an explicit origin allowlist with `credentials: true` and never `*`.
- SQL only through parameterized queries (`$1…`). No string-built SQL, including `ORDER BY`. Map sort fields through an allowlist.
- Validate every input with zod at the HTTP edge. Validate env config at startup and fail fast.
- Central error handler: domain errors → status codes, everything else → `500 {error:'internal_error'}`. No stack traces or SQL in responses.
- File uploads: size limits, type sniffing, random storage keys, never served from the app origin without `Content-Disposition`.
- Dependencies: lockfile committed, `npm audit` clean of high and critical issues.

### 4.1 Rate limiting (always included)
Use the stack's own rate-limit library (named in each backend profile); never hand-roll counters in route code. Express: `express-rate-limit` (`middleware/rate-limit.ts`, policy in `RATE_LIMIT_POLICY`).

| Limiter | Key | Limit | Over the limit |
|---|---|---|---|
| All `/api` | IP | 300 / min | 429 |
| Signed-in app routes | user id | 120 / min | 429 |
| Login | IP | 30 / 15 min | 429 |
| Login | account | 5 **failed** / 15 min | 429 |
| MFA verify (TOTP, email OTP, recovery code) | user id | 10 / 15 min | 429 |
| Email OTP send | IP and user id | 10 and 3 / 15 min | 429 |
| Forgot password | IP | 10 / 15 min | 429 |
| Forgot password | account | 3 / 15 min | **same 202 as a real request** (dropped silently) |
| Reset password (token submit) | IP | 10 / 15 min | 429 |
| Step-up re-auth (MFA reset, password change, TOTP disable) | user id | 5 **failed** / 15 min | 429 |

- **Keys.** IP = client address with IPv6 grouped by /56 (one user owns a whole prefix). Account = HMAC of the normalized email under `BLIND_INDEX_KEY` with its own purpose (`ratelimit.account`), so the limiter store never holds an address. User id comes from the server session, so session-keyed limiters run **after** `requireAuth`; a limiter that finds no actor is a wiring bug and fails closed.
- **Failures only.** "Failed" limits count only rejected attempts where the library supports it; where it cannot, counting every attempt on that key is acceptable.
- **Account limits are not lockouts.** They throttle guessing on one account across every IP without disabling the account; the owner can still log in after the window. Hard lockouts let anyone lock a victim out and are not used.
- **Why both IP and account:** per-IP alone falls to a botnet rotating addresses; per-account alone lets one IP spray many accounts. Mobile carriers put many users behind one IP (CGNAT), so per-IP auth limits stay loose and the per-account and per-user limits do the real work.
- **Proxy trust.** Per-IP limits are only as good as `req.ip`. Set `trust proxy` (`TRUST_PROXY`) to the hop count or proxy addresses in front of the app, and `false` when clients connect directly. Never `true` and never a blanket "trust all forwarded headers": clients could then send `X-Forwarded-For` to get a fresh limit each request.
- **Shared store.** In-memory stores are per process. With more than one API instance, use a shared store (Redis, or the stack's distributed backend) so a limit is global. Auth limiters fail closed when the store is unreachable; the general `/api` limiter fails open.
- **Responses.** 429 `{error:'rate_limited'}` with `Retry-After` and the standard `RateLimit` / `RateLimit-Policy` headers. Clients show "Too many attempts, try again in N minutes" from `Retry-After` and never retry automatically on 429.
- **Signals.** Each rejection is logged as `security.rate_limited` with the limiter name (no email, no body), and auth-route rejections are audited (§6). Repeated trips from one key are an alerting signal.
- **Tests.** `templates/server/tests/rate-limit.test.ts`: the account limit trips, holds across rotating IPs and does not block other accounts; forgot-password stays 202; headers are present.

### 4.2 Native mobile clients
React Native, Flutter, Android and iOS apps have no browser cookie jar and send no `Origin`.
- Login and MFA return the same opaque session token in the body when the client asks for it (e.g. `{ "client": "native" }`); the app keeps it in Keychain / Keystore / `expo-secure-store` / `flutter_secure_storage` and sends `Authorization: Bearer <token>`. The server stores only `SHA-256(token)`, as for cookies (§3.4), with the same idle and absolute timeouts, rotation on MFA success and server-side revocation.
- `requireAuth` accepts the cookie first, then the Bearer header; both map to the same session row. Never JWTs with long lifetimes, and never tokens in plain storage or logs.
- CSRF does not apply to a request that carries no cookie, so `sameOriginWrites` lets through a write that has no session cookie and neither `Origin` nor `Sec-Fetch-Site` (no browser sends a cross-site write without `Origin`).
- Rate limits are the same; the per-account and per-user ones matter most because many phones share one carrier IP.

## 5. Frontend
- No secrets in client code or `VITE_*` env vars (they are public).
- Render user content as text. Do not use `dangerouslySetInnerHTML`; if HTML is unavoidable, sanitize with DOMPurify.
- Every authorization decision happens on the server; client checks are UX only.
- Clear the TanStack Query cache on logout and on 401.

## 6. Audit logging (always included)
Who did what, to what, from where, and whether it worked. It is a security record, separate from the server log (§7).
- **Append-only table** `audit_logs`: `id` (UUIDv7), `occurred_at`, `actor_id` (nullable, no foreign key so rows outlive users), `actor_role`, `action`, `outcome` (`success|failure`), `target_type`, `target_id`, `ip`, `user_agent`, `request_id`, `metadata` (jsonb), `prev_hash`, `hash`. A trigger rejects UPDATE, DELETE and TRUNCATE, and the app's database role has INSERT and SELECT only. Retention is handled by a separate maintenance role that archives, never by the app.
- **Tamper evidence:** `hash = SHA-256(prev_hash || canonical JSON of the row)`, appends serialised (advisory lock). A `verifyChain` job (daily, and on demand by an admin) recomputes it and alerts on a break.
- **Same transaction:** admin and security state changes (role, status, sessions, MFA reset, password change) write their audit row in the same transaction as the change, so neither exists without the other. Events with no state change (failed login, forgot password, audit views) go through a standalone `AuditLogger.record`; a failed write is logged loudly and, for anonymous events, does not fail the request.
- **Always audit:** login success and failure, MFA verify and failure, lockouts and rate-limit trips on auth routes, logout, password forgot, reset and change, invite acceptance, TOTP enrol, disable and recovery-code regeneration, MFA reset (self-service and admin), session revoke, every admin user action, audit-log views and exports, decryption failures.
- **No sensitive data:** people are referenced by id only. `metadata` is an allowlist of scalar keys (`from`, `to`, `method`, `reason`, `count`, `status`, `role`, `filter`), enforced in code. Never passwords, tokens, OTPs, secrets, envelopes, request bodies, or email addresses and names.
- **Read access:** `GET /api/admin/audit-logs` only for admins with MFA: keyset pagination, bounded limit, allowlisted filters (actor, action, target, date range) as bound parameters. Viewing and CSV export are themselves audited; exports neutralise spreadsheet formulas (`=`, `+`, `-`, `@` prefixes). A user may see only their own security events through an owner-scoped `/api/me/activity`.
- Actor, role, IP and request id come from the server session and request, never from the body.

## 7. Server logs (always included)
Operational logs for debugging and incident response. They are not the audit record (§6) and must not duplicate its job.
- **Structured JSON** logger behind a port (pino or the stack's equivalent): timestamp, level, request id, method, route pattern, status, duration, user id. No request or response bodies, no query strings, no `Authorization` or `Cookie` headers. A redaction list covers passwords, tokens, OTPs, secrets, envelopes and email addresses. Unhandled errors and security events (decryption failure, lockout, audit write failure) are logged with stable event names. No `console.log` in server code. Never log plaintext of encrypted fields (§1.3).
- **One file per day**, named by date (UTC): `app-YYYY-MM-DD.log`, plus `error-YYYY-MM-DD.log` for `error` and above. Today's file stays plain so it can be tailed.
- **Compressed archives:** when a day ends (and on startup for any missed day) its files are compressed and the plain file removed. `LOG_ARCHIVE_FORMAT=gz` (default, Linux gzip, `app-YYYY-MM-DD.log.gz`) or `zip` (`app-YYYY-MM-DD.zip`). Write to a temporary name and rename, verify the archive, then delete the source. Archiving runs asynchronously and never blocks requests; a failure is logged and retried next day. Old archives are deleted after `LOG_RETENTION_DAYS` (default 30).
- **Stored outside the website:** `LOG_DIR` is an absolute path validated at startup (fail fast otherwise) and must be outside the repository, the app directory and any static or web root, e.g. `/var/log/<app>`. Directory mode `0700`, files `0600`, owned by the app user. No route, static handler or reverse-proxy location may serve it. Docker: a named volume or host bind mount at `/var/log/app`, never baked into the image (`references/delivery.md`).
- Variables in `.env.example` and startup validation: `MFA_MODE` (commented out in `.env.example`, with the note that it defaults to off in development and must be required in production), `LOG_DIR`, `LOG_LEVEL`, `LOG_RETENTION_DAYS`, `LOG_ARCHIVE_FORMAT`. Production logs are also shipped to central storage when the project has one.

## Reviewer checklist
- [ ] **IDOR / ownership:** every query on user-owned data filters by the actor's id inside SQL; no unscoped lookup is reachable from a handler; nested and bulk paths are scoped; foreign resources return 404.
- [ ] **Actor source:** owner, user or role ids come only from `req.actor`; no body, query or param can set or override them; zod schemas are strict.
- [ ] **Cross-user tests:** each new or changed resource endpoint has read, list, update, delete, body-owner, malformed-id and no-session tests.
- [ ] **Encryption:** sensitive fields use `FieldEncryptor` with AAD `[table, column, rowId, ownerId]` matching the real row; a random IV each time; no plaintext copies, logs or responses beyond the intended DTO; passwords, OTPs and tokens are hashed, not encrypted.
- [ ] **Keys and secrets:** no keys, peppers, passwords or tokens in code, tests, fixtures, logs or `VITE_*` vars; new env vars appear in `.env.example` with placeholders and in startup validation.
- [ ] **MFA and session:** protected routes require `requireAuth` + `requireMfa(mfaMode)`; `MFA_MODE` comes from `loadMfaMode` (off by default only in development/test, startup refuses anything but `required` elsewhere) and is never read per request from the client; password-only sessions carry `second_factor = 'none'` and stop working when the mode is `required`; TOTP replay guard and ±1 window; email OTP TTL, attempts, single use and rate limits; session rotation on login and MFA success; cookie flags correct.
- [ ] **Password reset:** forgot-password answers identically for known and unknown emails (body and timing); tokens are 256-bit, stored hashed, single use, short-lived, one generic error; link token is in the URL fragment; reset revokes all sessions, sends a notice, and does not bypass MFA; per-IP and per-account rate limits.
- [ ] **User management:** admin routes have `requireAuth` + `requireMfa` + role check and the use case re-checks it; admin has its own repository; no self role or status change; last active admin is protected under a lock; disable, role change and MFA reset revoke sessions; DTOs omit hashes and MFA data; self-service session revoke is scoped to the actor.
- [ ] **MFA reset:** self-service reset needs an MFA session plus step-up (password and a current factor); lost-device recovery goes through a recovery code or email OTP into an enrolment-only session; admin reset needs admin role, MFA and step-up, is refused on the admin's own account, and deletes secret, recovery codes and all sessions in one transaction with its audit row; the owner gets a notice; nothing secret is logged.
- [ ] **Audit log:** every action listed in §6 writes a row; admin and security changes audit in the same transaction; table is append-only (trigger plus INSERT/SELECT-only role) with a hash chain and verification; metadata is allowlisted with no PII, secrets or bodies; viewing and exporting are audited and admin-only; filters are parameterized.
- [ ] **Server logs:** structured JSON with redaction and request ids; one file per day, compressed after rollover (gz or zip), retention enforced; `LOG_DIR` is absolute, validated, outside the repo and any web root, with `0700/0600` permissions and never served; no `console.log`; no secrets, tokens, bodies or PII in logs.
- [ ] **Injection and validation:** parameterized SQL only, including dynamic sort/filter; all inputs validated; output encoded; no `dangerouslySetInnerHTML` on user data.
- [ ] **CSRF, CORS and headers:** unsafe methods pass `sameOriginWrites`; writes require JSON; no wildcard CORS with credentials; API CSP, HSTS (production), `nosniff`, `no-store` and request ids present; the SPA is served with the default CSP (no `unsafe-inline`/`unsafe-eval` scripts in production, no wildcard sources); server timeouts set (§4).
- [ ] **Rate limiting:** every limiter in §4.1 exists with the stack's own library; auth limits key on IP **and** account or user (account key hashed, never the raw email); session-keyed limiters run after auth; forgot-password over-limit answers 202; `trust proxy` is a hop count or address list, never `true`; a shared store when there is more than one instance; 429 carries `Retry-After`; auth trips are logged and audited; new app routers mount the per-user limiter.
- [ ] **Native clients:** Bearer tokens are the same opaque, hashed, revocable session tokens; stored in Keychain/Keystore/secure storage; never logged.
- [ ] **Error handling:** domain errors are mapped correctly; no stack traces or internals leak; async errors reach the handler.
- [ ] **Correctness:** edge cases (empty, null, concurrent updates, pagination bounds, time zones), transactions where multiple writes must be atomic, no unhandled promise.
- [ ] **Architecture:** dependency rule holds (domain imports nothing outward; application depends only on ports); no business logic in routes or React components; server state in TanStack Query, not Zustand.
- [ ] **Frontend behaviour:** loading, error and empty states; query invalidation after mutations; animations respect `prefers-reduced-motion`; accessible labels and focus handling on forms and dialogs.
- [ ] **Mobile view:** new or changed UI works at phone width (360 px) with no horizontal scroll; mobile-first layout; touch targets of at least 44 px; no hover-only actions; inputs at least 16 px; `dvh` rather than `100vh`; safe-area insets on fixed bars; viewport meta allows zoom; tables and dialogs adapt. (Native clients: small screens, safe areas, dynamic type, rotation.)
- [ ] **UI quality:** new or changed UI matches `.orchestrator/design.md` and the approved screen; colours, sizes, radii and shadows come from theme tokens (no hex or arbitrary values in components); shared components reused instead of one-off variants; skeleton, empty (with next action), error (with retry) and pending states exist; long and empty data do not break the layout; copy is specific, sentence case, verb buttons, no marketing filler; AA contrast and visible focus; none of the banned patterns in `references/ui-quality.md` §4 (each is a MAJOR `ui` finding unless the design brief asks for it).
- [ ] **Tests and build:** the tests the developer reports actually cover the change; nothing skipped or `.only`; types are not silenced with `any` or `@ts-ignore`.
