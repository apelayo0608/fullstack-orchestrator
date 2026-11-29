# Database: MySQL / MariaDB

- Use InnoDB, `utf8mb4`, `owner_id` on every user-owned table with an index on it; plain SQL migrations through the backend's migration tool.
- Placeholders are `?` (driver-specific); never interpolate. IDOR rule unchanged: `WHERE id = ? AND owner_id = ?`.
- No Row Level Security: ownership is enforced only in the repository layer, so cross-user tests are mandatory.
- Ciphertext columns: `VARBINARY`/`TEXT` sized for the envelope; the blind index is a separate indexed column. Use `UUID`/`CHAR(36)` or `BINARY(16)` ids, not auto-increment ids that leak counts.
- Docker: `mysql:8` / `mariadb:11` with a named volume and healthcheck (`mysqladmin ping`).
