# Backend: Rust (Axum default, Actix-web acceptable)

No templates: port the design from `templates/server/`.
- Layout: a Cargo workspace or one crate with modules `domain`, `application`, `infrastructure`, `interface::http`; `main.rs` as composition root. Ports are traits; infrastructure implements them; use `Arc<dyn Trait>` or generics in `AppState`.
- Input: `serde` structs with `#[serde(deny_unknown_fields)]`, validated with `validator`; response DTO structs. One `AppError` enum implementing `IntoResponse`; no internals in messages.
- Actor: an extractor (`FromRequestParts`) builds the actor from the server session; handlers never take owner or role from the body.
- Data access: `sqlx` with bound parameters (compile-time checked queries where possible) or `diesel`; every owned-data query filters by `owner_id`; foreign resources → 404. Migrations: `sqlx migrate` (plain SQL).
- Crypto: `aes-gcm` crate (12-byte random nonce, AAD), `argon2` crate, `totp-rs`, `hmac` + `sha2`; `zeroize` key material.
- Hardening: `tower-http` (security headers, CORS, request limits), `tower_governor` rate limits, same-origin check on unsafe methods.
- Tests: `cargo test` with `axum::Router` + `tower::ServiceExt::oneshot` against a disposable DB; cross-user IDOR tests per endpoint.
- Test command: `cargo clippy -- -D warnings && cargo test`.
