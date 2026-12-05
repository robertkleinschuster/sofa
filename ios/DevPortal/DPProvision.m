#import "DPProvision.h"

@implementation DPProvision

+ (NSDate *)expirationOfProfile:(NSData *)profile {
    if (!profile.length) return nil;
    NSData *open = [@"<?xml" dataUsingEncoding:NSUTF8StringEncoding], *close = [@"</plist>" dataUsingEncoding:NSUTF8StringEncoding];
    NSRange start = [profile rangeOfData:open options:0 range:NSMakeRange(0, profile.length)];
    if (start.location == NSNotFound) return nil;
    NSUInteger from = NSMaxRange(start);
    NSRange end = [profile rangeOfData:close options:0 range:NSMakeRange(from, profile.length - from)];
    if (end.location == NSNotFound) return nil;
    NSData *plist = [profile subdataWithRange:NSMakeRange(start.location, NSMaxRange(end) - start.location)];
    id d = [NSPropertyListSerialization propertyListWithData:plist options:NSPropertyListImmutable format:NULL error:nil];
    id expiry = [d isKindOfClass:[NSDictionary class]] ? d[@"ExpirationDate"] : nil;
    return [expiry isKindOfClass:[NSDate class]] ? expiry : nil;
}

+ (NSDate *)expirationOfEmbeddedProfile {
    NSString *path = [[NSBundle mainBundle] pathForResource:@"embedded" ofType:@"mobileprovision"];
    return path ? [self expirationOfProfile:[NSData dataWithContentsOfFile:path]] : nil;
}

+ (NSInteger)daysFrom:(NSDate *)now until:(NSDate *)expiry {
    return (NSInteger)floor([expiry timeIntervalSinceDate:now] / 86400);
}

@end
