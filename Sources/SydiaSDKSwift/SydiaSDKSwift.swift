import Foundation
#if canImport(SydiaSDK)
@_exported import SydiaSDK
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Swift overlay for `SydiaSDK`: offline Ed25519 verification of entitlement
/// receipts and small conveniences. The Objective-C API is re-exported so
/// `import SydiaSDKSwift` is the only import a Swift app needs.
public enum SydiaSDKSwift {
    public static let version = "0.1.0"

    /// The exact bytes the server signs: compact JSON of the receipt payload
    /// with keys in the fixed order `v, account_id, repo, product, order_id,
    /// issued_at` (matching `serde_json::to_vec` on the Rust struct).
    public static func canonicalReceiptPayload(for receipt: SydiaReceipt) -> String {
        let version = (receipt.payload["v"] as? NSNumber)?.intValue ?? 1
        return "{"
            + "\"v\":\(version),"
            + "\"account_id\":\(jsonString(receipt.accountID)),"
            + "\"repo\":\(jsonString(receipt.repo)),"
            + "\"product\":\(jsonString(receipt.product)),"
            + "\"order_id\":\(jsonString(receipt.orderID)),"
            + "\"issued_at\":\(jsonString(receipt.issuedAt))"
            + "}"
    }

    /// Verifies an entitlement receipt offline against the server's
    /// `receipt_public_key` (base64, from `GET /store/v1/meta`). Uses
    /// CryptoKit's Ed25519 verification on iOS 13+/macOS 10.15+; older
    /// systems should treat `GET /store/v1/me/entitlements` as the source of
    /// truth instead.
    @available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
    public static func verifyReceipt(_ receipt: SydiaReceipt, publicKeyBase64: String) -> Bool {
        #if canImport(CryptoKit)
        guard let keyData = Data(base64Encoded: publicKeyBase64), keyData.count == 32,
              let signature = Data(base64Encoded: receipt.signature), signature.count == 64,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData)
        else { return false }
        let payload = Data(canonicalReceiptPayload(for: receipt).utf8)
        return key.isValidSignature(signature, for: payload)
        #else
        return false
        #endif
    }

    /// Escapes a string as a JSON string literal (defensive; server-issued
    /// receipt fields are identifiers and RFC 3339 timestamps).
    static func jsonString(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
        return out
    }
}
