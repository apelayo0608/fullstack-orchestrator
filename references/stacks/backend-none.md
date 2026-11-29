# Backend: none (client talks to Supabase or a local database)

Use only when the database choice is `supabase` (BaaS) or `realm` (on-device). There is no custom API.
- Supabase: Row Level Security on every table (`owner_id = auth.uid()`), enabled by default and tested; service-role key never in a client; Supabase Auth for sessions and MFA (TOTP enrolment); Edge Functions for anything needing secrets or email OTP. Encrypt sensitive fields client-side or in an Edge Function with AES-256-GCM; do not rely on column-level plaintext.
- Realm: data stays on device; see `db-realm.md`.
- The IDOR requirement becomes "RLS policy per table plus a cross-user test using two real Supabase users".
