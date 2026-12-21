# Client: React Native (Expo, TypeScript)

No templates (reuse the TanStack Query + Zustand split from `references/architecture.md` §5).
- Layout: `apps/mobile/` with Expo Router; `src/features/<name>/`, `src/shared/{api,stores,ui}`.
- Secrets: nothing secret in the bundle (`EXPO_PUBLIC_*` is public). Store tokens in `expo-secure-store`, never AsyncStorage. Use the API's session/token flow; MFA screens for TOTP and email OTP.
- Network: HTTPS only; base URL from config (emulators reach the host at `10.0.2.2` on Android, `localhost` on iOS). No CORS or proxy in native; the API still enforces ownership.
- Motion: `react-native-reanimated`, respect `AccessibilityInfo.isReduceMotionEnabled`.
- Tests: Jest + `@testing-library/react-native`; type check with `tsc --noEmit`.
- Test command: `npx tsc --noEmit && npx expo lint && npx jest`.
- Delivery: Docker covers the API and DB only; the app is built with EAS or `expo run:*` (plain).
- Mobile: design for small phones first, then tablets and rotation; wrap screens in `SafeAreaView`/`react-native-safe-area-context`, use `KeyboardAvoidingView` for forms, 44 pt touch targets, respect font scaling (`allowFontScaling`, test at large text).
- Auth transport and limits (`security.md` §4.2, §4.1): log in with `client: "native"`, keep the returned session token in secure storage and send it as `Authorization: Bearer`; clear it on logout and on 401. On 429, show the wait from `Retry-After` and never retry automatically.
- UI quality: match `.orchestrator/design.md` and the approved screen; theme tokens in the platform's theme system, never literal colours or sizes in views; designed loading, empty and error states. Spec: `references/ui-quality.md`.
