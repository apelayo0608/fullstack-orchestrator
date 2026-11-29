# Backend: Ruby (Rails 8, API mode)

No templates: port the design from `templates/server/`.
- Layout: keep controllers thin; `app/domain`, `app/services` (use cases), `app/repositories` or scoped model methods, `app/serializers`/`app/views` for DTOs, `lib/crypto`. Keep business rules out of controllers and callbacks.
- Input: strong parameters (`params.require(...).permit(...)`) with `action_on_unpermitted_parameters = :raise`; explicit serializers (no `render json: record`).
- Actor: `Current.user` from the server session; never from params. Owner-scoped lookups (`current_user.notes.find(id)` → 404 via `RecordNotFound`); Pundit policies.
- Data access: ActiveRecord with bound parameters, never string interpolation in `where`. Migrations: Rails migrations.
- Crypto: `OpenSSL::Cipher.new('aes-256-gcm')` with random 12-byte IV and `auth_data` = table|column|rowId|ownerId (Active Record Encryption does not bind AAD this way, so wrap a `FieldEncryptor`); `argon2` gem; `rotp`; `OpenSSL::HMAC` for OTPs.
- Hardening: `rack-attack`, secure headers, same-origin/CSRF for cookie sessions, strict CORS (`rack-cors`).
- Tests: RSpec or Minitest request specs against a test DB; cross-user IDOR tests per endpoint.
- Test command: `bin/rails test` (or `bundle exec rspec`) plus `bundle exec rubocop`.
