#import "SFICompat.h"

static NSString *SFIEscape(NSString *s) {
    NSMutableCharacterSet *ok = [NSMutableCharacterSet alphanumericCharacterSet];
    [ok addCharactersInString:@"-._~"];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:ok];
}

NSString *SFIQueryString(NSDictionary *query) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *k in [query.allKeys sortedArrayUsingSelector:@selector(compare:)])
        [parts addObject:[NSString stringWithFormat:@"%@=%@", SFIEscape(k), SFIEscape([query[k] description])]];
    return [parts componentsJoinedByString:@"&"];
}

NSDictionary *SFIQueryParse(NSString *query) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *part in [query componentsSeparatedByString:@"&"]) {
        NSRange eq = [part rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *k = [[part substringToIndex:eq.location] stringByRemovingPercentEncoding];
        NSString *v = [[[part substringFromIndex:eq.location + 1] stringByReplacingOccurrencesOfString:@"+" withString:@" "] stringByRemovingPercentEncoding];
        if (k && v) d[k] = v;
    }
    return d;
}
