#import "SydiaTypes.h"

NSErrorDomain const SydiaSDKErrorDomain = @"SydiaSDKErrorDomain";

NSError *SydiaError(SydiaSDKErrorCode code, NSString *message) {
    return [NSError errorWithDomain:SydiaSDKErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"SydiaSDK error"}];
}

static NSString *SYString(id value) {
    return [value isKindOfClass:[NSString class]] ? (NSString *)value : @"";
}

static NSString *SYNullableString(id value) {
    return [value isKindOfClass:[NSString class]] ? (NSString *)value : nil;
}

static NSInteger SYInteger(id value) {
    return [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : 0;
}

static int64_t SYLongLong(id value) {
    return [value respondsToSelector:@selector(longLongValue)] ? [value longLongValue] : 0;
}

static NSArray<NSString *> *SYStringArray(id value) {
    if (![value isKindOfClass:[NSArray class]]) { return @[]; }
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (id item in (NSArray *)value) {
        if ([item isKindOfClass:[NSString class]]) { [out addObject:item]; }
    }
    return out;
}

@implementation SydiaAccount
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (!self) { return nil; }
    NSString *accountID = SYNullableString(dictionary[@"account_id"]);
    NSString *token = SYNullableString(dictionary[@"account_token"]);
    if (!accountID || !token) { return nil; }
    _accountID = [accountID copy];
    _accountToken = [token copy];
    _recoveryKey = [SYNullableString(dictionary[@"recovery_key"]) copy];
    return self;
}
@end

@implementation SydiaProduct
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (!self) { return nil; }
    NSString *name = SYNullableString(dictionary[@"name"]);
    if (!name) { return nil; }
    _repo = [SYString(dictionary[@"repo"]) copy];
    _name = [name copy];
    _priceCents = SYInteger(dictionary[@"price_cents"]);
    _currency = [SYString(dictionary[@"currency"]) copy];
    NSString *title = SYNullableString(dictionary[@"title"]);
    _title = [(title.length > 0 ? title : name) copy];
    _synopsis = [SYString(dictionary[@"synopsis"]) copy];
    _version = [SYString(dictionary[@"version"]) copy];
    _architecture = [SYString(dictionary[@"architecture"]) copy];
    _section = [SYString(dictionary[@"section"]) copy];
    _sizeBytes = SYLongLong(dictionary[@"size_bytes"]);
    id installed = dictionary[@"installed_size_kib"];
    _installedSizeKiB = [installed isKindOfClass:[NSNumber class]] ? (NSNumber *)installed : nil;
    _sha256 = [SYNullableString(dictionary[@"sha256"]) copy];
    _depends = [SYNullableString(dictionary[@"depends"]) copy];
    return self;
}
- (NSString *)formattedPrice {
    NSInteger whole = _priceCents / 100;
    NSInteger frac = _priceCents % 100;
    if ([_currency isEqualToString:@"USD"]) {
        return [NSString stringWithFormat:@"$%ld.%02ld", (long)whole, (long)frac];
    }
    return [NSString stringWithFormat:@"%ld.%02ld %@", (long)whole, (long)frac, _currency];
}
@end

@implementation SydiaOrder
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (!self) { return nil; }
    NSString *orderID = SYNullableString(dictionary[@"id"]);
    if (!orderID) { return nil; }
    _orderID = [orderID copy];
    _repo = [SYString(dictionary[@"repo"]) copy];
    _product = [SYString(dictionary[@"product"]) copy];
    _amountCents = SYInteger(dictionary[@"amount_cents"]);
    _currency = [SYString(dictionary[@"currency"]) copy];
    NSString *status = SYString(dictionary[@"status"]);
    _status = [status isEqualToString:@"paid"] ? SydiaOrderStatusPaid
             : [status isEqualToString:@"pending"] ? SydiaOrderStatusPending
             : SydiaOrderStatusUnknown;
    _providerTransactionID = [SYNullableString(dictionary[@"provider_txn_id"]) copy];
    _simulated = [dictionary[@"simulated"] respondsToSelector:@selector(boolValue)] ? [dictionary[@"simulated"] boolValue] : NO;
    _checkoutURL = [SYNullableString(dictionary[@"checkout_url"]) copy];
    _paymentProvider = [SYNullableString(dictionary[@"payment_provider"]) copy];
    return self;
}
- (NSString *)statusString {
    switch (_status) {
        case SydiaOrderStatusPaid: return @"paid";
        case SydiaOrderStatusPending: return @"pending";
        default: return @"unknown";
    }
}
@end

@implementation SydiaReceipt
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (!self) { return nil; }
    NSDictionary *payload = dictionary[@"payload"];
    NSString *signature = SYNullableString(dictionary[@"signature"]);
    if (![payload isKindOfClass:[NSDictionary class]] || !signature) { return nil; }
    _payload = [payload copy];
    _signature = [signature copy];
    _accountID = [SYString(payload[@"account_id"]) copy];
    _repo = [SYString(payload[@"repo"]) copy];
    _product = [SYString(payload[@"product"]) copy];
    _orderID = [SYString(payload[@"order_id"]) copy];
    _issuedAt = [SYString(payload[@"issued_at"]) copy];
    return self;
}
@end

@implementation SydiaEntitlement
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (!self) { return nil; }
    NSString *product = SYNullableString(dictionary[@"product"]);
    if (!product) { return nil; }
    _accountID = [SYString(dictionary[@"account_id"]) copy];
    _repo = [SYString(dictionary[@"repo"]) copy];
    _product = [product copy];
    _orderID = [SYString(dictionary[@"order_id"]) copy];
    NSDictionary *receiptDict = dictionary[@"receipt"];
    if ([receiptDict isKindOfClass:[NSDictionary class]]) {
        _receipt = [[SydiaReceipt alloc] initWithDictionary:receiptDict];
    }
    return self;
}
@end

@implementation SydiaDeviceRegistration
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (!self) { return nil; }
    NSString *deviceID = SYNullableString(dictionary[@"device_id"]);
    NSString *token = SYNullableString(dictionary[@"device_token"]);
    if (!deviceID || !token) { return nil; }
    _deviceID = [deviceID copy];
    _deviceToken = [token copy];
    _name = [SYNullableString(dictionary[@"name"]) copy];
    return self;
}
@end

@implementation SydiaAccountDevice
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (!self) { return nil; }
    NSString *deviceID = SYNullableString(dictionary[@"device_id"]);
    if (!deviceID) { return nil; }
    _deviceID = [deviceID copy];
    _accountID = [SYString(dictionary[@"account_id"]) copy];
    _name = [SYNullableString(dictionary[@"name"]) copy];
    _createdAt = [SYString(dictionary[@"created_at"]) copy];
    _lastSeenAt = [SYString(dictionary[@"last_seen_at"]) copy];
    return self;
}
@end

@implementation SydiaPushRegistration
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (!self) { return nil; }
    NSString *deviceID = SYNullableString(dictionary[@"device_id"]);
    NSString *token = SYNullableString(dictionary[@"push_token"]);
    if (!deviceID || !token) { return nil; }
    _deviceID = [deviceID copy];
    _pushToken = [token copy];
    _topics = [SYStringArray(dictionary[@"topics"]) copy];
    return self;
}
@end

@implementation SydiaPushMessage
- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (!self) { return nil; }
    if (![dictionary isKindOfClass:[NSDictionary class]]) { return nil; }
    _seq = SYLongLong(dictionary[@"seq"]);
    _repo = [SYString(dictionary[@"repo"]) copy];
    _topic = [SYNullableString(dictionary[@"topic"]) copy];
    _title = [SYString(dictionary[@"title"]) copy];
    _body = [SYString(dictionary[@"body"]) copy];
    _data = dictionary[@"data"];
    return self;
}
@end
