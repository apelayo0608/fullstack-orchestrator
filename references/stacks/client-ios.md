# Client: iOS / macOS (Swift, SwiftUI)

No templates. Use the `write-swift` skill's guidance where available.
- Layout: Swift package or Xcode targets for `Domain`, `Data`, `UI`; `@Observable` view models; async/await with `URLSession`; Swift 6 strict concurrency.
- Secrets: nothing secret in the bundle. Tokens in the Keychain. App Transport Security stays on (HTTPS); `localhost` works from the simulator in debug builds only.
- Local data: SwiftData/Core Data/SQLite or Realm (see `db-realm.md`); scope rows by user id.
- Auth/MFA screens for TOTP and email OTP against the API.
- Motion: respect `accessibilityReduceMotion`.
- Tests: Swift Testing / XCTest.
- Test command: `xcodebuild test -scheme <Scheme> -destination 'platform=iOS Simulator,name=<device>'` (or `swift test` for packages).
- Delivery: Docker covers the API and DB only; the app builds with Xcode (plain).
- Mobile: iPhone SE size first, then Pro Max, iPad and rotation; respect safe areas and the keyboard, 44 pt touch targets, Dynamic Type (test at the largest sizes), `ViewThatFits`/size classes for adaptive layouts.
- Auth transport and limits (`security.md` §4.2, §4.1): log in with `client: "native"`, keep the returned session token in secure storage and send it as `Authorization: Bearer`; clear it on logout and on 401. On 429, show the wait from `Retry-After` and never retry automatically.
- UI quality: match `.orchestrator/design.md` and the approved screen; theme tokens in the platform's theme system, never literal colours or sizes in views; designed loading, empty and error states. Spec: `references/ui-quality.md`.
