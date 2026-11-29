# Database: Realm (on-device, mobile clients only)

- Valid only with `client` = android, ios, react-native or flutter. The data lives on the device; there is no server-side ownership boundary unless the app also syncs to a backend.
- Note: MongoDB deprecated Atlas Device Sync and the Realm SDKs; check the current status before choosing it for a new app and offer Room/SwiftData/SQLite as the alternative.
- Encrypt the Realm file with a 64-byte key generated per install and kept in the Keychain/Keystore; never hard-code it. Scope objects by user id when the device has several accounts.
- Without a backend, auth/MFA is limited to what the device supports (biometrics/local lock); say so in the plan so the user knows the MFA requirement is not met server-side.
- Migrations: schema versions with migration blocks; tests with in-memory Realm.
- Delivery: nothing to dockerize for the database.
