// Shared by SFWebServer.m (TLS, listening, dispatch, security headers) and SFWebServer+API.m (the JSON routes).
#import "SFWebServer.h"
#import "SFLocalHTTP.h"
#import "SFWebAccess.h"

// An answer from any queue (the exchange's calls go to its server queue)
void SFWebReply(SFHTTPExchange *x, NSInteger status, id object);

@interface SFWebServer (API)
// Main thread. `peer`: the device as the tailnet names it (SFWebAccess); nil = it may not (`refusal`
// says why) - only hello answers then.
- (void)api:(SFHTTPExchange *)x parts:(NSArray *)parts peer:(SFWebPeer *)peer refusal:(NSString *)refusal;
@end
