# Backend: PHP (Laravel 11+)

No templates: port the design from `templates/server/`.
- Layout: keep controllers thin; `app/Domain`, `app/Application` (actions/use cases), `app/Infrastructure` (Eloquent/query repositories, crypto), `app/Http` (controllers, requests, resources). Bind ports to implementations in a service provider.
- Input: Form Requests that use `$request->validated()` only (never `$request->all()`); reject unknown keys explicitly; API Resources as response DTOs; models use `$fillable`, never `$guarded = []`.
- Actor: `auth()->user()` from the server session; never from the request body. Policies plus owner-scoped queries (`$user->notes()->findOrFail($id)` → 404).
- Data access: Eloquent/Query Builder with bindings, no raw interpolation. Migrations: Laravel migrations.
- Crypto: use `openssl_encrypt('aes-256-gcm')` with random 12-byte IV and AAD in a `FieldEncryptor` (the built-in `encrypted` cast does not bind AAD); `Hash::driver('argon2id')`; `pragmarx/google2fa`; `hash_hmac` for OTPs.
- Hardening: security-headers middleware (`security.md` §4 values), CSRF/same-origin, strict CORS, JSON-only writes (415), `post_max_size`/`upload_max_filesize` and PHP-FPM `request_terminate_timeout`, request-id middleware (log context).
- Rate limiting (`security.md` §4.1) with Laravel's `RateLimiter` and the `throttle:<name>` middleware:
  - In `AppServiceProvider::boot()`: `RateLimiter::for('api', fn (Request $r) => Limit::perMinute(300)->by('ip:'.$r->ip()))`, `RateLimiter::for('user', fn (Request $r) => Limit::perMinute(120)->by('user:'.$r->user()->id))`, and `RateLimiter::for('login', fn (Request $r) => [Limit::perMinutes(15, 30)->by('ip:'.$r->ip()), Limit::perMinutes(15, 5)->by('acct:'.hash_hmac('sha256', Str::lower(trim((string) $r->input('email'))), config('security.blind_index_key')))])`.
  - Each `Limit` gets `->response(fn ($request, array $headers) => response()->json(['error' => 'rate_limited'], 429, $headers))` (the headers include `Retry-After`). Forgot-password's account limit responds with the normal 202 body instead.
  - Failed-only counting where needed: `RateLimiter::tooManyAttempts($key, 5)` before the check, `RateLimiter::hit($key, 900)` on failure, `RateLimiter::availableIn($key)` for `Retry-After`.
  - `CACHE_STORE=redis` (or another shared store) when more than one app server runs.
  - Client IP: `$middleware->trustProxies(at: ['10.0.0.0/8'])` in `bootstrap/app.php` with your proxy addresses, never `'*'`.
- Tests: Pest/PHPUnit feature tests with a test database; cross-user IDOR tests per endpoint.
- Test command: `composer test` (or `./vendor/bin/pest && ./vendor/bin/phpstan analyse`).
