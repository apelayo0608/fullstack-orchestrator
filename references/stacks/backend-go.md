# Backend: Go (Gin, Fiber or chi; chi + net/http by default)

No templates: port the design from `templates/server/`.
- Layout: `apps/api/{cmd/api/main.go (composition root), internal/domain, internal/application, internal/infrastructure, internal/interface/http}`. Ports are Go interfaces defined by the consumer (domain/application); infrastructure implements them.
- Input: decode with `json.Decoder.DisallowUnknownFields()` into request structs, then validate (`go-playground/validator`). Response DTO structs, never domain entities.
- Actor: middleware puts the authenticated actor in `context.Context`; handlers read it from there, never from body, query or path params.
- Data access: `database/sql`/`pgx`/`sqlx`/`sqlc` with bound parameters; `WHERE id = ? AND owner_id = ?` in every owned-data query; foreign resources → 404. Migrations: `golang-migrate` or `goose`, plain SQL.
- Crypto: `crypto/aes` + `cipher.NewGCM` with random 12-byte nonce and AAD; `golang.org/x/crypto/argon2`; TOTP via `pquerna/otp` (±1 step, replay guard); `crypto/hmac` for OTP hashes.
- Hardening: security headers middleware, rate limiting (`httprate`/`x/time/rate`), same-origin check on unsafe methods, strict CORS.
- Tests: `go test ./...` with `net/http/httptest` against a disposable DB (testcontainers-go or a per-run schema); cross-user IDOR tests per endpoint.
- Test command: `go vet ./... && go test ./...`.
