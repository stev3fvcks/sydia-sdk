import XCTest
import CryptoKit
@testable import SydiaSDKSwift

/// Opt-in end-to-end test against a real sydia-server with commerce enabled
/// and `allow_simulated_payments = true`, e.g.:
///
///     SYDIA_STORE_URL=http://127.0.0.1:8791 SYDIA_STORE_PRODUCT=com.example.demo \
///       swift test --filter StoreIntegrationTests
///
/// Skipped by default so `swift test` never needs the network.
final class StoreIntegrationTests: XCTestCase {
    private func configuredURL() throws -> URL {
        guard let raw = ProcessInfo.processInfo.environment["SYDIA_STORE_URL"],
              let url = URL(string: raw) else {
            throw XCTSkip("SYDIA_STORE_URL is not set; skipping real-server integration test")
        }
        return url
    }

    private func productName() -> String {
        ProcessInfo.processInfo.environment["SYDIA_STORE_PRODUCT"] ?? "com.example.sydiatemplate"
    }

    func testRealServerPurchaseDownloadRecoveryAndPush() async throws {
        let baseURL = try configuredURL()
        let store = SydiaStoreClient(baseURL: baseURL)

        // 1. Meta + catalog.
        let meta: [String: Any] = try await withCheckedThrowingContinuation { continuation in
            store.fetchMeta { meta, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: meta ?? [:])
            }
        }
        XCTAssertEqual(meta["enabled"] as? Bool, true)
        XCTAssertEqual(meta["simulated_payments"] as? Bool, true, "integration test needs allow_simulated_payments = true")
        guard let publicKey = meta["receipt_public_key"] as? String, !publicKey.isEmpty else {
            return XCTFail("meta has no receipt_public_key")
        }
        let products: [SydiaProduct] = try await withCheckedThrowingContinuation { continuation in
            store.fetchAllProducts { products, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: products ?? [])
            }
        }
        let targetName = productName()
        guard let product = products.first(where: { $0.name == targetName }) else {
            return XCTFail("product \(targetName) is not listed by the store")
        }
        XCTAssertFalse(product.version.isEmpty)
        XCTAssertFalse(product.architecture.isEmpty)
        XCTAssertGreaterThan(product.sizeBytes, 0)

        // 2. Account + recovery key + device binding.
        let account: SydiaAccount = try await withCheckedThrowingContinuation { continuation in
            store.createAccount { account, error in
                if let error { continuation.resume(throwing: error); return }
                guard let account else {
                    continuation.resume(throwing: NSError(domain: SydiaSDKErrorDomain, code: SydiaSDKErrorCode.decoding.rawValue))
                    return
                }
                continuation.resume(returning: account)
            }
        }
        XCTAssertTrue(account.accountID.hasPrefix("acc_"))
        XCTAssertTrue(account.recoveryKey?.hasPrefix("rec_") ?? false)
        store.updateAccountToken(account.accountToken)
        let deviceID = "sdk-it-\(UUID().uuidString.lowercased().prefix(18))"
        let registration: SydiaDeviceRegistration = try await withCheckedThrowingContinuation { continuation in
            store.registerDevice(withID: deviceID, name: "SDK Integration") { registration, error in
                if let error { continuation.resume(throwing: error); return }
                guard let registration else {
                    continuation.resume(throwing: NSError(domain: SydiaSDKErrorDomain, code: SydiaSDKErrorCode.decoding.rawValue))
                    return
                }
                continuation.resume(returning: registration)
            }
        }
        XCTAssertEqual(registration.deviceID, deviceID)
        store.updateDeviceToken(registration.deviceToken)

        // 3. Order + simulated payment + offline receipt verification.
        let order: SydiaOrder = try await withCheckedThrowingContinuation { continuation in
            store.createOrder(forRepo: product.repo, product: product.name) { order, error in
                if let error { continuation.resume(throwing: error); return }
                guard let order else {
                    continuation.resume(throwing: NSError(domain: SydiaSDKErrorDomain, code: SydiaSDKErrorCode.decoding.rawValue))
                    return
                }
                continuation.resume(returning: order)
            }
        }
        XCTAssertEqual(order.status, .pending)
        XCTAssertEqual(order.amountCents, product.priceCents)
        XCTAssertEqual(order.currency, product.currency)
        let entitlement: SydiaEntitlement = try await withCheckedThrowingContinuation { continuation in
            store.simulatePayment(forOrderID: order.orderID) { entitlement, error in
                if let error { continuation.resume(throwing: error); return }
                guard let entitlement else {
                    continuation.resume(throwing: NSError(domain: SydiaSDKErrorDomain, code: SydiaSDKErrorCode.decoding.rawValue))
                    return
                }
                continuation.resume(returning: entitlement)
            }
        }
        XCTAssertEqual(entitlement.product, product.name)
        XCTAssertEqual(entitlement.orderID, order.orderID)
        XCTAssertTrue(SydiaSDKSwift.verifyReceipt(entitlement.receipt, publicKeyBase64: publicKey))

        let entitlements: [SydiaEntitlement] = try await withCheckedThrowingContinuation { continuation in
            store.fetchEntitlements { entitlements, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: entitlements ?? [])
            }
        }
        XCTAssertTrue(entitlements.contains { $0.product == product.name && $0.orderID == order.orderID })
        XCTAssertTrue(store.ownsProduct(product.name, inRepo: product.repo))

        // 4. Licensed download + checksum.
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            store.downloadPackage(forRepo: product.repo, name: product.name, version: product.version, architecture: product.architecture) { data, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: data ?? Data())
            }
        }
        XCTAssertEqual(Int64(data.count), product.sizeBytes)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, product.sha256?.lowercased())

        // Device list exposes the bound device.
        let devices: [SydiaAccountDevice] = try await withCheckedThrowingContinuation { continuation in
            store.fetchDevices { devices, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: devices ?? [])
            }
        }
        XCTAssertTrue(devices.contains { $0.deviceID == deviceID })

        // 5. Recovery rotates the account token; old token stops working.
        guard let recoveryKey = account.recoveryKey else { return XCTFail("no recovery key") }
        let recovered: SydiaAccount = try await withCheckedThrowingContinuation { continuation in
            store.recoverAccount(withRecoveryKey: recoveryKey) { account, error in
                if let error { continuation.resume(throwing: error); return }
                guard let account else {
                    continuation.resume(throwing: NSError(domain: SydiaSDKErrorDomain, code: SydiaSDKErrorCode.decoding.rawValue))
                    return
                }
                continuation.resume(returning: account)
            }
        }
        XCTAssertEqual(recovered.accountID, account.accountID)
        XCTAssertNotEqual(recovered.accountToken, account.accountToken)
        XCTAssertNotEqual(recovered.recoveryKey, recoveryKey)
        let oldTokenFailed: Bool = await withCheckedContinuation { continuation in
            store.fetchEntitlements { _, error in
                continuation.resume(returning: error != nil)
            }
        }
        XCTAssertTrue(oldTokenFailed, "rotated account token must be rejected")
        store.updateAccountToken(recovered.accountToken)
        // Re-binding the same device id rotates its device token without using a slot.
        let rebound: SydiaDeviceRegistration = try await withCheckedThrowingContinuation { continuation in
            store.registerDevice(withID: deviceID, name: "SDK Integration") { registration, error in
                if let error { continuation.resume(throwing: error); return }
                guard let registration else {
                    continuation.resume(throwing: NSError(domain: SydiaSDKErrorDomain, code: SydiaSDKErrorCode.decoding.rawValue))
                    return
                }
                continuation.resume(returning: registration)
            }
        }
        store.updateDeviceToken(rebound.deviceToken)
        let restoredEntitlements: [SydiaEntitlement] = try await withCheckedThrowingContinuation { continuation in
            store.fetchEntitlements { entitlements, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: entitlements ?? [])
            }
        }
        XCTAssertTrue(restoredEntitlements.contains { $0.product == product.name })

        // 6. Push registration / poll / unregister against the same server.
        let push = SydiaPushClient(baseURL: baseURL)
        let pushRegistration: SydiaPushRegistration = try await withCheckedThrowingContinuation { continuation in
            push.registerDevice(withName: "SDK Integration", topics: ["dev.sydia.welcome"]) { registration, error in
                if let error { continuation.resume(throwing: error); return }
                guard let registration else {
                    continuation.resume(throwing: NSError(domain: SydiaSDKErrorDomain, code: SydiaSDKErrorCode.decoding.rawValue))
                    return
                }
                continuation.resume(returning: registration)
            }
        }
        push.updateDeviceToken(pushRegistration.pushToken)
        let messages: [SydiaPushMessage] = try await withCheckedThrowingContinuation { continuation in
            push.poll(after: 0, wait: 0) { messages, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: messages ?? [])
            }
        }
        _ = messages // queue contents vary; the call must succeed for this device.
        let removed: Bool = try await withCheckedThrowingContinuation { continuation in
            push.unregister { success, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: success)
            }
        }
        XCTAssertTrue(removed)
    }
}
