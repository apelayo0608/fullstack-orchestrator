# Database: SQLite

- Best for small or single-node apps and local development. One writer at a time: enable WAL (`PRAGMA journal_mode=WAL`), `PRAGMA foreign_keys=ON`, set `busy_timeout`.
- Placeholders are `?`; never interpolate. IDOR rule: `WHERE id = ? AND owner_id = ?`. No RLS, so cross-user tests are mandatory.
- Store ids as UUID text; ciphertext as `BLOB`/`TEXT`. Migrations: plain SQL via the backend's tool.
- The file is data at rest: keep it out of git and out of images; put it on a volume (`/data`). It does not scale horizontally; say so in the README.
- Tests: in-memory or temp-file database per test run.
