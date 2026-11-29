# Database: PostgreSQL (default)

Spec: `references/architecture.md` §3 (plain SQL migrations, `owner_id` on user-owned tables, indexes on owner columns, optional Row Level Security as defense in depth). Placeholders are `$1, $2`. Tests run against a disposable Postgres (Testcontainers or a per-run schema).
