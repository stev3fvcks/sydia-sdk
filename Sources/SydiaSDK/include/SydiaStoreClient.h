#import <Foundation/Foundation.h>
#import "SydiaTypes.h"

NS_ASSUME_NONNULL_BEGIN

/// Client for the sydia-server store (`/store/v1/...`): account creation,
/// paid catalog, orders and entitlement-gated downloads.
///
/// The client is completion-handler based and keeps no global state; pass a
/// custom `NSURLSessionConfiguration` (for example one with a mock
/// `NSURLProtocol`) in tests. `accountToken` is sent as
/// `Authorization: Bearer <token>` on authenticated calls.
@interface SydiaStoreClient : NSObject

@property (nonatomic, strong, readonly) NSURL *baseURL;
/// Bearer token for the current account (nil when not signed in to an account).
@property (nonatomic, copy, readonly, nullable) NSString *accountToken;
/// Products/entitlements from the most recent successful catalogue/entitlement
/// fetch, used by `ownsProduct:inRepo:`.
@property (nonatomic, copy, readonly) NSArray<SydiaProduct *> *cachedProducts;
@property (nonatomic, copy, readonly) NSArray<SydiaEntitlement *> *cachedEntitlements;

- (instancetype)initWithBaseURL:(NSURL *)baseURL;
- (instancetype)initWithBaseURL:(NSURL *)baseURL
           sessionConfiguration:(nullable NSURLSessionConfiguration *)configuration NS_DESIGNATED_INITIALIZER;

/// Sets or clears the account bearer token used by authenticated requests.
- (void)updateAccountToken:(nullable NSString *)accountToken;

/// `GET /store/v1/meta`
- (void)fetchMetaWithCompletion:(void (^)(NSDictionary<NSString *, id> * _Nullable meta, NSError * _Nullable error))completion;

/// `POST /store/v1/accounts` — creates an anonymous account. The token is
/// returned once by the server; persist it securely (Keychain) and call
/// `updateAccountToken:` with it.
- (void)createAccountWithCompletion:(void (^)(SydiaAccount * _Nullable account, NSError * _Nullable error))completion;

/// `GET /store/v1/repos/{repo}/products`
- (void)fetchProductsForRepo:(NSString *)repo
                  completion:(void (^)(NSArray<SydiaProduct *> * _Nullable products, NSError * _Nullable error))completion;

/// `POST /store/v1/orders` (account token required).
- (void)createOrderForRepo:(NSString *)repo
                   product:(NSString *)product
                completion:(void (^)(SydiaOrder * _Nullable order, NSError * _Nullable error))completion;

/// `GET /store/v1/orders/{id}` (account token required).
- (void)fetchOrderWithID:(NSString *)orderID
              completion:(void (^)(SydiaOrder * _Nullable order, NSError * _Nullable error))completion;

/// Development servers only (`commerce.allow_simulated_payments = true`):
/// `POST /store/v1/orders/{id}/simulate-pay`.
- (void)simulatePaymentForOrderID:(NSString *)orderID
                       completion:(void (^)(SydiaEntitlement * _Nullable entitlement, NSError * _Nullable error))completion;

/// `GET /store/v1/me/entitlements` (account token required). This is also the
/// "restore purchases" call: the account token is the proof of ownership.
- (void)fetchEntitlementsWithCompletion:(void (^)(NSArray<SydiaEntitlement *> * _Nullable entitlements, NSError * _Nullable error))completion;

/// YES when the last entitlement fetch contains `product` in `repo`.
- (BOOL)ownsProduct:(NSString *)product inRepo:(NSString *)repo;

/// `GET /store/v1/download/{repo}/{name}/{version}/{architecture}` (account
/// token required). Returns the `.deb` bytes only when the account owns the
/// product; otherwise the completion fails with
/// `SydiaSDKErrorEntitlementRequired` (or the HTTP error).
- (void)downloadPackageForRepo:(NSString *)repo
                          name:(NSString *)name
                       version:(NSString *)version
                  architecture:(NSString *)architecture
                    completion:(void (^)(NSData * _Nullable data, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
