# Backend: Go (Gin, Fiber or chi; chi + net/http by default)

No templates: port the design from `templates/server/`.
- Layout: `apps/api/{cmd/api/main.go (composition root), internal/domain, internal/application, internal/infrastructure, internal/interface/http}`. Ports are Go interfaces defined by the consumer (domain/application); infrastructure implements them.
- Input: decode with `json.Decoder.DisallowUnknownFields()` into request structs, then validate (`go-playground/validator`). Response DTO structs, never domain entities.
- Actor: middleware puts the authenticated actor in `context.Context`; handlers read it from there, never from body, query or path params.
- Data access: `database/sql`/`pgx`/`sqlx`/`sqlc` with bound parameters; `WHERE id = ? AND owner_id = ?` in every owned-data query; foreign resources → 404. Migrations: `golang-migrate` or `goose`, plain SQL.
- Crypto: `crypto/aes` + `cipher.NewGCM` with random 12-byte nonce and AAD; `golang.org/x/crypto/argon2`; TOTP via `pquerna/otp` (±1 step, replay guard); `crypto/hmac` for OTP hashes.
- Hardening: security headers middleware (`security.md` §4 values); `http.NewCrossOriginProtection()` (Go 1.25+) or an equivalent Origin / Sec-Fetch-Site check on unsafe methods; strict CORS; `http.Server{ReadHeaderTimeout: 20s, ReadTimeout: 30s, WriteTimeout: 30s, IdleTimeout: 60s, MaxHeaderBytes: 1 << 16}`; `http.MaxBytesReader(w, r.Body, 100<<10)`; reject non-JSON writes with 415; request-id middleware.
- Rate limiting (`security.md` §4.1) with `github.com/go-chi/httprate`:
  - Global and per-route: `r.Use(httprate.Limit(300, time.Minute, httprate.WithKeyFuncs(httprate.KeyByIP), httprate.WithLimitHandler(tooMany)))`; per user after the auth middleware with a key func that reads the actor from `context.Context`.
  - Per account (key from the body): a `httprate.NewRateLimiter(5, 15*time.Minute)` held by the handler, then `if lim.RespondOnLimit(w, r, "acct:"+hmacEmail) { return }` after decoding the body.
  - Client IP: `KeyByIP` uses `RemoteAddr`. Set it from `X-Forwarded-For` only in a middleware that trusts your proxy's CIDRs; do not use `KeyByRealIP` or chi's `middleware.RealIP` unless the API is reachable only through a proxy that overwrites those headers.
  - Several instances: `github.com/go-chi/httprate-redis` (`httprateredis.WithRedisLimitCounter`). `tooMany` writes `{"error":"rate_limited"}`; httprate sets `Retry-After`.
- Tests: `go test ./...` with `net/http/httptest` against a disposable DB (testcontainers-go or a per-run schema); cross-user IDOR tests per endpoint.
- Test command: `go vet ./... && go test ./...`.
