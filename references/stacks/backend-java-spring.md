# Backend: Java (Spring Boot 3, Java 21)

No templates: port the design from `templates/server/`.
- Layout: packages `domain`, `application`, `infrastructure`, `interface.web`; keep `domain` free of Spring and JPA annotations where practical (map entities in infrastructure). Config class is the composition root.
- Input: records with Bean Validation, `spring.jackson.deserialization.fail-on-unknown-properties=true`; response DTO records; `@ControllerAdvice` for error mapping.
- Actor: Spring Security principal from the server session (`@AuthenticationPrincipal`); never from body or params. Method security (`@PreAuthorize`) plus owner-scoped repositories.
- Data access: Spring Data JPA/JdbcTemplate with named/bound parameters; derived queries include the owner (`findByIdAndOwnerId`); foreign resources → 404. Migrations: Flyway (SQL).
- Crypto: JCA `AES/GCM/NoPadding` with 12-byte random IV and AAD; Spring Security `Argon2PasswordEncoder` (BouncyCastle); TOTP via `java-totp`/`otp-java`; `HmacSHA256` for OTP hashes.
- Hardening: Spring Security `headers()` (CSP `default-src 'none'`, HSTS, `frameOptions().deny()`, `referrerPolicy(NO_REFERRER)`, `Cache-Control: no-store`), CSRF/same-origin for cookie sessions, strict CORS, `server.max-http-request-header-size=16KB`, `server.tomcat.connection-timeout=20s`, `server.tomcat.max-swallow-size`, request body limits, JSON-only writes (415), request-id filter (MDC).
- Rate limiting (`security.md` §4.1) with Bucket4j (`com.bucket4j:bucket4j_jdk17-core`):
  - A `OncePerRequestFilter` for the global per-IP and per-user limits; per-account checks in the auth use case, where the email is parsed.
  - Buckets: `Bandwidth.builder().capacity(5).refillIntervally(5, Duration.ofMinutes(15)).build()`, one bucket per key. Single instance: buckets in a Caffeine cache with expiry. Several instances: `bucket4j_jdk17-lettuce` (`LettuceBasedProxyManager`) or `bucket4j_jdk17-redis-common` with `proxyManager.builder().build(key, () -> config)`.
  - `ConsumptionProbe probe = bucket.tryConsumeAndReturnRemaining(1)`; when not consumed, answer 429 `{"error":"rate_limited"}` with `Retry-After` = `probe.getNanosToWaitForRefill()` in seconds.
  - Client IP: `server.forward-headers-strategy=native` with `server.tomcat.remoteip.internal-proxies` set to your proxy addresses only.
- Tests: JUnit 5 + MockMvc/Testcontainers; cross-user IDOR tests per endpoint.
- Test command: `./mvnw verify` (or `./gradlew check`).
