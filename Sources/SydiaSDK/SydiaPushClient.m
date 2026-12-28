#import "SydiaPushClient.h"

@interface SydiaPushClient ()
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, copy, readwrite, nullable) NSString *deviceToken;
@end

@implementation SydiaPushClient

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
    return self;
}

- (void)updateDeviceToken:(nullable NSString *)deviceToken {
    self.deviceToken = [deviceToken copy];
}

- (nullable NSURL *)urlForPath:(NSString *)path {
    NSString *trimmed = self.baseURL.absoluteString;
    while ([trimmed hasSuffix:@"/"]) { trimmed = [trimmed substringToIndex:trimmed.length - 1]; }
    return [NSURL URLWithString:[trimmed stringByAppendingFormat:@"/store/v1/%@", path]];
}

- (NSURLRequest *)requestForPath:(NSString *)path
                          method:(NSString *)method
                     authenticated:(BOOL)authenticated
                        jsonBody:(nullable id)jsonBody
                           error:(NSError **)error {
    NSURL *url = [self urlForPath:path];
    if (!url) {
        if (error) { *error = SydiaError(SydiaSDKErrorInvalidArguments, @"Invalid URL"); }
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = method;
    request.timeoutInterval = authenticated ? 40 : 30;
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"SydiaSDK/0.2.0" forHTTPHeaderField:@"User-Agent"];
    if (authenticated) {
        if (self.deviceToken.length == 0) {
            if (error) { *error = SydiaError(SydiaSDKErrorNotConfigured, @"No push device token configured"); }
            return nil;
        }
        [request setValue:[@"Bearer " stringByAppendingString:self.deviceToken]
       forHTTPHeaderField:@"Authorization"];
    }
    if (jsonBody) {
        NSData *body = [NSJSONSerialization dataWithJSONObject:jsonBody options:0 error:nil];
        if (!body) {
            if (error) { *error = SydiaError(SydiaSDKErrorInvalidArguments, @"Could not encode request body"); }
            return nil;
        }
        request.HTTPBody = body;
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    return request;
}

static NSString *SYMessageFromErrorBody(id json, NSInteger status) {
    if ([json isKindOfClass:[NSDictionary class]] && [json[@"error"] isKindOfClass:[NSDictionary class]]) {
        id message = json[@"error"][@"message"];
        if ([message isKindOfClass:[NSString class]]) { return message; }
    }
    return [NSString stringWithFormat:@"Server returned HTTP %ld", (long)status];
}

- (void)registerDeviceWithName:(nullable NSString *)name
                        topics:(NSArray<NSString *> *)topics
                    completion:(void (^)(SydiaPushRegistration * _Nullable, NSError * _Nullable))completion {
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    body[@"topics"] = topics ?: @[];
    if (name.length > 0) { body[@"name"] = name; }
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"push/devices" method:@"POST" authenticated:NO jsonBody:body error:&error];
    if (!request) { completion(nil, error); return; }
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *transportError) {
        if (transportError) {
            completion(nil, SydiaError(SydiaSDKErrorNetwork, transportError.localizedDescription));
            return;
        }
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        NSInteger status = http ? http.statusCode : 0;
        id json = data.length > 0 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (status < 200 || status >= 300) {
            completion(nil, SydiaError(SydiaSDKErrorHTTP, SYMessageFromErrorBody(json, status)));
            return;
        }
        SydiaPushRegistration *registration = [json isKindOfClass:[NSDictionary class]]
            ? [[SydiaPushRegistration alloc] initWithDictionary:json] : nil;
        if (!registration) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected registration response"));
            return;
        }
        completion(registration, nil);
    }] resume];
}

- (void)updateTopics:(NSArray<NSString *> *)topics
          completion:(void (^)(NSArray<NSString *> * _Nullable, NSError * _Nullable))completion {
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"push/devices/topics" method:@"PUT" authenticated:YES
        jsonBody:@{@"topics": topics ?: @[]} error:&error];
    if (!request) { completion(nil, error); return; }
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *transportError) {
        if (transportError) {
            completion(nil, SydiaError(SydiaSDKErrorNetwork, transportError.localizedDescription));
            return;
        }
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        NSInteger status = http ? http.statusCode : 0;
        id json = data.length > 0 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (status < 200 || status >= 300) {
            completion(nil, SydiaError(SydiaSDKErrorHTTP, SYMessageFromErrorBody(json, status)));
            return;
        }
        NSArray *updated = [json isKindOfClass:[NSDictionary class]] ? json[@"topics"] : nil;
        completion([updated isKindOfClass:[NSArray class]] ? updated : @[], nil);
    }] resume];
}

- (void)unregisterWithCompletion:(void (^)(BOOL, NSError * _Nullable))completion {
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:@"push/devices" method:@"DELETE" authenticated:YES jsonBody:nil error:&error];
    if (!request) { completion(NO, error); return; }
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *transportError) {
        if (transportError) {
            completion(NO, SydiaError(SydiaSDKErrorNetwork, transportError.localizedDescription));
            return;
        }
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        NSInteger status = http ? http.statusCode : 0;
        if (status < 200 || status >= 300) {
            id json = data.length > 0 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            completion(NO, SydiaError(SydiaSDKErrorHTTP, SYMessageFromErrorBody(json, status)));
            return;
        }
        completion(YES, nil);
    }] resume];
}

- (void)pollAfter:(int64_t)seq
             wait:(NSTimeInterval)seconds
       completion:(void (^)(NSArray<SydiaPushMessage *> * _Nullable, NSError * _Nullable))completion {
    NSInteger waitSeconds = (NSInteger)MAX(0, MIN(20, seconds));
    NSString *path = [NSString stringWithFormat:@"push/messages?after=%lld&wait=%ld", (long long)MAX(0, seq), (long)waitSeconds];
    NSError *error = nil;
    NSURLRequest *request = [self requestForPath:path method:@"GET" authenticated:YES jsonBody:nil error:&error];
    if (!request) { completion(nil, error); return; }
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *transportError) {
        if (transportError) {
            completion(nil, SydiaError(SydiaSDKErrorNetwork, transportError.localizedDescription));
            return;
        }
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        NSInteger status = http ? http.statusCode : 0;
        id json = data.length > 0 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (status < 200 || status >= 300) {
            completion(nil, SydiaError(SydiaSDKErrorHTTP, SYMessageFromErrorBody(json, status)));
            return;
        }
        NSArray *items = [json isKindOfClass:[NSDictionary class]] ? json[@"messages"] : nil;
        if (![items isKindOfClass:[NSArray class]]) {
            completion(nil, SydiaError(SydiaSDKErrorDecoding, @"Unexpected messages response"));
            return;
        }
        NSMutableArray<SydiaPushMessage *> *messages = [NSMutableArray array];
        for (id item in (NSArray *)items) {
            if ([item isKindOfClass:[NSDictionary class]]) {
                SydiaPushMessage *message = [[SydiaPushMessage alloc] initWithDictionary:item];
                if (message) { [messages addObject:message]; }
            }
        }
        completion(messages, nil);
    }] resume];
}

@end
