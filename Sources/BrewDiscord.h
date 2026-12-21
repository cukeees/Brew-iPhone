#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Discord Rich Presence from the iPhone (Brew 0.9), through the Discord Social SDK.
// When the SDK isn't part of the build, `available` is NO and every call does nothing.
@interface BrewDiscord : NSObject
@property (class, nonatomic, readonly) BrewDiscord *shared;
@property (nonatomic, readonly) BOOL available;
// Status text for Settings; ready = signed in and able to show a status.
@property (nonatomic, copy, nullable) void (^onStatus)(NSString *text, BOOL ready);
// A new refresh token to keep in the Keychain (nil = forget it).
@property (nonatomic, copy, nullable) void (^onToken)(NSString *_Nullable refreshToken);
- (void)startWithApp:(NSString *)appId refreshToken:(nullable NSString *)token NS_SWIFT_NAME(start(app:refreshToken:));
- (void)linkAccount;
- (void)unlinkAccount;
- (void)retry;
- (void)tick;
- (void)showTitle:(NSString *)title artist:(NSString *)artist album:(NSString *)album cover:(nullable NSString *)cover
            start:(double)startMs end:(double)endMs button:(nullable NSString *)url
    NS_SWIFT_NAME(show(title:artist:album:cover:start:end:button:));
- (void)clear;
@end

NS_ASSUME_NONNULL_END
