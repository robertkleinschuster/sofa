// The lounge API's request encoding (pure): form bodies as youtube.com/tv sends them, the zx nonce.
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
