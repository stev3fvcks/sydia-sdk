# Changelog

## [0.2.0] - 2026-12-29

### Added

- **Checkout URLs**: `SydiaOrder.checkoutURL` / `paymentProvider` expose the
  hosted Stripe Checkout session returned by `POST /store/v1/orders` when the
  server uses `payment_provider = "stripe"`.
- **Account recovery**: `createAccount` exposes the single-use `recoveryKey`;
  `recoverAccountWithRecoveryKey:completion:` rotates the account token and
  recovery key via `POST /store/v1/accounts/recover`.
- **Account-bound devices** (App-Store-style download authorization):
  `registerDeviceWithID:name:completion:` (`POST /store/v1/me/devices`),
  `fetchDevicesWithCompletion:` and `removeDeviceWithID:completion:`;
  `SydiaDeviceRegistration` / `SydiaAccountDevice` models; `deviceToken`
  property and `X-Sydia-Device-Token` header on licensed downloads; error
  codes `SydiaSDKErrorDeviceRequired` (7) and
  `SydiaSDKErrorDeviceLimitReached` (8).
- **All-repo catalog**: `fetchAllProductsWithCompletion:` (`GET /store/v1/products`).
- **Product metadata**: `SydiaProduct` now exposes `title`, `synopsis`,
  `version`, `architecture`, `section`, `sizeBytes`, `installedSizeKiB`,
  `sha256` and `depends` so apps can render a store and verify downloads.
- 17 tests (was 11): recovery, all-products, device register/list/remove,
  device-required/device-limit error mapping, checkout URL decoding, enriched
  product metadata, device header on downloads.

### Changed

- User-Agent is `SydiaSDK/0.2.0`; `SydiaSDKSwift.version` is `0.2.0`.
- CI also builds `SydiaSDK` for generic iOS device (iOS 12 deployment target)
  with `xcodebuild`, in addition to `swift test` on macOS.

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
