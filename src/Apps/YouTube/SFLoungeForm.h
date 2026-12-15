// The lounge API's request encoding (pure): form bodies as youtube.com/tv sends them, the zx nonce,
// the screen identity's answer. Tests: tests/units/loungeretry.m.
#import <Foundation/Foundation.h>

static inline NSString *formEncode(NSString *s) {
    return (__bridge_transfer NSString *)CFURLCreateStringByAddingPercentEscapes(NULL, (__bridge CFStringRef)(s ?: @""), NULL,
        CFSTR(":/?#[]@!$&'()*+,;=\" %<>{}|\\^`"), kCFStringEncodingUTF8);
}
static inline NSString *formBody(NSArray *pairs) {   // @[@[k,v], ...] (order is kept)
    NSMutableArray *a = [NSMutableArray new];
    for (NSArray *p in pairs) [a addObject:[NSString stringWithFormat:@"%@=%@", formEncode(p[0]), formEncode(p[1])]];
    return [a componentsJoinedByString:@"&"];
}
static inline NSString *zx(void) {
    static const char cs[] = "abcdefghijklmnopqrstuvwxyz0123456789";
    char b[13]; for (int i = 0; i < 12; i++) b[i] = cs[arc4random_uniform(36)]; b[12] = 0;
    return @(b);
}

// A screen identity (generate_screen_id?enable_screen_id_secret_generation=true): since 2026-12
// YouTube refuses a screen without its secret - bind and get_pairing_code answer 403 "Invalid or
// missing screen id secret" - and youtube.com/tv asks for the pair: {"screenId", "screenIdSecret"}.
// The screenId, its secret into *secret; nil for anything else (the old plain-text id included:
// it is no use any more).
static inline NSString *SFLoungeScreenFrom(NSData *d, NSString **secret) {
    id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    NSString *sid = [j isKindOfClass:[NSDictionary class]] ? j[@"screenId"] : nil, *sec = [j isKindOfClass:[NSDictionary class]] ? j[@"screenIdSecret"] : nil;
    if (![sid isKindOfClass:[NSString class]] || sid.length < 10 || sid.length > 128 || ![sec isKindOfClass:[NSString class]] || !sec.length) return nil;
    if (secret) *secret = sec;
    return sid;
}
// what every bind and get_pairing_code carries with it
static inline NSArray *SFLoungeSecretParams(NSString *secret) {
    return @[@[@"screenIdSecret", secret ?: @""], @[@"enforce_screen_id_secret_validation", @"true"]];
}
