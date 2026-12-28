# Security Policy

`sydia-sdk` is the client library for Sydia's paid-package store and push
service. It handles account bearer tokens, purchase receipts and device push
tokens.

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting on this repository. Do not
open a public issue for security problems.

## Security notes

- **Tokens are bearer secrets.** `accountToken` and `deviceToken` are sent as
  `Authorization: Bearer …` over HTTPS. Store them in the Keychain; never log
  them or include them in crash reports.
- **HTTPS only.** Point the clients at `https://` origins. `NSURLSession`
  enforces App Transport Security; plain HTTP is only acceptable against a
  loopback development server.
- **Receipts.** `SydiaReceipt` is verified offline with Ed25519 through
  `SydiaSDKSwift.verifyReceipt(_:publicKeyBase64:)` using the server's
  `receipt_public_key` from `GET /store/v1/meta`. Pin that key in your app (or
  fetch it over a trusted connection) rather than trusting an arbitrary key
  supplied by the same untrusted channel. On iOS 12 and older, rely on the
  authenticated `GET /store/v1/me/entitlements` response over HTTPS.
- **No secrets are embedded in the SDK.** Payment provider secrets and
  `sydia-server` admin tokens never belong in an app binary.
- **Jailbroken devices** can be instrumented; treat local verification as a
  UX convenience, while the server enforces entitlement checks on every paid
  download.
