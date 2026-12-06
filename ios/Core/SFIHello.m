#import "SFIHello.h"
#import "SFIAPI.h"
#import "SFIModel.h"   // SFIDict, SFIStr, SFINum
#import "SFIConnection.h"   // SFITailnetHost

BOOL SFIUndecided(NSError *error) {
    return [error.domain isEqualToString:NSURLErrorDomain] || [[SFIAPI codeOf:error] isEqualToString:SFINotReady];
}

@implementation SFIHello {
    NSArray *_features;
}

- (NSArray *)features { return _features ?: @[]; }

+ (instancetype)helloWithJSON:(id)json error:(NSError *)error {
    SFIHello *h = [self new];
    NSString *code = [SFIAPI codeOf:error];
    NSDictionary *d = SFIDict(json);
    if ([code isEqualToString:SFINotAllowed]) {
        h->_access = SFIAccessRefused;
        h->_message = error.localizedDescription;
    } else if (SFIUndecided(error)) {
        h->_access = SFIAccessUndecided;
        h->_notReady = [code isEqualToString:SFINotReady];
        h->_message = [SFIAPI messageOf:error];
    } else if (error) {
        h->_access = SFIAccessNoSofa;
        h->_message = [SFIAPI messageOf:error];
    } else if (![SFIStr(d[@"name"]) isEqualToString:@"Sofa"] || !SFINum(d[@"allowed"])) {
        h->_access = SFIAccessNoSofa;
        h->_message = @"Dort antwortet kein Sofa.";
    } else if (SFINum(d[@"allowed"]).boolValue) {
        h->_access = SFIAccessAllowed;
        NSString *address = [SFIStr(d[@"address"]) lowercaseString];
        if (SFITailnetHost(address)) h->_address = address;
        NSMutableArray *features = [NSMutableArray array];
        for (id f in SFIArr(d[@"features"])) if (SFIStr(f)) [features addObject:f];
        h->_features = features;
    } else {
        h->_access = SFIAccessRefused;
        h->_message = SFIStr(d[@"refusal"]).length ? d[@"refusal"] : @"Dieses Gerät darf Sofa nicht benutzen.";
    }
    return h;
}

- (NSString *)refusalAfter:(NSString *)current {
    switch (_access) {
        case SFIAccessAllowed: return nil;
        case SFIAccessRefused: return _message;
        default: return current;
    }
}

@end
