# sydia-sdk

*Making the jailbreak community ready for AI and modern open-source software development.*

Client SDK for **Sydia's paid-package store and in-house push service** — an
open, Apple-free alternative to StoreKit + APNs for jailbroken iOS (rootless
and legacy) and the apps/tweaks distributed through Sydia.

The package ships two libraries:

| Library | Language | Deployment | Purpose |
| --- | --- | --- | --- |
| `SydiaSDK` | Objective-C (Foundation only) | iOS 12+ · macOS 10.15+ | Store client (accounts, products, orders, entitlements, licensed downloads) and push client (device registration, topics, poll/long-poll) |
| `SydiaSDKSwift` | Swift overlay | iOS 13+ for offline receipt verification | Re-exports the ObjC API and adds Ed25519 receipt verification via CryptoKit |

No third-party dependencies. The Objective-C core only uses Foundation
(`NSURLSession`, `NSJSONSerialization`), so it drops cleanly into old Xcode
toolchains and iOS versions for legacy jailbreak targets; on modern devices use
the Swift package or add `Sources/SydiaSDK` to your project directly.

Server side lives in [sydia-server](https://github.com/stev3fvcks/sydia-server)
(`docs/store-and-push.md`): server-side prices, anti-theft delivery, HMAC
payment webhooks, Ed25519 receipts, entitlement-gated downloads and
long-polling push.

## Installation

Swift Package Manager:

```swift
.package(url: "https://github.com/stev3fvcks/sydia-sdk.git", from: "0.1.0"),
```

```yaml
# project.yml (XcodeGen)
packages:
  SydiaSDK:
    path: ../sydia-sdk
targets:
  MyTweak:
    dependencies:
      - package: SydiaSDK
        product: SydiaSDKSwift
```

```swift
import SydiaSDKSwift
```

Objective-C only older target:

```objc
#import <SydiaSDK/SydiaSDK.h>
```

## In-app purchases (store client)

```swift
let store = SydiaStoreClient(baseURL: URL(string: "https://repo.sydia.dev")!)

// 1. Once per install: create an anonymous account and persist the token in
//    the Keychain (the server stores only its SHA-256 digest and shows it once).
store.createAccount { account, error in
    guard let account else { return }
    Keychain.save(account.accountToken, for: "sydia.account")
    store.updateAccountToken(account.accountToken)
}

// 2. Show the paid catalog for a repository.
store.fetchProducts(forRepo: "main") { products, error in
    // product.name, product.priceCents, product.currency, product.formattedPrice
}

// 3. Buy: create an order, complete payment with your provider adapter
//    (the adapter calls the server webhook), then refresh entitlements.
store.createOrder(forRepo: "main", product: "paidapp") { order, _ in
    // hand order.orderID + amountCents to your payment flow, then:
    store.fetchEntitlements { entitlements, _ in
        // entitlement.receipt is the signed proof of purchase
    }
}

// 4. Restore purchases on any device with the same account token.
store.fetchEntitlements { entitlements, _ in }

// 5. Offline receipt verification (CryptoKit, iOS 13+):
let meta = /* receipt_public_key from GET /store/v1/meta */
let valid = SydiaSDKSwift.verifyReceipt(receipt, publicKeyBase64: meta.receiptPublicKey)

// 6. Licensed download (requires the account token + entitlement):
store.downloadPackage(forRepo: "main", name: "paidapp", version: "1.0.0", architecture: "iphoneos-arm64") { data, error in
    // error code SydiaSDKErrorEntitlementRequired (403) when not owned
}
```

Payment flow in one line: `createOrder` → your payment provider (Stripe,
PayPal, …) collects money and its adapter calls
`POST /store/v1/webhooks/payments` on your `sydia-server` → the server marks
the order paid and issues the entitlement + receipt → `fetchEntitlements`
returns it. Development servers with `allow_simulated_payments = true` expose
`simulatePaymentForOrderID:completion:` for local testing.

Anti-theft properties enforced by the server (see sydia-server docs):

- prices are server-side only; `.deb` control files cannot set prices;
- paid packages disappear from the public APT indexes and pool routes;
- every paid download requires an account token with a matching entitlement;
- receipts are Ed25519-signed and verify offline;
- payment webhooks are HMAC-SHA256 authenticated and amount-checked.

Account tokens are bearer secrets — store them in the Keychain (or your own
secure storage) and never log them. Accounts are anonymous; losing the token
means losing access to the purchases, so back it up with your app's data.

## Push notifications

The server runs its own push queue (poll/long-poll over HTTPS — no APNs, no
Apple developer account). Devices register with a topic list; package owners
send notifications either with the admin API or from their own backend via a
`[[plugins]]` push token in `sydia-server.toml`.

```swift
let push = SydiaPushClient(baseURL: URL(string: "https://repo.sydia.dev")!)
push.registerDevice(withName: "iPhone", topics: ["dev.sydia.welcome"]) { registration, error in
    guard let registration else { return }
    push.updateDeviceToken(registration.pushToken) // persist in Keychain
}

// Long poll (server clamps wait to 20 s). Track the highest seq you processed.
push.poll(after: lastSeq, wait: 20) { messages, error in
    for message in messages ?? [] {
        lastSeq = max(lastSeq, message.seq)
        // present a local notification (UNUserNotificationCenter on iOS 10+),
        // trigger a refresh, or route on message.data
    }
}
```

Topic conventions: `dev.sydia.welcome` for a package's users, `*` to receive
everything (device-side), no topic on the server = broadcast. Push content is
validated server-side (title ≤ 120 chars, body ≤ 1000 chars, JSON-object data ≤
4 KiB).

## API surface

`SydiaStoreClient`: `fetchMeta`, `createAccount`, `fetchProducts(forRepo:)`,
`createOrder(forRepo:product:)`, `fetchOrder(withID:)`,
`simulatePayment(forOrderID:)` (dev only), `fetchEntitlements`,
`ownsProduct:inRepo:`, `downloadPackage(forRepo:name:version:architecture:)`,
`updateAccountToken:`.

`SydiaPushClient`: `registerDevice(withName:topics:)`, `updateTopics`,
`unregister`, `poll(after:wait:)`, `updateDeviceToken:`.

All calls are completion-handler based and thread-safe to call from any queue;
completions run on a URLSession delegate queue — hop to the main queue before
touching UI. Errors use the `SydiaSDKErrorDomain` domain with static server
messages (`SydiaSDKErrorCode`: `notConfigured`, `invalidArguments`, `network`,
`http`, `decoding`, `entitlementRequired`).

## Legacy iOS notes

- The Objective-C core avoids Swift-only runtime features and APIs newer than
  iOS 12 (Foundation `NSURLSession`, `NSJSONSerialization`,
  `NSCharacterSet`); for iOS 9–11 builds compile `Sources/SydiaSDK` directly in
  your Xcode project.
- Offline Ed25519 verification uses CryptoKit (iOS 13+). On older systems,
  treat `GET /store/v1/me/entitlements` (over HTTPS, with the account token) as
  the source of truth and verify the receipt online when needed.
- `SydiaSDKSwift.verifyReceipt` rebuilds the canonical receipt payload in the
  exact key order the Rust server signs (`v, account_id, repo, product,
  order_id, issued_at`) — do not re-serialize via `NSJSONSerialization`, whose
  key order is undefined.

## Development

```sh
swift test        # 11 tests on macOS: store/push clients via URLProtocol,
                  # Ed25519 receipt verification, error mapping
```

## License

MIT — see [LICENSE](LICENSE).

## Sydia ecosystem

| Repository | What it is |
| --- | --- |
| [Sydia](https://github.com/stev3fvcks/Sydia) | The iOS package manager (`SydiaCore`, SwiftUI on stev3ui) |
| [sydia-server](https://github.com/stev3fvcks/sydia-server) | Rust APT repository server with store, push service and plugins |
| [sydia-sdk](https://github.com/stev3fvcks/sydia-sdk) | This SDK (Objective-C core + Swift overlay) |
| [sydia-server-mcp](https://github.com/stev3fvcks/sydia-server-mcp) | MCP tooling to operate sydia-server |
| [sydia-package-mcp](https://github.com/stev3fvcks/sydia-package-mcp) | MCP tooling for `.deb` packages |
| [sydia-package-template](https://github.com/stev3fvcks/sydia-package-template) | Package template repo |
| [sydia-skills](https://github.com/stev3fvcks/sydia-skills) | Agent skills for the ecosystem |
| [stev3ui](https://github.com/stev3fvcks/stev3ui) | Shared SwiftUI design system |
