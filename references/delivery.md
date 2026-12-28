# Delivery: Docker or plain build

Chosen with `delivery=docker|plain` in the `Stack:` line of `plan.md`. Plan it as its own task (late, after the app runs) so the developer can verify it end to end.

## Docker

Deliver:
- One `Dockerfile` per deployable (api, web), **multi-stage**: build stage with dev dependencies, runtime stage with only what runs. Pin base image tags (no `latest`), run as a **non-root** user, `HEALTHCHECK` or a compose healthcheck, `.dockerignore` (excludes `.git`, `node_modules`, `.env*`, build output, `.orchestrator/`).
- `docker-compose.yml`: services `api`, `web` (when there is a web client), and the database service for the chosen db (image per `references/stacks/db-<db>.md`) with a **named volume** and a healthcheck; `api` uses `depends_on: condition: service_healthy`. Only the web/reverse-proxy port is published; the database port is published only in a separate `docker-compose.override.yml` for local development.
- `.env.example` listing every variable with placeholders. Secrets (DB passwords, `DATA_KEYS`, `OTP_PEPPER`, JWT/session secrets) come from env or Docker secrets, are **never** baked into images or committed, and compose reads them from `.env`.
- Static web clients (Vite) build to static files served by nginx or Caddy, which also proxies `/api` to the api service (same origin, as in `architecture.md`) and sends the SPA security headers and CSP (`security.md` §4). Start from `templates/client/deploy/nginx.conf` and `security-headers.conf`. Next.js runs with `output: "standalone"` and sets its CSP in `middleware.ts`.
- Server logs (`security.md` §7): mount a named volume or host bind mount at `/var/log/app` and set `LOG_DIR=/var/log/app`; never write logs inside the image or the web root. The volume is owned by the non-root app user (`0700`).
- Migrations run as a one-shot step before the api starts (a `migrate` service or an entrypoint command), not on every request.
- Mobile clients (`react-native`, `flutter`, `android`, `ios`) are **not** dockerized; Docker covers their API and database only.
- README section: `docker compose up --build`, URLs, how to run migrations and tests in containers (`docker compose run --rm api <test command>`), how to reset the volume.

Acceptance: `docker compose config` is valid; `docker compose up --build` reaches healthy for every service; the app responds through the published port. If Docker is not installed or the daemon is down in the environment, the developer reports that it could not be run instead of claiming it works.

## Plain build

Deliver no Docker files unless asked. Instead:
- A README "Run locally" section with prerequisites (runtime versions), install, database setup (local install or a managed service, plus the env vars and migration command), dev, test and production build/start commands for each app.
- Root scripts where the stack supports them (`npm run dev|build|test|lint|typecheck`, `make`, `cargo`, `go`, `dotnet`, `composer`, `bundle`, `./gradlew`).
- `.env.example` as above. Production hosting is out of scope unless the user asks.
- Server logs: document creating `LOG_DIR` (e.g. `/var/log/<app>`, or a directory outside the project for local dev) with `0700` permissions owned by the app user. The app refuses to start if `LOG_DIR` is relative or inside the project or web root.

Commands per backend: node `npm run build && node dist/main.js`; python `uvicorn app.main:app` (or `python manage.py runserver`/`gunicorn`); go `go build ./cmd/api`; rust `cargo build --release`; java `./mvnw package`; csharp `dotnet publish -c Release`; php `php artisan serve` / `composer install --no-dev`; ruby `bin/rails server`.
