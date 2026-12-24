# Stack choice

For a new app the orchestrator asks four questions (SKILL.md §3 step 1) and records the answers as one line in `.orchestrator/plan.md`:

```
Stack: client=vite backend=node-express db=postgres delivery=plain
```

A missing line or key means the default profile (`vite` + `node-express` + `postgres`, plain build). `scripts/lib.sh` reads it (`plan_stack`); `delegate-dev.sh`, `delegate-review.sh` and `check.sh` use it to pick the profile docs, the contract wording and the static rules.

## Options

| Question | Slugs (profile file `references/stacks/<kind>-<slug>.md`) |
|---|---|
| **client** | `vite` (default), `next`, `react-native`, `flutter`, `android` (Kotlin), `ios` (Swift, iOS/macOS), `none` (API only) |
| **backend** | `node-express` (default), `python` (FastAPI or Django), `go`, `rust`, `java-spring`, `csharp-aspnet`, `php-laravel`, `ruby-rails`, `none` (Supabase or on-device only) |
| **db** | `postgres` (default), `mysql` (MySQL/MariaDB), `mssql`, `sqlite`, `mongodb`, `supabase`, `realm` |
| **delivery** | `docker` (Dockerfiles + compose with the DB) or `plain` (native build/run), see `references/delivery.md` |

Ask in short rounds (the question tool allows four options each): client, then backend, then database and delivery. Offer the common options first and take the rest through "Other". Skip a question when the project already has that part or the user named it.

For a new app with a UI, the design round that follows also asks about in-app font settings (`references/font-settings.md` §1).

## Compatibility

- `realm` only with `android`, `ios`, `react-native` or `flutter`, and usually `backend=none`.
- `supabase` may replace the backend (`backend=none`, RLS + Supabase Auth) or sit behind one.
- A native or cross-platform mobile client (`react-native`, `flutter`, `android`, `ios`) needs a backend unless the db is `supabase` or `realm`.
- `mssql` Docker images do not run natively on Apple Silicon; mention it.
- `sqlite` does not scale horizontally and `docker` needs a volume for the file.
- `client=none` and `backend=none` together make no app: ask again.

## What each profile gives

- **Default profile** (`node-express` + `postgres`, client `vite` or `next`): copy-ready code in `templates/`, `scaffold-resource.sh`, and the full static rules in `check.sh`.
- **Any other backend or database**: a profile document with layout, layer mapping, migration tool, crypto libraries, the ownership and input-validation idioms, and the test command. The developer writes the code from it, porting the design in `templates/server/`. `check.sh` then runs the project's test command plus the generic JS/TS rules, so the reviewer is told to check ownership, strict validation and MFA by hand.

The security requirements (AES-256-GCM with AAD, IDOR scoping, MFA, argon2id) are the same on every stack; only the libraries change. Briefs for non-default stacks should name the profile file in "Start from".
