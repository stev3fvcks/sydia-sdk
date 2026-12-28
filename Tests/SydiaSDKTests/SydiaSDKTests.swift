import XCTest
import CryptoKit
@testable import SydiaSDKSwift

final class MockURLProtocol: URLProtocol {
    struct Stub {
        var status: Int = 200
        var body: String = "{}"
        var headers: [String: String] = ["Content-Type": "application/json"]
    }

    static var handler: ((URLRequest) throws -> Stub)?
    static var lastRequest: URLRequest?
    static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        MockURLProtocol.lastRequest = request
        MockURLProtocol.requestCount += 1
        guard let handler = MockURLProtocol.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let stub = try handler(request)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: stub.status,
                httpVersion: "HTTP/1.1",
                headerFields: stub.headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(stub.body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    static func reset() {
        handler = nil
        lastRequest = nil
        requestCount = 0
    }

    /// URLSession moves `httpBody` into `httpBodyStream` when using a custom
    /// URLProtocol, so read whichever is present.
    static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }

    static func bodyJSON(_ request: URLRequest) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: body(of: request))) as? [String: Any] ?? [:]
    }

    static func makeConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return config
    }
}

final class SydiaSDKTests: XCTestCase {
    let baseURL = URL(string: "https://repo.example.test")!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    private func storeClient() -> SydiaStoreClient {
        SydiaStoreClient(baseURL: baseURL, sessionConfiguration: MockURLProtocol.makeConfiguration())
    }

    private func pushClient() -> SydiaPushClient {
        SydiaPushClient(baseURL: baseURL, sessionConfiguration: MockURLProtocol.makeConfiguration())
    }

    // MARK: - Store

    func testCreateAccountParsesCredentials() {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/store/v1/accounts")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            return .init(status: 201, body: #"{"account_id":"acc_abc","account_token":"tok_123"}"#)
        }
        let expectation = expectation(description: "createAccount")
        storeClient().createAccount { account, error in
            XCTAssertNil(error)
            XCTAssertEqual(account?.accountID, "acc_abc")
            XCTAssertEqual(account?.accountToken, "tok_123")
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func testFetchProductsAndPriceFormatting() {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/store/v1/repos/main/products")
            return .init(body: """
            {"repo":"main","products":[
              {"repo":"main","name":"paidapp","price_cents":299,"currency":"USD"},
              {"repo":"main","name":"euroapp","price_cents":1050,"currency":"EUR"}
            ]}
            """)
        }
        let expectation = expectation(description: "products")
        let client = storeClient()
        client.fetchProducts(forRepo: "main") { products, error in
            XCTAssertNil(error)
            XCTAssertEqual(products?.count, 2)
            XCTAssertEqual(products?[0].name, "paidapp")
            XCTAssertEqual(products?[0].priceCents, 299)
            XCTAssertEqual(products?[0].formattedPrice, "$2.99")
            XCTAssertEqual(products?[1].currency, "EUR")
            XCTAssertEqual(products?[1].formattedPrice, "10.50 EUR")
            XCTAssertEqual(client.cachedProducts.count, 2)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func testCreateOrderSendsBearerTokenAndBody() {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/store/v1/orders")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer acct_token")
            let body = MockURLProtocol.bodyJSON(request)
            XCTAssertEqual(body["repo"] as? String, "main")
            XCTAssertEqual(body["product"] as? String, "paidapp")
            return .init(status: 201, body: """
            {"order":{"id":"ord_1","account_id":"acc_1","repo":"main","product":"paidapp",
             "amount_cents":299,"currency":"USD","status":"pending","created_at":"2026-12-29T04:00:00Z",
             "paid_at":null,"provider_txn_id":null,"simulated":false}}
            """)
        }
        let client = storeClient()
        // Without a token the client fails before touching the network.
        let noToken = expectation(description: "no token")
        client.createOrder(forRepo: "main", product: "paidapp") { order, error in
            XCTAssertNil(order)
            XCTAssertEqual((error as NSError?)?.domain, SydiaSDKErrorDomain)
            XCTAssertEqual((error as NSError?)?.code, SydiaSDKErrorCode.notConfigured.rawValue)
            noToken.fulfill()
        }
        wait(for: [noToken], timeout: 5)
        XCTAssertEqual(MockURLProtocol.requestCount, 0)

        client.updateAccountToken("acct_token")
        let expectation = expectation(description: "order")
        client.createOrder(forRepo: "main", product: "paidapp") { order, error in
            XCTAssertNil(error)
            XCTAssertEqual(order?.orderID, "ord_1")
            XCTAssertEqual(order?.amountCents, 299)
            XCTAssertEqual(order?.status, .pending)
            XCTAssertEqual(order?.statusString, "pending")
            XCTAssertEqual(order?.simulated, false)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func testEntitlementsDecodeAndReceiptVerifiesOfflineWithCryptoKit() throws {
        let signingKey = Curve25519.Signing.PrivateKey()
        let publicKeyBase64 = signingKey.publicKey.rawRepresentation.base64EncodedString()
        let issuedAt = "2026-12-29T04:00:00+00:00"
        let canonical = "{\"v\":1,\"account_id\":\"acc_1\",\"repo\":\"main\",\"product\":\"paidapp\",\"order_id\":\"ord_1\",\"issued_at\":\"\(issuedAt)\"}"
        let signature = try signingKey.signature(for: Data(canonical.utf8)).base64EncodedString()
        let response = """
        {"account_id":"acc_1","entitlements":[{"account_id":"acc_1","repo":"main","product":"paidapp","order_id":"ord_1",
         "acquired_at":"2026-12-29T04:00:01Z",
         "receipt":{"payload":{"v":1,"account_id":"acc_1","repo":"main","product":"paidapp","order_id":"ord_1","issued_at":"\(issuedAt)"},
                    "signature":"\(signature)"}}]}
        """
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/store/v1/me/entitlements")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer acct_token")
            return .init(body: response)
        }
        let client = storeClient()
        client.updateAccountToken("acct_token")
        let expectation = expectation(description: "entitlements")
        client.fetchEntitlements { entitlements, error in
            XCTAssertNil(error)
            XCTAssertEqual(entitlements?.count, 1)
            let entitlement = entitlements![0]
            XCTAssertEqual(entitlement.product, "paidapp")
            XCTAssertEqual(entitlement.orderID, "ord_1")
            let receipt = entitlement.receipt
            XCTAssertEqual(receipt.payload["product"] as? String, "paidapp")
            XCTAssertEqual(SydiaSDKSwift.canonicalReceiptPayload(for: receipt), canonical)
            XCTAssertTrue(SydiaSDKSwift.verifyReceipt(receipt, publicKeyBase64: publicKeyBase64))
            XCTAssertFalse(SydiaSDKSwift.verifyReceipt(receipt, publicKeyBase64: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()))
            XCTAssertTrue(client.ownsProduct("paidapp", inRepo: "main"))
            XCTAssertFalse(client.ownsProduct("paidapp", inRepo: "other"))
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)

        // Tampered payload no longer verifies.
        let entitlement = client.cachedEntitlements[0]
        let tamperedDict: [String: Any] = [
            "account_id": "acc_1", "repo": "main", "product": "freepkg", "order_id": "ord_1",
            "receipt": [
                "payload": ["v": 1, "account_id": "acc_1", "repo": "main", "product": "freepkg", "order_id": "ord_1", "issued_at": issuedAt],
                "signature": signature,
            ],
        ]
        let tampered = SydiaEntitlement(dictionary: tamperedDict)!
        XCTAssertEqual(tampered.receipt.signature, entitlement.receipt.signature)
        XCTAssertFalse(SydiaSDKSwift.verifyReceipt(tampered.receipt, publicKeyBase64: publicKeyBase64))
    }

    func testDownloadMapsEntitlementRequiredError() {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/store/v1/download/main/paidapp/1.0.0/iphoneos-arm64")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer acct_token")
            return .init(status: 403, body: #"{"error":{"code":"entitlement_required","message":"Purchase required to download this package"}}"#)
        }
        let client = storeClient()
        client.updateAccountToken("acct_token")
        let expectation = expectation(description: "download denied")
        client.downloadPackage(forRepo: "main", name: "paidapp", version: "1.0.0", architecture: "iphoneos-arm64") { data, error in
            XCTAssertNil(data)
            let nsError = error as NSError?
            XCTAssertEqual(nsError?.domain, SydiaSDKErrorDomain)
            XCTAssertEqual(nsError?.code, SydiaSDKErrorCode.entitlementRequired.rawValue)
            XCTAssertEqual(nsError?.localizedDescription, "Purchase required to download this package")
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func testDownloadReturnsDebBytesWhenEntitled() {
        MockURLProtocol.handler = { _ in
            .init(status: 200, body: "!<arch>\ndeb-bytes", headers: ["Content-Type": "application/vnd.debian.binary-package"])
        }
        let client = storeClient()
        client.updateAccountToken("acct_token")
        let expectation = expectation(description: "download ok")
        client.downloadPackage(forRepo: "main", name: "paidapp", version: "1.0.0", architecture: "iphoneos-arm64") { data, error in
            XCTAssertNil(error)
            XCTAssertEqual(String(data: data ?? Data(), encoding: .utf8), "!<arch>\ndeb-bytes")
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    // MARK: - Push

    func testPushRegisterUpdatePollAndUnregister() {
        MockURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? ""
            if path == "/store/v1/push/devices" && method == "POST" {
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                let body = MockURLProtocol.bodyJSON(request)
                XCTAssertEqual(body["name"] as? String, "iPhone")
                XCTAssertEqual(body["topics"] as? [String], ["dev.sydia.welcome"])
                return .init(status: 201, body: #"{"device_id":"dev_1","push_token":"ptok_1","topics":["dev.sydia.welcome"]}"#)
            }
            if path == "/store/v1/push/devices/topics" && method == "PUT" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer ptok_1")
                let body = MockURLProtocol.bodyJSON(request)
                XCTAssertEqual(body["topics"] as? [String], ["dev.sydia.welcome", "dev.sydia.extra"])
                return .init(body: #"{"device_id":"dev_1","topics":["dev.sydia.welcome","dev.sydia.extra"]}"#)
            }
            if path == "/store/v1/push/messages" && method == "GET" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer ptok_1")
                let query = request.url?.query ?? ""
                XCTAssertTrue(query.contains("after=2"), query)
                XCTAssertTrue(query.contains("wait=10"), query)
                return .init(body: """
                {"messages":[{"seq":3,"repo":"main","topic":"dev.sydia.welcome","title":"Hi","body":"World",
                  "data":{"version":"1.0.1"},"created_at":"2026-12-29T04:00:00Z"}]}
                """)
            }
            if path == "/store/v1/push/devices" && method == "DELETE" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer ptok_1")
                return .init(body: #"{"deleted":true}"#)
            }
            XCTFail("unexpected request \(method) \(path)")
            return .init(status: 404, body: #"{"error":{"code":"not_found","message":"Resource not found"}}"#)
        }

        let client = pushClient()
        let registered = expectation(description: "register")
        client.registerDevice(withName: "iPhone", topics: ["dev.sydia.welcome"]) { registration, error in
            XCTAssertNil(error)
            XCTAssertEqual(registration?.deviceID, "dev_1")
            XCTAssertEqual(registration?.pushToken, "ptok_1")
            XCTAssertEqual(registration?.topics, ["dev.sydia.welcome"])
            client.updateDeviceToken(registration?.pushToken)
            registered.fulfill()
        }
        wait(for: [registered], timeout: 5)

        let updated = expectation(description: "update topics")
        client.updateTopics(["dev.sydia.welcome", "dev.sydia.extra"]) { topics, error in
            XCTAssertNil(error)
            XCTAssertEqual(topics, ["dev.sydia.welcome", "dev.sydia.extra"])
            updated.fulfill()
        }
        wait(for: [updated], timeout: 5)

        let polled = expectation(description: "poll")
        client.poll(after: 2, wait: 10) { messages, error in
            XCTAssertNil(error)
            XCTAssertEqual(messages?.count, 1)
            XCTAssertEqual(messages?[0].seq, 3)
            XCTAssertEqual(messages?[0].title, "Hi")
            XCTAssertEqual(messages?[0].body, "World")
            XCTAssertEqual(messages?[0].topic, "dev.sydia.welcome")
            XCTAssertEqual((messages?[0].data as? [String: Any])?["version"] as? String, "1.0.1")
            polled.fulfill()
        }
        wait(for: [polled], timeout: 5)

        let removed = expectation(description: "unregister")
        client.unregister { success, error in
            XCTAssertNil(error)
            XCTAssertTrue(success)
            removed.fulfill()
        }
        wait(for: [removed], timeout: 5)
    }

    func testPushWithoutTokenFailsBeforeNetwork() {
        let client = pushClient()
        XCTAssertNil(client.deviceToken)
        let expectation = expectation(description: "no token")
        client.poll(after: 0, wait: 0) { messages, error in
            XCTAssertNil(messages)
            XCTAssertEqual((error as NSError?)?.code, SydiaSDKErrorCode.notConfigured.rawValue)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
        XCTAssertEqual(MockURLProtocol.requestCount, 0)
    }

    // MARK: - Errors

    func testNetworkFailureIsWrapped() {
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        let expectation = expectation(description: "network error")
        storeClient().fetchMeta { meta, error in
            XCTAssertNil(meta)
            let nsError = error as NSError?
            XCTAssertEqual(nsError?.domain, SydiaSDKErrorDomain)
            XCTAssertEqual(nsError?.code, SydiaSDKErrorCode.network.rawValue)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func testNonJSONSuccessIsDecodingError() {
        MockURLProtocol.handler = { _ in .init(status: 200, body: "<html>not json</html>") }
        let expectation = expectation(description: "decoding error")
        storeClient().fetchProducts(forRepo: "main") { products, error in
            XCTAssertNil(products)
            XCTAssertEqual((error as NSError?)?.code, SydiaSDKErrorCode.decoding.rawValue)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func testInvalidArgumentsAreRejectedLocally() {
        let expectation = expectation(description: "invalid args")
        storeClient().fetchProducts(forRepo: "") { products, error in
            XCTAssertNil(products)
            XCTAssertEqual((error as NSError?)?.code, SydiaSDKErrorCode.invalidArguments.rawValue)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
        XCTAssertEqual(MockURLProtocol.requestCount, 0)
    }
}
