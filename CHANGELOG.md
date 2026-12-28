# Changelog

## [0.1.0] - 2026-12-29

### Added

- Objective-C core `SydiaSDK` (Foundation only, iOS 12+ / macOS 10.15+):
  - `SydiaStoreClient`: meta, anonymous account creation, paid product catalog,
    orders, sandbox-only simulate-pay, entitlements (restore), licensed paid
    package downloads, account bearer token handling.
  - `SydiaPushClient`: device registration with topics, topic updates,
    unregister, long-poll message retrieval, device token handling.
  - Typed models: `SydiaAccount`, `SydiaProduct` (with formatted price),
    `SydiaOrder`, `SydiaReceipt`, `SydiaEntitlement`, `SydiaPushRegistration`,
    `SydiaPushMessage`; static error domain/codes.
- Swift overlay `SydiaSDKSwift` (re-exports the ObjC API) with offline Ed25519
  receipt verification (`verifyReceipt(_:publicKeyBase64:)`, CryptoKit, iOS 13+)
  and canonical receipt payload reconstruction.
- 11 tests on macOS using `URLProtocol` stubs: account/order/entitlement flows,
  bearer headers and JSON bodies, error mapping (403 entitlement_required,
  network, decoding, local argument validation), push registration/topics/
  polling/unregister, Ed25519 receipt verification and tamper rejection.
- Works with `sydia-server` 0.3.0 store & push APIs (`docs/store-and-push.md`).
