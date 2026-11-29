# Backend: Java (Spring Boot 3, Java 21)

No templates: port the design from `templates/server/`.
- Layout: packages `domain`, `application`, `infrastructure`, `interface.web`; keep `domain` free of Spring and JPA annotations where practical (map entities in infrastructure). Config class is the composition root.
- Input: records with Bean Validation, `spring.jackson.deserialization.fail-on-unknown-properties=true`; response DTO records; `@ControllerAdvice` for error mapping.
- Actor: Spring Security principal from the server session (`@AuthenticationPrincipal`); never from body or params. Method security (`@PreAuthorize`) plus owner-scoped repositories.
- Data access: Spring Data JPA/JdbcTemplate with named/bound parameters; derived queries include the owner (`findByIdAndOwnerId`); foreign resources → 404. Migrations: Flyway (SQL).
- Crypto: JCA `AES/GCM/NoPadding` with 12-byte random IV and AAD; Spring Security `Argon2PasswordEncoder` (BouncyCastle); TOTP via `java-totp`/`otp-java`; `HmacSHA256` for OTP hashes.
- Hardening: Spring Security headers, CSRF/same-origin for cookie sessions, rate limiting (Bucket4j), strict CORS.
- Tests: JUnit 5 + MockMvc/Testcontainers; cross-user IDOR tests per endpoint.
- Test command: `./mvnw verify` (or `./gradlew check`).
