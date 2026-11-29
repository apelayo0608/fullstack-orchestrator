# Database: Supabase (hosted PostgreSQL + Auth)

- Postgres with Row Level Security **enabled on every table** and policies `owner_id = auth.uid()` for select/insert/update/delete; no table without RLS, ever. Test the policies with two real users (cross-user suite).
- Never ship the `service_role` key to a client or commit it; clients get only the anon key and a user JWT. Keys in env / secret store.
- Auth: Supabase Auth for sessions; enable MFA (TOTP) enrolment and require `aal2` in policies for sensitive tables; email OTP via Supabase Auth OTP.
- Migrations: Supabase CLI (`supabase/migrations/*.sql`), applied locally with `supabase start` (Docker) and to the project with `supabase db push`.
- A custom backend is optional: choose `backend=none` for client-direct access, or keep a backend that talks to the Supabase Postgres connection string for privileged work.
- Encrypt sensitive fields with AES-256-GCM in the client or an Edge Function; Supabase does not bind AAD for you.
- Docker: `supabase start` already runs the local stack in Docker; do not hand-roll a compose file for it.
