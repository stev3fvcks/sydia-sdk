#import <Foundation/Foundation.h>
#import "SydiaTypes.h"

NS_ASSUME_NONNULL_BEGIN

/// Client for the sydia-server store (`/store/v1/...`): account creation,
/// paid catalog, orders and entitlement-gated downloads.
///
/// The client is completion-handler based and keeps no global state; pass a
/// custom `NSURLSessionConfiguration` (for example one with a mock
/// `NSURLProtocol`) in tests. `accountToken` is sent as
/// `Authorization: Bearer <token>` on authenticated calls; `deviceToken`
/// (obtained from `registerDeviceWithID:name:completion:`) is sent as
/// `X-Sydia-Device-Token` on paid downloads when the server requires device
/// binding.
@interface SydiaStoreClient : NSObject

@property (nonatomic, strong, readonly) NSURL *baseURL;
/// Bearer token for the current account (nil when not signed in to an account).
@property (nonatomic, copy, readonly, nullable) NSString *accountToken;
/// Account-bound device token used for licensed downloads. Persist it in the
/// Keychain and re-register (same device id) to rotate it if it is rejected.
@property (nonatomic, copy, readonly, nullable) NSString *deviceToken;
/// Products/entitlements from the most recent successful catalogue/entitlement
/// fetch, used by `ownsProduct:inRepo:`.
@property (nonatomic, copy, readonly) NSArray<SydiaProduct *> *cachedProducts;
@property (nonatomic, copy, readonly) NSArray<SydiaEntitlement *> *cachedEntitlements;

- (instancetype)initWithBaseURL:(NSURL *)baseURL;
- (instancetype)initWithBaseURL:(NSURL *)baseURL
           sessionConfiguration:(nullable NSURLSessionConfiguration *)configuration NS_DESIGNATED_INITIALIZER;

/// Sets or clears the account bearer token used by authenticated requests.
- (void)updateAccountToken:(nullable NSString *)accountToken;

/// Sets or clears the account-bound device token sent on licensed downloads.
- (void)updateDeviceToken:(nullable NSString *)deviceToken;

/// `GET /store/v1/meta` — keys: `enabled`, `currency`, `receipt_public_key`,
/// `simulated_payments`, `webhook_configured`, `payment_provider`,
/// `checkout_configured`, `device_binding_required`,
/// `max_devices_per_account`.
- (void)fetchMetaWithCompletion:(void (^)(NSDictionary<NSString *, id> * _Nullable meta, NSError * _Nullable error))completion;

/// `POST /store/v1/accounts` — creates an anonymous account. The token and
/// single-use recovery key are returned once by the server; persist them
/// securely (Keychain) and call `updateAccountToken:` with the token.
- (void)createAccountWithCompletion:(void (^)(SydiaAccount * _Nullable account, NSError * _Nullable error))completion;

/// `POST /store/v1/accounts/recover` — rotate the account token using a
/// recovery key. On success the previous account token is invalid; persist the
/// returned `accountToken` and new `recoveryKey` and call
/// `updateAccountToken:`.
- (void)recoverAccountWithRecoveryKey:(NSString *)recoveryKey
                           completion:(void (^)(SydiaAccount * _Nullable account, NSError * _Nullable error))completion;

/// `GET /store/v1/repos/{repo}/products`
- (void)fetchProductsForRepo:(NSString *)repo
                  completion:(void (^)(NSArray<SydiaProduct *> * _Nullable products, NSError * _Nullable error))completion;

/// `GET /store/v1/products` — paid products across every repository of the
/// store (no repo name needed; use `product.repo` for orders/downloads).
- (void)fetchAllProductsWithCompletion:(void (^)(NSArray<SydiaProduct *> * _Nullable products, NSError * _Nullable error))completion;

/// `POST /store/v1/me/devices` (account token required) — bind or re-bind this
/// device. Bind before downloading paid packages when the store requires it.
/// Fails with `SydiaSDKErrorDeviceLimitReached` when the account is full.
- (void)registerDeviceWithID:(NSString *)deviceID
                        name:(nullable NSString *)name
                  completion:(void (^)(SydiaDeviceRegistration * _Nullable registration, NSError * _Nullable error))completion;

/// `GET /store/v1/me/devices` (account token required)
- (void)fetchDevicesWithCompletion:(void (^)(NSArray<SydiaAccountDevice *> * _Nullable devices, NSError * _Nullable error))completion;

/// `DELETE /store/v1/me/devices/{device_id}` (account token required)
- (void)removeDeviceWithID:(NSString *)deviceID
                completion:(void (^)(BOOL success, NSError * _Nullable error))completion;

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
/// token required, plus `X-Sydia-Device-Token` when the store requires device
/// binding). Returns the `.deb` bytes only when the account owns the product;
/// otherwise the completion fails with `SydiaSDKErrorEntitlementRequired`,
/// `SydiaSDKErrorDeviceRequired`, or the HTTP error.
- (void)downloadPackageForRepo:(NSString *)repo
                          name:(NSString *)name
                       version:(NSString *)version
                  architecture:(NSString *)architecture
                    completion:(void (^)(NSData * _Nullable data, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
