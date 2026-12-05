// Shared by SFWebServer.m (TLS, listening, dispatch, security headers) and SFWebServer+API.m (the JSON routes).
#import "SFWebServer.h"
#import "SFLocalHTTP.h"
#import "SFWebAccess.h"

// An answer from any queue (the exchange's calls go to its server queue)
void SFWebReply(SFHTTPExchange *x, NSInteger status, id object);

@interface SFWebServer (API)
// Main thread. `verdict`: SFWebAccess's for the client - allowed (`peer`: the device as the tailnet
// names it), refused (403 not_allowed; `text` why) or undecided (503 not_ready; `text`). /hello answers
// allowed and refused itself.
- (void)api:(SFHTTPExchange *)x parts:(NSArray *)parts verdict:(SFWebVerdict)verdict peer:(SFWebPeer *)peer text:(NSString *)text;
@end
