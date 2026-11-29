# Backend: Python (FastAPI default, Django when the user asks)

No templates: port the design from `templates/server/` (TypeScript) to Python.
- Layout: `apps/api/app/{domain,application,infrastructure,interface}/`, `main.py` as composition root. FastAPI: routers in `interface/http/`, Pydantic models with `model_config = ConfigDict(extra="forbid")` (strict, unknown keys rejected) as input schemas and explicit response models as DTOs. Django: keep business logic out of views/models; use services + repositories; DRF serializers with explicit fields.
- Actor: dependency (`Depends(current_actor)`) / middleware sets the actor from the server session; never read owner or role from the body.
- Data access: SQLAlchemy 2 Core/ORM or the DB driver with bound parameters; every query on owned data filters by `owner_id` in the same statement; foreign resources return 404. Migrations: Alembic (FastAPI) or Django migrations.
- Crypto: `cryptography` (`AESGCM`, 12-byte random nonce, AAD = table|column|rowId|ownerId, envelope `v1.<keyId>.<iv>.<tag>.<ct>`); passwords with `argon2-cffi`; TOTP with `pyotp` (±1 step, replay guard); OTPs HMAC-SHA-256 hashed.
- Hardening: security headers middleware, rate limits (`slowapi` / `django-ratelimit`), same-origin check on unsafe methods, CORS without wildcard + credentials, secrets from env.
- Tests: `pytest` + `httpx`/test client against a disposable DB; cross-user IDOR tests per endpoint.
- Test command: `ruff check . && mypy . && pytest` (adjust to what the project has).
