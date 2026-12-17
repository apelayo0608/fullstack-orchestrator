# Backend: Ruby (Rails 8, API mode)

No templates: port the design from `templates/server/`.
- Layout: keep controllers thin; `app/domain`, `app/services` (use cases), `app/repositories` or scoped model methods, `app/serializers`/`app/views` for DTOs, `lib/crypto`. Keep business rules out of controllers and callbacks.
- Input: strong parameters (`params.require(...).permit(...)`) with `action_on_unpermitted_parameters = :raise`; explicit serializers (no `render json: record`).
- Actor: `Current.user` from the server session; never from params. Owner-scoped lookups (`current_user.notes.find(id)` → 404 via `RecordNotFound`); Pundit policies.
- Data access: ActiveRecord with bound parameters, never string interpolation in `where`. Migrations: Rails migrations.
- Crypto: `OpenSSL::Cipher.new('aes-256-gcm')` with random 12-byte IV and `auth_data` = table|column|rowId|ownerId (Active Record Encryption does not bind AAD this way, so wrap a `FieldEncryptor`); `argon2` gem; `rotp`; `OpenSSL::HMAC` for OTPs.
- Hardening: `config.force_ssl` (HSTS), API CSP in `config/initializers/content_security_policy.rb` (`default_src :none`, `frame_ancestors :none`), `nosniff`/`no-store` headers, same-origin/CSRF for cookie sessions, strict CORS (`rack-cors`), JSON-only writes (415), Puma `persistent_timeout` and `first_data_timeout`, request id (`config.log_tags = [:request_id]`).
- Rate limiting (`security.md` §4.1):
  - Per endpoint, Rails 8's built-in controller `rate_limit`: `rate_limit to: 30, within: 15.minutes, by: -> { request.remote_ip }, name: "login-ip", only: :create, with: -> { too_many }` plus `rate_limit to: 5, within: 15.minutes, by: -> { account_key(params[:email]) }, name: "login-acct", only: :create, with: -> { too_many }`. `too_many` renders `{ error: "rate_limited" }` with status 429 and sets `Retry-After`.
  - Global and per-user: `rack-attack`, e.g. `Rack::Attack.throttle("api/ip", limit: 300, period: 60) { |req| req.ip if req.path.start_with?("/api") }`, and `throttled_responder` returning the same 429 JSON with `Retry-After`.
  - Both use a shared cache store in production (`config.cache_store` Solid Cache or Redis; `Rack::Attack.cache.store` set to it).
  - Client IP: `config.action_dispatch.trusted_proxies` lists only your proxies; key on `request.remote_ip` (in rack-attack, `ActionDispatch::Request.new(req.env).remote_ip`).
- Tests: RSpec or Minitest request specs against a test DB; cross-user IDOR tests per endpoint.
- Test command: `bin/rails test` (or `bundle exec rspec`) plus `bundle exec rubocop`.
