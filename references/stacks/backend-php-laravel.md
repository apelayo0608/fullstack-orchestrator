# Backend: PHP (Laravel 11+)

No templates: port the design from `templates/server/`.
- Layout: keep controllers thin; `app/Domain`, `app/Application` (actions/use cases), `app/Infrastructure` (Eloquent/query repositories, crypto), `app/Http` (controllers, requests, resources). Bind ports to implementations in a service provider.
- Input: Form Requests that use `$request->validated()` only (never `$request->all()`); reject unknown keys explicitly; API Resources as response DTOs; models use `$fillable`, never `$guarded = []`.
- Actor: `auth()->user()` from the server session; never from the request body. Policies plus owner-scoped queries (`$user->notes()->findOrFail($id)` → 404).
- Data access: Eloquent/Query Builder with bindings, no raw interpolation. Migrations: Laravel migrations.
- Crypto: use `openssl_encrypt('aes-256-gcm')` with random 12-byte IV and AAD in a `FieldEncryptor` (the built-in `encrypted` cast does not bind AAD); `Hash::driver('argon2id')`; `pragmarx/google2fa`; `hash_hmac` for OTPs.
- Hardening: `RateLimiter`, security-headers middleware, CSRF/same-origin, strict CORS.
- Tests: Pest/PHPUnit feature tests with a test database; cross-user IDOR tests per endpoint.
- Test command: `composer test` (or `./vendor/bin/pest && ./vendor/bin/phpstan analyse`).
