# fullstack-orchestrator

A shared skill for **Claude Code**, **Codex** and **Antigravity**. It turns the host into a plan-and-delegate orchestrator for full-stack apps: the model you are talking to plans, a second model writes the code, and a third, by default from a different vendor than the planner, reviews it read-only.

## Demo

You ask for an app, the skill asks its questions, writes the plan, and hands the first task to the developer model.

![Demo: a request for an invoicing app, the questions the skill asks about stack, delivery, design and fonts, the plan it writes, and the first task being delegated](docs/demo.gif)

<sub>Scripted re-creation, 57 seconds. The questions and options come from the skill, the delegation output is from a real `--dry-run`, and the invoicing app is an example. Also as an [MP4 to download](docs/demo.mp4?raw=true).</sub>

## The team

| Host | Orchestrator | Developer | Reviewer (read-only) |
|---|---|---|---|
| Claude Code | host session model (e.g. Opus 5.6) | configurable (default OpenCode `opencode/gpt-5.6-luna`) · high, max for risk-high tasks | GPT 6.2 Sol · medium (`codex exec -s read-only`) |
| Codex | host session model (e.g. GPT 6.2 Sol) | same | Opus 5.6 · medium (`claude -p`, edit tools denied) |
| Antigravity (`agy` or the app) | host session model (e.g. Gemini 4 Argon) | same | Opus 5.6 · medium (`claude -p`, edit tools denied) |

Every role's **provider, model and thinking level** can be changed (see [Swap models](#swap-models)). Developer and reviewer providers can be `opencode`, `claude`, `codex` or `antigravity` (Google's Antigravity CLI, for Gemini 4).

Default stack: React/Vite (or Next) · Express 5 · PostgreSQL · Vite proxy · Zustand + TanStack Query · Clean Architecture · Tailwind v4 · Motion · mobile-first UI (every screen works on a phone).

## What it asks you

1. **Who does the work.** If you did not invoke the skill by name, it first asks whether to use the **fullstack orchestrator** (best for features and new apps, slower per change) or **just the current agent** (best for small fixes, roughly under 50 changed lines). It skips this when you name the skill, or when the project's `CLAUDE.md`, `AGENTS.md` or `GEMINI.md` says to always use it.
2. **Stack**, for a new app: client, backend, database, and Docker or plain build (see [Choosing the stack](#choosing-the-stack)).
3. **Design**, for an app with a UI: personality, density, brand and theme.
4. **Font settings**, for a new app with a UI: whether the app gets a screen for changing its fonts.

It skips anything you already said or the project already has. The answers go into `.orchestrator/plan.md` and `.orchestrator/design.md`, and for new or large work you see the plan before any code is written.

## What every app gets

### UI quality, not the generic AI look (always included)
- **Design interview:** for any app with a UI, the orchestrator asks once about personality, density, brand and theme (each with "Decide for me"), or reads the project's existing design system, and writes `.orchestrator/design.md`.
- **Font settings (optional):** for a new app with a UI, the orchestrator asks whether to include a font settings screen: global (whole app), individual (titles, body, buttons, tables, …) or both, who can change it, and which controls (family, size, color, weight and spacing). Spec: `references/font-settings.md`.
- **Direction, not category:** the key screen gets a direction from what people do there (triage, records, investigate, schedule, money, compose, monitor, setup, habit), a look with concrete starting tokens, and a check against generic forms (KPI-card rows, welcome banners, icon feature grids, modals for everything). See `references/ui-directions.md`.
- **Sample-screen gate:** the first UI task builds the tokens, shared components and one key screen; you approve it from phone and desktop screenshots before any other UI task starts, and every later task matches it.
- **Browser gate:** `ui-gate.sh` opens every UI task in headless Chromium at 390 and 1440 px (plus a 320 px probe), saves screenshots and fails on overflow, contrast, tap size, input zoom, focus, console errors, gradient text, decorative gradients, icon-badge grids, emoji in UI and filler copy; type, radius and colour variety, nested cards and copy tells are warnings. Review refuses a UI task until it passes, and the reviewer looks at the screenshots next to the approved ones. Needs Playwright (`npm i -D playwright && npx playwright install chromium`). The direction library, copy tells and browser gate are modelled on the approach of [taste-skill](https://github.com/leonxlnx/taste-skill) (MIT), rewritten for app screens.
- **Enforced:** theme tokens only (no hex colours or arbitrary Tailwind values), designed loading / empty / error / pending states, specific copy, AA contrast and visible focus. `check.sh` flags hard-coded styling, gradient text, removed focus outlines and filler copy; the reviewer treats banned patterns (decorative gradients, icon-in-circle feature grids, emoji headings, cards in cards, "Welcome back 👋") as findings. Spec: `references/ui-quality.md`.

### Built-in security & hardening (always included)

Every app built or modified with the orchestrator enforces `references/security.md` across all supported stacks:

- **AES-256-GCM field encryption & hashing:** sensitive data encrypted at rest via `FieldEncryptor` (random 12-byte IV, `v1.<keyId>.<iv>.<tag>.<ct>` envelope, AAD bound to `[table, column, rowId, ownerId]`, versioned key ring, HMAC blind indexes for equality lookups); passwords hashed with Argon2id, OTPs and tokens hashed with HMAC/SHA-256.
- **IDOR protection:** owner-scoped repository queries (`WHERE id = $1 AND owner_id = $2`), actor sourced strictly from the server session (`req.actor`), `z.strictObject` input schemas, explicit DTOs, `404` on foreign resources, and cross-user IDOR test suites.
- **MFA & sessions:** off by default in development (`MFA_MODE=off`, so you sign in with a password); turn it on with `MFA_MODE=required`, or `optional` to let each user enrol. Production always requires it and refuses to start otherwise. With MFA on: password → `mfa_pending` session → TOTP (RFC 6238, replay guard, encrypted secret, recovery codes) or email OTP (HMAC-hashed, TTL, attempt cap) → rotated session (`requireAuth` + `requireMfa(mfaMode)` on all app routes). Native mobile clients use the same opaque, revocable session tokens over `Authorization: Bearer <token>` stored in Keychain / Keystore.
- **Rate limiting (`security.md` §4.1):** uses each backend stack's native library (`express-rate-limit`, `httprate`, `slowapi`, `django-ratelimit`, `Bucket4j`, `Microsoft.AspNetCore.RateLimiting`, Laravel `RateLimiter`, Rails `rate_limit` + `rack-attack`, `tower_governor`, or Supabase Auth limits):
  - Global `/api` (`300 / min` per IP, IPv6 grouped by `/56`) and signed-in routes (`120 / min` per session user).
  - Auth routes keyed by IP **and** hashed account or user: login (`30 / 15 min` IP, `5 failed / 15 min` account), MFA verify (`10 / 15 min` user), email OTP send (`10` IP and `3` user `/ 15 min`), forgot password (`10` IP and `3` account `/ 15 min`, answering `202` silently over the account limit), reset password (`10 / 15 min` IP), and step-up re-auth (`5 failed / 15 min` user).
  - Explicit proxy-trust config (hop count or proxy list, never blanket `true`), shared store support (e.g. Redis) with fail-closed auth limiters, standard `RateLimit` / `RateLimit-Policy` + `Retry-After` headers, and logged/audited auth trips.
- **Content Security Policy by default:** the SPA templates send a strict CSP (no inline scripts, no third-party origins) from the Vite dev and preview servers and from the production nginx config; the API sends `default-src 'none'`.
- **API hardening:** strict API CSP, HSTS, `Cache-Control: no-store`, `nosniff`, `sameOriginWrites` CSRF protection, JSON-only writes (`415` otherwise, `100kb` default limit), slowloris header/request timeouts, and `X-Request-Id` propagation.
- **Password reset & user management:** enumeration-safe forgot/reset password (URL-fragment single-use tokens, session revocation, never bypasses MFA); `/api/me` self-service + `/api/admin/users` admin console (separate admin repository, step-up MFA reset, no self-lockout, last-active-admin lock).
- **Audit & server logs:** append-only `audit_logs` table with SHA-256 hash chain and same-transaction writes; structured, redacted JSON server logs rotated daily, compressed (`gz` or `zip`), retained for `LOG_RETENTION_DAYS`, and stored in `LOG_DIR` outside the repo and any web root.

### Choosing the stack

For a new app the orchestrator asks what to build, then records it as `Stack: client=… backend=… db=… delivery=…` in `.orchestrator/plan.md`. Incompatible options are dropped as you answer (for example, Realm only goes with a mobile client):

| Question | Options |
|---|---|
| Client | React + Vite (default), Next.js, React Native, Flutter, Android (Kotlin), iOS/macOS (Swift), none |
| Backend | Node/TypeScript + Express (default), Python (FastAPI/Django), Go, Rust, Java (Spring Boot), C# (ASP.NET Core), PHP (Laravel), Ruby (Rails), none |
| Database | PostgreSQL (default), MySQL/MariaDB, MSSQL, SQLite, MongoDB, Supabase, Realm (mobile only) |
| Delivery | **Docker** (Dockerfiles + compose with the database) or **plain build** |

Only the default Express/Postgres profile has code templates, the resource scaffold and the full static rules in `check.sh`. Every other choice gets a profile in `references/stacks/` (layout, crypto libraries, ownership and validation idioms, test command) that the developer follows and the reviewer checks against; the security rules apply to all of them. See `references/stacks.md` and `references/delivery.md`.

## Install

From GitHub:
```bash
npm install -g github:apelayo0608/fullstack-orchestrator
```
```bash
fullstack-orchestrator install
```
To update, re-run the first command. The skill links keep pointing at the updated files.

From a local clone of this folder:

```bash
npm run setup
```
That links two skills into `~/.claude/skills` and `~/.codex/skills` (plus `~/.gemini/config/skills`, `~/.cursor/skills` and `~/.qoder/skills` when installed): `fullstack-orchestrator`, and `orchestrator-models` for changing the developer and reviewer from inside a session. Other commands:

| Command | What it does |
|---|---|
| `npm run setup` | Install or re-link; safe to re-run |
| `npm run setup:copy` | Copy instead of symlink (re-run after every update) |
| `npm run doctor` | Check CLIs, links and the developer model |
| `npm run uninstall-skill` | Remove both skills from all installed hosts |

Optional global command from your clone, usable from anywhere (run it inside the clone):
```bash
npm install -g .
```
```bash
fullstack-orchestrator install
```
The package has no install script, so nothing is linked until you run `fullstack-orchestrator install` yourself. After that you can use `fullstack-orchestrator doctor` and `fullstack-orchestrator uninstall`. Run `uninstall` before `npm uninstall -g fullstack-orchestrator`, because npm doesn't run uninstall hooks.

**Antigravity** (the `agy` CLI and the app) loads global skills from `~/.gemini/config/skills`; the installer links there when `~/.gemini/config` exists or `agy` is on PATH. Check with `agy -p "/skills"`. `detect-host.sh` recognises Antigravity by its `ANTIGRAVITY_*` variables.

**Cursor and Qoder** read the same `SKILL.md` format from `~/.cursor/skills` and `~/.qoder/skills`. The installer links into those too when `~/.cursor` or `~/.qoder` exists. To limit which tools get it, use `fullstack-orchestrator install --only=cursor,qoder,antigravity` or `npm run setup -- --only=...`. In those tools the skill picks the reviewer from the orchestrator's model: Claude → GPT reviews, GPT or Gemini → Opus reviews.

### Requirements

- `node`, `git`, `perl`, and `shasum` or `sha256sum` on PATH. On Windows, Git Bash.
- **Developer:** `opencode` by default, version 2 or later (the thinking level is passed as `provider/model#variant`), logged in with `opencode auth`.
- **Reviewer:** `codex` 0.166.0 or later when Claude Code is the host (GPT 6.2 Sol needs it), `claude` 2.1.354 or later when Codex or Antigravity is (Opus 5.6 needs it).
- `agy` when you use Antigravity as host, developer or reviewer.
- Playwright, only for apps with a UI (the browser gate).

`fullstack-orchestrator doctor` checks the CLIs, the links and the developer model. It lists `opencode`, `codex` and `claude` as missing even if your setup does not use all three.

### Permissions to know about

The **developer runs unattended, with its tool calls approved in advance**, because no one is there to answer prompts:

| Developer | How it runs |
|---|---|
| `opencode` | `opencode run --auto` |
| `claude` | `claude -p --permission-mode bypassPermissions` |
| `codex` | `codex exec`, no approvals, `workspace-write` sandbox |
| `antigravity` | `agy --dangerously-skip-permissions` |

Use it in repositories you trust, and keep production credentials out of the environment you start it from. A task worktree also gets a copy of your git-ignored `.env` files. The **reviewer is read-only**: edits are denied or sandboxed, and its review is thrown away if any non-ignored file changed.

## Launch

```bash
claude --model claude-opus-5-6 --effort medium
```
```bash
codex -m gpt-6.2-sol -c model_reasoning_effort="medium"
```
```bash
agy --model gemini-4-argon --effort medium
```
Then ask for the work, or invoke it explicitly: `/fullstack-orchestrator …` in Claude Code and Antigravity, `$fullstack-orchestrator …` in Codex.

### Check progress
Inside a session: `/fullstack-orchestrator status` (`$fullstack-orchestrator status` in Codex). In a terminal, from the project folder:
```bash
fullstack-orchestrator status
```
It reads `.orchestrator/plan.md` and shows the percentage complete, what is running, blocked and left to do, and which tasks can start now. Add `--all` to list finished tasks too. Cancelled tasks don't count towards the percentage.

### Codex sandbox
Codex's default sandbox blocks network access and writes outside the workspace. The delegate scripts need both: they call OpenCode and Claude, which write to `~/.local/share/opencode` and `~/.claude`. Codex will ask to run them with escalated permissions. To stop being asked every time, you can add allow rules to `~/.codex/rules/default.rules` yourself (with your own absolute path):

```
prefix_rule(pattern=["/Users/you/.codex/skills/fullstack-orchestrator/scripts/delegate-dev.sh"], decision="allow")
prefix_rule(pattern=["/Users/you/.codex/skills/fullstack-orchestrator/scripts/delegate-review.sh"], decision="allow")
```

## Swap models

```bash
fullstack-orchestrator models                 # show provider, model and thinking of every role
fullstack-orchestrator models setup           # interactive for every role; Enter keeps a value
fullstack-orchestrator models set dev         # pick provider, then model, then thinking level
fullstack-orchestrator models set review      # same for the reviewer ("auto" = the other vendor of the host)
fullstack-orchestrator models set dev-runner claude       # provider: opencode | claude | codex | antigravity
fullstack-orchestrator models set dev opencode-go/deepseek-v4-pro
fullstack-orchestrator models set dev-effort medium       # risk low/none tasks
fullstack-orchestrator models set dev-effort-high-risk max
fullstack-orchestrator models set review-runner opencode  # force a provider (needs `review <model>`)
fullstack-orchestrator models set review-effort high
fullstack-orchestrator models set review-effort-delta low # later review rounds
fullstack-orchestrator models reset [role]    # back to the defaults
```

| Role | Provider | Model | Thinking |
|---|---|---|---|
| Developer | `dev-runner` (opencode, claude, codex, antigravity) | `dev` | `dev-effort`, `dev-effort-high-risk` (a `#variant` on the model id pins it for all tasks) |
| Reviewer | `review-runner` (auto, opencode, claude, codex, antigravity) | `review` (empty = per-host default) | `review-effort`, `review-effort-low`, `review-effort-delta` |
| Orchestrator | the host session | whatever model the harness has selected | set in the harness |

Per-host reviewer defaults used while the runner is `auto` and `review` is empty: `review-on-claude`, `review-on-codex`, `review-on-antigravity` (and their `-effort`, `-effort-low`; `review-on-antigravity-runner` picks its provider, default `claude`). Choices are saved to `~/.config/fullstack-orchestrator/models.env`, so reinstalling does not lose them. `set dev` warns when OpenCode does not list the model. The `codex` developer has no resumable session, so it gets the full contract on every run; `claude`, `opencode` and `antigravity` resume and get a short prompt on fix rounds. The orchestrator is your host session on whatever model it is running. From inside a session, the `orchestrator-models` skill (`/orchestrator-models`, `$orchestrator-models`) changes the developer and reviewer for you. To override once, export a variable, e.g. `ORCH_DEV_MODEL=... claude`. Defaults live in `config/models.env`; change them there only for the repo itself.

### Google (Gemini) as developer or reviewer
Google's models run through the Antigravity CLI (`agy`), which replaced the Gemini CLI for unpaid and Google One accounts and is the only way to use Gemini 4 Argon. Install Antigravity, sign in once, and check `agy models`. Then:
```bash
fullstack-orchestrator models set dev-runner antigravity
```
```bash
fullstack-orchestrator models set dev gemini-4-argon
```
```bash
fullstack-orchestrator models set review-runner antigravity
```
```bash
fullstack-orchestrator models set review gemini-4-argon
```
Or run `models set dev` / `models set review` to pick from what `agy models` lists. Thinking levels map to `agy --effort`; a model id that already ends in a level (`gemini-4-argon-high`) pins it. The developer runs `agy -p --dangerously-skip-permissions` and resumes its conversation on fix rounds. The reviewer runs in Default agent mode (not Auto) with `request-review`: it can read and search the workspace and run only `git diff/log/show/status/ls-files/blame`, and every edit is denied; the working-tree guard still checks it changed nothing. If headless `agy` hits a denied action it ends the turn with no answer; the review file then says which action was denied.

## What happens in a project

```
<repo>/.orchestrator/        (git-excluded automatically)
  plan.md  design.md  tasks/  baselines/  checks/  ui/  sessions/  reviews/  worktrees/  logs/
```
- The orchestrator writes `plan.md`, `design.md` and the briefs. The skill tells it never to edit your source, and not to commit or push unless you ask.
- `delegate-dev.sh` runs the developer in a stable session per task (`ses_orch_<repohash>_<task>` for OpenCode), so fix rounds keep context and get a short prompt.
- While it runs, a **live change feed** shows the files the developer is creating, editing and deleting, with line counts and optionally the diff hunks — for every runner, not just OpenCode. `--watch` opens it in a second terminal window; `watch-changes.sh` runs it standalone, and every run also writes `.orchestrator/logs/<task>-changes.jsonl`.
- After each developer run, `check.sh` runs static security, mobile and UI-quality rules on the added lines (strict schemas, owner-scoped SQL, `requireMfa`, per-user rate limiters on `/api` routers, proxy-trust checks, append-only audit logs, structured server logging, mobile `dvh` / zoom rules, theme tokens instead of hard-coded colours, focus outlines, gradient text and filler copy) plus the plan's test command. Static findings are reported before the tests run, an unchanged tree reuses a passing result, and failures go straight back to the developer (up to `ORCH_MAX_CHECK_FIXES`).
- `delegate-review.sh` refuses to review work that fails the checks, or a UI task that has not passed the browser gate on the current code. It scales the review to the task's risk (`high` / `low` / `none` in `plan.md`), reviews the whole task diff in round 1 and only the changes since the last round after that, and exits with 3 if the reviewer changed any non-ignored file.
- `task-worktree.sh` gives independent tasks their own git worktrees so they can be developed and reviewed in parallel, then lands each one back into the main working tree. Worktrees go in `<repo parent>/.<repo name>-orch/` unless you set `ORCH_WORKTREE_ROOT`.
- `scaffold-resource.sh` (run by the developer, Express/Postgres profile only) generates a full owner-scoped CRUD slice from the notes templates.

## Speed settings

All in `config/models.env` (or exported per session):

| Variable | Default | Effect |
|---|---|---|
| `ORCH_DEV_EFFORT` / `ORCH_DEV_EFFORT_HIGH_RISK` | high / max | Developer thinking level; max only where the risk is high |
| `ORCH_MAX_CHECK_FIXES` | 2 | Automatic check-failure round trips to the developer before the orchestrator steps in |
| `ORCH_MAX_FIX_ROUNDS` | 1 | Review fix rounds before escalating to you |
| `ORCH_HANG_CHECK_SECS` / `ORCH_HANG_RETRIES` | 300 / 2 | Every 5 min, a developer or reviewer run with no new output and no file changes is killed and restarted, up to 2 times (then exit 124); 0 disables |
| `ORCH_REVIEW_EFFORT_DELTA` | low | Reviewer effort for rounds after the first (fix verification) |
| `ORCH_REVIEW_EFFORT_LOW` | per-host (low) | Reviewer effort for `risk: low` tasks |
| `ORCH_SKIP_REVIEW_LINES` | 100 | `risk: low` tasks with fewer changed lines skip model review (0 disables) |
| `ORCH_CHECK_CMD` | (plan.md) | Test command for the checks |
| `ORCH_WATCH_INTERVAL` | 1 | Seconds between polls of the live change feed |
| `ORCH_LIVE_CHANGES` | (auto) | `1` forces the change feed on without a TTY, `0` forces it off |
| `ORCH_WORKTREE_ROOT` / `ORCH_WORKTREE_SETUP` | sibling folder / lockfile install | Where task worktrees go and how they get dependencies |

## Layout

```
SKILL.md               orchestrator instructions (all hosts)
skills/                orchestrator-models companion skill (swap dev/reviewer in chat)
bin/cli.js             global `fullstack-orchestrator` CLI entry point
agents/openai.yaml     Codex UI metadata
config/models.env      model routing and runtime defaults
scripts/               install.sh, models.sh, detect-host.sh, delegate-dev.sh, delegate-review.sh,
                       check.sh, ui-gate.sh (+ ui-gate.mjs), task-worktree.sh, scaffold-resource.sh, watch-changes.sh, lib.sh
tests/                 run.sh, fake-dev.sh (no model CLI needed; run with npm test)
docs/                  the demo in this README
references/            workflow.md, security.md, architecture.md, ui-quality.md, ui-directions.md, font-settings.md,
                       stacks.md, delivery.md, stacks/*.md
templates/server/      crypto (AES-GCM, key ring, blind index, TOTP, OTP), owner-scoped repo + use cases,
                       auth/MFA services (cookie + native Bearer tokens), hardening & rate-limit middleware,
                       routes, app, server timeouts, SQL migration, IDOR, MFA-mode and rate-limit test suites
templates/client/      vite.config.ts, csp.ts, deploy/ (nginx.conf, security-headers.conf), api client (429 Retry-After aware), query client, Zustand UI store,
                       auth hooks, notes CRUD hooks, Motion, mobile-first Tailwind CSS with design tokens,
                       shared UI (Button, Field, Card, Skeleton, EmptyState, ErrorState)
```
