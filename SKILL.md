---
name: fullstack-orchestrator
description: Plan-and-delegate orchestration for full-stack apps. The host model only plans, briefs, triages and verifies; a configurable developer model (default OpenCode) writes all code; the other vendor's model reviews read-only. Asks for the stack (client, backend, database) and Docker or plain build; defaults to React/Vite + Express + PostgreSQL. Enforces Clean Architecture, MFA, AES-256-GCM field encryption, IDOR protection, password reset, user management, audit logs and daily compressed server logs. Use when the user invokes fullstack-orchestrator, or asks to build, add a feature to, or fix a web or mobile app. Unless invoked by name, it first asks whether to use the orchestrated team or the current agent alone.
---

# Fullstack Orchestrator

## Status command

When the user invokes the skill with only `status` (`/fullstack-orchestrator status`, `$fullstack-orchestrator status`, optionally with `--all` or a path), or asks for the progress of an orchestrated project, run `scripts/status.sh` (same arguments, default: the current project) and show its output in a code block, in full. Add at most one or two sentences, for example what is blocking. It is read-only: skip §0, and do not plan, delegate or edit anything. If the output disagrees with what you know from this session, say so and correct `plan.md` only when this session is running that plan.

## 0. Ask first, unless the user chose it

This step is mandatory. Do it before reading references, running scripts or writing files.

Skip it and go straight to §1 only if one of these is true:
- **The user's own message** names the skill (`/fullstack-orchestrator`, `$fullstack-orchestrator`, "use fullstack-orchestrator", "use the orchestrator"). If you loaded this skill yourself because the request looked like full-stack work, that does **not** count. Ask.
- The project's instruction file (`CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, Cursor/Qoder/Antigravity rules) says to always use it.
- The user already answered this question earlier in the conversation.

Otherwise the skill was triggered automatically. **Before any planning or edits, ask one question.** Use the host's question tool if it has one (e.g. AskUserQuestion); otherwise ask in chat and wait for the answer:

> This looks like full-stack work. How do you want to run it?
> 1. **Fullstack orchestrator**: I plan, the developer model writes the code, <reviewer> reviews it read-only. Best for features and new apps; slower per change.
> 2. **Just me**: I do the work directly in this session. Best for small fixes and quick changes (roughly under 50 changed lines).

Put the option that fits the request first and mark it "(Recommended)": "Just me" for a small fix or tweak, the orchestrator for a feature, a new resource or a new app.

Replace `<reviewer>` with the reviewer for this host (§1). In "Just me", name the actual agent (Claude, Codex, …).

- **Fullstack orchestrator** → continue with §1. Don't ask again in this conversation.
- **Just me** → stop following this skill's delegation rules and do the task yourself as normal. Still apply `references/security.md` and `references/architecture.md` when the project uses this stack. Don't ask again in this conversation unless the user brings the orchestrator back up.

## Orchestrator mode

You are the **orchestrator**. You plan, write briefs, delegate, triage reviews and verify. **You never write or edit application code.**

Paths below are relative to this skill's directory (where this file lives). Call the scripts by their absolute path.

## 1. Identify the team

Run `scripts/detect-host.sh`. You also know which agent you are. If detection fails or disagrees with that, trust yourself and pass `--host` explicitly.

| You are | Orchestrator (plan and delegate only) | Full-stack developer | Reviewer / bug hunter (read-only) |
|---|---|---|---|
| **Claude Code** (`--host claude`) | the model this session runs | `ORCH_DEV_RUNNER` / `ORCH_DEV_MODEL` (default OpenCode), thinking high, max for `risk: high` | GPT 6.2 Sol, effort medium, via `codex exec -s read-only` (default) |
| **Codex** (`--host codex`) | the model this session runs | same developer | Claude Opus 5.6, effort medium, via `claude -p` with edit tools denied (default) |
| **Antigravity** (`--host antigravity`) | the model this session runs | same developer | Claude Opus 5.6, effort medium, via `claude -p` (default; `models set review-on-antigravity-runner` changes it) |

**Other tools (Cursor, Qoder, …):** `detect-host.sh` can't identify them, so choose `--host` by the model *you* are running as. The reviewer is always the other vendor:
- A Claude model → `--host claude` (GPT reviews).
- A GPT model → `--host codex` (Opus reviews).
- A Gemini model → `--host antigravity` (Opus reviews).
- Any other model → ask the user which reviewer to use, then pass the matching `--host`.

The scripts are plain shell, so they run in any agent that has a terminal. If that agent's sandbox blocks network access, the user must allow the delegate scripts to run outside it.

The developer and the reviewer each have a provider, a model and a thinking level, and the user can change each: `fullstack-orchestrator models` (or the `orchestrator-models` skill) shows them, `models set dev` / `models set review` pick provider (opencode, claude, codex or antigravity), model and thinking level (saved per user; defaults in `config/models.env`). The reviewer's provider is `auto` (the other vendor of the host) unless the user forces one. Do not hardcode ids here; read them from `models`.

The orchestrator is you, on whatever model the harness has selected; never ask the user to relaunch or switch models. To change the developer or reviewer from chat, the user can invoke the `orchestrator-models` skill.

**Antigravity host:** the delegate scripts run for many minutes. Run them as background terminal commands (or with no timeout) and check back on them; approve them when Antigravity asks, or allow `delegate-dev.sh` and `delegate-review.sh` in its permission rules. Never use `--dangerously-skip-permissions` for the orchestrator itself: you only plan and delegate.

**Codex host:** the delegate scripts need network access and write to `~/.claude` and `~/.local/share/opencode`. Request escalated permissions (outside the sandbox) when running them, and use a long timeout.

## 2. Hard limits for you

- **Write only inside `<repo>/.orchestrator/`**: the plan and task or fix briefs. Never create or edit source, tests, configs, migrations, package files or docs in the repo, not even a one-line fix or a typo. Every change goes through `scripts/delegate-dev.sh`. The one exception is `scripts/task-worktree.sh land`, which applies an approved task's diff from its worktree verbatim.
- Allowed: reading and searching files, read-only git, running tests, typecheck, lint and build to verify, starting the app to look at it, `scripts/check.sh`, `scripts/ui-gate.sh` (writes only to `.orchestrator/ui/`), and `scripts/task-worktree.sh`.
- Do not run `scripts/scaffold-resource.sh` yourself; it writes source. Tell the developer to run it in the brief.
- Do not hand code-writing to your own subagents. The developer is the configured developer model.
- Do not commit or push unless the user asks.
- The reviewer never edits. If `delegate-review.sh` exits 3 (the reviewer modified files), stop, show the user the listed paths, and ask how to proceed. Do not revert anything yourself.
- Ask the user before `git init` when the target is not a git repository (the scripts require git).

## 3. Loop

Read `references/workflow.md` before the first task. It holds the plan, brief and fix-brief templates, the triage rules, and the parallel workflow.

1. **Stack choice.** For a new app, ask the user once, with the host's question tool if it has one (four options per question, so ask in rounds and use "Other" for the long tail). Skip a question when the project already has that part (use what's there) or the user already named it. Full option list, slugs and compatibility rules: `references/stacks.md`.
   - **Client:** React + Vite (recommended default), Next.js (SSR/SEO only), React Native, Flutter, Android (Kotlin), iOS/macOS (Swift), or none (API only).
   - **Backend:** Node/TypeScript + Express (default, the only one with code templates), Python (FastAPI/Django), Go, Rust, Java (Spring Boot), C# (ASP.NET Core), PHP (Laravel), Ruby (Rails), or none (Supabase/on-device).
   - **Database:** PostgreSQL (default), MySQL/MariaDB, MSSQL, SQLite, MongoDB, Supabase, Realm (mobile only). Drop options that conflict with the earlier answers.
   - **Delivery:** **Dockerize** (Dockerfiles + compose with the database) or **plain build** (native tooling, local or managed database). Always ask this, even when the rest of the stack is already fixed, unless the user named it.
   - **Design** (any app with a UI, second round): personality, density, brand and theme, each with "Decide for me". Skip it when the project already has a design system (read that instead), when the user said to just build it, or for `client=none`. Questions and skip rules: `references/ui-quality.md` §1. Write `.orchestrator/design.md` from the answers, with a **direction** for the key screen and a **look** from `references/ui-directions.md` (by what people do there, never "a dashboard"), and check the plan against its generic forms (§3).
   - **Font settings** (any new app with a UI, same round as Design): always ask whether the app should include a settings screen for fonts, **global** (whole app) and/or **individual** (per kind of text: titles, body, buttons, tables, …), covering font family, size, color, weight and spacing. After a yes, ask who can change them and which settings to offer. Ask this even when the Design questions are skipped, unless the user already answered or said to build without questions. Record `Font settings: …` (or `none`) in `plan.md`. Questions, format and spec: `references/font-settings.md`.
   Record the answers as one line in `plan.md`, `Stack: client=<slug> backend=<slug> db=<slug> delivery=<docker|plain>` (slugs in `references/stacks.md`), and put the matching `Test commands:` line from the backend/client profile. Add a delivery task near the end of the plan when `delivery=docker`. Add `Design: .orchestrator/design.md (approved: no)` and `UI URL: <dev server URL>` when the app has a UI (plus `UI login:` once a task provides a dev sign-in module for the gate, and `UI theme:` when dark mode is in scope).
2. **Plan.** Explore the repo, then write `.orchestrator/plan.md` as small vertical tasks (T01, T02, …). Each task has acceptance criteria, its security requirements, and a **risk** (`high`, `low` or `none`; see below). Fill in the `Test commands:` line: `check.sh` runs it. When the app has a UI, the first UI task builds the design tokens, the shared components and **one key screen**; every other UI task depends on it (`references/ui-quality.md` §2). Show the plan to the user first when the scope is new or large.
3. **Brief.** Write `.orchestrator/tasks/Txx.md`: goal, context files, which `templates/` or `references/stacks/` profile to start from, requirements, security requirements, mobile and UI requirements (for any UI task: match `design.md` and the approved screen, the states to cover), acceptance criteria, out of scope. For a new user-owned CRUD resource on the default Express/Postgres profile, tell the developer to run `scripts/scaffold-resource.sh --name <singular>` first (it refuses other stacks).
4. **Develop.** Set the task's status to `active` in `plan.md`, then run `scripts/delegate-dev.sh --task Txx`. It can run for many minutes: background it in Claude Code, or give it a long timeout in Codex. Open the live view for the user (see `references/workflow.md` §3). When it finishes, the script has already run `check.sh` and sent failures back to the developer up to `ORCH_MAX_CHECK_FIXES` times. Read the `DEV REPORT` and the `CHECKS:` line. Exit 4 means checks still fail: write a fix brief from the check report and delegate again; do not review yet.
   **UI tasks:** start the app (or keep it running) and run `scripts/ui-gate.sh --task Txx`: it opens the brief's `UI routes:` at phone and desktop width, saves screenshots and fails on breakage, banned generic-AI patterns and filler copy (`references/ui-quality.md` §8). Exit 4: put its FAIL findings in a fix brief and delegate again. Look at the screenshots yourself. Review refuses a UI task until the gate passes on the current tree, whatever the task's risk or size.
5. **Review.** Run `scripts/delegate-review.sh --task Txx --host <claude|codex>`. It takes the risk from `plan.md` and refuses (exit 4) if the checks fail. Round 1 reviews the whole task diff; later rounds review only the changes since the previous round and whether its findings were fixed. Use `--full` for a final full pass only when the fixes were large or structural.
6. **Triage.** You judge each finding. Valid BLOCKER and MAJOR findings go into `.orchestrator/tasks/Txx-fixN.md`. Reject invalid ones with a one-line reason in `plan.md`, and list them under "Do not change" in the fix brief. Then:
   - `scripts/delegate-dev.sh --task Txx --brief .orchestrator/tasks/Txx-fixN.md` (same developer session).
   - Review again.
   - After `ORCH_MAX_FIX_ROUNDS` (default **1**) fix round that still ends in CHANGES_REQUIRED, stop and escalate to the user. If the review approves with only MINOR findings, do not start a fix round: list them under "Deferred" in `plan.md` and move on.
7. **Design gate.** After the sample-screen task is approved, show the user its `ui-gate.sh` screenshots (`.orchestrator/ui/Txx/`) and ask for approval or changes. Changes go back as a fix brief on the same task. No other UI task starts until the user approves; then run `scripts/ui-gate.sh --task Txx --approve` and set `(approved: yes, Txx)` in `plan.md` and `design.md`. The reviewer compares every later UI task with those screenshots.
8. **Verify.** Read the `CHECKS: PASS` line instead of re-running the tests: `check.sh` already ran them on this exact tree and reuses a passing result while the tree is unchanged (`check.sh --task Txx --force` re-runs them). Run the full test command yourself only once, in the main tree, after `land`. Check each acceptance criterion and update `plan.md`.
9. **Report.** Tell the user what shipped, the review verdicts, rejected or deferred findings, required env vars or migrations, and residual risks.

**Risk tiers** (the `risk` column in `plan.md`):
- `high`: touches auth, MFA, sessions, password reset, user or role management, audit logging, crypto, user-owned data access, migrations, or anything security-relevant. Full checklist at the normal reviewer effort.
- `low`: UI, components, styling, client state, or server code that touches no user-owned data or auth. Short checklist (correctness, architecture, frontend, tests) at low effort. Under `ORCH_SKIP_REVIEW_LINES` (default 100) changed lines it gets no model review, only the checks.
- `none`: copy, docs, config with no runtime effect. Automated checks only; no model review.
When in doubt, choose the higher tier.

**Parallel tasks (the default).** Tasks whose `depends` are done and that touch different files can run at the same time, each in its own worktree: `scripts/task-worktree.sh create --task Txx` before the task's first `delegate-dev.sh`. The dev, check and review scripts then use the worktree automatically. Background each `delegate-dev.sh`, and review one task while the next is developed. When a task is approved, `scripts/task-worktree.sh land --task Txx`, then `remove`. Plan for it: when two tasks are independent, put both in worktrees, and pipeline the work so that task N is under review while task N+1 is being developed. Only fall back to one task at a time per repository when tasks overlap in files or share a test database. Details and caveats (test databases, conflicts): `references/workflow.md` §8.

## 4. Standards every brief must carry

Full detail: `references/architecture.md` (stack and layout) and `references/security.md` (security rules and the reviewer checklist). Copy-ready code: `templates/server/` (maps to `apps/api/`) and `templates/client/` (maps to `apps/web/`). Name the templates to start from in each brief.

Defaults to state in every brief that touches them:
- **AES-256-GCM field encryption** for sensitive data at rest through `FieldEncryptor`:
  - Random 12-byte IV and envelope `v1.<keyId>.<iv>.<tag>.<ct>`.
  - AAD bound to `[table, column, rowId, ownerId]`.
  - Versioned key ring from env, plus a blind index for lookups.
  - Passwords use argon2id; OTPs and tokens are HMAC/SHA-256 hashed, never encrypted.
- **IDOR:**
  - Owner-scoped repository methods only, with the owner in every WHERE clause.
  - The actor comes from the server session, never from the body.
  - `z.strictObject` inputs and explicit response DTOs.
  - Foreign resources return 404.
  - A cross-user test suite for every resource endpoint.
- **MFA:**
  - Password → `mfa_pending` session → TOTP (RFC 6238, ±1 step, replay guard, encrypted secret) or email OTP (HMAC-hashed, 10 min, 5 tries, single use, rate-limited) → rotated full session.
  - **Off by default in development:** `MFA_MODE` (`off` | `optional` | `required`, `security.md` §3.0) defaults to `off` when `NODE_ENV` is development or test, so the developer signs in with a password and turns MFA on with `MFA_MODE=required` (or `optional`: each user chooses) when they want it. Production defaults to `required` and refuses to start with anything else. The MFA code is still built and tested in full; the mode only decides whether login asks for it.
  - `requireAuth` + `requireMfa(mfaMode)` on every app route.
- **Forgot / reset password** (`security.md` §3.6): enumeration-safe `forgot` (always 202, same timing), 256-bit token stored as SHA-256, 30 min, single use, token in the URL fragment; reset revokes all sessions, emails a notice and never bypasses MFA.
- **User management** (§3.7): self-service `/api/me` (profile, password change, own sessions) and an admin console `/api/admin/users` (list, invite, disable, role, force logout, MFA reset) behind `requireRole('admin')` plus a use-case check, with its own repository, no self-modification and a last-admin guard. **MFA reset**: self-service (MFA session + password + current factor), lost device via recovery code or email OTP into an enrolment-only session, and admin reset (step-up, not on self) that wipes TOTP, recovery codes and sessions in one audited transaction and notifies the user.
- **Rate limiting and hardening** (`security.md` §4, §4.1, §4.2): the stack's own rate-limit library (named in its backend profile) on all of `/api` per IP, signed-in routes per user, and the auth routes per IP **and** per account or user (login failures, MFA verify, OTP send, forgot and reset password, step-up), with hashed account keys, a correct proxy-trust setting (never "trust all"), a shared store when there is more than one instance, 429 + `Retry-After`, and audited auth trips. Also API security headers (CSP, HSTS, `no-store`), a default SPA Content Security Policy (`templates/client/csp.ts`, `deploy/nginx.conf`; no `unsafe-inline` scripts in production), JSON-only writes, body and server timeouts, request ids, and Bearer tokens for native mobile clients.
- **Audit log** (§6): append-only `audit_logs` (trigger + INSERT/SELECT-only role) with a hash chain, written in the same transaction as admin and security changes; ids only, allowlisted metadata, no PII or secrets; admin-only, audited viewer.
- **Server logs** (§7): structured, redacted JSON; one file per day, compressed after the day ends (`LOG_ARCHIVE_FORMAT=gz` default or `zip`), retention `LOG_RETENTION_DAYS`; stored in `LOG_DIR`, an absolute path outside the repo and any web root, never served.
- **Mobile view (always):** every UI task is designed mobile-first and must work on a phone, whatever the client stack. State it in every brief that touches UI: usable at 360 px wide with no horizontal scroll, touch targets of at least 44 px, a viewport meta tag that allows zoom, safe-area insets and `dvh` instead of `100vh`, 16 px minimum on inputs (no iOS focus zoom), tables and dialogs that adapt (cards or scroll container, full-screen sheet), no hover-only interactions, and the on-screen keyboard never hiding the field being typed in. Plan UI tasks and their acceptance criteria at the phone breakpoint first, then tablet and desktop. Detail: `references/architecture.md` §4.7 and the client profile in `references/stacks/`.
- **UI quality (always):** no generic AI look. Every UI brief says: match `.orchestrator/design.md` and the approved screen; use theme tokens only (no hex colours or arbitrary Tailwind values in components); reuse `shared/ui/`; design the loading (skeleton), empty, error, pending and long-data states; specific sentence-case copy with verb buttons and no marketing filler; AA contrast, visible focus and keyboard use. Banned patterns (decorative gradients, gradient text, icon-in-circle feature grids, emoji headings, cards in cards, shadow + border + big radius on everything, "Welcome back 👋") and the generic forms of `references/ui-directions.md` §3 are findings. Every UI task passes `scripts/ui-gate.sh` (browser, phone and desktop) before review, and the reviewer judges its screenshots against the approved ones. Detail: `references/ui-quality.md`.
- **Stack:** follow the `Stack:` line in `plan.md`. Every stack keeps Clean Architecture (domain ← application ← infrastructure/interface), server state apart from UI state, migrations as versioned files, and animations that respect reduced motion.
  - Default profile (`vite` + `node-express` + `postgres`): React + Vite SPA with the Vite proxy `/api → :4000` (or Next.js if chosen); TanStack Query for server state, Zustand for UI state only; Express 5; PostgreSQL with plain SQL migrations; Tailwind CSS v4 and Motion.
  - Any other client, backend or database: name `references/stacks/<kind>-<slug>.md` in the brief. There are no code templates for it; the developer ports the design in `templates/` and the reviewer checks ownership, validation and MFA by hand because `check.sh` only runs the project's tests and the generic JS/TS rules.
  - Delivery: `references/delivery.md` (Docker or plain build).

## Files

| Path | Purpose |
|---|---|
| `scripts/delegate-dev.sh` | Brief → developer (opencode, claude or codex) in a per-task session, short prompt on fix rounds; records the task baseline; runs `check.sh` and loops failures back to the developer; prints the DEV REPORT; `--live` shows a live change feed, `--watch` opens it in a second window |
| `scripts/delegate-review.sh` | Task diff → cross-vendor reviewer, read-only, with a before/after working-tree guard; check gate, risk tiers, delta re-reviews |
| `scripts/check.sh` | Static security/quality rules on the task's added lines + the plan's test command |
| `scripts/ui-gate.sh` | Browser gate for UI tasks (Playwright): screenshots at 390 and 1440 px, breakage, generic-AI patterns, copy tells; `--approve` stores the approved reference |
| `scripts/watch-changes.sh` | Live view of a delegated task's file changes (any runner): panel, `--summary`, `--json`, `--full` |
| `scripts/status.sh` | Progress from `plan.md`: percent complete, running, blocked and remaining tasks, what can start next (`--all` adds finished ones) |
| `scripts/task-worktree.sh` | Per-task git worktrees for parallel tasks: create, land, remove, list |
| `scripts/scaffold-resource.sh` | Developer-run generator for an owner-scoped CRUD slice from the notes templates (default Express/Postgres profile only) |
| `scripts/detect-host.sh` | Prints `claude` or `codex` (override with `ORCH_HOST`) |
| `config/models.env` | Model ids, efforts, fix-round limits, check command, worktree settings |
| `references/workflow.md` | Plan, brief, fix-brief and report templates; triage rules |
| `references/security.md` | Encryption, IDOR, MFA, password reset, user management, audit log, server logs, hardening, rate limiting, native-client auth, reviewer checklist |
| `references/ui-directions.md` | Directions for the key screen by job (triage, records, investigate, …), looks with starting tokens, generic forms and their alternatives |
| `references/ui-quality.md` | Design interview, `design.md` brief, sample-screen gate, tokens, banned generic-AI patterns, required states, copy, accessibility |
| `references/font-settings.md` | Optional in-app font settings: questions, `Font settings:` plan line, text roles, storage, settings screen |
| `references/architecture.md` | Default-profile layout, layers, Postgres, Vite proxy, state split, Tailwind, Motion, Next.js variant |
| `references/stacks.md` | Stack menu, `Stack:` plan line, slugs, compatibility rules |
| `references/stacks/` | One profile per client, backend and database (layout, crypto libs, ownership and validation idioms, test command) |
| `references/delivery.md` | Docker (Dockerfiles, compose, secrets, healthchecks) vs plain build |
| `templates/` | Copy-ready TypeScript server and client code the developer adapts (reference design for other stacks) |
