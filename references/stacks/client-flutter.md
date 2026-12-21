# Client: Flutter (Dart)

No templates.
- Layout: `apps/mobile/lib/{domain,application,infrastructure,presentation}`; state with Riverpod (server state via async providers, UI state in notifiers) or BLoC; `dio` or `http` for the API.
- Secrets: nothing secret in the app (assume it can be decompiled). Tokens in `flutter_secure_storage`. HTTPS only; consider certificate pinning for high-risk apps. `--dart-define` values are not secret.
- Auth/MFA screens for TOTP and email OTP against the API; the API still enforces ownership.
- Motion: respect `MediaQuery.disableAnimations`.
- Tests: `flutter test` (unit and widget), `integration_test` for flows.
- Test command: `flutter analyze && flutter test`.
- Delivery: Docker covers the API and DB only; the app is built with `flutter build` (plain).
- Mobile: design for small phones first, then tablets and rotation; `SafeArea`, `LayoutBuilder`/`MediaQuery` breakpoints, 48 dp touch targets, forms scroll above the keyboard (`resizeToAvoidBottomInset`), test with large text scale.
- Auth transport and limits (`security.md` §4.2, §4.1): log in with `client: "native"`, keep the returned session token in secure storage and send it as `Authorization: Bearer`; clear it on logout and on 401. On 429, show the wait from `Retry-After` and never retry automatically.
- UI quality: match `.orchestrator/design.md` and the approved screen; theme tokens in the platform's theme system, never literal colours or sizes in views; designed loading, empty and error states. Spec: `references/ui-quality.md`.
