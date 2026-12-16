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
