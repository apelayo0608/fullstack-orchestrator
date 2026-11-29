# Database: Microsoft SQL Server

- Use `UNIQUEIDENTIFIER` ids, `NVARCHAR` text, `VARBINARY(MAX)` or `NVARCHAR` for ciphertext envelopes; `owner_id` on every user-owned table with an index.
- Placeholders are `@p1`/named parameters; never interpolate. IDOR rule: `WHERE id = @id AND owner_id = @owner`.
- Row-Level Security (security policies) is available as defense in depth; the repository filter stays mandatory. Do not use Always Encrypted as a replacement for the app-level AES-GCM AAD scheme unless the user asks.
- Docker: `mcr.microsoft.com/mssql/server:2022-latest` needs `ACCEPT_EULA=Y` and a strong `MSSQL_SA_PASSWORD` from env (never committed), 2 GB+ RAM, healthcheck with `sqlcmd`. It does not run natively on Apple Silicon without emulation; say so in the README.
- Migrations: the backend's tool (EF Core, Flyway, DbUp).
