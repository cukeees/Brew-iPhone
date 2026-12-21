// Brew 0.9 · Discord Rich Presence from the iPhone, through the Discord Social SDK (discordpp).
// The SDK comes from your Discord Developer Portal; the GitHub workflow adds it to the build (see discord_sdk.py).
// Without it this file compiles to a stub, so Brew still builds and Settings says "Not in this build".
#import "BrewDiscord.h"

#if __has_include(<discord_partner_sdk/discordpp.h>)
#define DISCORDPP_IMPLEMENTATION
#include <discord_partner_sdk/discordpp.h>
#include <memory>
#include <string>
#define BREW_DISCORD 1
#else
#define BREW_DISCORD 0
#endif

@implementation BrewDiscord {
#if BREW_DISCORD
    std::shared_ptr<discordpp::Client> _client;
    uint64_t _app;
    std::string _refresh;
    BOOL _busy;
#endif
}

+ (BrewDiscord *)shared {
    static BrewDiscord *one;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ one = [BrewDiscord new]; });
    return one;
}

- (BOOL)available { return BREW_DISCORD ? YES : NO; }

#if BREW_DISCORD

static NSString *BrewNS(const std::string &s) { return [NSString stringWithUTF8String:s.c_str()] ?: @""; }
static std::string BrewCpp(NSString *s) { return s ? std::string(s.UTF8String ?: "") : std::string(); }

- (void)say:(NSString *)text ready:(BOOL)ready {
    void (^cb)(NSString *, BOOL) = self.onStatus;
    if (cb) dispatch_async(dispatch_get_main_queue(), ^{ cb(text, ready); });
}
- (void)keep:(nullable NSString *)token {
    void (^cb)(NSString *) = self.onToken;
    if (cb) dispatch_async(dispatch_get_main_queue(), ^{ cb(token); });
}

- (void)startWithApp:(NSString *)appId refreshToken:(NSString *)token {
    if (_client) return;
    _app = strtoull(appId.UTF8String, nullptr, 10);
    _client = std::make_shared<discordpp::Client>();
    _client->SetApplicationId(_app);
    __weak BrewDiscord *weak = self;
    _client->SetStatusChangedCallback([weak](discordpp::Client::Status status, discordpp::Client::Error error, int32_t) {
        BrewDiscord *me = weak;
        if (!me) return;
        BOOL ready = status == discordpp::Client::Status::Ready;
        NSString *text = ready ? @"Connected" : BrewNS(discordpp::Client::StatusToString(status));
        if (error != discordpp::Client::Error::None)
            text = [NSString stringWithFormat:@"%@ · %@", text, BrewNS(discordpp::Client::ErrorToString(error))];
        [me say:text ready:ready];
    });
    if (token.length) { _refresh = BrewCpp(token); [self retry]; }
}

// Sign in again with the saved refresh token (at launch, and after losing the connection).
- (void)retry {
    if (!_client || _refresh.empty() || _busy) return;
    _busy = YES;
    [self say:@"Connecting…" ready:NO];
    __weak BrewDiscord *weak = self;
    _client->RefreshToken(_app, _refresh, [weak](discordpp::ClientResult result, std::string access, std::string refresh,
                                                 discordpp::AuthorizationTokenType, int32_t, std::string) {
        BrewDiscord *me = weak;
        if (!me) return;
        me->_busy = NO;
        if (!result.Successful()) {
            // Keep the token: no internet is the usual reason. If Discord really logged us out, "Connect Discord" again fixes it.
            [me say:[NSString stringWithFormat:@"Couldn't reach Discord · %@", BrewNS(result.Error())] ready:NO];
            return;
        }
        [me useAccess:access refresh:refresh];
    });
}

- (void)useAccess:(std::string)access refresh:(std::string)refresh {
    if (!refresh.empty()) { _refresh = refresh; [self keep:BrewNS(refresh)]; }
    __weak BrewDiscord *weak = self;
    _client->UpdateToken(discordpp::AuthorizationTokenType::Bearer, access, [weak](discordpp::ClientResult result) {
        BrewDiscord *me = weak;
        if (!me) return;
        if (result.Successful()) me->_client->Connect();
        else [me say:BrewNS(result.Error()) ready:NO];
    });
}

// "Connect Discord": opens the Discord app (or the browser) to approve, then comes back to Brew.
- (void)linkAccount {
    if (!_client) return;
    auto verifier = _client->CreateAuthorizationCodeVerifier();
    std::string secret = verifier.Verifier();
    discordpp::AuthorizationArgs args{};
    args.SetClientId(_app);
    args.SetScopes(discordpp::Client::GetDefaultPresenceScopes());
    args.SetCodeChallenge(verifier.Challenge());
    uint64_t app = _app;
    [self say:@"Waiting for Discord…" ready:NO];
    __weak BrewDiscord *weak = self;
    _client->Authorize(args, [weak, secret, app](discordpp::ClientResult result, std::string code, std::string redirect) {
        BrewDiscord *me = weak;
        if (!me) return;
        if (!result.Successful()) { [me say:BrewNS(result.Error()) ready:NO]; return; }
        me->_client->GetToken(app, code, secret, redirect, [weak](discordpp::ClientResult r, std::string access, std::string refresh,
                                                                 discordpp::AuthorizationTokenType, int32_t, std::string) {
            BrewDiscord *again = weak;
            if (!again) return;
            if (!r.Successful()) { [again say:BrewNS(r.Error()) ready:NO]; return; }
            [again useAccess:access refresh:refresh];
        });
    });
}

- (void)unlinkAccount {
    if (_client) { _client->ClearRichPresence(); _client->Disconnect(); }
    _refresh.clear();
    [self keep:nil];
    [self say:@"Not connected" ready:NO];
}

- (void)tick { if (_client) discordpp::RunCallbacks(); }

- (void)showTitle:(NSString *)title artist:(NSString *)artist album:(NSString *)album cover:(NSString *)cover
            start:(double)startMs end:(double)endMs button:(NSString *)url {
    if (!_client) return;
    discordpp::Activity activity;
    activity.SetType(discordpp::ActivityTypes::Listening);
    activity.SetDetails(BrewCpp(title));
    if (artist.length) activity.SetState(BrewCpp(artist));
    activity.SetStatusDisplayType(discordpp::StatusDisplayTypes::Details);   // "Listening to <song>" in the member list
    discordpp::ActivityTimestamps times;
    times.SetStart((uint64_t)startMs);
    if (endMs > startMs) times.SetEnd((uint64_t)endMs);
    activity.SetTimestamps(times);
    if (cover.length) {
        discordpp::ActivityAssets assets;
        assets.SetLargeImage(BrewCpp(cover));
        assets.SetLargeText(BrewCpp(album));
        activity.SetAssets(assets);
    }
    if (url.length) {
        discordpp::ActivityButton button;
        button.SetLabel("listen along on cukees.com");
        button.SetUrl(BrewCpp(url));
        activity.AddButton(button);
    }
    _client->UpdateRichPresence(activity, [](discordpp::ClientResult) {});
}

- (void)clear { if (_client) _client->ClearRichPresence(); }

#else

- (void)startWithApp:(NSString *)appId refreshToken:(NSString *)token {}
- (void)linkAccount {}
- (void)unlinkAccount {}
- (void)retry {}
- (void)tick {}
- (void)showTitle:(NSString *)title artist:(NSString *)artist album:(NSString *)album cover:(NSString *)cover
            start:(double)startMs end:(double)endMs button:(NSString *)url {}
- (void)clear {}

#endif

@end
