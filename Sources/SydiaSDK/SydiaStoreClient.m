#import "SydiaStoreClient.h"

static NSString *SYNullableMessage(id value) {
    return [value isKindOfClass:[NSString class]] ? (NSString *)value : nil;
}

static NSError *SydiaErrorFromResponse(id json, NSInteger status) {
    NSInteger code = SydiaSDKErrorHTTP;
    NSString *message = nil;
    if ([json isKindOfClass:[NSDictionary class]] && [json[@"error"] isKindOfClass:[NSDictionary class]]) {
        message = SYNullableMessage(json[@"error"][@"message"]);
        id errorCode = json[@"error"][@"code"];
        if ([errorCode isKindOfClass:[NSString class]]) {
            if ([errorCode isEqualToString:@"entitlement_required"]) {
                code = SydiaSDKErrorEntitlementRequired;
            } else if ([errorCode isEqualToString:@"device_required"]) {
                code = SydiaSDKErrorDeviceRequired;
            } else if ([errorCode isEqualToString:@"device_limit_reached"]) {
                code = SydiaSDKErrorDeviceLimitReached;
            }
        }
    }
    if (!message) {
        message = [NSString stringWithFormat:@"Server returned HTTP %ld", (long)status];
    }
    return SydiaError(code, message);
}

static NSString *SYPercentEncode(NSString *value) {
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    return [value stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

@interface SydiaStoreClient ()
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, copy, readwrite, nullable) NSString *accountToken;
@property (nonatomic, copy, readwrite, nullable) NSString *deviceToken;
@property (nonatomic, copy, readwrite) NSArray<SydiaProduct *> *cachedProducts;
@property (nonatomic, copy, readwrite) NSArray<SydiaEntitlement *> *cachedEntitlements;
@end

@implementation SydiaStoreClient

- (instancetype)initWithBaseURL:(NSURL *)baseURL {
    return [self initWithBaseURL:baseURL sessionConfiguration:nil];
}

- (instancetype)initWithBaseURL:(NSURL *)baseURL
           sessionConfiguration:(nullable NSURLSessionConfiguration *)configuration {
    self = [super init];
    if (!self) { return nil; }
    _baseURL = [baseURL copy];
    NSURLSessionConfiguration *config = configuration ?: [NSURLSessionConfiguration ephemeralSessionConfiguration];
    _session = [NSURLSession sessionWithConfiguration:config];
    _cachedProducts = @[];
    _cachedEntitlements = @[];
    return self;
}

- (void)updateAccountToken:(nullable NSString *)accountToken {
    self.accountToken = [accountToken copy];
}

- (void)updateDeviceToken:(nullable NSString *)deviceToken {
    self.deviceToken = [deviceToken copy];
}

- (NSMutableURLRequest *)requestForPath:(NSString *)path
                                 method:(NSString *)method
                            authenticated:(BOOL)authenticated
                                  jsonBody:(nullable id)jsonBody
                                    error:(NSError **)error {
    NSString *trimmed = self.baseURL.absoluteString;
    while ([trimmed hasSuffix:@"/"]) { trimmed = [trimmed substringToIndex:trimmed.length - 1]; }
    NSString *urlString = [trimmed stringByAppendingFormat:@"/store/v1/%@", path];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        if (error) { *error = SydiaError(SydiaSDKErrorInvalidArguments, @"Invalid base URL or path"); }
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = method;
    request.timeoutInterval = 30;
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"SydiaSDK/0.2.0" forHTTPHeaderField:@"User-Agent"];
    if (authenticated) {
        if (self.accountToken.length == 0) {
            if (error) { *error = SydiaError(SydiaSDKErrorNotConfigured, @"No account token configured"); }
            return nil;
        }
        [request setValue:[@"Bearer " stringByAppendingString:self.accountToken]
       forHTTPHeaderField:@"Authorization"];
    }
    if (self.deviceToken.length > 0) {
        [request setValue:self.deviceToken forHTTPHeaderField:@"X-Sydia-Device-Token"];
    }
    if (jsonBody) {
        NSError *encodeError = nil;
        NSData *body = [NSJSONSerialization dataWithJSONObject:jsonBody options:0 error:&encodeError];
        if (!body) {
            if (error) { *error = [NSError errorWithDomain:SydiaSDKErrorDomain
                                                      code:SydiaSDKErrorInvalidArguments
                                                  userInfo:@{NSLocalizedDescriptionKey: @"Could not encode request body",
                                                              NSUnderlyingErrorKey: encodeError ?: [NSNull null]}]; }
            return nil;
        }
        request.HTTPBody = body;
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    return request;
}

- (void)performRequest:(NSURLRequest *)request
            completion:(void (^)(id _Nullable json, NSError * _Nullable error))completion {
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *transportError) {
            if (transportError) {
                completion(nil, SydiaError(SydiaSDKErrorNetwork, transportError.localizedDescription));
                return;
            }
            NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
            NSInteger status = http ? http.statusCode : 0;
            id json = nil;
            if (data.length > 0) {
                json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            }
            if (status < 200 || status >= 300) {
                completion(nil, SydiaErrorFromResponse(json, status));
                return;
            }
            if (data.length > 0 && !json) {
                completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Response was not valid JSON"));
                return;
            }
            completion(json ?: @{}, nil);
        }];
    [task resume];
}

- (void)fetchMetaWithCompletion:(void (^)(NSDictionary<NSString *, id> * _Nullable, NSError * _Nullable))completion {
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"meta" method:@"GET" authenticated:NO jsonBody:nil error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        if (![json isKindOfClass:[NSDictionary class]]) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected meta response"));
            return;
        }
        completion(json, nil);
    }];
}

- (void)createAccountWithCompletion:(void (^)(SydiaAccount * _Nullable, NSError * _Nullable))completion {
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"accounts" method:@"POST" authenticated:NO jsonBody:@{} error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        SydiaAccount *account = [json isKindOfClass:[NSDictionary class]] ? [[SydiaAccount alloc] initWithDictionary:json] : nil;
        if (!account) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected account response"));
            return;
        }
        completion(account, nil);
    }];
}

- (void)recoverAccountWithRecoveryKey:(NSString *)recoveryKey
                           completion:(void (^)(SydiaAccount * _Nullable, NSError * _Nullable))completion {
    if (recoveryKey.length == 0) {
        completion(nil, SydiaError(SydiaSDKErrorInvalidArguments, @"recoveryKey must not be empty"));
        return;
    }
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"accounts/recover"
                                          method:@"POST"
                                   authenticated:NO
                                        jsonBody:@{@"recovery_key": recoveryKey}
                                           error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        SydiaAccount *account = [json isKindOfClass:[NSDictionary class]] ? [[SydiaAccount alloc] initWithDictionary:json] : nil;
        if (!account) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected recovery response"));
            return;
        }
        completion(account, nil);
    }];
}

- (void)registerDeviceWithID:(NSString *)deviceID
                        name:(nullable NSString *)name
                  completion:(void (^)(SydiaDeviceRegistration * _Nullable, NSError * _Nullable))completion {
    if (deviceID.length == 0) {
        completion(nil, SydiaError(SydiaSDKErrorInvalidArguments, @"deviceID must not be empty"));
        return;
    }
    NSMutableDictionary *body = [NSMutableDictionary dictionaryWithObject:deviceID forKey:@"id"];
    if (name.length > 0) { body[@"name"] = name; }
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"me/devices"
                                          method:@"POST"
                                   authenticated:YES
                                        jsonBody:body
                                           error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        SydiaDeviceRegistration *registration = [json isKindOfClass:[NSDictionary class]]
            ? [[SydiaDeviceRegistration alloc] initWithDictionary:json] : nil;
        if (!registration) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected device registration response"));
            return;
        }
        completion(registration, nil);
    }];
}

- (void)fetchDevicesWithCompletion:(void (^)(NSArray<SydiaAccountDevice *> * _Nullable, NSError * _Nullable))completion {
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"me/devices" method:@"GET" authenticated:YES jsonBody:nil error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        NSArray *items = [json isKindOfClass:[NSDictionary class]] ? json[@"devices"] : nil;
        if (![items isKindOfClass:[NSArray class]]) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected devices response"));
            return;
        }
        NSMutableArray<SydiaAccountDevice *> *devices = [NSMutableArray array];
        for (id item in (NSArray *)items) {
            if ([item isKindOfClass:[NSDictionary class]]) {
                SydiaAccountDevice *device = [[SydiaAccountDevice alloc] initWithDictionary:item];
                if (device) { [devices addObject:device]; }
            }
        }
        completion(devices, nil);
    }];
}

- (void)removeDeviceWithID:(NSString *)deviceID
                completion:(void (^)(BOOL, NSError * _Nullable))completion {
    if (deviceID.length == 0) {
        completion(NO, SydiaError(SydiaSDKErrorInvalidArguments, @"deviceID must not be empty"));
        return;
    }
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:[@"me/devices/" stringByAppendingString:SYPercentEncode(deviceID)]
                                          method:@"DELETE" authenticated:YES jsonBody:nil error:&error];
    if (!request) { completion(NO, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(NO, requestError); return; }
        completion(YES, nil);
    }];
}

- (void)fetchProductsForRepo:(NSString *)repo
                  completion:(void (^)(NSArray<SydiaProduct *> * _Nullable, NSError * _Nullable))completion {
    if (repo.length == 0) {
        completion(nil, SydiaError(SydiaSDKErrorInvalidArguments, @"repo must not be empty"));
        return;
    }
    NSError *error = nil;
    NSString *path = [NSString stringWithFormat:@"repos/%@/products", SYPercentEncode(repo)];
    NSURLRequest *request = [self requestForPath:path method:@"GET" authenticated:NO jsonBody:nil error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        NSArray *items = [json isKindOfClass:[NSDictionary class]] ? json[@"products"] : nil;
        if (![items isKindOfClass:[NSArray class]]) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected products response"));
            return;
        }
        NSMutableArray<SydiaProduct *> *products = [NSMutableArray array];
        for (id item in (NSArray *)items) {
            if ([item isKindOfClass:[NSDictionary class]]) {
                SydiaProduct *product = [[SydiaProduct alloc] initWithDictionary:item];
                if (product) { [products addObject:product]; }
            }
        }
        self.cachedProducts = products;
        completion(products, nil);
    }];
}

- (void)fetchAllProductsWithCompletion:(void (^)(NSArray<SydiaProduct *> * _Nullable, NSError * _Nullable))completion {
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"products" method:@"GET" authenticated:NO jsonBody:nil error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        NSArray *items = [json isKindOfClass:[NSDictionary class]] ? json[@"products"] : nil;
        if (![items isKindOfClass:[NSArray class]]) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected products response"));
            return;
        }
        NSMutableArray<SydiaProduct *> *products = [NSMutableArray array];
        for (id item in (NSArray *)items) {
            if ([item isKindOfClass:[NSDictionary class]]) {
                SydiaProduct *product = [[SydiaProduct alloc] initWithDictionary:item];
                if (product) { [products addObject:product]; }
            }
        }
        self.cachedProducts = products;
        completion(products, nil);
    }];
}

- (void)createOrderForRepo:(NSString *)repo
                   product:(NSString *)product
                completion:(void (^)(SydiaOrder * _Nullable, NSError * _Nullable))completion {
    if (repo.length == 0 || product.length == 0) {
        completion(nil, SydiaError(SydiaSDKErrorInvalidArguments, @"repo and product are required"));
        return;
    }
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"orders"
                                          method:@"POST"
                                   authenticated:YES
                                        jsonBody:@{@"repo": repo, @"product": product}
                                           error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        NSDictionary *orderDict = [json isKindOfClass:[NSDictionary class]] ? json[@"order"] : nil;
        SydiaOrder *order = [orderDict isKindOfClass:[NSDictionary class]] ? [[SydiaOrder alloc] initWithDictionary:orderDict] : nil;
        if (!order) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected order response"));
            return;
        }
        completion(order, nil);
    }];
}

- (void)fetchOrderWithID:(NSString *)orderID
              completion:(void (^)(SydiaOrder * _Nullable, NSError * _Nullable))completion {
    if (orderID.length == 0) {
        completion(nil, SydiaError(SydiaSDKErrorInvalidArguments, @"orderID must not be empty"));
        return;
    }
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:[@"orders/" stringByAppendingString:SYPercentEncode(orderID)]
                                          method:@"GET" authenticated:YES jsonBody:nil error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        NSDictionary *orderDict = [json isKindOfClass:[NSDictionary class]] ? json[@"order"] : nil;
        SydiaOrder *order = [orderDict isKindOfClass:[NSDictionary class]] ? [[SydiaOrder alloc] initWithDictionary:orderDict] : nil;
        if (!order) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected order response"));
            return;
        }
        completion(order, nil);
    }];
}

- (void)simulatePaymentForOrderID:(NSString *)orderID
                       completion:(void (^)(SydiaEntitlement * _Nullable, NSError * _Nullable))completion {
    if (orderID.length == 0) {
        completion(nil, SydiaError(SydiaSDKErrorInvalidArguments, @"orderID must not be empty"));
        return;
    }
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:[NSString stringWithFormat:@"orders/%@/simulate-pay", SYPercentEncode(orderID)]
                                          method:@"POST" authenticated:YES jsonBody:nil error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        NSDictionary *entitlementDict = [json isKindOfClass:[NSDictionary class]] ? json[@"entitlement"] : nil;
        SydiaEntitlement *entitlement = [entitlementDict isKindOfClass:[NSDictionary class]]
            ? [[SydiaEntitlement alloc] initWithDictionary:entitlementDict] : nil;
        if (!entitlement) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected payment response"));
            return;
        }
        completion(entitlement, nil);
    }];
}

- (void)fetchEntitlementsWithCompletion:(void (^)(NSArray<SydiaEntitlement *> * _Nullable, NSError * _Nullable))completion {
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"me/entitlements" method:@"GET" authenticated:YES jsonBody:nil error:&error];
    if (!request) { completion(nil, error); return; }
    [self performRequest:request completion:^(id json, NSError *requestError) {
        if (requestError) { completion(nil, requestError); return; }
        NSArray *items = [json isKindOfClass:[NSDictionary class]] ? json[@"entitlements"] : nil;
        if (![items isKindOfClass:[NSArray class]]) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected entitlements response"));
            return;
        }
        NSMutableArray<SydiaEntitlement *> *entitlements = [NSMutableArray array];
        for (id item in (NSArray *)items) {
            if ([item isKindOfClass:[NSDictionary class]]) {
                SydiaEntitlement *entitlement = [[SydiaEntitlement alloc] initWithDictionary:item];
                if (entitlement) { [entitlements addObject:entitlement]; }
            }
        }
        self.cachedEntitlements = entitlements;
        completion(entitlements, nil);
    }];
}

- (BOOL)ownsProduct:(NSString *)product inRepo:(NSString *)repo {
    for (SydiaEntitlement *entitlement in self.cachedEntitlements) {
        if ([entitlement.product isEqualToString:product] && [entitlement.repo isEqualToString:repo]) {
            return YES;
        }
    }
    return NO;
}

- (void)downloadPackageForRepo:(NSString *)repo
                          name:(NSString *)name
                       version:(NSString *)version
                  architecture:(NSString *)architecture
                    completion:(void (^)(NSData * _Nullable, NSError * _Nullable))completion {
    if (repo.length == 0 || name.length == 0 || version.length == 0 || architecture.length == 0) {
        completion(nil, SydiaError(SydiaSDKErrorInvalidArguments, @"repo, name, version and architecture are required"));
        return;
    }
    NSError *error = nil;
    NSString *path = [NSString stringWithFormat:@"download/%@/%@/%@/%@",
                      SYPercentEncode(repo), SYPercentEncode(name), SYPercentEncode(version), SYPercentEncode(architecture)];
    NSURLRequest *request = [self requestForPath:path method:@"GET" authenticated:YES jsonBody:nil error:&error];
    if (!request) { completion(nil, error); return; }
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *transportError) {
            if (transportError) {
                completion(nil, SydiaError(SydiaSDKErrorNetwork, transportError.localizedDescription));
                return;
            }
            NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
            NSInteger status = http ? http.statusCode : 0;
            if (status < 200 || status >= 300) {
                id json = data.length > 0 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
                completion(nil, SydiaErrorFromResponse(json, status));
                return;
            }
            completion(data ?: [NSData data], nil);
        }];
    [task resume];
}

@end
