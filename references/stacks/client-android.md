# Client: Android (Kotlin, Jetpack Compose)

No templates.
- Layout: Gradle multi-module or single `app` with packages `domain`, `data`, `ui`; MVVM with `ViewModel` + `StateFlow`; Hilt for DI; Retrofit/Ktor + kotlinx.serialization (`ignoreUnknownKeys` only on responses you control).
- Secrets: nothing secret in the APK. Tokens in `EncryptedSharedPreferences`/Keystore. `usesCleartextTraffic=false`; `10.0.2.2` reaches the host machine from the emulator in debug builds only.
- Local data: Room (SQLite, optionally SQLCipher) or Realm (see `db-realm.md`); scope rows by user id.
- Auth/MFA screens for TOTP and email OTP against the API.
- Motion: respect `Settings.Global.ANIMATOR_DURATION_SCALE`/reduce motion.
- Tests: JUnit + Turbine for ViewModels, Compose UI tests.
- Test command: `./gradlew lintDebug testDebugUnitTest`.
- Delivery: Docker covers the API and DB only; the app builds with Gradle in Android Studio (plain).
- Mobile: small phones first, then tablets, foldables and rotation (`WindowSizeClass`, adaptive layouts); edge-to-edge with `WindowInsets` (status bar, nav bar, IME), 48 dp touch targets, `sp` text that scales.
- Auth transport and limits (`security.md` §4.2, §4.1): log in with `client: "native"`, keep the returned session token in secure storage and send it as `Authorization: Bearer`; clear it on logout and on 401. On 429, show the wait from `Retry-After` and never retry automatically.
- UI quality: match `.orchestrator/design.md` and the approved screen; theme tokens in the platform's theme system, never literal colours or sizes in views; designed loading, empty and error states. Spec: `references/ui-quality.md`.
