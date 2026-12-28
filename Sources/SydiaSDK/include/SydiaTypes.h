#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Error domain for all SydiaSDK failures.
FOUNDATION_EXPORT NSErrorDomain const SydiaSDKErrorDomain;

typedef NS_ENUM(NSInteger, SydiaSDKErrorCode) {
    SydiaSDKErrorNotConfigured = 1,
    SydiaSDKErrorInvalidArguments = 2,
    SydiaSDKErrorNetwork = 3,
    SydiaSDKErrorHTTP = 4,
    SydiaSDKErrorDecoding = 5,
    SydiaSDKErrorEntitlementRequired = 6,
};

/// Anonymous store account returned by `POST /store/v1/accounts`. The token is
/// shown once and is only stored as a SHA-256 digest by the server.
@interface SydiaAccount : NSObject
@property (nonatomic, copy, readonly) NSString *accountID;
@property (nonatomic, copy, readonly) NSString *accountToken;
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary;
@end

/// A paid product in a repository.
@interface SydiaProduct : NSObject
@property (nonatomic, copy, readonly) NSString *repo;
@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, assign, readonly) NSInteger priceCents;
@property (nonatomic, copy, readonly) NSString *currency;
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary;
/// `$2.99` for USD, `2.99 EUR` otherwise.
@property (nonatomic, copy, readonly) NSString *formattedPrice;
@end

typedef NS_ENUM(NSInteger, SydiaOrderStatus) {
    SydiaOrderStatusPending = 0,
    SydiaOrderStatusPaid = 1,
    SydiaOrderStatusUnknown = 2,
};

/// A purchase order. `orderID` is `id` on the wire.
@interface SydiaOrder : NSObject
@property (nonatomic, copy, readonly) NSString *orderID;
@property (nonatomic, copy, readonly) NSString *repo;
@property (nonatomic, copy, readonly) NSString *product;
@property (nonatomic, assign, readonly) NSInteger amountCents;
@property (nonatomic, copy, readonly) NSString *currency;
@property (nonatomic, assign, readonly) SydiaOrderStatus status;
@property (nonatomic, copy, readonly, nullable) NSString *providerTransactionID;
@property (nonatomic, assign, readonly) BOOL simulated;
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary;
@property (nonatomic, copy, readonly) NSString *statusString;
@end

/// Ed25519-signed entitlement receipt. `payload` is the dictionary as sent by
/// the server: `{v, account_id, repo, product, order_id, issued_at}` and
/// `signature` is the base64 signature over the canonical JSON payload (see
/// `SydiaSDKSwift.verifyReceipt`).
@interface SydiaReceipt : NSObject
@property (nonatomic, copy, readonly) NSDictionary<NSString *, id> *payload;
@property (nonatomic, copy, readonly) NSString *signature;
@property (nonatomic, copy, readonly) NSString *accountID;
@property (nonatomic, copy, readonly) NSString *repo;
@property (nonatomic, copy, readonly) NSString *product;
@property (nonatomic, copy, readonly) NSString *orderID;
@property (nonatomic, copy, readonly) NSString *issuedAt;
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary;
@end

/// A purchased product with its signed receipt.
@interface SydiaEntitlement : NSObject
@property (nonatomic, copy, readonly) NSString *accountID;
@property (nonatomic, copy, readonly) NSString *repo;
@property (nonatomic, copy, readonly) NSString *product;
@property (nonatomic, copy, readonly) NSString *orderID;
@property (nonatomic, strong, readonly) SydiaReceipt *receipt;
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary;
@end

/// Result of `POST /store/v1/push/devices`.
@interface SydiaPushRegistration : NSObject
@property (nonatomic, copy, readonly) NSString *deviceID;
@property (nonatomic, copy, readonly) NSString *pushToken;
@property (nonatomic, copy, readonly) NSArray<NSString *> *topics;
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary;
@end

/// One notification returned by `GET /store/v1/push/messages`.
@interface SydiaPushMessage : NSObject
@property (nonatomic, assign, readonly) int64_t seq;
@property (nonatomic, copy, readonly) NSString *repo;
@property (nonatomic, copy, readonly, nullable) NSString *topic;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *body;
@property (nonatomic, strong, readonly, nullable) id data;
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary;
@end

/// Error helper: userInfo[NSLocalizedDescriptionKey] carries the server's
/// static error message when available.
FOUNDATION_EXPORT NSError * _Nonnull SydiaError(SydiaSDKErrorCode code, NSString *message);

NS_ASSUME_NONNULL_END
