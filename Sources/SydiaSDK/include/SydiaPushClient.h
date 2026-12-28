#import <Foundation/Foundation.h>
#import "SydiaTypes.h"

NS_ASSUME_NONNULL_BEGIN

/// Client for sydia-server's in-house push service (`/store/v1/push/...`).
/// No APNs or Apple developer account is involved: the device holds a
/// `deviceToken` and long-polls for notifications.
///
/// A package can ship this client (or the Swift wrapper) to subscribe its
/// users to a topic such as `dev.sydia.welcome`; the package owner's backend
/// (or a sydia-server plugin) sends notifications for that topic.
@interface SydiaPushClient : NSObject

@property (nonatomic, strong, readonly) NSURL *baseURL;
/// Device bearer token returned once by `registerDeviceWithName:topics:`.
@property (nonatomic, copy, readonly, nullable) NSString *deviceToken;

- (instancetype)initWithBaseURL:(NSURL *)baseURL;
- (instancetype)initWithBaseURL:(NSURL *)baseURL
           sessionConfiguration:(nullable NSURLSessionConfiguration *)configuration NS_DESIGNATED_INITIALIZER;

/// Sets or clears the device token used by authenticated push calls.
- (void)updateDeviceToken:(nullable NSString *)deviceToken;

/// `POST /store/v1/push/devices`
- (void)registerDeviceWithName:(nullable NSString *)name
                        topics:(NSArray<NSString *> *)topics
                    completion:(void (^)(SydiaPushRegistration * _Nullable registration, NSError * _Nullable error))completion;

/// `PUT /store/v1/push/devices/topics`
- (void)updateTopics:(NSArray<NSString *> *)topics
          completion:(void (^)(NSArray<NSString *> * _Nullable topics, NSError * _Nullable error))completion;

/// `DELETE /store/v1/push/devices`
- (void)unregisterWithCompletion:(void (^)(BOOL success, NSError * _Nullable error))completion;

/// `GET /store/v1/push/messages?after=<seq>&wait=<seconds>` — returns queued
/// messages with a sequence number greater than `seq`. Pass `wait > 0`
/// (clamped to 20 s by the server) for a long poll. Track the highest `seq`
/// you processed and pass it on the next call.
- (void)pollAfter:(int64_t)seq
             wait:(NSTimeInterval)seconds
       completion:(void (^)(NSArray<SydiaPushMessage *> * _Nullable messages, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
