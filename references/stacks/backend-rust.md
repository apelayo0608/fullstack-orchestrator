# Backend: Rust (Axum default, Actix-web acceptable)

No templates: port the design from `templates/server/`.
- Layout: a Cargo workspace or one crate with modules `domain`, `application`, `infrastructure`, `interface::http`; `main.rs` as composition root. Ports are traits; infrastructure implements them; use `Arc<dyn Trait>` or generics in `AppState`.
- Input: `serde` structs with `#[serde(deny_unknown_fields)]`, validated with `validator`; response DTO structs. One `AppError` enum implementing `IntoResponse`; no internals in messages.
- Actor: an extractor (`FromRequestParts`) builds the actor from the server session; handlers never take owner or role from the body.
- Data access: `sqlx` with bound parameters (compile-time checked queries where possible) or `diesel`; every owned-data query filters by `owner_id`; foreign resources → 404. Migrations: `sqlx migrate` (plain SQL).
- Crypto: `aes-gcm` crate (12-byte random nonce, AAD), `argon2` crate, `totp-rs`, `hmac` + `sha2`; `zeroize` key material.
- Hardening: `tower-http` (`SetResponseHeaderLayer` for the `security.md` §4 headers, `CorsLayer`, `RequestBodyLimitLayer` 100 KB, `TimeoutLayer` 30 s, `SetRequestIdLayer`/`PropagateRequestIdLayer`), same-origin check on unsafe methods, JSON-only writes (415; axum's `Json` extractor already rejects other content types).
- Rate limiting (`security.md` §4.1) with `tower_governor` (GCRA: burst = limit, period = window / limit):
  - Per IP: `GovernorConfigBuilder::default().period(Duration::from_millis(200)).burst_size(300).key_extractor(PeerIpKeyExtractor).use_headers().finish()` as a `GovernorLayer` on `/api`; a stricter config on the login, forgot and reset routes. Serve with `into_make_service_with_connect_info::<SocketAddr>()`.
  - Per user: a custom `KeyExtractor` that reads the session actor.
  - Per account (key from the body): the `governor` crate directly, `RateLimiter::keyed(Quota::with_period(Duration::from_secs(180)).unwrap().allow_burst(nonzero!(5u32)))`, `check_key(&hmac_email)`; on `Err(not_until)` answer 429 with `Retry-After` from `not_until.wait_time_from(clock.now())`. Call `retain_recent()` periodically.
  - Client IP: `PeerIpKeyExtractor` by default; `SmartIpKeyExtractor` reads forwarding headers, so use it only behind a proxy that overwrites them.
  - Governor is in-memory. Several instances: a Redis-backed limiter (fixed window or GCRA script via the `redis` crate) behind the same `KeyExtractor` interface.
  - Over-limit responses are 429 `{"error":"rate_limited"}` with `Retry-After` (map the governor error in `AppError`).
- Tests: `cargo test` with `axum::Router` + `tower::ServiceExt::oneshot` against a disposable DB; cross-user IDOR tests per endpoint.
- Test command: `cargo clippy -- -D warnings && cargo test`.
